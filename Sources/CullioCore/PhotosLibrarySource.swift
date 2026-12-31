import AppKit
import Photos

/// The user's Apple Photos library, through PhotoKit.
public struct PhotosLibrarySource: PhotoSource {
    public init() {}

    public var hasAccess: Bool { Self.allows(PHPhotoLibrary.authorizationStatus(for: .readWrite)) }

    public func requestAccess() async -> Bool {
        Self.allows(await PHPhotoLibrary.requestAuthorization(for: .readWrite))
    }

    private static func allows(_ status: PHAuthorizationStatus) -> Bool { status == .authorized || status == .limited }

    public func shots(since date: Date?) async throws -> [ShotInfo] {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        options.includeAssetSourceTypes = .typeUserLibrary
        if let date { options.predicate = NSPredicate(format: "creationDate >= %@", date as NSDate) }

        var shots: [ShotInfo] = []
        PHAsset.fetchAssets(with: .image, options: options).enumerateObjects { asset, _, _ in
            if asset.canPerform(.delete), let info = info(asset) { shots.append(info) }
        }
        return shots
    }

    /// Returns nil for bursts, as if they weren't there: deleting the one photo that stands for a burst might delete
    /// all of it. This also keeps bursts in results from an older version from being deleted.
    private func info(_ asset: PHAsset) -> ShotInfo? {
        guard let created = asset.creationDate, asset.burstIdentifier == nil else { return nil }
        return ShotInfo(
            id: asset.localIdentifier, date: created, modified: asset.modificationDate,
            pixelWidth: asset.pixelWidth, pixelHeight: asset.pixelHeight,
            isFavorite: asset.isFavorite, isEdited: asset.hasAdjustments,
            isScreenshot: asset.mediaSubtypes.contains(.photoScreenshot),
            cell: asset.location.map { MapCell(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude) }
        )
    }

    public func image(for id: String, maxPixels: Int) async -> CGImage? {
        guard let asset = fetch([id]).firstObject else { return nil }
        // Fall back to the thumbnail Photos keeps locally when the original is only in iCloud.
        if let image = await request(asset, maxPixels: maxPixels, mode: .highQualityFormat) { return image }
        return await request(asset, maxPixels: maxPixels, mode: .fastFormat)
    }

    /// Both delivery modes used here call the result handler exactly once.
    private func request(_ asset: PHAsset, maxPixels: Int, mode: PHImageRequestOptionsDeliveryMode) async -> CGImage? {
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = false
        options.deliveryMode = mode
        options.resizeMode = .exact
        options.version = .current
        let scale = min(1, Double(maxPixels) / Double(max(asset.pixelWidth, asset.pixelHeight, 1)))
        let size = CGSize(width: (Double(asset.pixelWidth) * scale).rounded(),
                          height: (Double(asset.pixelHeight) * scale).rounded())
        return await withCheckedContinuation { continuation in
            PHImageManager.default().requestImage(
                for: asset, targetSize: size, contentMode: .aspectFit, options: options
            ) { @Sendable image, _ in
                continuation.resume(returning: image?.cgImage(forProposedRect: nil, context: nil, hints: nil))
            }
        }
    }

    public func current(_ ids: [String]) async -> [ShotInfo] {
        var found: [ShotInfo] = []
        fetch(ids).enumerateObjects { asset, _, _ in if let info = info(asset) { found.append(info) } }
        return found
    }

    /// Photos shows its own confirmation, then moves the photos to Recently Deleted.
    public func delete(_ ids: [String]) async throws -> Bool {
        do {
            try await PHPhotoLibrary.shared().performChanges { @Sendable in
                let assets = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
                PHAssetChangeRequest.deleteAssets(assets)
            }
            return true
        } catch let error as PHPhotosError where error.code == .userCancelled {
            return false
        }
    }

    private func fetch(_ ids: [String]) -> PHFetchResult<PHAsset> {
        PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
    }
}
