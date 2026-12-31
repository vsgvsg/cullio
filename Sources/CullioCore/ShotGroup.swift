import Foundation

/// Similar shots plus the decision about which to keep.
/// At least one shot is kept, and the best is among them, unless the user explicitly rejects the whole group.
public struct ShotGroup: Identifiable, Codable, Hashable, Sendable {
    /// In capture order.
    public let shots: [ScoredShot]
    /// What the scoring suggested, regardless of later user choices.
    public let suggestedID: String
    /// Still set when every shot is rejected, as the one to return to.
    public private(set) var bestID: String
    public private(set) var keepers: Set<String>
    /// Only approved groups are ever deleted from.
    public private(set) var isApproved = false

    public var id: String { shots[0].id }

    /// `shots` must not be empty. Favorites are kept, and win over non-favorites.
    public init(shots: [ScoredShot]) {
        precondition(!shots.isEmpty)
        self.shots = shots
        let favorites = shots.filter(\.info.isFavorite)
        let pool = favorites.isEmpty ? shots : favorites
        // `max` keeps the last of equal elements; the id comparison makes ties deterministic.
        let best = pool.max { ($0.score.total, $1.id) < ($1.score.total, $0.id) }!
        suggestedID = best.id
        bestID = best.id
        keepers = Set(favorites.map(\.id)).union([best.id])
    }

    /// Where the group was taken, if any of its shots knows.
    public var cell: MapCell? { shots.lazy.compactMap(\.info.cell).first }
    public var best: ScoredShot { shots.first { $0.id == bestID }! }
    /// "5 shots, delete 4"
    public var summary: String {
        "\(shots.count) shots, delete \(isRejected ? "all" : "\(rejects.count)")"
    }
    public var rejects: [ScoredShot] { shots.filter { !keepers.contains($0.id) } }

    public var isRejected: Bool { keepers.isEmpty }

    /// Returns false if the change was refused because it would leave nothing to keep. That takes `rejectAll`.
    @discardableResult
    public mutating func toggleKeep(_ id: String) -> Bool {
        guard shots.contains(where: { $0.id == id }) else { return false }
        if keepers.contains(id) {
            guard keepers.count > 1 else { return false }
            keepers.remove(id)
            if bestID == id {
                bestID = shots.filter { keepers.contains($0.id) }.max { $0.score.total < $1.score.total }!.id
            }
        } else {
            if isRejected { bestID = id }
            keepers.insert(id)
        }
        isApproved = false
        return true
    }

    /// Rejects every shot, favorites included.
    public mutating func rejectAll() {
        keepers = []
        isApproved = false
    }

    /// Goes back to keeping the best shot and any favorites.
    public mutating func undoRejectAll() {
        guard isRejected else { return }
        keepers = Set(shots.filter(\.info.isFavorite).map(\.id)).union([bestID])
        isApproved = false
    }

    /// Makes `id` the best shot. The previous best is no longer kept, unless it is a favorite.
    public mutating func makeBest(_ id: String) {
        guard id != bestID, shots.contains(where: { $0.id == id }) else { return }
        if !best.info.isFavorite { keepers.remove(bestID) }
        keepers.insert(id)
        bestID = id
        isApproved = false
    }

    public mutating func setApproved(_ approved: Bool) { isApproved = approved }

    /// Carries decisions over from an earlier scan, if the group is made of the same shots.
    public mutating func adoptDecisions(from old: ShotGroup) {
        guard shots.map(\.info) == old.shots.map(\.info) else { return }
        bestID = old.bestID
        keepers = old.keepers
        isApproved = old.isApproved
    }

    /// The group without shots that are gone, or nil when fewer than two remain.
    public func removing(_ ids: Set<String>) -> ShotGroup? {
        let remaining = shots.filter { !ids.contains($0.id) }
        return remaining.count > 1 ? ShotGroup(shots: remaining) : nil
    }
}

public enum DeletionPlan {
    /// IDs to delete from approved groups, given which photos still exist.
    /// A group is skipped if none of its keepers exist any more, so the last copy is never deleted
    /// unless the user rejected the whole group.
    public static func ids(for groups: [ShotGroup], existing: Set<String>) -> [String] {
        groups.filter { $0.isApproved && ($0.isRejected || !$0.keepers.isDisjoint(with: existing)) }
            .flatMap(\.rejects)
            .map(\.id)
            .filter(existing.contains)
    }
}
