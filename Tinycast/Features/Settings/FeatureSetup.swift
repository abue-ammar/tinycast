import Foundation

/// An imported item can suggest setup, but it can never authorize a feature.
enum SetupFeature: Hashable, Codable, Sendable {
    case pane(SettingsTab)
    case customCommands
    case hyperKey

    static func owner(of action: HotKeyAction) -> Self? {
        switch action {
        case .command(let command):
            if command.owner == .commands { return .customCommands }
            if command.owner == .emoji { return nil }
            return .pane(command.owner ?? .commands)
        case .windowCommand, .windowLayout, .windowRoom, .customWindowSize:
            return .pane(.windowManagement)
        case .customCommand: return .customCommands
        case .app: return .pane(.applications)
        case .settingsPane: return .pane(.systemSettings)
        case .systemAction: return .pane(.systemActions)
        case .quicklink: return .pane(.quicklinks)
        case .quickAction: return .pane(.quickActions)
        case .appleShortcut: return .pane(.appleShortcuts)
        case .snippet: return .pane(.snippets)
        case .extensionCommand: return .pane(.extensions)
        case .dictation: return .pane(.dictation)
        case .togglePalette: return nil
        }
    }

    @MainActor
    func needsSetup(settings: AppSettings, visibility: VisibilityStore) -> Bool {
        switch self {
        case .customCommands: !settings.customCommandsEnabled
        case .hyperKey: settings.hyperKey == .none
        case .pane(.applications): !visibility.isKindEnabled(.application)
        case .pane(.systemSettings): !visibility.isKindEnabled(.systemSettings)
        case .pane(.systemActions): !visibility.isKindEnabled(.systemAction)
        case .pane(.commands): !visibility.isKindEnabled(.command)
        case .pane(.notes): !settings.notesEnabled
        case .pane(.snippets): !settings.snippetsEnabled
        case .pane(.quicklinks): !settings.quicklinksEnabled
        case .pane(.fileSearch): !settings.fileSearchEnabled
        case .pane(.windowManagement): !settings.windowManagementEnabled
        case .pane(.clipboard): !settings.clipboardEnabled
        case .pane(.extensions): !settings.extensionsEnabled
        case .pane(.navigation): !settings.navigationEnabled
        case .pane(.calendar): !settings.calendarEnabled
        case .pane(.ai): !settings.aiEnabled
        case .pane(.quickActions): !settings.quickActionsEnabled
        case .pane(.dictation): !settings.dictationEnabled
        case .pane(.appleShortcuts): !settings.appleShortcutsEnabled
        case .pane: false
        }
    }

    @MainActor
    func needsReview(
        settings: AppSettings, visibility: VisibilityStore, hasAppControl: Bool,
        fileIndex: FileIndexer.Status, hyperKey: HyperKeyManager.Status
    ) -> Bool {
        if needsSetup(settings: settings, visibility: visibility) { return true }
        switch self {
        case .pane(.fileSearch): return fileIndex == .needsAccess || !settings.fileSearchShowInLauncher
        case .pane(.windowManagement), .pane(.snippets): return !hasAppControl
        case .hyperKey: return hyperKey != .active
        default: return false
        }
    }

    var title: String {
        switch self {
        case .pane(let tab): tab.title
        case .hyperKey: SettingsAnchor.generalHyperKey.title
        case .customCommands: SettingsAnchor.commandsCustomCommands.title
        }
    }

    var destination: (SettingsTab, SettingsTarget?) {
        switch self {
        case .pane(let tab): (tab, nil)
        case .hyperKey: (.general, .section(.generalHyperKey))
        case .customCommands: (.commands, .section(.commandsCustomCommands))
        }
    }
}
