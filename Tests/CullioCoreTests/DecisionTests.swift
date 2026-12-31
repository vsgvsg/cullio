import Foundation
import Testing
@testable import CullioCore

private func info(_ id: String, at seconds: Double = 0, size: Int = 1000, favorite: Bool = false, cell: MapCell? = nil) -> ShotInfo {
    ShotInfo(id: id, date: Date(timeIntervalSince1970: seconds), pixelWidth: size, pixelHeight: size, isFavorite: favorite, cell: cell)
}

private func group(_ scores: [(String, Double)], favorites: Set<String> = []) -> ShotGroup {
    ShotGroup(shots: scores.map { id, total in
        ScoredShot(info: info(id, favorite: favorites.contains(id)), score: ShotScore(total: total, resolution: 1))
    })
}

@Suite struct GrouperTests {
    private func groups(_ shots: [(Double, Double)], window: Double = 10, threshold: Double = 1) -> [[Double]] {
        Grouper.group(shots, window: window, threshold: threshold,
                      date: { Date(timeIntervalSince1970: $0.0) }, distance: { abs($0.1 - $1.1) })
            .map { $0.map(\.0) }
    }

    @Test func splitsOnTimeGap() { #expect(groups([(0, 0), (5, 0), (30, 0), (35, 0)]) == [[0, 5], [30, 35]]) }
    @Test func splitsOnLooks() { #expect(groups([(0, 0), (1, 5), (2, 0.1), (3, 5.1)]) == [[0, 2], [1, 3]]) }
    @Test func dropsSingles() { #expect(groups([(0, 0), (100, 0)]).isEmpty) }
    @Test func slowDriftDoesNotChain() { #expect(groups([(0, 0), (1, 0.8), (2, 1.6), (3, 2.4)]) == [[0, 1], [2, 3]]) }

    @Test func candidatesNeedANeighbour() {
        let shots = [info("a", at: 0), info("b", at: 5), info("c", at: 100), info("d", at: 200), info("e", at: 210)]
        #expect(Grouper.candidates(shots, window: 10).map(\.id) == ["a", "b", "d", "e"])
        #expect(Grouper.candidates([], window: 10).isEmpty)
    }
}

@Suite struct ScorerTests {
    private func best(_ metrics: [ShotMetrics], sizes: [Int]? = nil) -> String {
        ShotGroup(shots: Scorer.score(metrics.enumerated().map {
            (info("\($0.offset)", size: sizes?[$0.offset] ?? 1000), $0.element)
        })).suggestedID
    }

    @Test func sharperWins() { #expect(best([.init(sharpness: 5), .init(sharpness: 20)]) == "1") }
    @Test func openEyesBeatSlightlySharper() {
        #expect(best([.init(sharpness: 20, faceQuality: 0.5, eyesOpen: 0),
                      .init(sharpness: 18, faceQuality: 0.5, eyesOpen: 1)]) == "1")
    }
    @Test func missingFaceIsNotClosedEyes() {
        let face = ShotMetrics(sharpness: 9, faceQuality: 0.5, eyesOpen: 0.9)
        let scored = Scorer.score([(info("a"), face), (info("b"), face), (info("c"), .init(sharpness: 9))])
        #expect(scored[2].score.eyesOpen == nil)
        #expect(scored[2].score.total < scored[0].score.total)
        #expect(!Scorer.notes(for: scored[2], in: ShotGroup(shots: scored)).contains("Eyes may be closed"))
    }
    @Test func higherResolutionCopyWins() {
        #expect(best([.init(sharpness: 9), .init(sharpness: 9)], sizes: [500, 1000]) == "1")
    }
    @Test func sharpnessIgnoredAtDifferentSizes() {
        let scored = Scorer.score([(info("a"), .init(sharpness: 50, measuredLongEdge: 300)),
                                   (info("b"), .init(sharpness: 10, measuredLongEdge: 1024))])
        #expect(scored.allSatisfy { $0.score.sharpness == nil })
    }
    @Test func eyeRatioIgnoresHeadTilt() {
        let eye = [CGPoint(x: 0, y: 0), CGPoint(x: 5, y: 1.5), CGPoint(x: 10, y: 0), CGPoint(x: 5, y: -1.5)]
        let tilted = eye.map { CGPoint(x: $0.x * 0.6 - $0.y * 0.8, y: $0.x * 0.8 + $0.y * 0.6) }
        #expect(abs(Analyzer.aspectRatio(eye)! - 0.3) < 1e-9)
        #expect(abs(Analyzer.aspectRatio(tilted)! - 0.3) < 1e-9)
    }
    @Test func eyesThatWereNotFoundAreNotClosed() {
        #expect(Analyzer.aspectRatio(Array(repeating: CGPoint(x: -298.67, y: 1024), count: 6)) == nil)
        #expect(Analyzer.aspectRatio([]) == nil)
    }
}

@Suite struct SafetyTests {
    private func ids(_ groups: [ShotGroup], existing: Set<String>) -> [String] {
        DeletionPlan(groups: groups, current: groups.flatMap { $0.shots.map(\.info) }.filter { existing.contains($0.id) }).ids
    }

    @Test func suggestsHighestScore() {
        let g = group([("a", 0.2), ("b", 0.9), ("c", 0.5)])
        #expect(g.bestID == "b")
        #expect(g.rejects.map(\.id) == ["a", "c"])
    }
    @Test func favoritesAreKeptAndWin() {
        let g = group([("a", 0.2), ("b", 0.9), ("c", 0.5)], favorites: ["a"])
        #expect(g.bestID == "a")
        #expect(g.keepers == ["a"])
    }
    @Test func lastKeeperCannotBeRejected() {
        var g = group([("a", 0.9), ("b", 0.1)])
        let changed = g.toggleKeep("a")
        #expect(!changed)
        #expect(g.keepers == ["a"])
    }
    @Test func rejectingBestPromotesAnotherKeeper() {
        var g = group([("a", 0.9), ("b", 0.1)])
        g.toggleKeep("b")
        g.toggleKeep("a")
        #expect(g.bestID == "b")
        #expect(g.keepers == ["b"])
    }
    @Test func changingADecisionRevokesApproval() {
        var g = group([("a", 0.9), ("b", 0.1)])
        g.setApproved(true)
        g.makeBest("b")
        #expect(!g.isApproved)
        #expect(g.rejects.map(\.id) == ["a"])
    }
    @Test func onlyApprovedGroupsAreDeleted() {
        var approved = group([("a", 0.9), ("b", 0.1)])
        approved.setApproved(true)
        let pending = group([("c", 0.9), ("d", 0.1)])
        #expect(ids([approved, pending], existing: ["a", "b", "c", "d"]) == ["b"])
    }
    @Test func wholeGroupIsDeletedOnlyWhenRejectedAndApproved() {
        var g = group([("a", 0.9), ("b", 0.1)], favorites: ["b"])
        g.setApproved(true)
        g.rejectAll()
        #expect(ids([g], existing: ["a", "b"]).isEmpty)
        g.setApproved(true)
        #expect(ids([g], existing: ["a", "b"]) == ["a", "b"])
        g.undoRejectAll()
        #expect(!g.isApproved)
        #expect(g.keepers == ["b"])
    }
    @Test func undoingRejectAllBringsBackEveryKeeper() {
        let fresh = group([("a", 0.9), ("b", 0.1), ("c", 0.5)])
        var g = fresh
        g.toggleKeep("b")
        let before = g
        g.rejectAll()
        g.rejectAll()
        // Also after a scan, such as the one at every launch.
        var decisions = Decisions()
        decisions.remember(g)
        for var rejected in [g, decisions.applied(to: fresh)] {
            #expect(rejected.isRejected)
            rejected.undoRejectAll()
            #expect(rejected == before)
        }
    }
    @Test func keepingAShotOfARejectedGroupMakesItBest() {
        for keep in [{ (g: inout ShotGroup) in _ = g.toggleKeep("b") }, { $0.makeBest("b") }] {
            var g = group([("a", 0.9), ("b", 0.1)])
            g.rejectAll()
            keep(&g)
            #expect(g.bestID == "b")
            #expect(g.keepers == ["b"])
        }
    }
    @Test func nothingDeletedWhenKeeperIsGone() {
        var g = group([("a", 0.9), ("b", 0.1), ("c", 0.2)])
        g.setApproved(true)
        #expect(ids([g], existing: ["b", "c"]).isEmpty)
        #expect(ids([g], existing: ["a", "c"]) == ["c"])
    }
    @Test func groupsChangedSinceTheScanAreSkipped() {
        var g = group([("a", 0.9), ("b", 0.1)]), other = group([("c", 0.9), ("d", 0.1)])
        g.setApproved(true)
        other.setApproved(true)
        let current = [info("a"), info("b", favorite: true), info("c"), info("d")]
        let plan = DeletionPlan(groups: [g, other], current: current)
        #expect(plan.ids == ["d"])
        #expect(plan.skippedGroups == 1)
    }
}

@Suite struct DecisionsTests {
    /// Keeps b besides a, rejects c, and approves.
    private func reviewed() -> ShotGroup {
        var g = group([("a", 0.9), ("b", 0.1), ("c", 0.5)])
        g.toggleKeep("b")
        g.setApproved(true)
        return g
    }
    private func decisions(_ groups: ShotGroup...) -> Decisions {
        var decisions = Decisions()
        for group in groups { decisions.remember(group) }
        return decisions
    }

    @Test func surviveSavingAndRescanning() throws {
        var decided = group([("a", 0.9), ("b", 0.1), ("c", 0.5)])
        decided.makeBest("c")
        decided.setApproved(true)
        let data = try PropertyListEncoder().encode(decisions(decided))
        let restored = try PropertyListDecoder().decode(Decisions.self, from: data)
        #expect(restored.applied(to: group([("a", 0.9), ("b", 0.1), ("c", 0.5)])) == decided)
    }
    @Test func keptPhotosStayKeptAfterDeletingTheRest() {
        var decisions = decisions(reviewed())
        decisions.forget(["c"])
        let rest = decisions.applied(to: group([("a", 0.9), ("b", 0.1)]))
        #expect(rest.rejects.isEmpty)
        #expect(rest.isApproved)
        // Also when a new photo joins them.
        let joined = decisions.applied(to: group([("a", 0.9), ("b", 0.1), ("n", 0.3)]))
        #expect(joined.rejects.map(\.id) == ["n"])
        #expect(!joined.isApproved)
    }
    @Test func betterNewcomerIsKeptToo() {
        let joined = decisions(reviewed()).applied(to: group([("a", 0.9), ("b", 0.1), ("c", 0.5), ("n", 1)]))
        #expect(joined.keepers == ["a", "b", "n"])
        #expect(joined.bestID == "a")
        #expect(!joined.isApproved)
    }
    @Test func changedPhotoKeepsChoicesButNotApproval() {
        let old = reviewed()
        let edited = ShotInfo(id: "c", date: old.shots[2].info.date, modified: .now, pixelWidth: 1000, pixelHeight: 1000)
        let shots = Array(old.shots[..<2]) + [ScoredShot(info: edited, score: old.shots[2].score)]
        let result = decisions(old).applied(to: ShotGroup(shots: shots))
        #expect(result.keepers == ["a", "b"])
        #expect(!result.isApproved)
    }
    @Test func newFavoriteIsKept() {
        let favorited = group([("a", 0.9), ("b", 0.1), ("c", 0.5)], favorites: ["c"])
        let result = decisions(reviewed()).applied(to: favorited)
        #expect(result.keepers == ["a", "b", "c"])
        #expect(!result.isApproved)

        var rejected = group([("a", 0.9), ("b", 0.1), ("c", 0.5)])
        rejected.rejectAll()
        let saved = decisions(rejected).applied(to: favorited)
        #expect(saved.keepers == ["c"])
        #expect(saved.bestID == "c")
    }
    @Test func rejectAllNeedsTheWholeGroup() {
        var g = group([("a", 0.9), ("b", 0.1), ("c", 0.5)])
        g.rejectAll()
        g.setApproved(true)
        #expect(decisions(g).applied(to: group([("a", 0.9), ("b", 0.1), ("c", 0.5)])) == g)
        let part = decisions(g).applied(to: group([("b", 0.1), ("c", 0.5)]))
        #expect(part.keepers == ["c"])
        #expect(!part.isApproved)
    }
    /// a was approved together with b, then with c. The first approval must not come back.
    @Test func approvalsDoNotMix() {
        var first = group([("a", 0.9), ("b", 0.1)]), second = group([("a", 0.1), ("c", 0.9)])
        first.setApproved(true)
        second.setApproved(true)
        let result = decisions(first, second).applied(to: group([("a", 0.9), ("b", 0.1)]))
        #expect(!result.isApproved)
        #expect(!result.isRejected)
        // Kept photos of two groups were never compared with each other.
        #expect(!decisions(first, second).applied(to: group([("b", 0.1), ("c", 0.9)])).isApproved)
        let third = group([("d", 0.9), ("e", 0.1)])
        var fourth = third
        fourth.setApproved(true)
        let merged = decisions(second, fourth).applied(to: group([("c", 0.9), ("d", 0.9)]))
        #expect(merged.keepers == ["c", "d"])
        #expect(!merged.isApproved)
    }
    @Test func suggestionsAreNotDecisions() {
        let untouched = group([("a", 0.9), ("b", 0.1)])
        let decisions = Decisions(madeIn: [untouched, reviewed()])
        #expect(decisions.applied(to: reviewed()).isApproved)
        #expect(Decisions(madeIn: [untouched]) == Decisions())
    }
}

@Suite struct AnalysisCacheTests {
    @Test func retriesOncePerLaunch() async {
        let cache = AnalysisCache(url: nil)
        #expect(await cache.shouldRetry("a"))
        #expect(await !cache.shouldRetry("a"))
    }
}

@Suite struct DateSectionTests {
    @Test func nestsYearsMonthsDaysAndPlaces() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let beach = MapCell(latitude: 10, longitude: 20)
        // Jan 1 2024 (three times), Jan 2 2024, Feb 1 2024, Jan 1 2025
        let days = [0.0, 0.3, 0.6, 1, 31, 366].map { 1_704_067_200 + $0 * 86400 }
        let groups = days.enumerated().map { index, seconds in
            ShotGroup(shots: [ScoredShot(info: info("\(index)", at: seconds, cell: index == 1 ? beach : nil), score: ShotScore(total: 1, resolution: 1))])
        }
        let place: (ShotGroup) -> String = { $0.id == "1" ? "Beach" : "Home" }
        let years = DateSection.years(of: groups, calendar: calendar, place: place)
        #expect(years.map(\.groups.count) == [5, 1])
        #expect(years[0].children.map(\.groups.count) == [4, 1])
        let day = years[0].children[0].children[0]
        #expect(day.children.map(\.name) == ["Home", "Beach"])
        #expect(day.children.map { $0.groups.map(\.id) } == [["0", "2"], ["1"]])
        // Approving walks groups in the order they are shown.
        #expect(years.flatMap(\.groups).map(\.id) == ["0", "2", "1", "3", "4", "5"])
        let path = [years[0].id, years[0].children[0].id, day.id, day.children[1].id]
        #expect(Set(path).count == 4)
        #expect(DateSection.path(to: "1", in: years) == path)
        // Learning a place's name must not change the section's identity.
        let renamed = DateSection.years(of: groups, calendar: calendar) { $0.id == "1" ? "Praia" : "Home" }
        #expect(DateSection.path(to: "1", in: renamed) == path)
    }
}
