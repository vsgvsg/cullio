import CoreGraphics
import Foundation
import Testing
@testable import Cullio
@testable import CullioCore

/// A library in memory, where every photo looks the same.
private actor FakeLibrary: PhotoSource {
    private(set) var photos: [ShotInfo]
    private(set) var requests = 0
    private var imageWidth = 1024

    init(_ photos: [ShotInfo]) { self.photos = photos }

    nonisolated var hasAccess: Bool { true }
    func requestAccess() async -> Bool { true }
    func shots(since date: Date?) async throws -> [ShotInfo] { photos.filter { date == nil || $0.date >= date! } }
    func current(_ ids: [String]) async -> [ShotInfo] { photos.filter { ids.contains($0.id) } }
    func delete(_ ids: [String]) async throws -> Bool { photos.removeAll { ids.contains($0.id) }; return true }

    func image(for id: String, maxPixels: Int) async -> CGImage? {
        requests += 1
        let context = CGContext(data: nil, width: imageWidth, height: imageWidth, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 0.8, green: 0.3, blue: 0.1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: imageWidth / 2, height: imageWidth))
        return context.makeImage()
    }

    func replace(_ photo: ShotInfo) { photos = photos.map { $0.id == photo.id ? photo : $0 } }
    func setImageWidth(_ width: Int) { imageWidth = width }
}

private func photo(_ id: String, daysAgo: Double = 0, second: Double = 0, favorite: Bool = false) -> ShotInfo {
    ShotInfo(id: id, date: Date(timeIntervalSinceReferenceDate: (Date.now.timeIntervalSinceReferenceDate / 86400).rounded(.down) * 86400
                                - (daysAgo + 1) * 86400 + second),
             pixelWidth: 2000, pixelHeight: 2000, isFavorite: favorite)
}

@MainActor @Suite struct LibraryModelTests {
    private func wait(until isDone: () -> Bool) async throws {
        for _ in 0..<2000 where !isDone() { try await Task.sleep(for: .milliseconds(5)) }
        try #require(isDone())
    }

    private func scan(_ model: LibraryModel) async throws {
        model.scan()
        try await wait { model.phase == .results }
    }

    private func delete(_ model: LibraryModel) async throws {
        model.deleteApproved()
        try await wait { !model.isDeleting }
    }

    private func model(_ library: FakeLibrary, sessionURL: URL? = nil) -> LibraryModel {
        let model = LibraryModel(source: library, sessionURL: sessionURL)
        model.includeDocuments = true
        return model
    }

    @Test func keptPhotosAreNotSuggestedForDeletionAgain() async throws {
        let library = FakeLibrary([photo("a"), photo("b", second: 1), photo("c", second: 2)])
        let model = model(library)
        try await scan(model)
        try #require(model.groups.map(\.keepers) == [["a"]])
        model.toggleKeep("b")
        model.toggleApproval()
        try await delete(model)
        #expect(await library.photos.map(\.id) == ["a", "b"])
        #expect(model.groups.map(\.keepers) == [["a", "b"]])
        #expect(model.photoCount == 2)

        try await scan(model)
        #expect(model.groups.map(\.keepers) == [["a", "b"]])
        model.approveOpened()
        #expect(model.approvedRejectCount == 0)
    }

    @Test func decisionsOutlastOtherSettings() async throws {
        let library = FakeLibrary([photo("a", daysAgo: 90), photo("b", daysAgo: 90, second: 1),
                                   photo("c"), photo("d", second: 100), photo("e", second: 101)])
        let model = model(library)
        model.range = .all
        try await scan(model)
        try #require(model.groups.map { $0.shots.map(\.id) } == [["a", "b"], ["d", "e"]])
        model.selection = .group("a")
        model.makeBest("b")
        model.selection = .group("d")
        model.toggleRejectAll()
        model.approveOpened()
        let decided = model.groups

        model.range = .month
        model.window = 300
        try await scan(model)
        #expect(model.groups.map { $0.shots.map(\.id) } == [["c", "d", "e"]])
        #expect(model.groups.allSatisfy { !$0.isApproved && !$0.isRejected })

        model.range = .all
        model.window = 60
        try await scan(model)
        #expect(model.groups == decided)
    }

