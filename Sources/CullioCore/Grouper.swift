import Foundation

public enum Grouper {
    /// Drops shots with no neighbour in time, which can never be in a group and need no analysis.
    /// `shots` must be sorted by date.
    public static func candidates(_ shots: [ShotInfo], window: TimeInterval) -> [ShotInfo] {
        shots.indices.filter { i in
            (i > 0 && shots[i].date.timeIntervalSince(shots[i - 1].date) <= window)
                || (i + 1 < shots.count && shots[i + 1].date.timeIntervalSince(shots[i].date) <= window)
        }.map { shots[$0] }
    }

    /// Groups shots taken within `window` of the previous one in the group.
    /// A shot must be within `threshold` of *every* member, so a slow pan can't chain
    /// unrelated frames together. `shots` must be sorted by date.
    public static func group<S>(
        _ shots: [S], window: TimeInterval, threshold: Double,
        date: (S) -> Date, distance: (S, S) -> Double
    ) -> [[S]] {
        var open: [[S]] = []
        var closed: [[S]] = []
        for shot in shots {
            var stillOpen: [[S]] = []
            for group in open {
                if date(shot).timeIntervalSince(date(group.last!)) <= window {
                    stillOpen.append(group)
                } else if group.count > 1 {
                    closed.append(group)
                }
            }
            open = stillOpen

            var match: (index: Int, distance: Double)?
            for (index, group) in open.enumerated() {
                var farthest = 0.0
                for member in group {
                    farthest = max(farthest, distance(member, shot))
                    if farthest > threshold { break }
                }
                if farthest <= threshold, farthest < match?.distance ?? .infinity {
                    match = (index, farthest)
                }
            }
            if let match { open[match.index].append(shot) } else { open.append([shot]) }
        }
        closed += open.filter { $0.count > 1 }
        return closed.sorted { date($0[0]) < date($1[0]) }
    }
}
