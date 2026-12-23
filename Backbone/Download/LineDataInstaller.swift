import Foundation
import CryptoKit
import Combine

public enum LineDataError: LocalizedError {
    case badResponse(Int)
    case checksumMismatch(String)
    case invalidLine(String)
    case schemaTooOld(Int)
    case schemaTooNew(Int)

    public var errorDescription: String? {
        switch self {
        case .badResponse(let code): return "Server returned \(code)"
        case .checksumMismatch(let file): return "\(file) did not match its checksum"
        case .invalidLine(let folder): return "Could not read the expected line in \(folder)/Line.json"
        case .schemaTooOld(let v): return "Data format \(v) is too old for this app"
        case .schemaTooNew(let v): return "Data format \(v) is newer than this app understands"
        }
    }
}

/// A file the device does not have, or has an outdated copy of.
public struct PendingLine: Identifiable, Sendable, Equatable {
    public let line: CatalogLine
    public let needsLine: Bool
    public let needsBadge: Bool

    public var id: String { line.id }

    /// Line.json is the bulk of a line; a badge-only patch is a few kilobytes.
    var weight: Int { needsLine ? line.bytes : 2_048 }
}

/// What a running download has done so far.
public struct LineDataProgress: Sendable, Equatable {
    public var totalLines: Int
    public var completedLines: Int
    public var totalBytes: Int
    public var completedBytes: Int
    /// The line being written, for a caption.
    public var currentLine: String?

    public var fraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1, max(0, Double(completedBytes) / Double(totalBytes)))
    }
}

/// Keeps the device's copy of the data repository in step with the catalog.
///
/// The app carries every line, so there is nothing to choose: one download
/// brings the device up to the catalog, and later checks re-fetch only the
/// lines whose hashes moved.
@MainActor
public final class LineDataInstaller: ObservableObject {

    public static let shared = LineDataInstaller()

    /// The branch the data repository is normally read from.
    public static let defaultBranch = "main"
    private static let branchKey = "lineData.branch"

    /// Branch of the data repository the device tracks. `overhead://trackChange`
    /// points a build at work in progress; everything else stays on `main`.
    public static var branch: String {
        get { UserDefaults.standard.string(forKey: branchKey) ?? defaultBranch }
        set {
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || trimmed == defaultBranch {
                UserDefaults.standard.removeObject(forKey: branchKey)
            } else {
                UserDefaults.standard.set(trimmed, forKey: branchKey)
            }
        }
    }

    /// Root of the published data repository.
    public static var baseURL: URL {
        let branch = branch
        let escaped = branch.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? branch
        return URL(string: "https://raw.githubusercontent.com/katagaki/OverheadData/\(escaped)/")
            ?? URL(string: "https://raw.githubusercontent.com/katagaki/OverheadData/\(defaultBranch)/")!
    }

    public static var archiveURL: URL {
        let branch = branch
        let escaped = branch.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? branch
        return URL(string: "https://codeload.github.com/katagaki/OverheadData/tar.gz/refs/heads/\(escaped)")
            ?? URL(string: "https://codeload.github.com/katagaki/OverheadData/tar.gz/refs/heads/\(defaultBranch)")!
    }

    /// Outstanding work: missing lines on a fresh install, changed ones after.
    @Published public private(set) var pending: [PendingLine] = []
    /// Non-nil only while a download is running.
    @Published public private(set) var progress: LineDataProgress?
    @Published public private(set) var isChecking = false
    /// The published data has moved to a format this build cannot read.
    @Published public private(set) var needsAppUpdate = false
    @Published public private(set) var lastChecked: Date?
    /// How many of the catalog's lines are on the device.
    @Published public private(set) var installedCount = 0
    /// Lines on disk that this build could not read.
    @Published public private(set) var failedLines: [CatalogLine] = []
    /// The version the data on disk answers to. The catalog file lands during
    /// the check, ahead of the lines it describes, so its own version runs on
    /// in front of what the device actually holds.
    @Published public private(set) var installedVersion: String = Catalog.current.version
    /// Bumped by every wipe, so a screen watching for one sees the second in
    /// a row as well as the first.
    @Published public private(set) var wipeCount = 0
    @Published public private(set) var assetsVersion = 0

