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
        #expect(abs(Analyzer.aspectRatio(eye) - 0.3) < 1e-9)
        #expect(abs(Analyzer.aspectRatio(tilted) - 0.3) < 1e-9)
    }
}

@Suite struct SafetyTests {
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
    @Test func decisionsSurviveSavingAndRescanning() throws {
        let fresh = group([("a", 0.9), ("b", 0.1), ("c", 0.5)])
        var decided = fresh
        decided.makeBest("c")
        decided.setApproved(true)
        let restored = try PropertyListDecoder().decode(ShotGroup.self, from: PropertyListEncoder().encode(decided))
        #expect(restored == decided)
        var rescanned = fresh
        rescanned.adoptDecisions(from: restored)
        #expect(rescanned == decided)
    }
    @Test func onlyApprovedGroupsAreDeleted() {
        var approved = group([("a", 0.9), ("b", 0.1)])
        approved.setApproved(true)
        let pending = group([("c", 0.9), ("d", 0.1)])
        #expect(DeletionPlan.ids(for: [approved, pending], existing: ["a", "b", "c", "d"]) == ["b"])
    }
    @Test func wholeGroupIsDeletedOnlyWhenRejectedAndApproved() {
        var g = group([("a", 0.9), ("b", 0.1)], favorites: ["b"])
        g.setApproved(true)
        g.rejectAll()
        #expect(DeletionPlan.ids(for: [g], existing: ["a", "b"]).isEmpty)
        g.setApproved(true)
        #expect(DeletionPlan.ids(for: [g], existing: ["a", "b"]) == ["a", "b"])
        g.undoRejectAll()
        #expect(!g.isApproved)
        #expect(g.keepers == ["b"])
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
        #expect(DeletionPlan.ids(for: [g], existing: ["b", "c"]).isEmpty)
        #expect(DeletionPlan.ids(for: [g], existing: ["a", "c"]) == ["c"])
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
