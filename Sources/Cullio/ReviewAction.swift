import AppKit
import SwiftUI

/// The single-key commands for the selected group.
enum ReviewAction: CaseIterable {
    case previousShot, nextShot, toggleKeep, makeBest, rejectAll, zoom, approve

    var title: String {
        switch self {
        case .previousShot: "Previous Shot"
        case .nextShot: "Next Shot"
        case .toggleKeep: "Keep or Reject Shot"
        case .makeBest: "Make Shot the Best"
        case .rejectAll: "Reject All or Undo"
        case .zoom: "Zoom"
        case .approve: "Approve Group"
        }
    }

    var key: KeyEquivalent {
        switch self {
        case .previousShot: .leftArrow
        case .nextShot: .rightArrow
        case .toggleKeep: "k"
        case .makeBest: "b"
        case .rejectAll: "x"
        case .zoom: "z"
        case .approve: .return
        }
    }

    /// Holding the key down should step through shots, but never approve one group after another.
    private var repeats: Bool { self == .previousShot || self == .nextShot }

    @MainActor
    func perform(on model: LibraryModel) {
        switch self {
        case .previousShot: model.moveCandidate(by: -1)
        case .nextShot: model.moveCandidate(by: 1)
        case .toggleKeep: model.toggleKeep(model.candidateID)
        case .makeBest: model.makeBest(model.candidateID)
        case .rejectAll: model.toggleRejectAll()
        case .zoom: model.isZoomed.toggle()
        case .approve: model.toggleApproval()
        }
    }

    /// Handles these keys before the focused view does. The menu alone isn't enough: a focused
    /// sidebar takes letters to jump to a row, and arrows to collapse sections.
    @MainActor
    static func installKeyMonitor(for model: LibraryModel) {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated { handle(event, model: model) } ? nil : event
        }
    }

    /// Returns whether the event was used up.
    @MainActor
    private static func handle(_ event: NSEvent, model: LibraryModel) -> Bool {
        guard event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift]),
              let character = event.charactersIgnoringModifiers?.lowercased().first,
              let action = allCases.first(where: { $0.key.character == character }) else { return false }
        if model.isSliderFocused, action == .previousShot || action == .nextShot {
            // Straight to the slider, or the menu's shortcuts would take the arrow keys.
            event.window?.sendEvent(event)
            return true
        }
        // With a section selected or an alert open, the keys keep their usual meaning.
        guard model.selectedGroup != nil, model.message == nil,
              !(event.window?.firstResponder is NSText) else { return false }
        if model.canReview, !event.isARepeat || action.repeats { action.perform(on: model) }
        return true
    }
}
