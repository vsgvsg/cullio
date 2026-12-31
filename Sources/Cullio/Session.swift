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
    /// No longer used, but older versions can't read a session without it.
    var collapsed: Set<DateSection.ID> = []
    var selection: ShotGroup.ID?
    /// Missing in sessions saved by version 0.1.
    var selectedSection: DateSection.ID?
    /// Missing in sessions saved before decisions were kept apart from `groups`.
    var decisions: Decisions?
    /// Missing in sessions saved when Approve All didn't leave out groups that were never opened.
    var opened: [ShotGroup.ID: OpenedGroup]?

    static var defaultURL: URL { URL.applicationSupportDirectory.appending(path: "Cullio/session.plist") }

    /// Returns nil if there is no session. Throws if it is damaged or was written by an incompatible version.
    static func load(from url: URL) throws -> Session? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try PropertyListDecoder().decode(Session.self, from: Data(contentsOf: url))
    }

    /// Renames an unreadable session, so that it isn't overwritten. Returns nil if that fails.
    static func setAside(_ url: URL) -> URL? {
        let time = Date.now.formatted(.iso8601.timeSeparator(.omitted))
        let backup = url.deletingLastPathComponent().appending(path: "session-unreadable-\(time).plist")
        return (try? FileManager.default.moveItem(at: url, to: backup)) == nil ? nil : backup
    }

    func save(to url: URL) throws {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(self).write(to: url, options: .atomic)
    }
}
