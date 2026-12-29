import Foundation
import Observation

/// One button; role decides its colour, severity living separately in `DialogTone`.
struct DialogAction {
    enum Role {
        case standard
        case destructive
        case cancel
    }

    let title: String
    var role: Role = .standard
}

/// How serious a dialog is; it tints the glyph but never picks one. See docs/ui.md.
enum DialogTone: Sendable {
    case neutral
    case success
    case danger
}

struct DialogRequest {
    let title: String
    var message: String?
    /// Nil where the title already names the subject and a glyph would repeat it.
    let symbol: String?
    var tone: DialogTone = .neutral
    var actions: [DialogAction]
    /// The button ↵ fires, normally the primary action.
    var defaultIndex: Int
    /// Resolved when the dialog goes without a choice: Esc, or losing key status.
    var cancelIndex: Int
    /// The caller reads the result back out of the state object it passed in.
    var accessory: DialogAccessory?
    var files: [(name: String, isFolder: Bool)] = []
}

/// A dialog carries at most one control, so the cases are exclusive by construction.
enum DialogAccessory {
    case volume(VolumeState)
    case applications(ApplicationChoice)
    case snippetArguments(SnippetArgumentsState)
    case clipboardText(ClipboardEditState)

    /// Whether ←/→/↑/↓ belong to the control rather than to whatever has focus inside it.
    var claimsArrowKeys: Bool {
        switch self {
        case .volume, .applications: true
        case .snippetArguments, .clipboardText: false
        }
    }

    /// Whether ⇥ walks the accessory's own fields rather than AppKit's key-view loop.
    var claimsTabKey: Bool {
        if case .snippetArguments = self { return true }
        return false
    }

    /// Whether ↵ belongs to a multi-line field, which leaves ⌘↵ to confirm the dialog.
    var acceptsLineBreaks: Bool {
        if case .clipboardText = self { return true }
        return false
    }
}

@MainActor
@Observable
final class ApplicationChoice {
    let names: [String]
    let defaultIndex: Int?
    var selection: Int

    init(names: [String], defaultIndex: Int?) {
        self.names = names
        self.defaultIndex = defaultIndex
        selection = defaultIndex ?? 0
    }

    func move(by delta: Int) {
        selection = min(max(selection + delta, 0), names.count - 1)
    }
}
