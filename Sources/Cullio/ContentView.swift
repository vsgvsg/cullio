import CullioCore
import SwiftUI

struct ContentView: View {
    @Bindable var model: LibraryModel

    var body: some View {
        content
            .toolbar { toolbar }
            .alert(model.message ?? "", isPresented: Binding(
                get: { model.message != nil }, set: { if !$0 { model.message = nil } }
            )) { Button("OK") {} }
            .task { if model.source is FolderSource { model.scan() } }
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .welcome:
            ContentUnavailableView {
                Label("Keep the Best Shot", systemImage: "photo.stack")
            } description: {
                Text("Cullio finds similar photos and suggests which to keep. Everything happens on this Mac, and nothing is deleted until you approve it.")
            } actions: {
                Button("Scan Photos") { model.scan() }.buttonStyle(.borderedProminent)
            }
        case .denied:
            ContentUnavailableView {
                Label("Cullio Can't See Your Photos", systemImage: "lock")
            } description: {
                Text("Allow full access in System Settings, under Privacy & Security > Photos, then scan again.")
            } actions: {
                Link("Open System Settings",
                     destination: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Photos")!)
                Button("Scan Again") { model.scan() }
            }
        case .scanning(let done, let total):
            VStack(spacing: 12) {
                if total > 0 {
                    ProgressView(value: Double(done), total: Double(total)).frame(width: 280)
                    Text("Analyzing \(done) of \(total) photos").monospacedDigit()
                } else {
                    ProgressView()
                    Text("Reading your library")
                }
                Button("Cancel") { model.cancelScan() }.keyboardShortcut(.cancelAction)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .results where model.groups.isEmpty:
            ContentUnavailableView("No Similar Photos", systemImage: "checkmark.circle",
                                   description: Text("Looked at \(model.photoCount) photos. Try a longer range or looser matching.\(skippedNote)"))
        case .results:
            NavigationSplitView {
                List(model.groups, selection: $model.selection) { GroupRow(group: $0, source: model.source) }
                    .navigationSplitViewColumnWidth(min: 220, ideal: 250)
                    .safeAreaInset(edge: .bottom) {
                        Text("\(model.groups.count) groups in \(model.photoCount) photos.\(skippedNote)")
                            .font(.caption).foregroundStyle(.secondary).padding(8)
                    }
            } detail: {
                if let group = model.selectedGroup { CompareView(model: model, group: group) }
            }
        }
    }

    private var skippedNote: String {
        model.skippedCount == 0 ? "" : " \(model.skippedCount) couldn't be read."
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup {
            Picker("Range", selection: $model.range) {
                ForEach(ScanRange.allCases) { Text($0.rawValue).tag($0) }
            }
            .labelsHidden()
            .frame(width: 130)
            .disabled(model.isScanning)
            Menu("Matching", systemImage: "slider.horizontal.3") {
                Picker("Similarity", selection: $model.similarity) {
                    ForEach(Similarity.allCases) { Text($0.rawValue).tag($0) }
                }
                Picker("Taken Within", selection: $model.window) {
                    Text("10 Seconds").tag(TimeInterval(10))
                    Text("1 Minute").tag(TimeInterval(60))
                    Text("10 Minutes").tag(TimeInterval(600))
                    Text("1 Hour").tag(TimeInterval(3600))
                }
                Toggle("Include Screenshots and Documents", isOn: $model.includeDocuments)
            }
            .disabled(model.isScanning)
            Button("Scan", systemImage: "arrow.clockwise") { model.scan() }
                .help("Scan with these settings")
                .disabled(model.isScanning || model.isDeleting)
        }
        ToolbarItem(placement: .primaryAction) {
            Button { model.deleteApproved() } label: {
                Text(model.approvedRejectCount == 0 ? "Delete" : "Delete \(model.approvedRejectCount)")
            }
            .help("Delete the rejected photos in approved groups")
            .disabled(model.approvedRejectCount == 0 || model.phase != .results || model.isDeleting)
        }
    }
}

private struct GroupRow: View {
    let group: ShotGroup
    let source: any PhotoSource

    var body: some View {
        HStack(spacing: 10) {
            ShotImage(id: group.bestID, maxPixels: 160, source: source, fill: true)
                .frame(width: 52, height: 52)
                .clipShape(.rect(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 2) {
                Text(group.shots[0].info.date, format: .dateTime.day().month().year())
                Text("\(group.shots[0].info.date.formatted(date: .omitted, time: .shortened)), \(group.shots.count) shots, delete \(group.rejects.count)")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if group.isApproved {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel("Approved")
            }
        }
        .padding(.vertical, 2)
    }
}
