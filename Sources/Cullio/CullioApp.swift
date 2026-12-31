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
        // The menu in the toolbar is missing from accessibility, so VoiceOver needs this one.
        CommandGroup(before: .toolbar) {
            Menu("Filter") { FilterOptions(model: model) }.disabled(!model.showsResults || model.isDeleting)
            Divider()
        }
        CommandMenu("Review") {
            Group {
                ForEach(ReviewAction.allCases, id: \.self) { action in
                    if action == .approve { Divider() }
                    Button(action.title) { action.perform(on: model) }.keyboardShortcut(action.key, modifiers: [])
                }
            }
            .disabled(!model.canReview)
            Button("Approve All Opened Groups") { model.approveOpened() }
                .disabled(model.groups.isEmpty || model.phase != .results || model.isDeleting)
            Divider()
            Button("Scan") { model.scan() }.keyboardShortcut("r").disabled(model.isScanning || model.isDeleting)
            Button("Delete Rejected Photos…") { model.deleteApproved() }
                .keyboardShortcut(.delete)
                .disabled(model.approvedRejectCount == 0 || model.phase != .results || model.isDeleting)
        }
    }
}
