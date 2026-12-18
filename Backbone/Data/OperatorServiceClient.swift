import Foundation

/// Share a response across journeys and lines. A failed request does not
/// renew the age of the previous observation, even if the device is offline.
public actor OperatorServiceClient {
    public static let shared = OperatorServiceClient()

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private let session: URLSession
    private struct Snapshot: Sendable {
        let data: Data
        let fetched: Date
    }
    private var cache: [URL: Snapshot] = [:]
    private var pending: [URL: Task<Snapshot?, Never>] = [:]
    private var nextFetch: [URL: Date] = [:]

    private init() {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 20
        session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    }

    private func snapshot(_ url: URL, interval: TimeInterval) async -> Snapshot? {
        if let task = pending[url] { return await task.value ?? cache[url] }
        let now = Date()
        cache = cache.filter { now.timeIntervalSince($0.value.fetched) < 600 }
        if let next = nextFetch[url], next > now { return cache[url] }
        nextFetch[url] = now.addingTimeInterval(interval)
        let task = Task<Snapshot?, Never> { [session] in
            do {
                let (bytes, response) = try await session.bytes(from: url)
                guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                      response.expectedContentLength <= 1_500_000 else { return nil }
                var data = Data()
                for try await byte in bytes {
                    guard data.count < 1_500_000 else { return nil }
                    data.append(byte)
                }
                let age = max(0, Double(http.value(forHTTPHeaderField: "Age") ?? "") ?? 0)
                return Snapshot(data: data, fetched: Date().addingTimeInterval(-age))
            } catch { return nil }
        }
        pending[url] = task
        let result = await task.value
        pending[url] = nil
        if let result { cache[url] = result }
        return cache[url]
    }

    public func report(for line: CatalogLine, rule: OperatorServiceRule,
                       page: String, operatorName: LocalizedText) async -> MetroServiceReport? {
        if rule.format == "schedule" {
            let now = Date()
            guard let end = rule.scheduledEnd(for: line.id, at: now) else { return nil }
            return MetroServiceReport(railway: "odpt." + line.id, operatorID: "odpt." + line.operatorId,
                                      issued: now, expires: end,
                                      status: LocalizedText(ja: "計画運休", en: "Scheduled closure"),
                                      message: nil, lineName: line.name, section: nil, direction: nil, cause: nil)
        }
        guard let url = rule.source(statusPage: page, lineID: line.id),
              let sample = await snapshot(url, interval: Double(min(600, max(120, rule.interval ?? 180)))),
              sample.fetched.addingTimeInterval(600) > Date(),
              let status = rule.parse(sample.data, lineID: line.id), status != .normal else { return nil }
        // A company-wide notice must not identify a particular branch or train.
        // Some sources publish a single row for a main line and its branch.
        let parent = rule.lineKeys?.first { id, key in
            id + "Branch" == line.id && rule.lineKeys?[line.id] == key
        }.flatMap { Catalog.line(id: $0.key) }
        let name = rule.operatorWide == true ? operatorName : (parent ?? line).name
        return MetroServiceReport(railway: "odpt." + line.id, operatorID: "odpt." + line.operatorId,
                                  issued: sample.fetched, expires: sample.fetched.addingTimeInterval(600),
                                  status: status.label, message: nil, lineName: name,
                                  section: nil, direction: nil, cause: nil)
    }
}
