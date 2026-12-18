import AVFoundation
import Combine
import SwiftUI

struct PermissionsSettingsView: View {
    @Environment(AppCore.self) private var core
    @Environment(MainAppLink.self) private var mainApp
    @State private var appControl = Permissions.appControlAccess()
    @State private var fullDiskAccess = Permissions.hasFullDiskAccess()
    @State private var calendarAccess = Permissions.calendarAccess()
    @State private var microphoneAccess = Permissions.microphoneAccess()
    private let refreshTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    HStack(spacing: Theme.Spacing.lg) {
                        HStack(spacing: Theme.Spacing.xs) {
                            Image(
                                systemName: appControl == .granted
                                    ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                            )
                            .accessibilityHidden(true)
                            Text(appControl.title)
                        }
                        .foregroundStyle(appControl == .granted ? Color.green : .orange)
                        Button(appControl == .notGranted ? "Grant Access…" : "Open…") {
                            Permissions.openAccessibilitySettings()
                        }
                        .help("Opens Privacy & Security › \(Permissions.appControlName).")
                    }
                } label: {
                    HStack(spacing: Theme.Spacing.lg) {
                        SettingsSymbolTile(
                            symbol: "accessibility.fill", tint: SettingsTab.permissions.tint, scale: .feature)
                        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                            SettingsRowTitle(.permissionsAccessibility, PrivacySettings.current.appControl)
                            Group {
                                if appControl == .limited {
                                    Text("Tinycast can control only the apps you choose.")
                                } else {
                                    Text("Allows pasting and window management.")
                                }
                            }
                            .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                SettingsSectionHeader(.permissionsAccessibility)
            }

            Section {
                LabeledContent {
                    HStack(spacing: Theme.Spacing.lg) {
                        HStack(spacing: Theme.Spacing.xs) {
                            Image(systemName: fullDiskAccessStatus.symbol)
                                .accessibilityHidden(true)
                            Text(fullDiskAccessStatus.title)
                        }
                        .foregroundStyle(fullDiskAccessStatus.tint)
                        Button(fullDiskAccess ? "Open…" : "Open Privacy Settings…") {
                            Permissions.openFullDiskAccessSettings()
                        }
                        .help("Open Privacy & Security and select Full Disk Access.")
                    }
                } label: {
                    HStack(spacing: Theme.Spacing.lg) {
                        SettingsSymbolTile(symbol: "internaldrive.fill", tint: .gray, scale: .feature)
                        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                            SettingsRowTitle(.permissionsFullDiskAccess, "Full Disk Access")
                            Text("Allows File Search and finding protected app leftovers.")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                SettingsSectionHeader(.permissionsFullDiskAccess)
            } footer: {
                if #available(macOS 27.3, *) {
                    Text("Open Privacy & Security and select Full Disk Access.")
                }
            }

            Section {
                LabeledContent {
                    HStack(spacing: Theme.Spacing.lg) {
                        HStack(spacing: Theme.Spacing.xs) {
                            Image(systemName: calendarStatus.symbol)
                                .accessibilityHidden(true)
                            Text(calendarStatus.title)
                        }
                        .foregroundStyle(calendarStatus.tint)
                        Button(calendarNeedsPrompt ? "Grant Access…" : "Open…") {
                            // Settings lists no app TCC was never asked about, so asking is the way in.
                            if calendarNeedsPrompt {
                                Task {
                                    guard await core.calendarCoordinator.setCalendarEnabled(true) else {
                                        return
                                    }
                                    core.calendarStore.start()
                                    mainApp.send(.reloadCalendar)
                                }
                            } else {
                                Permissions.openCalendarSettings()
                            }
                        }
                        .help(
                            calendarNeedsPrompt
                                ? "Turns the calendar on, then asks macOS for access."
                                : "Opens Privacy & Security › Calendars.")
                    }
                } label: {
                    HStack(spacing: Theme.Spacing.lg) {
                        SettingsSymbolTile(
                            symbol: "calendar", tint: SettingsTab.calendar.tint, scale: .feature)
                        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                            SettingsRowTitle(.permissionsCalendars, "Calendars")
                            Text("Allows joining your next meeting.")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                SettingsSectionHeader(.permissionsCalendars)
            }

            Section {
                LabeledContent {
                    HStack(spacing: Theme.Spacing.lg) {
                        HStack(spacing: Theme.Spacing.xs) {
                            Image(systemName: microphoneStatus.symbol)
                                .accessibilityHidden(true)
                            Text(microphoneStatus.title)
                        }
                        .foregroundStyle(microphoneStatus.tint)
                        Button(microphoneAccess == .notDetermined ? "Grant Access…" : "Open…") {
                            if microphoneAccess == .notDetermined {
                                Task {
                                    _ = await Permissions.requestMicrophoneAccess()
                                    refresh()
                                }
                            } else {
                                Permissions.openMicrophoneSettings()
                            }
                        }
                        .help(
                            microphoneAccess == .notDetermined
                                ? "Asks macOS for microphone access."
                                : "Opens Privacy & Security › Microphone.")
                    }
                } label: {
                    HStack(spacing: Theme.Spacing.lg) {
                        SettingsSymbolTile(
                            symbol: "mic.fill", tint: SettingsTab.dictation.tint, scale: .feature)
                        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                            SettingsRowTitle(.permissionsMicrophone, "Microphone")
                            Text("Allows dictating text.")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                SettingsSectionHeader(.permissionsMicrophone)
            }
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.permissions)
        .onAppear(perform: refresh)
        .onReceive(refreshTimer) { _ in refresh() }
    }

    private var calendarNeedsPrompt: Bool { calendarAccess == .notDetermined }

    private var fullDiskAccessStatus: (title: String, symbol: String, tint: Color) {
        fullDiskAccess
            ? (String(localized: "Granted"), "checkmark.circle.fill", .green)
            : (String(localized: "Not granted"), "exclamationmark.triangle.fill", .orange)
    }

    private var calendarStatus: (title: String, symbol: String, tint: Color) {
        switch calendarAccess {
        case .granted: return (String(localized: "Granted"), "checkmark.circle.fill", .green)
        case .notDetermined:
            return (String(localized: "Not asked yet"), "questionmark.circle.fill", .secondary)
        case .denied: return (String(localized: "Not granted"), "exclamationmark.triangle.fill", .orange)
        }
    }

    private var microphoneStatus: (title: String, symbol: String, tint: Color) {
        switch microphoneAccess {
        case .authorized: return (String(localized: "Granted"), "checkmark.circle.fill", .green)
        case .notDetermined:
            return (String(localized: "Not asked yet"), "questionmark.circle.fill", .secondary)
        default: return (String(localized: "Not granted"), "exclamationmark.triangle.fill", .orange)
        }
    }

    private func refresh() {
        let access = Permissions.appControlAccess()
        if access != appControl { appControl = access }
        let diskAccess = Permissions.hasFullDiskAccess()
        if diskAccess != fullDiskAccess {
            fullDiskAccess = diskAccess
            mainApp.send(.refreshFileAccess)
        }
        let calendar = Permissions.calendarAccess()
        if calendar != calendarAccess { calendarAccess = calendar }
        let microphone = Permissions.microphoneAccess()
        if microphone != microphoneAccess { microphoneAccess = microphone }
    }
}
