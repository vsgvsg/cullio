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
                Text("Cullio finds similar photos and suggests which to keep. Photos are analyzed on this Mac and never leave it. Approximate locations are sent to Apple to look up place names. Nothing is deleted until you approve it.")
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
        case .scanning where model.hasScanned:
            results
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
        case .results:
            results
        }
    }

    private var results: some View {
        NavigationSplitView {
            SidebarView(model: model).navigationSplitViewColumnWidth(min: 230, ideal: 270)
        } detail: {
            if let group = model.selectedGroup {
                CompareView(model: model, group: group)
            } else {
                ContentUnavailableView("No Similar Photos", systemImage: "checkmark.circle",
                                       description: Text("Try a longer range, more time between photos, or looser matching."))
            }
        }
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
