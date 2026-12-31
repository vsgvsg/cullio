import CullioCore
import SwiftUI

@MainActor
private final class ImageLoader: ObservableObject {
    @Published var image: CGImage?
    @Published var failed = false
    private var loadedID: String?

    func load(_ id: String, maxPixels: Int, from source: any PhotoSource) async {
        if loadedID != id { image = nil }
        failed = false
        let loaded = await source.image(for: id, maxPixels: maxPixels)
        guard !Task.isCancelled else { return }
        loadedID = id
        image = loaded
        failed = loaded == nil
    }
}

struct ShotImage: View {
    /// A scan may have found the photo edited, or downloaded from iCloud, so it is loaded again after each.
    private struct Request: Equatable {
        let id: String
        let scan: Int
    }

    let id: String
    let maxPixels: Int
    let model: LibraryModel
    var fill = false
    @StateObject private var loader = ImageLoader()

    var body: some View {
        ZStack {
            if let image = loader.image {
                Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: fill ? .fill : .fit)
            } else if loader.failed {
                Image(systemName: "icloud.slash").foregroundStyle(.secondary).help("This photo isn't on this Mac")
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: Request(id: id, scan: model.scanCount)) { await loader.load(id, maxPixels: maxPixels, from: model.source) }
    }
}
