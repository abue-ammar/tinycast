import DictationCore
import FileIndexing
import SwiftUI

/// Delay before a closed palette pops to root; an unset key reads as `.immediately`.
enum PopToRootTimeout: Int, CaseIterable, Identifiable, Sendable {
    case immediately = 0
    case afterFive = 5
    case afterFifteen = 15
    case afterThirty = 30
    case afterSixty = 60
    case afterNinety = 90

    var id: Int { rawValue }

    var title: String {
        self == .immediately
            ? String(localized: "Immediately") : String(localized: "After \(rawValue) seconds")
    }

    var interval: TimeInterval { TimeInterval(rawValue) }
}

/// How early the join card appears, and how long past the start it stays. See UpcomingWindow.
enum JoinWindow: Int, CaseIterable, Identifiable, Sendable {
    case one = 1
    case two = 2
    case five = 5
    case ten = 10
    case fifteen = 15

    var id: Int { rawValue }

    var title: String { String(localized: "\(rawValue) minutes") }
}

/// How early the calendar item picks the next event up. Zero, which `integer(forKey:)` also
/// returns unset, keeps it for the rest of today.
enum MenuBarEvents: Int, CaseIterable, Identifiable, Sendable {
    case today = 0
    case two = 2
    case five = 5
    case ten = 10
    case thirty = 30

    var id: Int { rawValue }

    var title: String {
        self == .today ? String(localized: "Today") : String(localized: "\(rawValue) minutes before")
    }
}

/// The calendar's independent menu-bar presence. Zero matches an unset preference.
enum CalendarMenuBarDisplay: Int, CaseIterable, Identifiable, Sendable {
    case disabled = 0
    case meetingIcon = 1
    case meetingTitle = 2

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .disabled: String(localized: "Disabled")
        case .meetingIcon: String(localized: "Meeting Icon")
        case .meetingTitle: String(localized: "Meeting Title")
        }
    }
}

enum CalendarLauncherLimit: Int, CaseIterable, Identifiable, Sendable {
    case one = 1
    case three = 3
    case five = 5
    case all = 0

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .one, .three, .five: String(localized: "\(rawValue) next")
        case .all: String(localized: "All")
        }
    }

    var maximum: Int? { self == .all ? nil : rawValue }
}

/// Whether a started event remains in the menu bar long enough to show its time left.
enum HideCurrentEvent: Int, CaseIterable, Identifiable, Sendable {
    case dontHide = -1
    case automatically = 0
    case afterFive = 5
    case afterTen = 10
    case afterThirty = 30

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .dontHide: String(localized: "Keep visible — show time left")
        case .automatically: String(localized: "Automatically")
        default: String(localized: "After \(rawValue) minutes")
        }
    }

    var hidesAtStart: Bool { self == .automatically }
    var minutes: Int? { rawValue > 0 ? rawValue : nil }
}

@MainActor
@Observable
final class AppSettings {
    @ObservationIgnored private let defaults: UserDefaults
    private typealias Key = AppSettingsKey

    /// What `AppIndex` scans, in scan order; editing it re-indexes, being observed.
    var searchScopes: [String] {
        didSet { defaults.set(searchScopes, forKey: Key.searchScopes.rawValue) }
    }

    var launcherShowsSuggestions: Bool {
        didSet {
            defaults.set(launcherShowsSuggestions, forKey: Key.launcherShowsSuggestions.rawValue)
        }
    }

    /// How loose a fuzzy root-search hit may be and still show.
    var rootSearchSensitivity: SearchSensitivity {
        didSet {
            defaults.set(rootSearchSensitivity.rawValue, forKey: Key.rootSearchSensitivity.rawValue)
        }
    }

    var clipboardEnabled: Bool {
        didSet { defaults.set(clipboardEnabled, forKey: Key.clipboardEnabled.rawValue) }
    }

    var clipboardTextSearchEnabled: Bool {
        didSet { defaults.set(clipboardTextSearchEnabled, forKey: Key.clipboardTextSearchEnabled.rawValue) }
    }

    var clipboardRetention: ClipboardRetention {
        didSet {
            defaults.set(clipboardRetention.rawValue, forKey: Key.clipboardRetention.rawValue)
        }
    }

    /// Bundle IDs never recorded from; ordered, so the Settings list stays stable.
    var clipboardDisabledApps: [String] {
        didSet { defaults.set(clipboardDisabledApps, forKey: Key.clipboardDisabledApps.rawValue) }
    }

    /// What ↵ does on a clipboard entry; Paste takes the chord the chosen action leaves free.
    var clipboardDefaultAction: ClipboardDefaultAction {
        didSet {
            defaults.set(
                clipboardDefaultAction.rawValue, forKey: Key.clipboardDefaultAction.rawValue)
        }
    }

    var launchAtLogin: Bool {
        didSet { LaunchAtLogin.set(launchAtLogin) }
    }

    /// The launcher icon's visibility; dragging the icon out of the menu bar turns it off.
    var showInMenuBar: Bool {
        didSet { defaults.set(showInMenuBar, forKey: Key.showInMenuBar.rawValue) }
    }

    var automaticallyCheckForUpdates: Bool {
        didSet {
            defaults.set(
                automaticallyCheckForUpdates, forKey: Key.automaticallyCheckForUpdates.rawValue)
        }
    }

    /// The physical key remapped to the Hyper chord; `HyperKeyManager` reacts via its observer.
    var hyperKey: HyperKeyPhysicalKey {
        didSet { defaults.set(hyperKey.rawValue, forKey: Key.hyperKey.rawValue) }
    }

    var hyperKeyIncludesShift: Bool {
        didSet { defaults.set(hyperKeyIncludesShift, forKey: Key.hyperKeyIncludesShift.rawValue) }
    }

    var hyperKeyQuickPress: HyperKeyQuickPress {
        didSet {
            defaults.set(hyperKeyQuickPress.rawValue, forKey: Key.hyperKeyQuickPress.rawValue)
        }
    }

    var hyperKeySecureInputCompatibility: Bool {
        didSet {
            defaults.set(
                hyperKeySecureInputCompatibility,
                forKey: Key.hyperKeySecureInputCompatibility.rawValue)
        }
    }

    var emojiEnabled: Bool {
        didSet { defaults.set(emojiEnabled, forKey: Key.emojiEnabled.rawValue) }
    }

    /// Preferred skin tone applied to modifier-capable emoji at render and copy time.
    var emojiSkinTone: EmojiSkinTone {
        didSet { defaults.set(emojiSkinTone.rawValue, forKey: Key.emojiSkinTone.rawValue) }
    }

    /// Grid density used when the emoji picker opens; in-session zoom remains temporary.
    var emojiGridColumns: EmojiGridColumns {
        didSet { defaults.set(emojiGridColumns.rawValue, forKey: Key.emojiGridColumns.rawValue) }
    }

    /// How long a closed palette keeps its state before popping back to the root launcher.
    var popToRootTimeout: PopToRootTimeout {
        didSet { defaults.set(popToRootTimeout.rawValue, forKey: Key.popToRootTimeout.rawValue) }
    }

