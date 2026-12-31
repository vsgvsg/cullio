import CullioCore
import SwiftUI

/// The best shot next to one candidate, with every shot of the group in a strip below.
struct CompareView: View {
    let model: LibraryModel
    let group: ShotGroup

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            ShotPane(model: model, group: group, shot: group.best)
            if let candidate = model.candidate { ShotPane(model: model, group: group, shot: candidate) }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .safeAreaInset(edge: .bottom, spacing: 16) { filmstrip }
    }

    private var filmstrip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(group.shots) { thumbnail($0) }
                }
                .padding(10)
            }
            .onChange(of: model.candidateID) { _, id in
                // Must be unwrapped: an optional never equals the ids in the strip.
                if let id { withAnimation { proxy.scrollTo(id) } }
            }
        }
        .scrollIndicators(.never)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .fixedSize(horizontal: group.shots.count <= 6, vertical: true)
        .clipShape(.rect(cornerRadius: 22))
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
        .padding(.horizontal, 20)
        .padding(.bottom, 16)
    }

    private func thumbnail(_ shot: ScoredShot) -> some View {
        let kept = group.keepers.contains(shot.id)
        let isBest = shot.id == group.bestID
        return Button { if !isBest { model.candidateID = shot.id } } label: {
            ShotImage(id: shot.id, maxPixels: 240, model: model, fill: true)
                .frame(width: 72, height: 72)
                .opacity(kept ? 1 : 0.55)
                .clipShape(.rect(cornerRadius: 12))
                // Clipping only hides the rest of the picture. It would still take clicks meant for the next shot.
                .contentShape(.rect(cornerRadius: 12))
                .overlay(alignment: .bottomTrailing) { KeepBadge(kept: kept).padding(4) }
                .overlay {
                    if isBest || shot.id == model.candidateID {
                        RoundedRectangle(cornerRadius: 12).strokeBorder(!isBest ? .accentColor : kept ? .green : .red, lineWidth: 3)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Shot at \(shot.info.date.formatted(date: .omitted, time: .standard)), \(kept ? "kept" : "rejected")")
    }
}

/// Toolbar buttons for the selected group.
struct ReviewToolbar: ToolbarContent {
    @Bindable var model: LibraryModel
    let group: ShotGroup

    var body: some ToolbarContent {
        let isKept = model.candidateID.map(group.keepers.contains) == true
        let isBusy = model.isDeleting || model.isScanning
        ToolbarItem {
            Toggle("Zoom", systemImage: "plus.magnifyingglass", isOn: $model.isZoomed)
                .help("Zoom both photos and move the pointer to look around (Z)")
        }
        ToolbarSpacer(.fixed)
        ToolbarItemGroup {
            Button("Make Best", systemImage: "star") { model.makeBest(model.candidateID) }
                .help("Make the photo on the right the best (B)")
                .disabled(isBusy)
            Button(isKept ? "Reject" : "Keep", systemImage: isKept ? "hand.thumbsdown" : "hand.thumbsup") {
                model.toggleKeep(model.candidateID)
            }
            .help(isKept ? "Reject the photo on the right (K)" : "Keep the photo on the right too (K)")
            .disabled(isBusy)
            Button(group.isRejected ? "Undo Reject All" : "Reject All",
                   systemImage: group.isRejected ? "arrow.uturn.backward" : "xmark.bin") { model.toggleRejectAll() }
                .help(group.isRejected ? "Keep the best photo after all (X)" : "Reject every photo in this group (X)")
                .disabled(isBusy)
        }
        ToolbarSpacer(.fixed)
        ToolbarItem {
            Button(group.isApproved ? "Undo Approval" : "Approve") { model.toggleApproval() }
                .buttonStyle(.glassProminent)
                .help("Mark this group as ready to delete from (Return)")
                .disabled(isBusy)
        }
    }
}

private struct KeepBadge: View {
    let kept: Bool
    var body: some View {
        Image(systemName: kept ? "checkmark.circle.fill" : "trash.circle.fill")
            .symbolRenderingMode(.palette)
            .foregroundStyle(.white, kept ? .green : .red)
            .accessibilityHidden(true)
    }
}

private struct ShotPane: View {
    let model: LibraryModel
    let group: ShotGroup
    let shot: ScoredShot

    var body: some View {
        let kept = group.keepers.contains(shot.id)
        VStack(alignment: .leading, spacing: 10) {
            GeometryReader { proxy in
                ShotImage(id: shot.id, maxPixels: 4096, model: model)
                    .scaleEffect(model.isZoomed ? 4 : 1, anchor: model.zoomAnchor)
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped()
                    .contentShape(.rect)
                    .onContinuousHover { phase in
                        guard case .active(let point) = phase, proxy.size.width > 0, proxy.size.height > 0 else { return }
                        model.zoomAnchor = UnitPoint(x: point.x / proxy.size.width, y: point.y / proxy.size.height)
                    }
                    .onTapGesture { model.isZoomed.toggle() }
            }
            .background(.quaternary.opacity(0.4))
            .clipShape(.rect(cornerRadius: 16))
            .overlay(alignment: .topLeading) {
                HStack(spacing: 6) {
                    KeepBadge(kept: kept)
                    Text(!kept ? "Reject" : shot.id == group.bestID ? "Best" : "Keep").fontWeight(.semibold)
                    Text(shot.score.total, format: .percent.precision(.fractionLength(0))).monospacedDigit()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .glassEffect(.regular, in: .capsule)
                .padding(12)
                .allowsHitTesting(false)
            }

            HStack(spacing: 14) {
                Meter(name: "Sharpness", value: shot.score.sharpness)
                Meter(name: "Look", value: shot.score.aesthetics)
                Meter(name: "Faces", value: shot.score.faceQuality)
                Meter(name: "Eyes", value: shot.score.eyesOpen)
            }
            Text(([caption] + Scorer.notes(for: shot, in: group)).joined(separator: ", "))
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    private var caption: String {
        "\(shot.info.date.formatted(date: .omitted, time: .standard)), \(shot.info.pixelWidth) × \(shot.info.pixelHeight)"
    }
}

private struct Meter: View {
    let name: String
    let value: Double?
    var body: some View {
        if let value {
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.caption).foregroundStyle(.secondary)
                ProgressView(value: min(1, max(0, value))).accessibilityLabel(name)
            }
        }
    }
}