    private let defaults = UserDefaults.standard
    private let etagKey = "lineData.catalogETag"
    private let modifiedKey = "lineData.catalogModified"
    private let checkedKey = "lineData.lastChecked"
    private let pinnedKey = "lineData.pinnedToLegacy"
    /// The schema the pin was taken for, so a later build can drop it.
    private let pinnedSchemaKey = "lineData.pinnedSchema"
    private let installedVersionKey = "lineData.installedVersion"
    /// The background refresh must not spend the user's cellular allowance;
    /// the screens they are looking at may use whatever they are connected to.
    public var restrictsToUnmeteredNetworks = false
    private nonisolated let meteredSession: URLSession
    private nonisolated let unmeteredSession: URLSession
    private var session: URLSession { restrictsToUnmeteredNetworks ? unmeteredSession : meteredSession }

    private var settledBytes = 0

    private init() {
        meteredSession = URLSession(configuration: Self.configuration(unmetered: false))
        unmeteredSession = URLSession(configuration: Self.configuration(unmetered: true))
        lastChecked = defaults.object(forKey: checkedKey) as? Date
        installedVersion = defaults.string(forKey: installedVersionKey) ?? Catalog.current.version
        needsAppUpdate = defaults.bool(forKey: pinnedKey)
        // The pin belongs to the build that took it: once the app understands
        // a newer schema, it follows the live catalog again.
        if needsAppUpdate,
           defaults.integer(forKey: pinnedSchemaKey) < Catalog.supportedSchemaVersions.upperBound {
            pin(toLegacy: false)
        }
    }

    private static func configuration(unmetered: Bool) -> URLSessionConfiguration {
        let config = URLSessionConfiguration.default
        config.waitsForConnectivity = true
        // URLSession's own cache would revalidate behind our back and hand us a
        // 200, hiding the cheap 304. Ours are the conditional headers that count.
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        if unmetered {
            // A backstop behind the path check, in case the phone falls back to
            // cellular part-way through a run.
            config.allowsExpensiveNetworkAccess = false
            config.allowsConstrainedNetworkAccess = false
        }
        return config
    }

    /// The catalog this build should read. Once the repository moves to a
    /// newer schema, an old build keeps reading the snapshot frozen for it.
    private var catalogURL: URL {
        needsAppUpdate
            ? Self.baseURL.appendingPathComponent(
                "legacy/v\(Catalog.supportedSchemaVersions.upperBound)/catalog.json")
            : Self.baseURL.appendingPathComponent("catalog.json")
    }

    // MARK: - State

    public var isDownloading: Bool { progress != nil }
    public var isBusy: Bool { isDownloading || isChecking }
    /// A wipe in flight; a download started meanwhile waits for it.
    private var wipeTask: Task<Void, Never>?
    private var assetsTask: Task<Void, Never>?
    /// Nothing on the device yet, so the next download is the first one.
    public var isFirstDownload: Bool { installedCount == 0 }
    public var hasPendingWork: Bool { !pending.isEmpty }
    /// Worth badging: data the device is missing or has fallen behind on.
    public var hasUpdate: Bool { hasPendingWork && !isDownloading }
    public var pendingBytes: Int { pending.reduce(0) { $0 + $1.weight } }
    /// Everything the catalog lists, for the first-run offer.
    public var catalogBytes: Int { Catalog.current.lines.reduce(0) { $0 + $1.bytes } }

    // MARK: - Update check

