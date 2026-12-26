import Foundation

/// Reads line data from the downloaded copy. The app ships no data of its own.
public enum LineDataStore {

    /// Downloads land here, one folder per line.
    public static let installedRoot: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                            in: .userDomainMask)[0]
        return base.appendingPathComponent("LineData", isDirectory: true)
    }()

    public static func installedDirectory(folder: String) -> URL {
        installedRoot
            .appendingPathComponent("Lines", isDirectory: true)
            .appendingPathComponent(folder, isDirectory: true)
    }

    static func installedURL(folder: String, file: String) -> URL {
        installedDirectory(folder: folder).appendingPathComponent(file)
    }

    /// Curated operator mark, downloaded with the catalog.
    public static func operatorIconURL(operatorId: String) -> URL? {
        let name = operatorId.replacingOccurrences(of: ":", with: "_")
        let url = installedRoot
            .appendingPathComponent("OperatorIcons", isDirectory: true)
            .appendingPathComponent("\(name).png")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    public static func data(folder: String, file: String) -> Data? {
        try? Data(contentsOf: installedURL(folder: folder, file: file))
    }

    public static func isDownloaded(folder: String) -> Bool {
        FileManager.default.fileExists(
            atPath: installedURL(folder: folder, file: "Line.json").path)
    }

    // MARK: Catalog and styles

    static func catalogData() -> Data? {
        try? Data(contentsOf: installedRoot.appendingPathComponent("catalog.json"))
    }

    static func badgeStyleData() -> [Data] {
        let installedStyles = installedRoot.appendingPathComponent("BadgeStyles", isDirectory: true)
        let files = (try? FileManager.default.contentsOfDirectory(
            at: installedStyles, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }.compactMap { try? Data(contentsOf: $0) }
    }
}
