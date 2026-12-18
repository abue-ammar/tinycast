import AVFoundation
import AppKit
import EventKit
import IOKit.hidsystem
// `@preconcurrency` downgrades AX diagnostics: the option key is a constant C global.
@preconcurrency import ApplicationServices

struct PrivacySettings {
    static let current = Self(version: ProcessInfo.processInfo.operatingSystemVersion)
    private static let accessibility: LocalizedStringResource = "Accessibility"
    private static let deviceControl: LocalizedStringResource = "Device Control and Data Access"
    private static let protectionOverride: LocalizedStringResource = "System & App Protection Override"
    static let appControlNames = [accessibility, deviceControl, protectionOverride]

    let appControl: LocalizedStringResource
    let diskAccessURL: URL

    init(version: OperatingSystemVersion) {
        switch (version.majorVersion, version.minorVersion) {
        case (26, _):
            appControl = Self.accessibility
        case (27, 0...2):
            appControl = Self.deviceControl
        default:
            appControl = Self.protectionOverride
            diskAccessURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy")!
            return
        }
        diskAccessURL = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!
    }
}

enum Permissions {
    enum AppControlAccess {
        case notGranted, limited, unverified, granted

        init(trusted: Bool, allApps: () -> Bool?) {
            guard trusted else {
                self = .notGranted
                return
            }
            guard let allowed = allApps() else {
                self = .unverified
                return
            }
            self = allowed ? .granted : .limited
        }

        var title: LocalizedStringResource {
            switch self {
            case .notGranted: "Not granted"
            case .limited: "Selected apps"
            case .unverified: "Review access"
            case .granted: "Granted"
            }
        }
    }

    static let appControlName = PrivacySettings.current.appControl.resolved()

    static var appControlRequired: String {
        String(localized: "“\(appControlName)” required")
    }

    static var appControlInstructions: String {
        String(localized: "Allow Tinycast under “\(appControlName)” in System Settings.")
    }

    static func appControlAccess() -> AppControlAccess {
        AppControlAccess(trusted: isAccessibilityTrusted()) {
            guard #available(macOS 27.3, *) else { return true }
            // The 27.2 SDK on release runners predates the target options.
            #if compiler(>=6.4.4)
                return canControl(bundleID: kAXTrustedCheckTargetAllApplications as String)
            #else
                return nil
            #endif
        }
    }

    static func canControl(_ app: NSRunningApplication, prompt: Bool = false) -> Bool {
        guard !app.isTerminated else { return false }
        return canControl(bundleID: app.bundleIdentifier, prompt: prompt)
    }

    static func canControl(bundleID: String?, prompt: Bool = false) -> Bool {
        #if compiler(>=6.4.4)
            if #available(macOS 27.3, *) {
                let key = kAXTrustedCheckOptionTargetBundleIdentifier as String
                // A missing identifier cannot justify asking for control of every app.
                let target = bundleID ?? (kAXTrustedCheckTargetAllApplications as String)
                var options: [String: Any] = [key: target]
                if prompt, bundleID != nil {
                    options[kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String] = true
                }
                return AXIsProcessTrustedWithOptions(options as CFDictionary)
            }
        #endif
        return prompt ? ensureAccessibility() : isAccessibilityTrusted()
    }

    static func isAccessibilityTrusted() -> Bool {
        AXIsProcessTrusted()
    }

    @discardableResult
    static func ensureAccessibility() -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        return AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    @MainActor
    static func openAccessibilitySettings() {
        guard
            let url = URL(
                string:
                    "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        else { return }
        NSWorkspace.shared.open(url)
    }

    /// Implied by the Accessibility grant, unless Tinycast is switched off under Input Monitoring.
    static func hasInputMonitoring() -> Bool {
        IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
    }

    /// Full Disk Access has no prompt and no API; opening a file it guards is the only probe.
    static func hasFullDiskAccess() -> Bool {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let guarded = [
            home + "/Library/Application Support/com.apple.TCC/TCC.db",
            // macOS 27 has no per-user TCC.db, so only the system one can answer there.
            "/Library/Application Support/com.apple.TCC/TCC.db"
        ]
        return guarded.contains { path in
            let descriptor = open(path, O_RDONLY | O_CLOEXEC)
            guard descriptor >= 0 else { return false }
            close(descriptor)
            return true
        }
    }

    @MainActor
    static func openFullDiskAccessSettings() {
        NSWorkspace.shared.open(PrivacySettings.current.diskAccessURL)
    }

    static func calendarAccess() -> CalendarAccess {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: return .granted
        case .notDetermined: return .notDetermined
        // Write-only is the same as nothing here: Tinycast only ever reads.
        default: return .denied
        }
    }

    /// The store is built and dropped here: a grant is process-wide, so nothing travels.
    nonisolated static func requestCalendarAccess() async -> Bool {
        (try? await EKEventStore().requestFullAccessToEvents()) ?? false
    }

    static func cameraAccess() -> CameraAccess {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return .granted
        case .notDetermined: return .notDetermined
        default: return .denied
        }
    }

    /// The one camera prompt, raised from the gesture that asked for it.
    nonisolated static func requestCameraAccess() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .video)
    }

    static func microphoneAccess() -> AVAuthorizationStatus {
        AVCaptureDevice.authorizationStatus(for: .audio)
    }

    nonisolated static func requestMicrophoneAccess() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .audio)
    }

    @MainActor
    static func openMicrophoneSettings() {
        guard
            let url = URL(
                string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")
        else { return }
        NSWorkspace.shared.open(url)
    }

    @MainActor
    static func openCalendarSettings() {
        guard
            let url = URL(
                string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")
        else { return }
        NSWorkspace.shared.open(url)
    }
}