    /// One conditional GET. A 304 costs a few hundred bytes and means the
    /// catalog is unchanged, so the pending set cannot have moved either.
    @discardableResult
    public func refreshCatalog(force: Bool = false) async throws -> Bool {
        await wipeTask?.value
        isChecking = true
        defer { isChecking = false }

        var request = URLRequest(url: catalogURL)
        if !force, hasLocalCatalog, catalogAssetsPresent {
            if let etag = defaults.string(forKey: etagKey) {
                request.setValue(etag, forHTTPHeaderField: "If-None-Match")
            } else if let modified = defaults.string(forKey: modifiedKey) {
                request.setValue(modified, forHTTPHeaderField: "If-Modified-Since")
            }
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw LineDataError.badResponse(0) }

        lastChecked = Date()
        defaults.set(lastChecked, forKey: checkedKey)

        if http.statusCode == 304 {
            await recomputePending()
            return false
        }
        guard http.statusCode == 200 else { throw LineDataError.badResponse(http.statusCode) }

        let catalog = try JSONDecoder().decode(LineCatalog.self, from: data)
        guard !catalog.needsSchemaUpgrade else { throw LineDataError.schemaTooOld(catalog.schemaVersion) }
        guard catalog.schemaVersion <= Catalog.supportedSchemaVersions.upperBound else {
            // The repository has moved on. Pin to the snapshot kept for this
            // schema if there is one, and say so either way — silently serving
            // stale timetables forever is worse than an honest row.
            pin(toLegacy: true)
            if try await adoptLegacyCatalog() { return true }
            throw LineDataError.schemaTooNew(catalog.schemaVersion)
        }
        if !needsAppUpdate { pin(toLegacy: false) }

        try FileManager.default.createDirectory(at: LineDataStore.installedRoot,
                                                withIntermediateDirectories: true)
        try data.write(to: LineDataStore.installedRoot.appendingPathComponent("catalog.json"),
                       options: .atomic)
        clearValidator()
        Catalog.reload()
        StaticTrainData.invalidate()
        await recomputePending()
        startCatalogAssetsRefresh(catalog: catalog, response: http, base: Self.baseURL)
        return true
    }

    /// Fetches the catalog frozen for this build's schema. False when the
    /// repository publishes no snapshot for it.
    private func adoptLegacyCatalog() async throws -> Bool {
        var request = URLRequest(url: catalogURL)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              let catalog = try? JSONDecoder().decode(LineCatalog.self, from: data),
              Catalog.supportedSchemaVersions.contains(catalog.schemaVersion)
        else { return false }

        try FileManager.default.createDirectory(at: LineDataStore.installedRoot,
                                                withIntermediateDirectories: true)
        try data.write(to: LineDataStore.installedRoot.appendingPathComponent("catalog.json"),
                       options: .atomic)
        clearValidator()
        Catalog.reload()
        StaticTrainData.invalidate()
        await recomputePending()
        startCatalogAssetsRefresh(catalog: catalog, response: http, base: Self.baseURL)
        return true
    }

    /// Validators belong to whichever catalog we are following.
    private func pin(toLegacy pinned: Bool) {
        guard pinned != needsAppUpdate else { return }
        needsAppUpdate = pinned
        defaults.set(pinned, forKey: pinnedKey)
        defaults.set(pinned ? Catalog.supportedSchemaVersions.upperBound : 0, forKey: pinnedSchemaKey)
        defaults.removeObject(forKey: etagKey)
        defaults.removeObject(forKey: modifiedKey)
    }

    /// Only claim to hold a copy if one is actually on disk: otherwise a 304
    /// would leave the app with no catalog at all.
    private var hasLocalCatalog: Bool {
        FileManager.default.fileExists(
            atPath: LineDataStore.installedRoot.appendingPathComponent("catalog.json").path)
    }

    private var catalogAssetsPresent: Bool {
        let catalog = Catalog.current
        let root = LineDataStore.installedRoot
        let files = catalog.styles.map { "BadgeStyles/\($0).json" }
            + (catalog.operatorIcons ?? []).map { "OperatorIcons/\($0).png" }
        let missing = files.filter {
            !FileManager.default.fileExists(atPath: root.appendingPathComponent($0).path)
        }
        #if DEBUG
        if !missing.isEmpty { NSLog("[OverheadData] missing catalog assets: %@", missing.joined(separator: ", ")) }
        #endif
        return missing.isEmpty
    }

    private func clearValidator() {
        defaults.removeObject(forKey: etagKey)
        defaults.removeObject(forKey: modifiedKey)
    }

    private func storeValidator(from http: HTTPURLResponse) {
        if let etag = http.value(forHTTPHeaderField: "Etag") {
            defaults.set(etag, forKey: etagKey)
        } else if let modified = http.value(forHTTPHeaderField: "Last-Modified") {
            defaults.set(modified, forKey: modifiedKey)
        }
    }

