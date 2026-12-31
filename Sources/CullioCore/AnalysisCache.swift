import Foundation

/// Remembers analyses between launches. An entry is stale once the photo is modified.
public actor AnalysisCache {
    private struct Entry: Codable {
        let modified: Date?
        let analysis: ShotAnalysis
    }

    private struct File: Codable {
        /// Raise whenever `Analyzer` changes what it measures.
        static let currentVersion = 2
        var version = File.currentVersion
        var entries: [String: Entry]
    }

    private let url: URL?
    private var entries: [String: Entry]?
    private var isDirty = false
    private var unsavedCount = 0
    private var retried: Set<String> = []

    /// Pass nil to keep the cache in memory only.
    public init(url: URL?) { self.url = url }

    public static var defaultURL: URL {
        URL.cachesDirectory.appending(path: "Cullio/analysis.plist")
    }

    func analysis(for shot: ShotInfo) -> ShotAnalysis? {
        load()
        guard let entry = entries?[shot.id], entry.modified == shot.modified else { return nil }
        return entry.analysis
    }

    func store(_ analysis: ShotAnalysis, for shot: ShotInfo) {
        load()
        entries?[shot.id] = Entry(modified: shot.modified, analysis: analysis)
        isDirty = true
        unsavedCount += 1
    }

    /// Whether to measure a photo again that was only available small. True once per launch, so that scanning
    /// again after changing a setting stays quick.
    func shouldRetry(_ id: String) -> Bool { retried.insert(id).inserted }

    /// Drops photos that are no longer in the library.
    func keepOnly(_ ids: Set<String>) {
        load()
        guard let kept = entries?.filter({ ids.contains($0.key) }), kept.count != entries?.count else { return }
        entries = kept
        isDirty = true
    }

    /// Saves during a long scan. Every save writes the whole file, so the larger it is, the more has to be new.
    func saveIfWorthwhile() {
        if unsavedCount >= max(500, (entries?.count ?? 0) / 4) { save() }
    }

    /// Failing to write only costs a slower scan next time.
    func save() {
        guard isDirty, let url, let entries else { return }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        guard let data = try? encoder.encode(File(entries: entries)) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard (try? data.write(to: url, options: .atomic)) != nil else { return }
        isDirty = false
        unsavedCount = 0
    }

    private func load() {
        guard entries == nil else { return }
        entries = [:]
        if let url, let data = try? Data(contentsOf: url),
           let file = try? PropertyListDecoder().decode(File.self, from: data), file.version == File.currentVersion {
            entries = file.entries
        }
    }
}