    var escapeKeyBehavior: EscapeKeyBehavior {
        didSet { defaults.set(escapeKeyBehavior.rawValue, forKey: Key.escapeKeyBehavior.rawValue) }
    }

    /// Follow macOS, or pin Tinycast to one appearance. Applied by `AppCore.applyAppearance()`.
    var appearance: AppAppearance {
        didSet { defaults.set(appearance.rawValue, forKey: Key.appearance.rawValue) }
    }

    /// The per-app key System Settings writes too, so the two never disagree.
    var language: AppLanguage {
        didSet { defaults.set([language.rawValue], forKey: Key.language.rawValue) }
    }

    /// Which separators the calculator reads and writes; `.system` follows Language & Region.
    var calcNumberStyle: CalcNumberStyle {
        didSet { defaults.set(calcNumberStyle.rawValue, forKey: Key.calcNumberStyle.rawValue) }
    }

    /// Scales the palette and its floating siblings only. Read through `InterfaceSize.metrics`.
    var interfaceSize: InterfaceSize {
        didSet {
            defaults.set(interfaceSize.rawValue, forKey: Key.interfaceSize.rawValue)
            let shift = Double(
                (oldValue.metrics.size.panelWidth - interfaceSize.metrics.size.panelWidth) / 2)
            if shift != 0 {
                palettePositions = palettePositions.mapValues { offset in
                    offset.count == 2 ? [offset[0] + shift, offset[1]] : offset
                }
            }
        }
    }

    /// Summon the launcher as a slim search bar that expands into the full list on typing.
    var compactMode: Bool {
        didSet { defaults.set(compactMode, forKey: Key.compactMode.rawValue) }
    }

    var widgetLayout: WidgetLayout {
        didSet { defaults.set(try? JSONEncoder().encode(widgetLayout), forKey: Key.widgetLayout.rawValue) }
    }

    var weatherPlace: WeatherPlace? {
        didSet {
            defaults.set(
                weatherPlace.flatMap { try? JSONEncoder().encode($0) }, forKey: Key.weatherPlace.rawValue)
        }
    }

    var widgetFlight: FlightNumber? {
        didSet { defaults.set(widgetFlight?.rawValue, forKey: Key.widgetFlight.rawValue) }
    }

    var compactBarCommands: [CommandID] {
        didSet { defaults.set(compactBarCommands.map(\.rawValue), forKey: Key.compactBarCommands.rawValue) }
    }

    /// Summon the palette on the display under the pointer instead of the one holding the menu bar.
    var openOnCursorScreen: Bool {
        didSet { defaults.set(openOnCursorScreen, forKey: Key.openOnCursorScreen.rawValue) }
    }

    var autoSwitchInputSourceID: String? {
        didSet {
            guard let autoSwitchInputSourceID else {
                defaults.removeObject(forKey: Key.autoSwitchInputSource.rawValue)
                return
            }
            defaults.set(autoSwitchInputSourceID, forKey: Key.autoSwitchInputSource.rawValue)
        }
    }

    /// Lets the panel be dragged by its top edge; off by default, so most launches never grab it.
    var paletteDraggable: Bool {
        didSet { defaults.set(paletteDraggable, forKey: Key.paletteDraggable.rawValue) }
    }

    /// Off, every surface changes at once; on, Reduce Motion still trims movement where it did.
    var animationsEnabled: Bool {
        didSet { defaults.set(animationsEnabled, forKey: Key.animationsEnabled.rawValue) }
    }

    var iconStyle: IconStyle {
        didSet { defaults.set(iconStyle.rawValue, forKey: Key.iconStyle.rawValue) }
    }

    /// Where a drag left the panel's top-left, per display and relative to it.
    var palettePositions: [String: [Double]] {
        didSet { defaults.set(palettePositions, forKey: Key.palettePosition.rawValue) }
    }

    var paletteExpandedCenterDisplays: Set<String> {
        didSet {
            defaults.set(
                Array(paletteExpandedCenterDisplays),
                forKey: Key.paletteExpandedCenterDisplays.rawValue)
        }
    }

    func palettePosition(on display: String) -> CGPoint? {
        palettePositions[display].flatMap { $0.count == 2 ? CGPoint(x: $0[0], y: $0[1]) : nil }
    }

    func setPalettePosition(_ offset: CGPoint?, on display: String, expandedCenter: Bool) {
        if offset != nil && expandedCenter {
            paletteExpandedCenterDisplays.insert(display)
        } else {
            paletteExpandedCenterDisplays.remove(display)
        }
        guard let offset else {
            palettePositions.removeValue(forKey: display)
            return
        }
        palettePositions[display] = [offset.x, offset.y]
    }

    // Feature switches, off out of the box, and off means fully off.
    var fileSearchEnabled: Bool {
        didSet { defaults.set(fileSearchEnabled, forKey: Key.fileSearchEnabled.rawValue) }
    }

    /// Tilde-abbreviated, so a backup taken on one machine still points somewhere on another.
    var fileSearchScopes: [String] {
        didSet { defaults.set(fileSearchScopes, forKey: Key.fileSearchScopes.rawValue) }
    }

    /// Only what the user added; the shipped rules are compiled into `FileSearchIgnoreList`.
    var fileSearchIgnorePatterns: [String] {
        didSet {
            defaults.set(fileSearchIgnorePatterns, forKey: Key.fileSearchIgnorePatterns.rawValue)
        }
    }

    var fileSearchRemovedDefaultPatterns: [String] {
        didSet {
            defaults.set(
                fileSearchRemovedDefaultPatterns,
                forKey: Key.fileSearchRemovedDefaultPatterns.rawValue)
        }
    }

    var fileSearchEffectiveIgnorePatterns: [String] {
        FileSearchIgnoreList.patterns(
            added: fileSearchIgnorePatterns, removedDefaults: fileSearchRemovedDefaultPatterns)
    }

    var fileSearchShowInLauncher: Bool {
        didSet {
            defaults.set(fileSearchShowInLauncher, forKey: Key.fileSearchShowInLauncher.rawValue)
        }
    }

    var fileSearchIncludesHiddenFiles: Bool {
        didSet {
            defaults.set(
                fileSearchIncludesHiddenFiles, forKey: Key.fileSearchIncludesHiddenFiles.rawValue)
        }
    }

    var notesEnabled: Bool {
        didSet { defaults.set(notesEnabled, forKey: Key.notesEnabled.rawValue) }
    }

    var dictationEnabled: Bool {
        didSet { defaults.set(dictationEnabled, forKey: Key.dictationEnabled.rawValue) }
    }

    var dictationMode: DictationMode {
        didSet { defaults.set(dictationMode.rawValue, forKey: Key.dictationMode.rawValue) }
    }

    var dictationModel: DictationModel {
        didSet { defaults.set(dictationModel.rawValue, forKey: Key.dictationModel.rawValue) }
    }

    /// Nil lets macOS follow the system input device as it changes.
    var dictationMicrophone: String? {
        didSet { defaults.set(dictationMicrophone, forKey: Key.dictationMicrophone.rawValue) }
    }

