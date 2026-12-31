import Foundation
import ImageIO

/// A folder of image files, for tests and for trying the app without touching the Photos library.
/// Deleting moves files into a "Deleted" subfolder.
public struct FolderSource: PhotoSource {
    let folder: URL

    public init(folder: URL) { self.folder = folder }

    public var hasAccess: Bool { true }
    public func requestAccess() async -> Bool { true }

    public func shots(since date: Date?) async throws -> [ShotInfo] {
        let files = try FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey])
        return files.compactMap { url -> ShotInfo? in
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let width = properties[kCGImagePropertyPixelWidth] as? Int,
                  let height = properties[kCGImagePropertyPixelHeight] as? Int,
                  let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            else { return nil }
            return ShotInfo(id: url.lastPathComponent, date: modified, modified: modified,
                            pixelWidth: width, pixelHeight: height, cell: cell(properties))
        }
        .filter { date == nil || $0.date >= date! }
        .sorted { ($0.date, $0.id) < ($1.date, $1.id) }
    }

    private func cell(_ properties: [CFString: Any]) -> MapCell? {
        guard let gps = properties[kCGImagePropertyGPSDictionary] as? [CFString: Any],
              let latitude = gps[kCGImagePropertyGPSLatitude] as? Double,
              let longitude = gps[kCGImagePropertyGPSLongitude] as? Double else { return nil }
        return MapCell(latitude: gps[kCGImagePropertyGPSLatitudeRef] as? String == "S" ? -latitude : latitude,
                       longitude: gps[kCGImagePropertyGPSLongitudeRef] as? String == "W" ? -longitude : longitude)
    }

    public func image(for id: String, maxPixels: Int) async -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(folder.appending(path: id) as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ] as CFDictionary)
    }

    public func existing(_ ids: [String]) async -> Set<String> {
        Set(ids.filter { FileManager.default.fileExists(atPath: folder.appending(path: $0).path) })
    }

    public func delete(_ ids: [String]) async throws -> Bool {
        let bin = folder.appending(path: "Deleted")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        for id in ids {
            try FileManager.default.moveItem(at: folder.appending(path: id), to: bin.appending(path: id))
        }
        return true
    }
}