    private func startCatalogAssetsRefresh(catalog: LineCatalog, response: HTTPURLResponse, base: URL) {
        assetsTask?.cancel()
        let styles = catalog.styles
        let icons = catalog.operatorIcons ?? []
        let catalogVersion = catalog.version
        let etag = response.value(forHTTPHeaderField: "Etag")
        let modified = response.value(forHTTPHeaderField: "Last-Modified")
        assetsTask = Task { [weak self] in
            guard let self else { return }
            let landed = (try? await self.refreshCatalogAssets(styles: styles, icons: icons, base: base)) ?? false
            guard !Task.isCancelled else { return }
            BadgeStyles.invalidate()
            self.assetsVersion += 1
            NotificationCenter.default.post(name: StaticTrainData.didChangeNotification, object: nil)
            if landed, Catalog.current.version == catalogVersion {
                if let etag {
                    self.defaults.set(etag, forKey: self.etagKey)
                } else if let modified {
                    self.defaults.set(modified, forKey: self.modifiedKey)
                }
            }
        }
    }

    private func refreshCatalogAssets(styles: [String], icons: [String], base: URL) async throws -> Bool {
        let stylesDir = LineDataStore.installedRoot.appendingPathComponent("BadgeStyles", isDirectory: true)
        try FileManager.default.createDirectory(at: stylesDir, withIntermediateDirectories: true)
        let iconsDir = LineDataStore.installedRoot.appendingPathComponent("OperatorIcons", isDirectory: true)
        if !icons.isEmpty {
            try FileManager.default.createDirectory(at: iconsDir, withIntermediateDirectories: true)
        }

        let dataPath = Catalog.dataPath
        let jobs: [(URL, URL)] = styles.map {
            (base.appendingPathComponent("\(dataPath)BadgeStyles/\($0).json"),
             stylesDir.appendingPathComponent("\($0).json"))
        } + icons.map {
            (base.appendingPathComponent("\(dataPath)OperatorIcons/\($0).png"),
             iconsDir.appendingPathComponent("\($0).png"))
        }
        guard !jobs.isEmpty else { return true }

        let session = self.session
        return await withTaskGroup(of: Bool.self) { group in
            var nextIndex = 0
            var complete = true
            let limit = min(Self.assetParallelism, jobs.count)
            for _ in 0..<limit {
                let (source, destination) = jobs[nextIndex]
                nextIndex += 1
                group.addTask {
                    guard let data = try? await Self.fetch(source, using: session) else { return false }
                    return (try? data.write(to: destination, options: .atomic)) != nil
                }
            }
            for await ok in group {
                if !ok { complete = false }
                if nextIndex < jobs.count {
                    let (source, destination) = jobs[nextIndex]
                    nextIndex += 1
                    group.addTask {
                        guard let data = try? await Self.fetch(source, using: session) else { return false }
                        return (try? data.write(to: destination, options: .atomic)) != nil
                    }
                }
            }
            return complete
        }
    }

    // MARK: - Pending work

    /// Compares what is on disk against the catalog's hashes. Hashing 18 MB is
    /// not main-thread work, and the file per line is the patch unit: a line
    /// whose hash still matches is not fetched again.
    public func recomputePending() async {
        let lines = Catalog.current.lines
        let linesDir = LineDataStore.installedRoot.appendingPathComponent("Lines", isDirectory: true)
        if !FileManager.default.fileExists(atPath: linesDir.path) {
            pending = lines.map { PendingLine(line: $0, needsLine: true, needsBadge: true) }
            installedCount = 0
            failedLines = []
            if lines.isEmpty {
                installedVersion = Catalog.current.version
                defaults.set(installedVersion, forKey: installedVersionKey)
            }
            return
        }
        let result = await Task.detached(priority: .utility) { () -> ([PendingLine], Int, [CatalogLine]) in
            var work: [PendingLine] = []
            var installed = 0
            var failed: [CatalogLine] = []
            let undecodable = StaticTrainData.undecodableFolders()
            for line in lines {
                let lineURL = LineDataStore.installedURL(folder: line.folder, file: "Line.json")
                let badgeURL = LineDataStore.installedURL(folder: line.folder, file: "Badge.json")
                let lineData = try? Data(contentsOf: lineURL)
                let badgeData = try? Data(contentsOf: badgeURL)
                if lineData != nil {
                    if undecodable.contains(line.folder) { failed.append(line) } else { installed += 1 }
                }
                let needsLine = lineData.map { Self.hash($0) != line.sha256 } ?? true
                let needsBadge = badgeData.map { Self.hash($0) != line.badgeSha256 } ?? true
                if needsLine || needsBadge {
                    work.append(PendingLine(line: line, needsLine: needsLine, needsBadge: needsBadge))
                }
            }
            return (work, installed, failed)
        }.value
        pending = result.0
        installedCount = result.1
        failedLines = result.2
        // Nothing outstanding means the disk matches the catalog, so the
        // catalog's version is now the installed one.
        if result.0.isEmpty {
            installedVersion = Catalog.current.version
            defaults.set(installedVersion, forKey: installedVersionKey)
        }
    }