    var dictationDestination: DictationDestination {
        didSet { defaults.set(dictationDestination.rawValue, forKey: Key.dictationDestination.rawValue) }
    }

    var dictationAdaptsCapitalization: Bool {
        didSet {
            defaults.set(dictationAdaptsCapitalization, forKey: Key.dictationAdaptsCapitalization.rawValue)
        }
    }

    /// Off by default: chunked transcription costs extra inference while recording.
    var dictationLiveInsertion: Bool {
        didSet { defaults.set(dictationLiveInsertion, forKey: Key.dictationLiveInsertion.rawValue) }
    }

    var dictationPlaysSounds: Bool {
        didSet { defaults.set(dictationPlaysSounds, forKey: Key.dictationPlaysSounds.rawValue) }
    }

    var dictationIdleRelease: DictationIdleRelease {
        didSet { defaults.set(dictationIdleRelease.rawValue, forKey: Key.dictationIdleRelease.rawValue) }
    }

    var dictationLanguage: String? {
        didSet { defaults.set(dictationLanguage, forKey: Key.dictationLanguage.rawValue) }
    }

    var notesRendersMarkdown: Bool {
        didSet { defaults.set(notesRendersMarkdown, forKey: Key.notesRendersMarkdown.rawValue) }
    }

    var notesShowsFormattingBar: Bool {
        didSet { defaults.set(notesShowsFormattingBar, forKey: Key.notesShowsFormattingBar.rawValue) }
    }

    var notesShowsInMenuBar: Bool {
        didSet { defaults.set(notesShowsInMenuBar, forKey: Key.notesShowsInMenuBar.rawValue) }
    }

    /// The notes folder as the user wrote it, `~` allowed; nil keeps it in Application Support.
    var notesFolder: String? {
        didSet { defaults.set(notesFolder, forKey: Key.notesFolder.rawValue) }
    }

    /// Off by default: connecting a server is consent to run code Tinycast did not write.
    var mcpEnabled: Bool {
        didSet { defaults.set(mcpEnabled, forKey: Key.mcpEnabled.rawValue) }
    }
    var aiEnabled: Bool {
        didSet { defaults.set(aiEnabled, forKey: Key.aiEnabled.rawValue) }
    }

    var customCommandsEnabled: Bool {
        didSet { defaults.set(customCommandsEnabled, forKey: Key.customCommandsEnabled.rawValue) }
    }

    /// With the feature on, controls only whether its launcher section appears.
    var customCommandsShowInLauncher: Bool {
        didSet {
            defaults.set(
                customCommandsShowInLauncher, forKey: Key.customCommandsShowInLauncher.rawValue)
        }
    }

    /// Also keyword-expansion consent, so it confirms first and never rides a backup.
    var snippetsEnabled: Bool {
        didSet { defaults.set(snippetsEnabled, forKey: Key.snippetsEnabled.rawValue) }
    }

    /// Off out of the box: on means Tinycast may read a selection anywhere and type over it.
    var quickActionsEnabled: Bool {
        didSet { defaults.set(quickActionsEnabled, forKey: Key.quickActionsEnabled.rawValue) }
    }

    var snippetsShowInLauncher: Bool {
        didSet { defaults.set(snippetsShowInLauncher, forKey: Key.snippetsShowInLauncher.rawValue) }
    }

    /// The snippets folder as the user wrote it, `~` allowed; nil keeps it in Application Support.
    var snippetsFolder: String? {
        didSet { defaults.set(snippetsFolder, forKey: Key.snippetsFolder.rawValue) }
    }

    var snippetDefaultAction: SnippetDefaultAction {
        didSet { defaults.set(snippetDefaultAction.rawValue, forKey: Key.snippetDefaultAction.rawValue) }
    }

    var navigationEnabled: Bool {
        didSet { defaults.set(navigationEnabled, forKey: Key.navigationEnabled.rawValue) }
    }

    var menuSearchDisabledApps: [String] {
        didSet { defaults.set(menuSearchDisabledApps, forKey: Key.menuSearchDisabledApps.rawValue) }
    }

    /// Off: the Apple menu is the same on every app, so it would only pad every snapshot.
    var menuSearchShowsAppleMenu: Bool {
        didSet {
            defaults.set(menuSearchShowsAppleMenu, forKey: Key.menuSearchShowsAppleMenu.rawValue)
        }
    }

    /// Consent to run third-party JavaScript: it confirms, defaults off, rides no backup.
    var extensionsEnabled: Bool {
        didSet { defaults.set(extensionsEnabled, forKey: Key.extensionsEnabled.rawValue) }
    }

    var extensionsShowInLauncher: Bool {
        didSet {
            defaults.set(extensionsShowInLauncher, forKey: Key.extensionsShowInLauncher.rawValue)
        }
    }

    /// Only an install from GitHub needs one — the store serves extensions already built.
    var extensionPackageManager: ExtensionPackageManager {
        didSet {
            defaults.set(
                extensionPackageManager.rawValue, forKey: Key.extensionPackageManager.rawValue)
        }
    }

    /// For a toolchain Tinycast doesn't know — mise or Nix shims are the common case.
    var extensionCustomSearchPaths: [String] {
        didSet {
            defaults.set(
                extensionCustomSearchPaths, forKey: Key.extensionCustomSearchPaths.rawValue)
        }
    }

    /// Doubles as calendar-access consent, so only `CalendarCoordinator` may write it.
    var calendarEnabled: Bool {
        didSet { defaults.set(calendarEnabled, forKey: Key.calendarEnabled.rawValue) }
    }

    var calendarShowInLauncher: Bool {
        didSet {
            defaults.set(calendarShowInLauncher, forKey: Key.calendarShowInLauncher.rawValue)
        }
    }

    var calendarLauncherLimit: CalendarLauncherLimit {
        didSet {
            defaults.set(calendarLauncherLimit.rawValue, forKey: Key.calendarLauncherLimit.rawValue)
        }
    }

    /// Narrows the fetch itself rather than what is shown, so every surface reads the same days.
    var calendarSpan: MeetingSpan {
        didSet { defaults.set(calendarSpan.rawValue, forKey: Key.calendarSpan.rawValue) }
    }

    var joinWindowMinutes: JoinWindow {
        didSet { defaults.set(joinWindowMinutes.rawValue, forKey: Key.joinWindowMinutes.rawValue) }
    }

    /// Arms the app to open meeting links unattended, so only the Calendar pane's switch writes it.
    var autoJoinMeetings: Bool {
        didSet { defaults.set(autoJoinMeetings, forKey: Key.autoJoinMeetings.rawValue) }
    }

    var autoJoinConfirms: Bool {
        didSet { defaults.set(autoJoinConfirms, forKey: Key.autoJoinConfirms.rawValue) }
    }

    var autoJoinNamedProvidersOnly: Bool {
        didSet {
            defaults.set(
                autoJoinNamedProvidersOnly, forKey: Key.autoJoinNamedProvidersOnly.rawValue)
        }
    }

    /// Doubles as camera consent, so only the Calendar pane's switch writes it.
    var cameraPreview: Bool {
        didSet { defaults.set(cameraPreview, forKey: Key.cameraPreview.rawValue) }
    }

