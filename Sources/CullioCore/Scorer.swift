import Foundation

public enum Scorer {
    /// Scores shots relative to each other. A measurement counts only when it is
    /// comparable across the whole group, so no shot wins because data is missing.
    public static func score(_ shots: [(info: ShotInfo, metrics: ShotMetrics)]) -> [ScoredShot] {
        guard !shots.isEmpty else { return [] }
        let metrics = shots.map(\.metrics)
        let maxPixels = Double(max(1, shots.map(\.info.pixelCount).max()!))
        let maxSharpness = metrics.map(\.sharpness).max()!
        let edges = metrics.map(\.measuredLongEdge)
        let useSharpness = maxSharpness > 0 && Double(edges.min()!) >= 0.9 * Double(edges.max()!)
        let useAesthetics = metrics.allSatisfy { $0.aesthetics != nil }
        // When most shots show a face, a shot without a detectable one scores zero for it. Its eyes still
        // stay unmeasured in the result, since they weren't seen closed.
        let useFaces = metrics.filter { $0.faceQuality != nil }.count * 2 > shots.count
        let useEyes = metrics.filter { $0.eyesOpen != nil }.count * 2 > shots.count

        return shots.map { info, m in
            var score = ShotScore(
                total: 0,
                sharpness: useSharpness ? m.sharpness / maxSharpness : nil,
                aesthetics: useAesthetics ? m.aesthetics : nil,
                faceQuality: useFaces ? m.faceQuality ?? 0 : nil,
                eyesOpen: useEyes ? m.eyesOpen : nil,
                resolution: Double(info.pixelCount) / maxPixels
            )
            let parts: [(value: Double?, weight: Double)] = [
                (score.sharpness, 0.25), (score.aesthetics, 0.30), (score.faceQuality, 0.20),
                (useEyes ? m.eyesOpen ?? 0 : nil, 0.20), (score.resolution, 0.10),
            ]
            let used = parts.filter { $0.value != nil }
            let mean = used.reduce(0) { $0 + $1.value! * $1.weight } / used.reduce(0) { $0 + $1.weight }
            // Someone already spent time on an edited photo.
            score.total = min(1, mean + (info.isEdited ? 0.03 : 0))
            return ScoredShot(info: info, score: score)
        }
    }

    /// Short explanations of how `shot` compares with the best of its group.
    public static func notes(for shot: ScoredShot, in group: ShotGroup) -> [String] {
        var notes: [String] = []
        if shot.info.isFavorite { notes.append("Favorite") }
        if shot.info.isEdited { notes.append("Edited") }
        if let eyes = shot.score.eyesOpen, eyes < 0.35 { notes.append("Eyes may be closed") }
        if shot.score.resolution < 0.8 { notes.append("Lower resolution") }
        func leads(_ key: KeyPath<ShotScore, Double?>, by margin: Double) -> Bool {
            guard let mine = shot.score[keyPath: key] else { return false }
            return group.shots.allSatisfy { $0.id == shot.id || ($0.score[keyPath: key] ?? 0) + margin <= mine }
        }
        if leads(\.sharpness, by: 0.05) { notes.append("Sharpest") }
        if let sharpness = shot.score.sharpness, sharpness < 0.7 { notes.append("Softer") }
        if leads(\.aesthetics, by: 0.02) { notes.append("Best look") }
        if leads(\.faceQuality, by: 0.03) { notes.append("Best faces") }
        return notes
    }
}