    // MARK: - Download

    static let parallelism = 16
    static let assetParallelism = 24
    static let installParallelism = 8
    nonisolated static let bulkThreshold = 20

    private struct InstallOutcome: @unchecked Sendable {
        let lines: [StaticTrainLine]
        let badgeWrote: Bool
        let error: Error?
    }

    nonisolated static func shouldUseBulkArchive(for work: [PendingLine], catalogBytes: Int) -> Bool {
        let lineWork = work.filter(\.needsLine)
        guard lineWork.count >= bulkThreshold else { return false }
        guard catalogBytes > 0 else { return true }
        let pendingLineBytes = lineWork.reduce(0) { $0 + $1.line.bytes }
        return pendingLineBytes * 2 >= catalogBytes
    }

    /// Brings the device up to the catalog. Everything the catalog lists ends
    /// up on disk; lines it no longer lists are dropped.
    public func sync() async throws {
        await wipeTask?.value
        guard !isDownloading else { return }
        if Catalog.current.lines.isEmpty { try await refreshCatalog(force: true) }
        if pending.isEmpty { await recomputePending() }
        let work = pending
        guard !work.isEmpty else {
            pruneObsoleteFolders()
            return
        }

        settledBytes = 0
        progress = LineDataProgress(totalLines: work.count, completedLines: 0,
                                    totalBytes: work.reduce(0) { $0 + $1.weight },
                                    completedBytes: 0, currentLine: nil)
        defer {
            progress = nil
        }

        do {
            try await download(work, base: Self.baseURL)
        } catch {
            // Whatever landed before the failure still counts as installed.
            await recomputePending()
            throw error
        }
        pruneObsoleteFolders()
        await recomputePending()
    }

    private func advanceProgress(to bytes: Int) {
        guard let current = progress else { return }
        if bytes > current.completedBytes {
            progress?.completedBytes = min(bytes, current.totalBytes)
        }
    }

    private func download(_ work: [PendingLine], base: URL) async throws {
        var failures: [Error] = []
        if Self.shouldUseBulkArchive(for: work, catalogBytes: catalogBytes),
           let bulk = try await downloadBulk(work) {
            failures.append(contentsOf: bulk.failures)
            if !bulk.remaining.isEmpty {
                let tailFailures = try await downloadIndividual(bulk.remaining, base: base)
                failures.append(contentsOf: tailFailures)
            }
        } else {
            failures.append(contentsOf: try await downloadIndividual(work, base: base))
        }
        if let first = failures.first { throw first }
    }

