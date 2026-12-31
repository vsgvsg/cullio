import CoreImage
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import CullioCore

/// Runs the real Vision models over generated files.
@Suite struct PipelineTests {
    private func scene(_ hue: Double, seed: UInt64) -> CIImage {
        let context = CGContext(data: nil, width: 1200, height: 900, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: hue, green: 0.6, blue: 1 - hue, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 1200, height: 900))
        var state = seed
        func next(_ limit: Int) -> Int {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Int(state >> 33) % limit
        }
        for _ in 0..<60 {
            context.setFillColor(CGColor(red: Double(next(100)) / 100, green: Double(next(100)) / 100, blue: hue, alpha: 1))
            let rect = CGRect(x: next(1100), y: next(800), width: 20 + next(180), height: 20 + next(180))
            if hue > 0.5 { context.fillEllipse(in: rect) } else { context.fill(rect) }
        }
        return CIImage(cgImage: context.makeImage()!)
    }

    private func write(_ image: CIImage, _ name: String, at date: Date, in folder: URL) throws {
        let url = folder.appending(path: name)
        let cropped = image.cropped(to: CGRect(x: 0, y: 0, width: 1200, height: 900))
        try CIContext().writeJPEGRepresentation(of: cropped, to: url, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
    }

    @Test func groupsPicksSharpestAndDeletesTheRest() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "cullio-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let first = scene(0.9, seed: 1), second = scene(0.1, seed: 99)
        try write(first.clampedToExtent().applyingGaussianBlur(sigma: 5), "a-blurred.jpg", at: start, in: folder)
        try write(first, "a-sharp.jpg", at: start + 2, in: folder)
        try write(second, "b-other-scene.jpg", at: start + 4, in: folder)
        try write(first, "a-much-later.jpg", at: start + 9000, in: folder)

        let source = FolderSource(folder: folder)
        let cacheURL = folder.appending(path: "cache/analysis.plist")
        let options = ScanOptions(threshold: 0.6, includeDocuments: true)
        let result = try await LibraryScanner(source: source, cache: AnalysisCache(url: cacheURL)).scan(options) { _, _ in }

        #expect(result.photoCount == 4)
        #expect(result.skippedCount == 0)
        try #require(result.groups.map { $0.shots.map(\.id) } == [["a-blurred.jpg", "a-sharp.jpg"]])
        #expect(result.groups[0].bestID == "a-sharp.jpg")

        // A second launch reads the cache from disk.
        let shots = try await source.shots(since: nil)
        #expect(await AnalysisCache(url: cacheURL).analysis(for: shots[0]) != nil)

        var approved = result.groups[0]
        approved.setApproved(true)
        let ids = DeletionPlan(groups: [approved], current: await source.current(shots.map(\.id))).ids
        #expect(ids == ["a-blurred.jpg"])
        #expect(try await source.delete(ids))
        #expect(try await source.shots(since: nil).count == 3)
    }
}
