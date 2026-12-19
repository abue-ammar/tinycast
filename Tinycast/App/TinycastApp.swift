import SwiftUI

#if !SWIFT_PACKAGE
    @main
#endif
@MainActor
enum TinycastLaunch {
    static func main() {
        if ProcessRole.current == .colorSampler { return ExtensionColorSampler.run() }
        // A test host starts no app, so no suite ever runs under its hotkeys, monitors or prefs.
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else {
            return NSApplication.shared.run()
        }
        LaunchedExecutable.pin()
        AppSettings.pinLanguage()
        if ProcessRole.current == .settings {
            SettingsApp.main()
        } else if let choice = LegacyExtensionChoice(
            defaults: .standard, support: AppPaths.applicationSupport(),
            channel: ReleaseChannel(bundleID: Bundle.main.bundleIdentifier))
        {
            LegacyExtensionChoiceSession.run(choice)
        } else {
            LegacyExtensionMigration.removePreferences(from: .standard)
            Task.detached(priority: .utility) {
                LegacyExtensionFiles.remove(
                    in: AppPaths.applicationSupport(), caches: AppPaths.caches(),
                    temporary: FileManager.default.temporaryDirectory)
            }
            TinycastApp.main()
        }
    }
}

struct TinycastApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    private let appName = Bundle.main.appDisplayName

    /// Two independent items: one preference each, no state either can read off the other.
    var body: some Scene {
        MenuBarExtra(isInserted: menuBarInsertion) {
            MenuBarMenu(appName: appName)
        } label: {
            MenuBarLabel(appName: appName)
        }
        .commands { menuBarCommands }

        MenuBarExtra(isInserted: calendarMenuBarInsertion) {
            CalendarMenuBarMenu()
        } label: {
            CalendarMenuBarLabel(appName: appName)
        }
    }

    /// Read in `body` for Observation; SwiftUI echoes the binding back, so only a change writes.
    private var menuBarInsertion: Binding<Bool> {
        let settings = AppCore.shared.settings
        let isInserted = settings.showInMenuBar
        return Binding(
            get: { isInserted },
            set: { inserted in
                guard inserted != settings.showInMenuBar else { return }
                settings.showInMenuBar = inserted
            })
    }

    /// Writes through `AppSettings`: dragging the item out must stop the clock and move the picker.
    private var calendarMenuBarInsertion: Binding<Bool> {
        let settings = AppCore.shared.settings
        let isInserted = settings.calendarMenuBarDisplay != .disabled && !isCalendarMenuBarHiddenWhenEmpty
        return Binding(
            get: { isInserted },
            set: { inserted in
                if inserted {
                    guard settings.calendarMenuBarDisplay == .disabled else { return }
                    settings.calendarMenuBarDisplay = .meetingIcon
                } else {
                    // SwiftUI echoes our own removal back; only a drag-out means "turn it off".
                    guard !isCalendarMenuBarHiddenWhenEmpty, settings.calendarMenuBarDisplay != .disabled
                    else { return }
                    settings.calendarMenuBarDisplay = .disabled
                }
            })
    }

    /// Read in `body`, so Observation re-runs the scene when the coordinator's flag flips.
    private var isCalendarMenuBarHiddenWhenEmpty: Bool {
        AppCore.shared.settings.calendarMenuBarHidesWhenEmpty
            && !AppCore.shared.calendarCoordinator.hasMenuBarEvent
    }

    /// Declared, not assigned to `NSApp.mainMenu`: SwiftUI rebuilds the menu on any scene change.
    @CommandsBuilder
    private var menuBarCommands: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About \(appName)") { AppCore.shared.settingsCoordinator.showAbout() }
            Button("Check for Updates…") { AppCore.shared.updateCoordinator.checkForUpdates() }
        }
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { AppCore.shared.launcherCoordinator.runCommand(.settings) }
                .keyboardShortcut(",")
        }
        CommandGroup(replacing: .appTermination) {
            Button("Close Window") { _ = AppCore.shared.aiChatCoordinator.closeWindowIfKey() }
                .keyboardShortcut("q")
        }
    }
}