    private func downloadBulk(_ work: [PendingLine]) async throws -> (remaining: [PendingLine], failures: [Error])? {
        let totalRawBytes = max(work.reduce(0) { $0 + $1.weight }, 1)
        let archiveRawBytes = catalogBytes > 0 ? catalogBytes : totalRawBytes
        let estimatedCompressed = max(archiveRawBytes / 13, 1)
        let archiveURL = Self.archiveURL
        let session = self.session

        let archiveData: Data
        do {
            archiveData = try await Self.fetchArchiveWithProgress(
                archiveURL, estimatedBytes: estimatedCompressed, using: session
            ) { [weak self] fraction in
                Task { @MainActor in
                    guard let self else { return }
                    self.advanceProgress(to: Int(Double(totalRawBytes) * min(0.3, fraction * 0.3)))
                }
            }
        } catch {
            if Self.isCancellation(error) { throw error }
            return nil
        }

        try Task.checkCancellation()

        let dataPath = Catalog.dataPath
        let styles = Catalog.current.styles
        let icons = Catalog.current.operatorIcons ?? []
        let extractTask = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            let files = try TarGzipArchive.extract(archiveData)
            try Task.checkCancellation()
            var matched: [(PendingLine, Data?, Data?)] = []
            var remaining: [PendingLine] = []
            matched.reserveCapacity(work.count)

            let stylesDir = LineDataStore.installedRoot.appendingPathComponent("BadgeStyles", isDirectory: true)
            let iconsDir = LineDataStore.installedRoot.appendingPathComponent("OperatorIcons", isDirectory: true)
            try? FileManager.default.createDirectory(at: stylesDir, withIntermediateDirectories: true)
            if !icons.isEmpty {
                try? FileManager.default.createDirectory(at: iconsDir, withIntermediateDirectories: true)
            }
            var assetsWrote = false
            for style in styles {
                let dst = stylesDir.appendingPathComponent("\(style).json")
                if !FileManager.default.fileExists(atPath: dst.path),
                   let data = files["\(dataPath)BadgeStyles/\(style).json"] {
                    if (try? data.write(to: dst, options: .atomic)) != nil { assetsWrote = true }
                }
            }
            for icon in icons {
                let dst = iconsDir.appendingPathComponent("\(icon).png")
                if !FileManager.default.fileExists(atPath: dst.path),
                   let data = files["\(dataPath)OperatorIcons/\(icon).png"] {
                    if (try? data.write(to: dst, options: .atomic)) != nil { assetsWrote = true }
                }
            }

            for item in work {
                if Task.isCancelled { throw CancellationError() }
                let folder = item.line.folder
                var lineData: Data?
                var badgeData: Data?
                if item.needsLine {
                    guard let data = files["\(dataPath)Lines/\(folder)/Line.json"],
                          Self.hash(data) == item.line.sha256 else {
                        remaining.append(item)
                        continue
                    }
                    lineData = data
                }
                if item.needsBadge {
                    guard let data = files["\(dataPath)Lines/\(folder)/Badge.json"],
                          Self.hash(data) == item.line.badgeSha256 else {
                        remaining.append(item)
                        continue
                    }
                    badgeData = data
                }
                matched.append((item, lineData, badgeData))
            }
            return (remaining, matched, assetsWrote)
        }

        let extracted: ([PendingLine], [(PendingLine, Data?, Data?)], Bool)
        do {
            extracted = try await withTaskCancellationHandler {
                try await extractTask.value
            } onCancel: {
                extractTask.cancel()
            }
        } catch {
            if Self.isCancellation(error) { throw error }
            return nil
        }

        let (remaining, matched, assetsWrote) = extracted
        if assetsWrote {
            assetsTask?.cancel()
            BadgeStyles.invalidate()
            assetsVersion += 1
        }
        guard !matched.isEmpty else { return nil }

        let installBaseBytes = max(progress?.completedBytes ?? 0, Int(Double(totalRawBytes) * 0.35))
        advanceProgress(to: installBaseBytes)
        let installSpanBytes = max(totalRawBytes - installBaseBytes, 1)
        var installed: [StaticTrainLine] = []
        var badgesChanged = false
        var failures: [Error] = []

        await withTaskGroup(of: (PendingLine, InstallOutcome).self) { group in
            var nextIndex = 0
            let limit = min(Self.installParallelism, matched.count)
            for _ in 0..<limit where !Task.isCancelled {
                let (item, lineData, badgeData) = matched[nextIndex]
                nextIndex += 1
                group.addTask {
                    Self.installPayload(item: item, lineData: lineData, badgeData: badgeData)
                }
            }
            for await (item, outcome) in group {
                installed.append(contentsOf: outcome.lines)
                if outcome.badgeWrote { badgesChanged = true }
                if let error = outcome.error { failures.append(error) }
                settledBytes += item.weight
                progress?.completedLines += 1
                progress?.currentLine = item.line.localizedName
                let frac = Double(settledBytes) / Double(totalRawBytes)
                advanceProgress(to: installBaseBytes + Int(Double(installSpanBytes) * frac))

                if !Task.isCancelled, nextIndex < matched.count {
                    let (nextItem, lineData, badgeData) = matched[nextIndex]
                    nextIndex += 1
                    group.addTask {
                        Self.installPayload(item: nextItem, lineData: lineData, badgeData: badgeData)
                    }
                }
            }
        }

