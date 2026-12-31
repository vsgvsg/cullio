import CullioCore
import Foundation

/// What the app remembers between launches: settings, results and the user's decisions.
struct Session: Codable {
    var range: ScanRange
    var window: TimeInterval
    var similarity: Similarity
    var includeDocuments: Bool
    var hasScanned: Bool
    var groups: [ShotGroup]
    var photoCount: Int
    var skippedCount: Int
    var collapsed: Set<DateSection.ID>
    var selection: ShotGroup.ID?
    /// Missing in sessions saved by version 0.1.
    var selectedSection: DateSection.ID?

    static var defaultURL: URL { URL.applicationSupportDirectory.appending(path: "Cullio/session.plist") }

    /// Returns nil if there is no session, or it was written by an incompatible version.
    static func load(from url: URL) -> Session? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? PropertyListDecoder().decode(Session.self, from: data)
    }

    func save(to url: URL) throws {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(self).write(to: url, options: .atomic)
    }
}
