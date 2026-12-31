import CullioCore
import SwiftUI

struct ContentView: View {
    let model: LibraryModel

    var body: some View {
        content
            // The title says what is selected; without results there is nothing to say.
            .toolbar(removing: model.showsResults ? nil : .title)
            .alert(model.message ?? "", isPresented: Binding(
                get: { model.message != nil }, set: { if !$0 { model.message = nil } }
            )) { Button("OK") {} }
            .task { model.start() }
    }

    @ViewBuilder private var content: some View {
        // One branch for results, whether or not a scan is running. With two, every scan would build the window
        // anew, and lose the scroll position and the keyboard focus.
        if model.showsResults { results } else { placeholder }
    }

    @ViewBuilder private var placeholder: some View {
        switch model.phase {
        case .welcome, .results:
            ContentUnavailableView {
                Label("Keep the Best Shot", systemImage: "photo.stack")
            } description: {
                Text("Cullio finds similar photos and suggests which to keep. Photos are analyzed on this Mac and never leave it. Approximate locations are sent to Apple to look up place names. Nothing is deleted until you approve it.")
            } actions: {
                Button("Scan Photos") { model.scan() }.buttonStyle(.glassProminent).controlSize(.large)
            }
        case .waitingForAccess:
            ContentUnavailableView("Waiting for Access to Your Photos", systemImage: "photo.stack",
                                   description: Text("Your last results are saved. Allow access to continue where you left off."))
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
        }
    }

    private var results: some View {
        NavigationSplitView {
            SidebarView(model: model).navigationSplitViewColumnWidth(min: 270, ideal: 300)
        } detail: {
            detail
                .navigationTitle(model.heading?.title ?? "No Similar Photos")
                .navigationSubtitle(model.heading?.subtitle ?? "")
                .toolbar {
                    if let group = model.selectedGroup { ReviewToolbar(model: model, group: group) }
                    if model.approvedRejectCount > 0 {
                        ToolbarSpacer(.fixed)
                        ToolbarItem {
                            Button { model.deleteApproved() } label: {
                                Label("Delete \(model.approvedRejectCount)", systemImage: "trash").labelStyle(.titleAndIcon)
                            }
                            .help("Delete the rejected photos in approved groups")
                            .disabled(model.isScanning || model.isDeleting)
                        }
                    }
                }
        }
    }

    @ViewBuilder private var detail: some View {
        if let group = model.selectedGroup {
            CompareView(model: model, group: group)
        } else if let section = model.selectedSection {
            OverviewView(model: model, section: section)
        } else {
            ContentUnavailableView("No Similar Photos", systemImage: "checkmark.circle",
                                   description: Text("Try a longer range, more time between photos, or looser matching."))
        }
    }
}