    private func threeGroups() -> FakeLibrary {
        FakeLibrary([photo("a"), photo("b", second: 1), photo("c", second: 100), photo("d", second: 101),
                     photo("e", second: 200), photo("f", second: 201)])
    }

    @Test func approvingAllLeavesOutGroupsNobodyOpened() async throws {
        let model = model(threeGroups())
        try await scan(model)
        try #require(model.groups.map(\.id) == ["a", "c", "e"])
        model.selection = model.years.first.map { .section($0.id) }
        model.selection = .group("c")
        model.approveOpened()
        #expect(model.groups.map(\.isApproved) == [true, true, false])
        #expect(model.message == "Approved 2 groups. 1 group was skipped, because you haven't opened it yet.")
        #expect(model.approvedRejectCount == 2)

        model.message = nil
        model.selection = .group("e")
        model.approveOpened()
        #expect(model.groups.map(\.isApproved) == [true, true, true])
        #expect(model.message == nil)
    }

    @Test func groupThatChangedMustBeOpenedAgain() async throws {
        let library = threeGroups()
        let model = model(library)
        try await scan(model)
        model.selection = .group("c")
        model.selection = .group("a")
        await library.replace(photo("d", second: 101, favorite: true))
        try await scan(model)
        model.approveOpened()
        #expect(model.groups.map(\.isApproved) == [true, false, false])
        #expect(model.message == "Approved 1 group. 2 groups were skipped, because you haven't opened them yet.")
    }

    @Test func openedGroupsAreRememberedInTheSession() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "cullio-session-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "session.plist")
        let library = threeGroups()
        let first = model(library, sessionURL: url)
        try await scan(first)
        first.selection = .group("c")
        first.selection = .group("a")
        first.save()

        let second = LibraryModel(source: library, sessionURL: url)
        second.restoreSession()
        try await scan(second)
        second.approveOpened()
        #expect(second.groups.map(\.isApproved) == [true, true, false])