    /// Nil opens meeting links in the default browser.
    var meetingBrowserBundleID: String? {
        didSet {
            guard let meetingBrowserBundleID else {
                defaults.removeObject(forKey: Key.meetingBrowser.rawValue)
                return
            }
            defaults.set(meetingBrowserBundleID, forKey: Key.meetingBrowser.rawValue)
        }
    }

    var menuBarEvents: MenuBarEvents {
        didSet { defaults.set(menuBarEvents.rawValue, forKey: Key.menuBarEvents.rawValue) }
    }

    var calendarMenuBarDisplay: CalendarMenuBarDisplay {
        didSet {
            defaults.set(
                calendarMenuBarDisplay.rawValue, forKey: Key.calendarMenuBarDisplay.rawValue)
        }
    }

    var menuBarLinkedEventsOnly: Bool {
        didSet {
            defaults.set(
                menuBarLinkedEventsOnly, forKey: Key.menuBarLinkedEventsOnly.rawValue)
        }
    }

    var calendarMenuBarHidesWhenEmpty: Bool {
        didSet {
            defaults.set(
                calendarMenuBarHidesWhenEmpty, forKey: Key.calendarMenuBarHidesWhenEmpty.rawValue)
        }
    }

    var hideCurrentEvent: HideCurrentEvent {
        didSet { defaults.set(hideCurrentEvent.rawValue, forKey: Key.hideCurrentEvent.rawValue) }
    }

    /// Off means fully off: no launcher entries and no registered shortcut.
    var windowManagementEnabled: Bool {
        didSet {
            defaults.set(windowManagementEnabled, forKey: Key.windowManagementEnabled.rawValue)
        }
    }

    var windowManagementShowInLauncher: Bool {
        didSet {
            defaults.set(
                windowManagementShowInLauncher,
                forKey: Key.windowManagementShowInLauncher.rawValue)
        }
    }

    /// Points between tiled windows and the screen edge; `WindowPlacementEngine` caps it.
    var windowGap: Int {
        didSet { defaults.set(windowGap, forKey: Key.windowGap.rawValue) }
    }

    /// Its own flag: hiding 34 command rows must not also hide the layouts you wrote.
    var windowLayoutsShowInLauncher: Bool {
        didSet {
            defaults.set(
                windowLayoutsShowInLauncher, forKey: Key.windowLayoutsShowInLauncher.rawValue)
        }
    }

    var windowRoomsShowInLauncher: Bool {
        didSet {
            defaults.set(windowRoomsShowInLauncher, forKey: Key.windowRoomsShowInLauncher.rawValue)
        }
    }

    /// What re-triggering a half does: nothing, step its size, or walk it across the displays.
    var windowCycle: WindowCycle {
        didSet { defaults.set(windowCycle.rawValue, forKey: Key.windowCycle.rawValue) }
    }

    var windowWrapsDisplays: Bool {
        didSet { defaults.set(windowWrapsDisplays, forKey: Key.windowWrapsDisplays.rawValue) }
    }

    var windowKeepsProportions: Bool {
        didSet {
            defaults.set(windowKeepsProportions, forKey: Key.windowKeepsProportions.rawValue)
        }
    }

    /// Off means fully off: no launcher entries and no registered shortcut.
    var quicklinksEnabled: Bool {
        didSet { defaults.set(quicklinksEnabled, forKey: Key.quicklinksEnabled.rawValue) }
    }

    var quicklinksShowInLauncher: Bool {
        didSet {
            defaults.set(quicklinksShowInLauncher, forKey: Key.quicklinksShowInLauncher.rawValue)
        }
    }

    /// Off means the Shortcuts tool is never run, down to a bound shortcut running nothing.
    var appleShortcutsEnabled: Bool {
        didSet { defaults.set(appleShortcutsEnabled, forKey: Key.appleShortcutsEnabled.rawValue) }
    }

    /// Ask for a new window rather than a tab; off is the macOS default.
    var quicklinkOpensNewWindow: Bool {
        didSet {
            defaults.set(quicklinkOpensNewWindow, forKey: Key.quicklinkOpensNewWindow.rawValue)
        }
    }

    var quicklinkPassesSelectedText: Bool {
        didSet {
            defaults.set(
                quicklinkPassesSelectedText, forKey: Key.quicklinkPassesSelectedText.rawValue)
        }
    }

    var quicklinkConfirmsBeforeDelete: Bool {
        didSet {
            defaults.set(
                quicklinkConfirmsBeforeDelete, forKey: Key.quicklinkConfirmsBeforeDelete.rawValue)
        }
    }

    /// Whether the support window may reopen itself; off means never ask again.
    var supportRemindersEnabled: Bool {
        didSet { defaults.set(supportRemindersEnabled, forKey: Key.supportReminders.rawValue) }
    }

    /// Whether settings.json mirrors these settings; `AppCore` starts and stops the mirror.
    var settingsFileEnabled: Bool {
        didSet { defaults.set(settingsFileEnabled, forKey: Key.settingsFileEnabled.rawValue) }
    }

    /// Sends this Mac's data to iCloud, so only the iCloud Sync pane may turn it on.
    var iCloudSyncEnabled: Bool {
        didSet { defaults.set(iCloudSyncEnabled, forKey: Key.iCloudSyncEnabled.rawValue) }
    }

    /// The categories this Mac leaves out; stored as exclusions, so a new category starts synced.
    var iCloudSyncDisabledCategories: Set<SyncCategory> {
        didSet {
            defaults.set(
                iCloudSyncDisabledCategories.map(\.rawValue).sorted(),
                forKey: Key.iCloudSyncDisabledCategories.rawValue)
        }
    }

    var iCloudSyncOptedInCategories: Set<SyncCategory> {
        didSet {
            defaults.set(
                iCloudSyncOptedInCategories.map(\.rawValue).sorted(),
                forKey: Key.iCloudSyncOptedInCategories.rawValue)
        }
    }

    /// Rows a link from outside may run without asking; only `DeepLinkCoordinator` adds to it.
    var allowedDeepLinks: [String] {
        didSet { defaults.set(allowedDeepLinks, forKey: Key.allowedDeepLinks.rawValue) }
    }

    /// Adopts what another process stored, through each property, so its observers run here too.
    func reload() {
        let stored = AppSettings()
        for key in Key.allCases { adopt(key, from: stored) }
    }

    /// Not in defaults: the login item is the system's, so it is read back rather than told.
    func reloadLaunchAtLogin() {
        let enabled = LaunchAtLogin.isEnabled
        if launchAtLogin != enabled { launchAtLogin = enabled }
    }

