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
    /// What undoing `rejectAll` goes back to. Nil in groups saved by older versions.
    private(set) var keepersBeforeRejectAll: Set<String>?
    /// Only approved groups are ever deleted from.
    public private(set) var isApproved = false

    public var id: String { shots[0].id }

    /// `shots` must not be empty. Favorites are kept, and win over non-favorites.
    public init(shots: [ScoredShot]) {
        precondition(!shots.isEmpty)
        self.shots = shots
        let best = Self.top(shots)!
        suggestedID = best.id
        bestID = best.id
        keepers = Set(shots.filter(\.info.isFavorite).map(\.id)).union([best.id])
    }

    /// The highest score among the favorites, or among all shots if there are none.
    static func top(_ shots: [ScoredShot]) -> ScoredShot? {
        let favorites = shots.filter(\.info.isFavorite)
        // `max` keeps the last of equal elements; the id comparison makes ties deterministic.
        return (favorites.isEmpty ? shots : favorites).max { ($0.score.total, $1.id) < ($1.score.total, $0.id) }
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
            keepersBeforeRejectAll = nil
        }
        isApproved = false
        return true
    }

    /// Rejects every shot, favorites included.
    public mutating func rejectAll() {
        if !isRejected { keepersBeforeRejectAll = keepers }
        keepers = []
        isApproved = false
    }

    /// Goes back to the shots that were kept before.
    public mutating func undoRejectAll() {
        guard isRejected else { return }
        keepers = keepersBeforeRejectAll ?? Set(shots.filter(\.info.isFavorite).map(\.id)).union([bestID])
        keepersBeforeRejectAll = nil
        isApproved = false
    }

    /// Makes `id` the best shot. The previous best is no longer kept, unless it is a favorite.
    public mutating func makeBest(_ id: String) {
        guard id != bestID, shots.contains(where: { $0.id == id }) else { return }
        if !best.info.isFavorite { keepers.remove(bestID) }
        keepers.insert(id)
        keepersBeforeRejectAll = nil
        bestID = id
        isApproved = false
    }

    public mutating func setApproved(_ approved: Bool) { isApproved = approved }

    /// Puts back earlier decisions. Unless `keepers` is empty, it must include `best`.
    mutating func decide(best: String, keepers: Set<String>, beforeRejectAll: Set<String>?, isApproved: Bool) {
        bestID = best
        self.keepers = keepers
        keepersBeforeRejectAll = keepers.isEmpty ? beforeRejectAll : nil
        self.isApproved = isApproved
    }

    /// The group without shots that are gone, or nil when fewer than two remain. Decisions start over.
    public func removing(_ ids: Set<String>) -> ShotGroup? {
        let remaining = shots.filter { !ids.contains($0.id) }
        return remaining.count > 1 ? ShotGroup(shots: remaining) : nil
    }
}

/// What to delete from the approved groups, given the photos as they are now.
public struct DeletionPlan: Sendable {
    public let ids: [String]
    /// Approved groups left alone because their photos changed since the scan, or none of the keepers are left.
    public let skippedGroups: Int

    /// `current` has the photos that still exist. A group is skipped if any of them was changed, for example made a
    /// favorite, because the user approved something else. It is also skipped if none of its keepers exist any more,
    /// so the last copy is never deleted unless the user rejected the whole group.
    public init(groups: [ShotGroup], current: [ShotInfo]) {
        let current = Dictionary(current.map { ($0.id, $0) }) { first, _ in first }
        var ids: [String] = []
        var skipped = 0
        for group in groups where group.isApproved {
            let rejects = group.rejects.map(\.id).filter { current[$0] != nil }
            if rejects.isEmpty { continue }
            let isUnchanged = group.shots.allSatisfy { current[$0.id] == nil || current[$0.id] == $0.info }
            if isUnchanged, group.isRejected || group.keepers.contains(where: { current[$0] != nil }) {
                ids += rejects
            } else {
                skipped += 1
            }
        }
        self.ids = ids
        skippedGroups = skipped
    }
}