        // As saved by a version that didn't note which groups were opened.
        var old = try #require(try Session.load(from: url))
        old.opened = nil
        try old.save(to: url)
        let third = LibraryModel(source: library, sessionURL: url)
        third.restoreSession()
        third.approveOpened()
        #expect(third.groups.map(\.isApproved) == [true, false, false])
    }

    @Test func photoMadeFavoriteAfterTheScanIsNotDeleted() async throws {
        let library = FakeLibrary([photo("a"), photo("b", second: 1)])
        let model = model(library)
        try await scan(model)
        model.approveOpened()
        await library.replace(photo("b", second: 1, favorite: true))
        try await delete(model)
        #expect(await library.photos.count == 2)
        try await scan(model)
        #expect(model.groups.map(\.keepers) == [["a", "b"]])
        #expect(model.groups.allSatisfy { !$0.isApproved })
    }

    @Test func sessionBringsBackDecisions() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "cullio-session-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "session.plist")
        let library = FakeLibrary([photo("a"), photo("b", second: 1)])
        let first = model(library, sessionURL: url)
        try await scan(first)
        first.makeBest("b")
        first.toggleApproval()
        first.save()

        // As saved by a version that had no separate decisions.
        var old = try #require(try Session.load(from: url))
        old.decisions = nil
        let oldURL = folder.appending(path: "old.plist")
        try old.save(to: oldURL)

        for url in [url, oldURL] {
            let second = LibraryModel(source: library, sessionURL: url)
            second.restoreSession()
            #expect(second.groups == first.groups)
            try await scan(second)
            #expect(second.groups == first.groups)
            #expect(second.groups.map(\.bestID) == ["b"])
        }
    }

    @Test func unreadableSessionIsKept() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "cullio-session-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "session.plist")
        try Data("damaged".utf8).write(to: url)
        let model = model(FakeLibrary([]), sessionURL: url)
        model.restoreSession()
        model.save()
        #expect(model.message != nil)
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        try #require(files.count == 2)
        #expect(files[0].hasPrefix("session-unreadable-"))
        #expect(try Data(contentsOf: folder.appending(path: files[0])) == Data("damaged".utf8))
    }

    @Test func sidebarStartsCollapsedAndFollowsApprovals() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "cullio-session-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "session.plist")
        let library = FakeLibrary([photo("a", daysAgo: 3), photo("b", daysAgo: 3, second: 1), photo("c"), photo("d", second: 1)])
        let first = model(library, sessionURL: url)
        try await scan(first)
        #expect(first.selectedGroup?.id == "a")
        #expect(first.expanded.isEmpty)
        first.toggleApproval()
        #expect(first.selectedGroup?.id == "c")
        #expect(first.expanded == Set(DateSection.path(to: "c", in: first.years)))
        #expect(first.expanded.count == 4)
        first.save()

        let second = LibraryModel(source: library, sessionURL: url)
        second.restoreSession()
        try await scan(second)
        #expect(second.selectedGroup?.id == "c")
        #expect(second.expanded.isEmpty)
    }

    @Test func sectionsFollowTheGroups() async throws {
        let model = model(FakeLibrary([photo("a"), photo("b", second: 1)]))
        #expect(model.years.isEmpty)
        try await scan(model)
        #expect(model.years.flatMap(\.groups) == model.groups)
        model.approveOpened()
        #expect(model.years.flatMap(\.groups).map(\.isApproved) == [true])
    }
}

@Test func countsUseTheRightPlural() {
    #expect([0, 1, 2].map { counted($0, "group") } == ["0 groups", "1 group", "2 groups"])
}

@Suite struct ScannerCacheTests {
    @Test func thumbnailsAreMeasuredAgainOnceTheOriginalIsHere() async throws {
        let library = FakeLibrary([photo("a"), photo("b", second: 1)])
        let cache = AnalysisCache(url: nil)
        let scanner = LibraryScanner(source: library, cache: cache)
        let shots = await library.photos
        func edges() async -> [Int?] {
            var edges: [Int?] = []
            for shot in shots { edges.append(await cache.analysis(for: shot)?.metrics.measuredLongEdge) }
            return edges
        }
        await library.setImageWidth(300)
        _ = try await scanner.scan(ScanOptions()) { _, _ in }
        #expect(await edges() == [300, 300])
        await library.setImageWidth(1024)
        _ = try await scanner.scan(ScanOptions()) { _, _ in }
        #expect(await edges() == [1024, 1024])
        let requests = await library.requests
        _ = try await scanner.scan(ScanOptions()) { _, _ in }
        #expect(await library.requests == requests)
    }

    @Test func fullScanForgetsDeletedPhotos() async throws {
        let library = FakeLibrary([photo("a"), photo("b", second: 1), photo("c", second: 2)])
        let cache = AnalysisCache(url: nil)
        let scanner = LibraryScanner(source: library, cache: cache)
        let shots = await library.photos
        _ = try await scanner.scan(ScanOptions()) { _, _ in }
        #expect(await cache.analysis(for: shots[2]) != nil)
        _ = try await library.delete(["c"])
        _ = try await scanner.scan(ScanOptions(since: .distantPast)) { _, _ in }
        #expect(await cache.analysis(for: shots[2]) != nil)
        _ = try await scanner.scan(ScanOptions()) { _, _ in }
        #expect(await cache.analysis(for: shots[2]) == nil)
        #expect(await cache.analysis(for: shots[0]) != nil)
    }
}
