enum SettingsTab: CaseIterable, Identifiable {
    case general, iCloudSync, applications, systemSettings, systemActions, commands, quicklinks,
        appleShortcuts,
        fallbacks, widgets, clipboard, snippets, fileSearch, windowManagement, navigation, notes, calendar,
        emoji,
        dictation, ai, quickActions, extensionStore, extensions, permissions, backup, about
    #if DEBUG
        case developerMode
    #endif
    /// The case, never an index: a selectable `List` flattens section and row IDs together.
    var id: Self { self }

    init?(slug: String) {
        guard let tab = Self.allCases.first(where: { $0.slug == slug }) else { return nil }
        self = tab
    }

    /// `tinycast://settings/<slug>`; spelled out, so renaming a case never breaks a saved link.
    var slug: String {
        switch self {
        case .general: "general"
        case .iCloudSync: "icloud-sync"
        case .applications: "applications"
        case .systemSettings: "system-settings"
        case .systemActions: "system-actions"
        case .commands: "commands"
        case .quicklinks: "quicklinks"
        case .appleShortcuts: "apple-shortcuts"
        case .widgets: "widgets"
        case .fallbacks: "fallbacks"
        case .clipboard: "clipboard"
        case .snippets: "snippets"
        case .fileSearch: "file-search"
        case .windowManagement: "window-management"
        case .navigation: "navigation"
        case .notes: "notes"
        case .calendar: "calendar"
        case .emoji: "emoji"
        case .dictation: "dictation"
        case .ai: "ai"
        case .quickActions: "quick-actions"
        case .extensionStore: "extension-store"
        case .extensions: "extensions"
        #if DEBUG
            case .developerMode: "developer-mode"
        #endif
        case .permissions: "permissions"
        case .backup: "backup"
        case .about: "about"
        }
    }

    /// Existing links and command anchors for Installed still use the "extensions" slug.
    var sidebarTab: Self { self == .extensions ? .extensionStore : self }

    var needsExtensionRefresh: Bool {
        #if DEBUG
            if self == .developerMode { return true }
        #endif
        return sidebarTab == .extensionStore || self == .widgets
    }

    var title: String {
        switch self {
        case .general: return String(localized: "General")
        case .iCloudSync: return String(localized: "iCloud Sync")
        case .applications: return String(localized: "Applications")
        case .systemSettings: return String(localized: "System Settings")
        case .systemActions: return String(localized: "System Actions")
        case .commands: return String(localized: "Commands")
        case .quicklinks: return String(localized: "Quicklinks")
        case .appleShortcuts: return String(localized: "Apple Shortcuts")
        case .widgets: return String(localized: "Widgets")
        case .fallbacks: return String(localized: "Fallbacks")
        case .ai: return String(localized: "AI")
        case .quickActions: return String(localized: "Quick Actions")
        case .extensionStore: return String(localized: "Extension Store")
        case .extensions: return String(localized: "Extensions")
        #if DEBUG
            case .developerMode: return String(localized: "Developer Mode")
        #endif
        case .dictation: return String(localized: "Dictation")
        case .fileSearch: return String(localized: "File Search")
        case .notes: return String(localized: "Notes")
        case .snippets: return String(localized: "Snippets")
        case .navigation: return String(localized: "Navigation")
        case .windowManagement: return String(localized: "Window Management")
        case .clipboard: return String(localized: "Clipboard")
        case .emoji: return String(localized: "Emoji & Symbols")
        case .calendar: return String(localized: "Calendar")
        case .permissions: return String(localized: "Permissions")
        case .backup: return String(localized: "Backup")
        case .about: return String(localized: "About")
        }
    }

    var systemImage: String {
        switch self {
        case .general: return "switch.2"
        case .iCloudSync: return "icloud.fill"
        case .applications: return "square.grid.2x2.fill"
        case .systemSettings: return "gearshape.fill"
        case .systemActions: return "bolt.fill"
        case .commands: return "terminal.fill"
        case .quicklinks: return "link"
        case .appleShortcuts: return "square.2.layers.3d.fill"
        case .widgets: return "rectangle.3.group.fill"
        case .fallbacks: return "arrow.turn.down.right"
        case .ai: return "sparkles"
        case .quickActions: return "wand.and.sparkles"
        case .extensionStore: return "storefront.fill"
        case .extensions: return "puzzlepiece.extension.fill"
        #if DEBUG
            case .developerMode: return "chevron.left.forwardslash.chevron.right"
        #endif
        case .dictation: return "waveform"
        case .fileSearch: return "doc.text.magnifyingglass"
        case .notes: return "text.page.fill"
        case .snippets: return "curlybraces"
        case .navigation: return "arrow.left.arrow.right"
        case .windowManagement: return "macwindow"
        case .clipboard: return "list.clipboard.fill"
        case .emoji: return "face.smiling.inverse"
        case .calendar: return "calendar"
        case .permissions: return "lock.shield.fill"
        case .backup: return "arrow.up.arrow.down.circle.fill"
        case .about: return "info.circle.fill"
        }
    }

    var tint: IconTint {
        switch self {
        case .general, .systemSettings, .fallbacks, .about: return .gray
        case .commands, .navigation: return .graphite
        case .permissions, .quicklinks, .fileSearch: return .blue
        case .applications, .iCloudSync, .extensionStore: return .cyan
        case .windowManagement: return .mint
        case .extensions, .backup: return .green
        #if DEBUG
            case .developerMode: return .indigo
        #endif
        case .notes: return .yellow
        case .systemActions, .emoji: return .orange
        case .calendar: return .red
        case .appleShortcuts, .dictation: return .pink
        case .ai: return .purple
        case .clipboard, .quickActions, .widgets: return .indigo
        case .snippets: return .brown
        }
    }
}

/// Declaration order is display order; not `.Section`, which would shadow SwiftUI's `Section`.
enum SettingsSection: CaseIterable, Identifiable {
    case launcher, search, workspace, textAndAI, automation, privacyAndData
    /// See `SettingsTab.id`: distinct types keep the two namespaces from colliding.
    var id: Self { self }

    var title: String {
        switch self {
        case .launcher: return String(localized: "Launcher")
        case .search: return String(localized: "settings-search-section", defaultValue: "Search")
        case .workspace: return String(localized: "Workspace")
        case .textAndAI: return String(localized: "Text & AI")
        case .automation: return String(localized: "Automation")
        case .privacyAndData: return String(localized: "Privacy & Data")
        }
    }

    var tabs: [SettingsTab] {
        switch self {
        case .launcher:
            var tabs: [SettingsTab] = [.general, .widgets, .extensionStore]
            #if DEBUG
                tabs.append(.developerMode)
            #endif
            return tabs
        case .search: return [.applications, .fileSearch, .systemSettings, .quicklinks, .fallbacks]
        case .workspace: return [.windowManagement, .navigation, .calendar, .notes]
        case .textAndAI: return [.clipboard, .snippets, .emoji, .dictation, .ai, .quickActions]
        case .automation: return [.commands, .appleShortcuts, .systemActions]
        case .privacyAndData: return [.permissions, .iCloudSync, .backup, .about]
        }
    }
}

/// By slug, the spelling saved links use, so a renamed case still decodes.
extension SettingsTab: Codable {
    init(from decoder: any Decoder) throws {
        let slug = try decoder.singleValueContainer().decode(String.self)
        guard let tab = Self(slug: slug) else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Unknown tab \(slug)"))
        }
        self = tab
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(slug)
    }
}
