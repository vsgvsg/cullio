import Foundation

/// The user's choices for each photo they decided on. Kept apart from the scan results, so that they outlast
/// deletions and scans with other settings, which regroup photos or leave them out.
public struct Decisions: Codable, Hashable, Sendable {
    /// The group a choice was made in. The id is new for every decision, so choices made at different times never
    /// pass for one, and the count shows whether any photo of the group is missing.
    private struct Origin: Codable, Hashable {
        let id: UUID
        let count: Int
    }

    private struct Choice: Codable, Hashable {
        let info: ShotInfo
        let isKept: Bool
        /// Whether undoing Reject All keeps the photo again. Nil if its group wasn't rejected as a whole.
        let wasKept: Bool?
        let isBest: Bool
        let isApproved: Bool
        let origin: Origin
    }

    private var choices: [ShotInfo.ID: Choice] = [:]

    public init() {}

    /// Collects the decisions from groups saved before decisions were stored separately.
    public init(madeIn groups: [ShotGroup]) {
        for group in groups where group != ShotGroup(shots: group.shots) { remember(group) }
    }

    /// Call after the user changes or approves a group. Mere suggestions must not be remembered, or
    /// they would count as the user's wish to keep a photo.
    public mutating func remember(_ group: ShotGroup) {
        let origin = Origin(id: UUID(), count: group.shots.count)
        for shot in group.shots {
            choices[shot.id] = Choice(info: shot.info, isKept: group.keepers.contains(shot.id),
                                      wasKept: group.keepersBeforeRejectAll?.contains(shot.id),
                                      isBest: shot.id == group.bestID, isApproved: group.isApproved, origin: origin)
        }
    }

    /// Drops photos that were deleted.
    public mutating func forget(_ ids: Set<ShotInfo.ID>) {
        for id in ids { choices[id] = nil }
    }

    /// The group with earlier choices put back. Approval returns only if nothing about the photos has changed.
    public func applied(to group: ShotGroup) -> ShotGroup {
        let shots = group.shots
        let known = shots.compactMap { choices[$0.id] }
        guard let origin = known.first?.origin else { return group }

        var keepers = Set(known.filter(\.isKept).map(\.info.id))
        var bestID: String
        let isFromOneGroup = known.count == shots.count && known.allSatisfy { $0.origin == origin }
        let isSameGroup = isFromOneGroup && origin.count == shots.count
        if isSameGroup {
            // A photo that became a favorite since then is a newer wish to keep it.
            let favorites = shots.filter { $0.info.isFavorite && choices[$0.id]?.info.isFavorite == false }
            keepers.formUnion(favorites.map(\.id))
            bestID = known.first(where: \.isBest)?.info.id ?? group.bestID
            // Only after Reject All is the best not among the keepers.
            if !keepers.contains(bestID), let favorite = ShotGroup.top(favorites) { bestID = favorite.id }
        } else {
            // With other photos around, keep what the user kept, plus the best of what they didn't reject.
            let open = shots.filter { choices[$0.id]?.isKept != false || $0.info.isFavorite }
            let suggestion = ShotGroup.top(open)?.id ?? group.bestID
            keepers.formUnion(shots.filter(\.info.isFavorite).map(\.id))
            keepers.insert(suggestion)
            let best = shots.filter { shot in choices[shot.id].map { $0.isBest && $0.isKept } ?? false }
            bestID = ShotGroup.top(best)?.id ?? suggestion
        }

        // What is left of an approved group after deleting needs no second look, as nothing in it is rejected.
        let isApproved = isFromOneGroup && (isSameGroup || keepers.count == shots.count)
            && shots.allSatisfy { choices[$0.id]?.isApproved == true && choices[$0.id]?.info == $0.info }
        var group = group
        let before = Set(known.filter { $0.wasKept == true }.map(\.info.id))
        group.decide(best: bestID, keepers: keepers, beforeRejectAll: before.isEmpty ? nil : before, isApproved: isApproved)
        return group
    }
}