    /// Exhaustive, so a new key can't build unadopted; key order moves size before position.
    private func adopt(_ key: Key, from stored: AppSettings) {
        switch key {
        case .clipboardEnabled: adopt(\.clipboardEnabled, from: stored)
        case .clipboardTextSearchEnabled: adopt(\.clipboardTextSearchEnabled, from: stored)
        case .clipboardRetention: adopt(\.clipboardRetention, from: stored)
        case .clipboardDefaultAction: adopt(\.clipboardDefaultAction, from: stored)
        case .clipboardDisabledApps: adopt(\.clipboardDisabledApps, from: stored)
        case .hyperKey: adopt(\.hyperKey, from: stored)
        case .hyperKeyIncludesShift: adopt(\.hyperKeyIncludesShift, from: stored)
        case .hyperKeyQuickPress: adopt(\.hyperKeyQuickPress, from: stored)
        case .hyperKeySecureInputCompatibility: adopt(\.hyperKeySecureInputCompatibility, from: stored)
        case .emojiEnabled: adopt(\.emojiEnabled, from: stored)
        case .emojiSkinTone: adopt(\.emojiSkinTone, from: stored)
        case .emojiGridColumns: adopt(\.emojiGridColumns, from: stored)
        case .showInMenuBar: adopt(\.showInMenuBar, from: stored)
        case .automaticallyCheckForUpdates: adopt(\.automaticallyCheckForUpdates, from: stored)
        case .popToRootTimeout: adopt(\.popToRootTimeout, from: stored)
        case .escapeKeyBehavior: adopt(\.escapeKeyBehavior, from: stored)
        case .appearance: adopt(\.appearance, from: stored)
        case .language: adopt(\.language, from: stored)
        case .calcNumberStyle: adopt(\.calcNumberStyle, from: stored)
        case .interfaceSize: adopt(\.interfaceSize, from: stored)
        case .compactMode: adopt(\.compactMode, from: stored)
        case .widgetLayout: adopt(\.widgetLayout, from: stored)
        case .weatherPlace: adopt(\.weatherPlace, from: stored)
        case .widgetFlight: adopt(\.widgetFlight, from: stored)
        case .compactBarCommands: adopt(\.compactBarCommands, from: stored)
        case .searchScopes: adopt(\.searchScopes, from: stored)
        case .launcherShowsSuggestions: adopt(\.launcherShowsSuggestions, from: stored)
        case .rootSearchSensitivity: adopt(\.rootSearchSensitivity, from: stored)
        case .openOnCursorScreen: adopt(\.openOnCursorScreen, from: stored)
        case .autoSwitchInputSource: adopt(\.autoSwitchInputSourceID, from: stored)
        case .paletteDraggable: adopt(\.paletteDraggable, from: stored)
        case .animationsEnabled: adopt(\.animationsEnabled, from: stored)
        case .iconStyle: adopt(\.iconStyle, from: stored)
        case .palettePosition: adopt(\.palettePositions, from: stored)
        case .paletteExpandedCenterDisplays: adopt(\.paletteExpandedCenterDisplays, from: stored)
        case .fileSearchEnabled: adopt(\.fileSearchEnabled, from: stored)
        case .fileSearchScopes: adopt(\.fileSearchScopes, from: stored)
        case .fileSearchIgnorePatterns: adopt(\.fileSearchIgnorePatterns, from: stored)
        case .fileSearchRemovedDefaultPatterns: adopt(\.fileSearchRemovedDefaultPatterns, from: stored)
        case .fileSearchShowInLauncher: adopt(\.fileSearchShowInLauncher, from: stored)
        case .fileSearchIncludesHiddenFiles: adopt(\.fileSearchIncludesHiddenFiles, from: stored)
        case .notesEnabled: adopt(\.notesEnabled, from: stored)
        case .notesRendersMarkdown: adopt(\.notesRendersMarkdown, from: stored)
        case .notesShowsFormattingBar: adopt(\.notesShowsFormattingBar, from: stored)
        case .notesShowsInMenuBar: adopt(\.notesShowsInMenuBar, from: stored)
        case .notesFolder: adopt(\.notesFolder, from: stored)
        case .customCommandsEnabled: adopt(\.customCommandsEnabled, from: stored)
        case .customCommandsShowInLauncher: adopt(\.customCommandsShowInLauncher, from: stored)
        case .snippetsEnabled: adopt(\.snippetsEnabled, from: stored)
        case .snippetsShowInLauncher: adopt(\.snippetsShowInLauncher, from: stored)
        case .snippetsFolder: adopt(\.snippetsFolder, from: stored)
        case .snippetDefaultAction: adopt(\.snippetDefaultAction, from: stored)
        case .navigationEnabled: adopt(\.navigationEnabled, from: stored)
        case .menuSearchDisabledApps: adopt(\.menuSearchDisabledApps, from: stored)
        case .menuSearchShowsAppleMenu: adopt(\.menuSearchShowsAppleMenu, from: stored)
        case .windowManagementEnabled: adopt(\.windowManagementEnabled, from: stored)
        case .windowManagementShowInLauncher: adopt(\.windowManagementShowInLauncher, from: stored)
        case .windowGap: adopt(\.windowGap, from: stored)
        case .windowCycle: adopt(\.windowCycle, from: stored)
        case .windowWrapsDisplays: adopt(\.windowWrapsDisplays, from: stored)
        case .windowKeepsProportions: adopt(\.windowKeepsProportions, from: stored)
        case .windowLayoutsShowInLauncher: adopt(\.windowLayoutsShowInLauncher, from: stored)
        case .windowRoomsShowInLauncher: adopt(\.windowRoomsShowInLauncher, from: stored)
        case .quicklinksEnabled: adopt(\.quicklinksEnabled, from: stored)
        case .quicklinksShowInLauncher: adopt(\.quicklinksShowInLauncher, from: stored)
        case .quicklinkOpensNewWindow: adopt(\.quicklinkOpensNewWindow, from: stored)
        case .quicklinkPassesSelectedText: adopt(\.quicklinkPassesSelectedText, from: stored)
        case .quicklinkConfirmsBeforeDelete: adopt(\.quicklinkConfirmsBeforeDelete, from: stored)
        case .appleShortcutsEnabled: adopt(\.appleShortcutsEnabled, from: stored)
        case .extensionsEnabled: adopt(\.extensionsEnabled, from: stored)
        case .extensionsShowInLauncher: adopt(\.extensionsShowInLauncher, from: stored)
        case .extensionPackageManager: adopt(\.extensionPackageManager, from: stored)
        case .extensionCustomSearchPaths: adopt(\.extensionCustomSearchPaths, from: stored)
        case .calendarEnabled: adopt(\.calendarEnabled, from: stored)
        case .calendarShowInLauncher: adopt(\.calendarShowInLauncher, from: stored)
        case .calendarLauncherLimit: adopt(\.calendarLauncherLimit, from: stored)
        case .calendarSpan: adopt(\.calendarSpan, from: stored)
        case .joinWindowMinutes: adopt(\.joinWindowMinutes, from: stored)
        case .autoJoinMeetings: adopt(\.autoJoinMeetings, from: stored)
        case .autoJoinConfirms: adopt(\.autoJoinConfirms, from: stored)
        case .autoJoinNamedProvidersOnly: adopt(\.autoJoinNamedProvidersOnly, from: stored)
        case .cameraPreview: adopt(\.cameraPreview, from: stored)
        case .meetingBrowser: adopt(\.meetingBrowserBundleID, from: stored)
        case .menuBarEvents: adopt(\.menuBarEvents, from: stored)
        case .calendarMenuBarDisplay: adopt(\.calendarMenuBarDisplay, from: stored)
        case .menuBarLinkedEventsOnly: adopt(\.menuBarLinkedEventsOnly, from: stored)
        case .calendarMenuBarHidesWhenEmpty: adopt(\.calendarMenuBarHidesWhenEmpty, from: stored)
        case .hideCurrentEvent: adopt(\.hideCurrentEvent, from: stored)
        case .aiEnabled: adopt(\.aiEnabled, from: stored)
        case .mcpEnabled: adopt(\.mcpEnabled, from: stored)
        case .quickActionsEnabled: adopt(\.quickActionsEnabled, from: stored)
        case .dictationEnabled: adopt(\.dictationEnabled, from: stored)
        case .dictationMode: adopt(\.dictationMode, from: stored)
        case .dictationModel: adopt(\.dictationModel, from: stored)
        case .dictationMicrophone: adopt(\.dictationMicrophone, from: stored)
        case .dictationDestination: adopt(\.dictationDestination, from: stored)
        case .dictationAdaptsCapitalization: adopt(\.dictationAdaptsCapitalization, from: stored)
        case .dictationLiveInsertion: adopt(\.dictationLiveInsertion, from: stored)
        case .dictationPlaysSounds: adopt(\.dictationPlaysSounds, from: stored)
        case .dictationIdleRelease: adopt(\.dictationIdleRelease, from: stored)
        case .dictationLanguage: adopt(\.dictationLanguage, from: stored)
        case .supportReminders: adopt(\.supportRemindersEnabled, from: stored)
        case .settingsFileEnabled: adopt(\.settingsFileEnabled, from: stored)
        case .iCloudSyncEnabled: adopt(\.iCloudSyncEnabled, from: stored)
        case .iCloudSyncDisabledCategories: adopt(\.iCloudSyncDisabledCategories, from: stored)
        case .iCloudSyncOptedInCategories: adopt(\.iCloudSyncOptedInCategories, from: stored)
        case .allowedDeepLinks: adopt(\.allowedDeepLinks, from: stored)
        // Read by the AI, Quick Actions and MCP stores, which reload themselves.
        case .aiInstalledProviders, .aiConnections, .aiDefaultModel, .aiWebSearch, .aiChoices,
            .aiExpandsReasoning, .aiUsageMenuBar, .aiUsageAlerts, .aiSystemPrompt,
            .aiSystemPromptEnabled, .aiRetention, .aiOpensTo, .aiNewChatAfter, .aiToolRounds,
            .aiShownModels, .aiDisabledRoutes, .aiInstalledOverrides,
            .mcpServers, .quickActionModel, .quickActionModelOverrides, .quickActionPreviews,
            .quickActionInstructions, .quickActionLanguage:
            break
        }
    }

