import Foundation

public struct ScanOptions: Hashable, Sendable {
    public var since: Date?
    /// Longest pause between two shots of the same group, in seconds.
    public var window: TimeInterval
    /// Largest feature print distance between two shots of the same group.
    public var threshold: Double
    /// Pages of a document look alike to Vision but aren't duplicates, so they are left out by default.
    public var includeDocuments: Bool

    public init(since: Date? = nil, window: TimeInterval = 60, threshold: Double = 0.18, includeDocuments: Bool = false) {
        self.since = since
        self.window = window
        self.threshold = threshold
        self.includeDocuments = includeDocuments
    }
}

public struct ScanResult: Sendable {
    public var groups: [ShotGroup]
    public var photoCount: Int
    /// Photos that could not be read or analyzed, and so are in no group.
    public var skippedCount: Int
}

public struct LibraryScanner: Sendable {
    let source: any PhotoSource
    let cache: AnalysisCache

    public init(source: any PhotoSource, cache: AnalysisCache) {
        self.source = source
        self.cache = cache
    }

    private typealias Analyzed = (info: ShotInfo, analysis: ShotAnalysis)

    /// `progress` receives the number of photos analyzed and the total.
    public func scan(_ options: ScanOptions, progress: @Sendable (Int, Int) async -> Void) async throws -> ScanResult {
        let all = try await source.shots(since: options.since)
        let shots = options.includeDocuments ? all : all.filter { !$0.isScreenshot }
        let candidates = Grouper.candidates(shots, window: options.window)

        var analyzed: [Analyzed] = []
        do {
            analyzed = try await analyze(candidates, progress: progress)
        } catch {
            await cache.save()
            throw error
        }
        // Only a scan of the whole library shows which photos are gone.
        if options.since == nil { await cache.keepOnly(Set(all.map(\.id))) }
        await cache.save()

        let usable = analyzed
            .filter { options.includeDocuments || !$0.analysis.metrics.isUtility }
            .sorted { ($0.info.date, $0.info.id) < ($1.info.date, $1.info.id) }
        let groups = Grouper.group(usable, window: options.window, threshold: options.threshold, date: \.info.date) {
            (try? $0.analysis.featurePrint.distance(to: $1.analysis.featurePrint)) ?? .infinity
        }
        try Task.checkCancellation()
        return ScanResult(
            groups: groups.map { ShotGroup(shots: Scorer.score($0.map { ($0.info, $0.analysis.metrics) })) },
            photoCount: all.count,
            skippedCount: candidates.count - analyzed.count
        )
    }

    private func analyze(_ shots: [ShotInfo], progress: @Sendable (Int, Int) async -> Void) async throws -> [Analyzed] {
        try await withThrowingTaskGroup(of: Analyzed?.self) { tasks in
            var pending = shots.makeIterator()
            var results: [Analyzed] = []
            var done = 0
            func addNext() {
                guard let shot = pending.next() else { return }
                tasks.addTask {
                    try Task.checkCancellation()
                    return await analysis(of: shot).map { (shot, $0) }
                }
            }
            // Vision already spreads each request over the Neural Engine and GPU; more only adds memory.
            for _ in 0..<4 { addNext() }
            while let result = try await tasks.next() {
                addNext()
                done += 1
                if let result { results.append(result) }
                if done % 10 == 0 || done == shots.count { await progress(done, shots.count) }
                if done % 100 == 0 { await cache.saveIfWorthwhile() }
            }
            return results
        }
    }

    private func analysis(of shot: ShotInfo) async -> ShotAnalysis? {
        let maxPixels = 1024
        let cached = await cache.analysis(for: shot)
        let cachedEdge = cached?.metrics.measuredLongEdge ?? 0
        if let cached {
            // A photo that was only in iCloud was measured by its thumbnail. A better image may be here by now.
            let isFullSize = Double(cachedEdge) >= 0.9 * Double(min(maxPixels, max(shot.pixelWidth, shot.pixelHeight)))
            if isFullSize { return cached }
            guard await cache.shouldRetry(shot.id) else { return cached }
        }
        guard let image = await source.image(for: shot.id, maxPixels: maxPixels),
              max(image.width, image.height) > cachedEdge,
              let analysis = try? await Analyzer.analyze(image) else { return cached }
        await cache.store(analysis, for: shot)
        return analysis
    }
}
