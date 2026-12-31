import AppKit
import SwiftUI

@main
struct CullioApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @StateObject private var root = Root()

    var body: some Scene {
        Window("Cullio", id: "main") {
            ContentView(model: root.model)
                .frame(minWidth: 900, minHeight: 600)
        }
        .defaultSize(width: 1280, height: 820)
        .commands { ReviewCommands(model: root.model) }
    }
}

/// Holds the model for the app's lifetime. (`@State` needs a compiler plugin that ships only with Xcode.)
@MainActor
final class Root: ObservableObject {
    let model = LibraryModel()
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

struct ReviewCommands: Commands {
    let model: LibraryModel

    var body: some Commands {
        CommandMenu("Review") {
            Group {
                Button("Previous Shot") { model.moveCandidate(by: -1) }.keyboardShortcut(.leftArrow, modifiers: [])
                Button("Next Shot") { model.moveCandidate(by: 1) }.keyboardShortcut(.rightArrow, modifiers: [])
                Button("Keep or Reject Shot") { model.toggleKeep(model.candidateID) }.keyboardShortcut("k", modifiers: [])
                Button("Make Shot the Best") { model.makeBest(model.candidateID) }.keyboardShortcut("b", modifiers: [])
                Button("Zoom") { model.isZoomed.toggle() }.keyboardShortcut("z", modifiers: [])
                Divider()
                Button("Approve Group") { model.toggleApproval() }.keyboardShortcut(.return, modifiers: [])
            }
            .disabled(model.selectedGroup == nil || model.phase != .results || model.message != nil)
            Button("Approve All Groups") { model.approveAll() }
                .disabled(model.groups.isEmpty || model.phase != .results || model.isDeleting)
            Divider()
            Button("Scan") { model.scan() }.keyboardShortcut("r").disabled(model.isScanning || model.isDeleting)
            Button("Delete Rejected Photos…") { model.deleteApproved() }
                .keyboardShortcut(.delete)
                .disabled(model.approvedRejectCount == 0 || model.phase != .results || model.isDeleting)
        }
    }
}
