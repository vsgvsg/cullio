import CullioCore
import SwiftUI

/// The best shot next to one candidate, with every shot of the group underneath.
struct CompareView: View {
    @Bindable var model: LibraryModel
    let group: ShotGroup

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                ShotPane(model: model, group: group, shot: group.best)
                if let candidate = model.candidate { ShotPane(model: model, group: group, shot: candidate) }
            }
            .padding(12)
            Divider()
            filmstrip
            Divider()
            actions
        }
    }

    private var filmstrip: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(group.shots) { shot in
                    let kept = group.keepers.contains(shot.id)
                    Button { if shot.id != group.bestID { model.candidateID = shot.id } } label: {
                        ShotImage(id: shot.id, maxPixels: 240, source: model.source, fill: true)
                            .frame(width: 84, height: 84)
                            .opacity(kept ? 1 : 0.5)
                            .clipShape(.rect(cornerRadius: 6))
                            .overlay(alignment: .bottomTrailing) { KeepBadge(kept: kept).padding(4) }
                            .overlay {
                                if shot.id == model.candidateID || shot.id == group.bestID {
                                    RoundedRectangle(cornerRadius: 6)
                                        .strokeBorder(shot.id == group.bestID ? .green : .accentColor, lineWidth: 3)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Shot at \(shot.info.date.formatted(date: .omitted, time: .standard)), \(kept ? "kept" : "rejected")")
                }
            }
            .padding(12)
        }
    }

    private var actions: some View {
        HStack {
            Toggle("Zoom", systemImage: "plus.magnifyingglass", isOn: $model.isZoomed)
                .toggleStyle(.button)
                .help("Zoom both photos and move the pointer to look around (Z)")
            Spacer()
            Button("Make Best") { model.makeBest(model.candidateID) }
                .help("Keep the photo on the right instead (B)")
            Button(model.candidateID.map(group.keepers.contains) == true ? "Reject" : "Keep Too") {
                model.toggleKeep(model.candidateID)
            }
            .help("Keep or reject the photo on the right (K)")
            Button(group.isApproved ? "Undo Approval" : "Approve") { model.toggleApproval() }
                .buttonStyle(.borderedProminent)
                .help("Mark this group as ready to delete from (Return)")
        }
        .disabled(model.isDeleting || model.isScanning)
        .padding(12)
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
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { proxy in
                ShotImage(id: shot.id, maxPixels: 4096, source: model.source)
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
            .clipShape(.rect(cornerRadius: 8))

            HStack {
                KeepBadge(kept: kept)
                Text(shot.id == group.bestID ? "Best" : kept ? "Keep" : "Reject").font(.headline)
                Text(Scorer.notes(for: shot, in: group).joined(separator: ", ")).foregroundStyle(.secondary)
                Spacer()
                Text(shot.score.total, format: .percent.precision(.fractionLength(0))).font(.headline).monospacedDigit()
            }
            .lineLimit(1)

            HStack(spacing: 14) {
                Meter(name: "Sharpness", value: shot.score.sharpness)
                Meter(name: "Look", value: shot.score.aesthetics)
                Meter(name: "Faces", value: shot.score.faceQuality)
                Meter(name: "Eyes", value: shot.score.eyesOpen)
            }
            Text("\(shot.info.date.formatted(date: .abbreviated, time: .standard)), \(String(shot.info.pixelWidth)) × \(String(shot.info.pixelHeight))")
                .font(.caption).foregroundStyle(.secondary)
        }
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