    private func adopt<Value: Equatable>(
        _ property: ReferenceWritableKeyPath<AppSettings, Value>, from stored: AppSettings
    ) {
        let value = stored[keyPath: property]
        if self[keyPath: property] != value { self[keyPath: property] = value }
    }

    /// With no per-app list the bundle follows macOS's languages, so this runs before any lookup.
    static func pinLanguage() {
        let defaults = UserDefaults.standard
        let language = storedLanguage(in: defaults, domain: Bundle.main.bundleIdentifier)
        defaults.set([language.rawValue], forKey: Key.language.rawValue)
    }

    /// The app's own domain only: a plain read falls through to the global list.
    private static func storedLanguage(in defaults: UserDefaults, domain: String?) -> AppLanguage {
        AppLanguage(
            storedPreferences: domain.flatMap(defaults.persistentDomain(forName:))?[Key.language.rawValue]
                as? [String], systemPreferences: SystemLanguages.preferred)
    }

    init(defaults: UserDefaults = .standard, domain: String? = Bundle.main.bundleIdentifier) {
        self.defaults = defaults
        clipboardEnabled =
            defaults.object(forKey: Key.clipboardEnabled.rawValue) == nil
            || defaults.bool(forKey: Key.clipboardEnabled.rawValue)
        // `integer(forKey:)` returns 0 when unset, which no case matches.
        clipboardTextSearchEnabled = defaults.bool(forKey: Key.clipboardTextSearchEnabled.rawValue)
        clipboardRetention =
            ClipboardRetention(rawValue: defaults.integer(forKey: Key.clipboardRetention.rawValue))
            ?? .threeMonths
        // Password managers ship excluded, until the user first edits the list.
        clipboardDisabledApps =
            defaults.stringArray(forKey: Key.clipboardDisabledApps.rawValue)
            ?? ["com.apple.keychainaccess", "com.apple.Passwords"]
        clipboardDefaultAction =
            defaults.string(forKey: Key.clipboardDefaultAction.rawValue)
            .flatMap(ClipboardDefaultAction.init) ?? .paste
        launchAtLogin = LaunchAtLogin.isEnabled
        showInMenuBar =
            defaults.object(forKey: Key.showInMenuBar.rawValue) == nil
            || defaults.bool(forKey: Key.showInMenuBar.rawValue)
        automaticallyCheckForUpdates =
            defaults.object(forKey: Key.automaticallyCheckForUpdates.rawValue) == nil
            || defaults.bool(forKey: Key.automaticallyCheckForUpdates.rawValue)
        hyperKey =
            defaults.string(forKey: Key.hyperKey.rawValue).flatMap(HyperKeyPhysicalKey.init)
            ?? .none
        // Defaults to true, so absence must be distinguished from a stored `false`.
        hyperKeyIncludesShift =
            defaults.object(forKey: Key.hyperKeyIncludesShift.rawValue) == nil
            || defaults.bool(forKey: Key.hyperKeyIncludesShift.rawValue)
        hyperKeyQuickPress =
            defaults.string(forKey: Key.hyperKeyQuickPress.rawValue)
            .flatMap(HyperKeyQuickPress.init)
            ?? .none
        hyperKeySecureInputCompatibility = defaults.bool(
            forKey: Key.hyperKeySecureInputCompatibility.rawValue)
        emojiEnabled =
            defaults.object(forKey: Key.emojiEnabled.rawValue) == nil
            || defaults.bool(forKey: Key.emojiEnabled.rawValue)
        emojiSkinTone =
            defaults.string(forKey: Key.emojiSkinTone.rawValue).flatMap(EmojiSkinTone.init) ?? .none
        emojiGridColumns =
            EmojiGridColumns(rawValue: defaults.integer(forKey: Key.emojiGridColumns.rawValue))
            ?? .default
        popToRootTimeout =
            PopToRootTimeout(rawValue: defaults.integer(forKey: Key.popToRootTimeout.rawValue))
            ?? .immediately
        escapeKeyBehavior =
            defaults.string(forKey: Key.escapeKeyBehavior.rawValue).flatMap(EscapeKeyBehavior.init)
            ?? .navigateBackOrClose
        appearance =
            defaults.string(forKey: Key.appearance.rawValue).flatMap(AppAppearance.init) ?? .system
        language = Self.storedLanguage(in: defaults, domain: domain)
        calcNumberStyle =
            defaults.string(forKey: Key.calcNumberStyle.rawValue).flatMap(CalcNumberStyle.init)
            ?? .system
        interfaceSize =
            defaults.string(forKey: Key.interfaceSize.rawValue).flatMap(InterfaceSize.init)
            ?? .standard
        compactMode =
            defaults.object(forKey: Key.compactMode.rawValue) == nil
            || defaults.bool(forKey: Key.compactMode.rawValue)
        if let data = defaults.data(forKey: Key.widgetLayout.rawValue),
            let layout = try? JSONDecoder().decode(WidgetLayout.self, from: data), WidgetLayout.valid(layout)
        {
            widgetLayout = layout
        } else {
            widgetLayout = WidgetLayout()
        }
        weatherPlace = defaults.data(forKey: Key.weatherPlace.rawValue).flatMap {
            guard let place = try? JSONDecoder().decode(WeatherPlace.self, from: $0),
                place.isValid
            else { return nil }
            return place
        }
        widgetFlight = defaults.string(forKey: Key.widgetFlight.rawValue).flatMap(
            FlightNumber.init(rawValue:))
        compactBarCommands =
            defaults.stringArray(forKey: Key.compactBarCommands.rawValue)
            .flatMap(CommandID.compactBarCommands(from:)) ?? CommandID.defaultCompactBarCommands
        // Unset seeds the defaults; a stored empty array is a deliberately cleared list.
        searchScopes =
            defaults.stringArray(forKey: Key.searchScopes.rawValue) ?? SearchScopes.defaults
        launcherShowsSuggestions =
            defaults.object(forKey: Key.launcherShowsSuggestions.rawValue) == nil
            || defaults.bool(forKey: Key.launcherShowsSuggestions.rawValue)
        rootSearchSensitivity =
            defaults.string(forKey: Key.rootSearchSensitivity.rawValue)
            .flatMap(SearchSensitivity.init) ?? .default
        openOnCursorScreen =
            defaults.object(forKey: Key.openOnCursorScreen.rawValue) == nil
            || defaults.bool(forKey: Key.openOnCursorScreen.rawValue)
        autoSwitchInputSourceID = defaults.string(forKey: Key.autoSwitchInputSource.rawValue)
        paletteDraggable = defaults.bool(forKey: Key.paletteDraggable.rawValue)
        animationsEnabled =
            defaults.object(forKey: Key.animationsEnabled.rawValue) == nil
            || defaults.bool(forKey: Key.animationsEnabled.rawValue)
        iconStyle = defaults.string(forKey: Key.iconStyle.rawValue).flatMap(IconStyle.init) ?? .system
        palettePositions =
            defaults.dictionary(forKey: Key.palettePosition.rawValue)
            as? [String: [Double]] ?? [:]
        paletteExpandedCenterDisplays =
            Set(defaults.stringArray(forKey: Key.paletteExpandedCenterDisplays.rawValue) ?? [])
        fileSearchEnabled = defaults.bool(forKey: Key.fileSearchEnabled.rawValue)
        // Unset seeds home; a stored empty array is a cleared list that searches nothing.
        fileSearchScopes =
            defaults.stringArray(forKey: Key.fileSearchScopes.rawValue)
            ?? FileSearchScope.defaultScopes
        fileSearchIgnorePatterns =
            defaults.stringArray(forKey: Key.fileSearchIgnorePatterns.rawValue) ?? []
        fileSearchRemovedDefaultPatterns =
            defaults.stringArray(forKey: Key.fileSearchRemovedDefaultPatterns.rawValue) ?? []
        fileSearchShowInLauncher = defaults.bool(forKey: Key.fileSearchShowInLauncher.rawValue)
        fileSearchIncludesHiddenFiles = defaults.bool(
            forKey: Key.fileSearchIncludesHiddenFiles.rawValue)
        notesEnabled = defaults.bool(forKey: Key.notesEnabled.rawValue)
        dictationEnabled = defaults.bool(forKey: Key.dictationEnabled.rawValue)
        dictationMode =
            defaults.string(forKey: Key.dictationMode.rawValue)
            .flatMap(DictationMode.init) ?? .toggle
        dictationModel =
            defaults.string(forKey: Key.dictationModel.rawValue)
            .flatMap(DictationModel.init) ?? .redux
        dictationMicrophone = defaults.string(forKey: Key.dictationMicrophone.rawValue)
        dictationDestination =
            defaults.string(forKey: Key.dictationDestination.rawValue)
            .flatMap(DictationDestination.init) ?? .paste
        dictationAdaptsCapitalization =
            defaults.object(forKey: Key.dictationAdaptsCapitalization.rawValue) == nil
            || defaults.bool(forKey: Key.dictationAdaptsCapitalization.rawValue)
        dictationLiveInsertion = defaults.bool(forKey: Key.dictationLiveInsertion.rawValue)
        dictationPlaysSounds =
            defaults.object(forKey: Key.dictationPlaysSounds.rawValue) == nil
            || defaults.bool(forKey: Key.dictationPlaysSounds.rawValue)
        dictationIdleRelease =
            defaults.object(forKey: Key.dictationIdleRelease.rawValue)
            .flatMap { $0 as? Int }
            .flatMap(DictationIdleRelease.init(rawValue:)) ?? .oneMinute
        dictationLanguage =
            defaults.string(forKey: Key.dictationLanguage.rawValue)
            .flatMap(DictationLanguage.init(rawValue:))?.rawValue
        notesRendersMarkdown =
            defaults.object(forKey: Key.notesRendersMarkdown.rawValue) == nil
            || defaults.bool(forKey: Key.notesRendersMarkdown.rawValue)
        notesShowsFormattingBar =
            defaults.object(forKey: Key.notesShowsFormattingBar.rawValue) == nil
            || defaults.bool(forKey: Key.notesShowsFormattingBar.rawValue)
        notesShowsInMenuBar = defaults.bool(forKey: Key.notesShowsInMenuBar.rawValue)
        notesFolder = defaults.string(forKey: Key.notesFolder.rawValue)
        aiEnabled = defaults.bool(forKey: Key.aiEnabled.rawValue)
        mcpEnabled = defaults.bool(forKey: Key.mcpEnabled.rawValue)
        customCommandsEnabled = defaults.bool(forKey: Key.customCommandsEnabled.rawValue)
        // These default on, so absence must be distinguished from a stored `false`.
        customCommandsShowInLauncher =
            defaults.object(forKey: Key.customCommandsShowInLauncher.rawValue) == nil
            || defaults.bool(forKey: Key.customCommandsShowInLauncher.rawValue)
        snippetsEnabled = defaults.bool(forKey: Key.snippetsEnabled.rawValue)
        quickActionsEnabled = defaults.bool(forKey: Key.quickActionsEnabled.rawValue)
        snippetsShowInLauncher =
            defaults.object(forKey: Key.snippetsShowInLauncher.rawValue) == nil
            || defaults.bool(forKey: Key.snippetsShowInLauncher.rawValue)
        snippetsFolder = defaults.string(forKey: Key.snippetsFolder.rawValue)
        snippetDefaultAction =
            defaults.string(forKey: Key.snippetDefaultAction.rawValue)
            .flatMap(SnippetDefaultAction.init) ?? .paste
        // Opt-in, unlike its siblings: until it is asked for, nothing about extensions is loaded.
        extensionsEnabled = defaults.bool(forKey: Key.extensionsEnabled.rawValue)
        extensionsShowInLauncher =
            defaults.object(forKey: Key.extensionsShowInLauncher.rawValue) == nil
            || defaults.bool(forKey: Key.extensionsShowInLauncher.rawValue)
        extensionPackageManager =
            defaults.string(forKey: Key.extensionPackageManager.rawValue)
            .flatMap(ExtensionPackageManager.init(rawValue:)) ?? .automatic
        extensionCustomSearchPaths =
            defaults.stringArray(forKey: Key.extensionCustomSearchPaths.rawValue) ?? []
        // Opt-in, like extensions: until it is asked for, EventKit is never loaded.
        calendarEnabled = defaults.bool(forKey: Key.calendarEnabled.rawValue)
        calendarShowInLauncher =
            defaults.object(forKey: Key.calendarShowInLauncher.rawValue) == nil
            || defaults.bool(forKey: Key.calendarShowInLauncher.rawValue)
        calendarLauncherLimit =
            defaults.object(forKey: Key.calendarLauncherLimit.rawValue)
            .flatMap { $0 as? Int }
            .flatMap(CalendarLauncherLimit.init(rawValue:)) ?? .five
        // No case is zero, so an unset key falls through to the default.
        calendarSpan =
            MeetingSpan(rawValue: defaults.integer(forKey: Key.calendarSpan.rawValue))
            ?? .todayAndTomorrow
        joinWindowMinutes =
            JoinWindow(rawValue: defaults.integer(forKey: Key.joinWindowMinutes.rawValue)) ?? .five
        autoJoinMeetings = defaults.bool(forKey: Key.autoJoinMeetings.rawValue)
        autoJoinConfirms =
            defaults.object(forKey: Key.autoJoinConfirms.rawValue) == nil
            || defaults.bool(forKey: Key.autoJoinConfirms.rawValue)
        autoJoinNamedProvidersOnly = defaults.bool(forKey: Key.autoJoinNamedProvidersOnly.rawValue)
        cameraPreview = defaults.bool(forKey: Key.cameraPreview.rawValue)
        meetingBrowserBundleID = defaults.string(forKey: Key.meetingBrowser.rawValue)
        // Both default to their zero case, so an unset key needs no presence check.
        menuBarEvents =
            MenuBarEvents(rawValue: defaults.integer(forKey: Key.menuBarEvents.rawValue)) ?? .today
        calendarMenuBarDisplay =
            CalendarMenuBarDisplay(
                rawValue: defaults.integer(forKey: Key.calendarMenuBarDisplay.rawValue))
            ?? .disabled
        menuBarLinkedEventsOnly =
            defaults.object(forKey: Key.menuBarLinkedEventsOnly.rawValue) == nil
            || defaults.bool(forKey: Key.menuBarLinkedEventsOnly.rawValue)
        calendarMenuBarHidesWhenEmpty =
            defaults.bool(forKey: Key.calendarMenuBarHidesWhenEmpty.rawValue)
        hideCurrentEvent =
            defaults.object(forKey: Key.hideCurrentEvent.rawValue)
            .flatMap { $0 as? Int }
            .flatMap(HideCurrentEvent.init(rawValue:)) ?? .dontHide
        navigationEnabled = defaults.bool(forKey: Key.navigationEnabled.rawValue)
        menuSearchDisabledApps =
            defaults.stringArray(forKey: Key.menuSearchDisabledApps.rawValue) ?? []
        menuSearchShowsAppleMenu = defaults.bool(forKey: Key.menuSearchShowsAppleMenu.rawValue)
        windowManagementEnabled = defaults.bool(forKey: Key.windowManagementEnabled.rawValue)
        windowManagementShowInLauncher =
            defaults.object(forKey: Key.windowManagementShowInLauncher.rawValue) == nil
            || defaults.bool(forKey: Key.windowManagementShowInLauncher.rawValue)
        // Unset reads as 0, which is the intended default anyway — no gap.
        windowGap = defaults.integer(forKey: Key.windowGap.rawValue)
        windowCycle =
            defaults.string(forKey: Key.windowCycle.rawValue).flatMap(WindowCycle.init) ?? .off
        windowWrapsDisplays =
            defaults.object(forKey: Key.windowWrapsDisplays.rawValue) == nil
            || defaults.bool(forKey: Key.windowWrapsDisplays.rawValue)
        windowKeepsProportions =
            defaults.object(forKey: Key.windowKeepsProportions.rawValue) == nil
            || defaults.bool(forKey: Key.windowKeepsProportions.rawValue)
        windowLayoutsShowInLauncher =
            defaults.object(forKey: Key.windowLayoutsShowInLauncher.rawValue) == nil
            || defaults.bool(forKey: Key.windowLayoutsShowInLauncher.rawValue)
        windowRoomsShowInLauncher =
            defaults.object(forKey: Key.windowRoomsShowInLauncher.rawValue) == nil
            || defaults.bool(forKey: Key.windowRoomsShowInLauncher.rawValue)
        quicklinksEnabled = defaults.bool(forKey: Key.quicklinksEnabled.rawValue)
        quicklinksShowInLauncher =
            defaults.object(forKey: Key.quicklinksShowInLauncher.rawValue) == nil
            || defaults.bool(forKey: Key.quicklinksShowInLauncher.rawValue)
        appleShortcutsEnabled = defaults.bool(forKey: Key.appleShortcutsEnabled.rawValue)
        quicklinkOpensNewWindow = defaults.bool(forKey: Key.quicklinkOpensNewWindow.rawValue)
        quicklinkPassesSelectedText = defaults.bool(
            forKey: Key.quicklinkPassesSelectedText.rawValue)
        quicklinkConfirmsBeforeDelete =
            defaults.object(forKey: Key.quicklinkConfirmsBeforeDelete.rawValue) == nil
            || defaults.bool(forKey: Key.quicklinkConfirmsBeforeDelete.rawValue)
        supportRemindersEnabled =
            defaults.object(forKey: Key.supportReminders.rawValue) == nil
            || defaults.bool(forKey: Key.supportReminders.rawValue)
        settingsFileEnabled = defaults.bool(forKey: Key.settingsFileEnabled.rawValue)
        iCloudSyncEnabled = defaults.bool(forKey: Key.iCloudSyncEnabled.rawValue)
        iCloudSyncDisabledCategories = Set(
            (defaults.stringArray(forKey: Key.iCloudSyncDisabledCategories.rawValue) ?? [])
                .compactMap(SyncCategory.init(rawValue:)))
        iCloudSyncOptedInCategories = Set(
            (defaults.stringArray(forKey: Key.iCloudSyncOptedInCategories.rawValue) ?? [])
                .compactMap(SyncCategory.init(rawValue:)))
        allowedDeepLinks = defaults.stringArray(forKey: Key.allowedDeepLinks.rawValue) ?? []
    }
}