        if !installed.isEmpty {
            StaticTrainData.absorb(installed)
        } else if badgesChanged {
            BadgeStyles.invalidate()
            NotificationCenter.default.post(name: StaticTrainData.didChangeNotification, object: nil)
        }

        try Task.checkCancellation()
        return (remaining, failures)
    }

    private func downloadIndividual(_ work: [PendingLine], base: URL) async throws -> [Error] {
        var failures: [Error] = []
        var installed: [StaticTrainLine] = []
        var badgesChanged = false
        let session = self.session
        let dataPath = Catalog.dataPath
        let totalRawBytes = max(progress?.totalBytes ?? work.reduce(0) { $0 + $1.weight }, 1)
        let startBytes = progress?.completedBytes ?? 0
        let remainingSpan = max(totalRawBytes - startBytes, 1)
        let workWeight = max(work.reduce(0) { $0 + $1.weight }, 1)
        var individualSettled = 0

        await withTaskGroup(of: (PendingLine, InstallOutcome).self) { group in
            var nextIndex = 0
            let limit = min(Self.parallelism, work.count)
            for _ in 0..<limit where !Task.isCancelled {
                let item = work[nextIndex]
                nextIndex += 1
                group.addTask {
                    await Self.downloadAndInstall(item, base: base, dataPath: dataPath, using: session)
                }
            }
            for await (item, outcome) in group {
                installed.append(contentsOf: outcome.lines)
                if outcome.badgeWrote { badgesChanged = true }
                if let error = outcome.error { failures.append(error) }
                settledBytes += item.weight
                individualSettled += item.weight
                progress?.completedLines += 1
                let frac = Double(individualSettled) / Double(workWeight)
                advanceProgress(to: startBytes + Int(Double(remainingSpan) * frac))
                progress?.currentLine = item.line.localizedName

                if !Task.isCancelled, nextIndex < work.count {
                    let nextItem = work[nextIndex]
                    nextIndex += 1
                    group.addTask {
                        await Self.downloadAndInstall(nextItem, base: base, dataPath: dataPath, using: session)
                    }
                }
            }
        }

        if !installed.isEmpty {
            StaticTrainData.absorb(installed)
        } else if badgesChanged {
            BadgeStyles.invalidate()
            NotificationCenter.default.post(name: StaticTrainData.didChangeNotification, object: nil)
        }

        try Task.checkCancellation()
        return failures
    }

    /// Removes the unreadable copies so the next sync fetches them afresh.
    public func redownloadFailedLines() async throws {
        await wipeTask?.value
        guard !isDownloading else { return }
        for line in failedLines {
            try? FileManager.default.removeItem(
                at: LineDataStore.installedURL(folder: line.folder, file: "Line.json"))
        }
        await recomputePending()
        try await sync()
    }

    /// Throws away everything that was downloaded — lines, the catalog, the
    /// badge styles and the operator marks — leaving the app on the seed it
    /// shipped with. The repair path for a copy that will not decode, and for
    /// data that has gone stale in a way a patch cannot reach.
    public func removeAllData() async {
        guard !isDownloading else { return }
        assetsTask?.cancel()
        assetsTask = nil
        try? FileManager.default.removeItem(at: LineDataStore.installedRoot)
        defaults.removeObject(forKey: etagKey)
        defaults.removeObject(forKey: modifiedKey)
        defaults.removeObject(forKey: checkedKey)
        defaults.removeObject(forKey: installedVersionKey)
        lastChecked = nil
        StaticTrainData.invalidate()
        installedVersion = Catalog.current.version
        await recomputePending()
    }

    /// Started without waiting, so a screen can move on while the disk
    /// catches up; anything that downloads next lands behind it.
    public func beginRemoveAllData() {
        wipeCount += 1
        wipeTask = Task { [weak self] in await self?.removeAllData() }
    }

    /// Points the device at another branch of the data repository. The stored
    /// hashes and conditional-GET tags belong to the branch being left, so the
    /// switch takes everything down with it and downloads the branch afresh.
    @discardableResult
    public func switchBranch(to branch: String) -> Bool {
        guard !isBusy else { return false }
        let trimmed = branch.trimmingCharacters(in: .whitespacesAndNewlines)
        let target = trimmed.isEmpty ? Self.defaultBranch : trimmed
        guard target != Self.branch else { return false }
        Self.branch = target
        // A pin taken against the branch being left says nothing about the new one.
        pin(toLegacy: false)
        beginRemoveAllData()
        return true
    }

    /// A line dropped from the catalog is data the app can no longer describe.
    private func pruneObsoleteFolders() {
        let root = LineDataStore.installedRoot.appendingPathComponent("Lines", isDirectory: true)
        guard let folders = try? FileManager.default.contentsOfDirectory(
            atPath: root.path) else { return }
        let known = Set(Catalog.current.lines.map(\.folder))
        for folder in folders where !known.contains(folder) {
            try? FileManager.default.removeItem(at: root.appendingPathComponent(folder))
        }
    }

    private nonisolated static func isCancellation(_ error: Error) -> Bool {
        Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled
    }

    private nonisolated static func downloadAndInstall(
        _ item: PendingLine, base: URL, dataPath: String, using session: URLSession
    ) async -> (PendingLine, InstallOutcome) {
        do {
            let folder = item.line.folder
            async let fetchedLine: Data? = {
                guard item.needsLine else { return nil }
                let data = try await fetch(
                    base.appendingPathComponent("\(dataPath)Lines/\(folder)/Line.json"),
                    using: session)
                guard hash(data) == item.line.sha256 else {
                    throw LineDataError.checksumMismatch("\(folder)/Line.json")
                }
                return data
            }()
            async let fetchedBadge: Data? = {
                guard item.needsBadge else { return nil }
                let data = try await fetch(
                    base.appendingPathComponent("\(dataPath)Lines/\(folder)/Badge.json"),
                    using: session)
                guard hash(data) == item.line.badgeSha256 else {
                    throw LineDataError.checksumMismatch("\(folder)/Badge.json")
                }
                return data
            }()
            let (lineData, badgeData) = try await (fetchedLine, fetchedBadge)
            return installPayload(item: item, lineData: lineData, badgeData: badgeData)
        } catch {
            return (item, InstallOutcome(lines: [], badgeWrote: false, error: error))
        }
    }

    private nonisolated static func installPayload(
        item: PendingLine, lineData: Data?, badgeData: Data?
    ) -> (PendingLine, InstallOutcome) {
        var installed: [StaticTrainLine] = []
        var badgeWrote = false
        do {
            let dir = LineDataStore.installedDirectory(folder: item.line.folder)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            if let lineData {
                installed = try LineStore.install(lineData, expectedID: item.line.id, in: dir)
            }
            if let badgeData {
                try badgeData.write(to: dir.appendingPathComponent("Badge.json"), options: .atomic)
                badgeWrote = true
            }
            return (item, InstallOutcome(lines: installed, badgeWrote: badgeWrote, error: nil))
        } catch {
            return (item, InstallOutcome(lines: installed, badgeWrote: badgeWrote, error: error))
        }
    }

    // MARK: - Helpers

    private nonisolated static func fetchArchiveWithProgress(
        _ url: URL, estimatedBytes: Int, using session: URLSession,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> Data {
        let delegate = DownloadProgressDelegate(estimatedBytes: estimatedBytes, onProgress: onProgress)
        let (fileURL, response) = try await session.download(from: url, delegate: delegate)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw LineDataError.badResponse((response as? HTTPURLResponse)?.statusCode ?? 0)
        }
        defer { try? FileManager.default.removeItem(at: fileURL) }
        return try Data(contentsOf: fileURL)
    }

    private nonisolated static func fetch(_ url: URL, using session: URLSession) async throws -> Data {
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw LineDataError.badResponse((response as? HTTPURLResponse)?.statusCode ?? 0)
        }
        return data
    }

    private nonisolated static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

private final class DownloadProgressDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let estimatedBytes: Int64
    private let onProgress: @Sendable (Double) -> Void

    init(estimatedBytes: Int, onProgress: @escaping @Sendable (Double) -> Void) {
        self.estimatedBytes = Int64(max(estimatedBytes, 1))
        self.onProgress = onProgress
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite totalBytesExpected: Int64) {
        let expected = totalBytesExpected > 0 ? totalBytesExpected : estimatedBytes
        onProgress(min(1, max(0, Double(totalBytesWritten) / Double(expected))))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {}
}
