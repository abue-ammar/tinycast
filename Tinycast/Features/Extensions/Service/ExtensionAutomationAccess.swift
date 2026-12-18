import AppKit
import CoreServices

@MainActor
enum ExtensionAutomationAccess {
    static func target(
        _ bundleID: String, requestPermission: Bool, hostBundleID: String? = Bundle.main.bundleIdentifier
    ) async throws -> ExtensionWire.AutomationTarget {
        try Task.checkCancellation()
        if let hostBundleID, bundleID.caseInsensitiveCompare(hostBundleID) == .orderedSame {
            throw ExtensionWire.HostCallError.applicationUnavailable
        }
        let workspace = NSWorkspace.shared
        let installed = workspace.urlForApplication(withBundleIdentifier: bundleID)?.resolvingSymlinksInPath()
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).filter {
            !$0.isTerminated && $0.bundleIdentifier == bundleID && $0.bundleURL != nil
        }
        let app: NSRunningApplication
        if let matching = running.first(where: { $0.bundleURL?.resolvingSymlinksInPath() == installed }) {
            app = matching
        } else if installed == nil, running.count == 1, let matching = running.first {
            app = matching
        } else if requestPermission, let installed {
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = false
            configuration.allowsRunningApplicationSubstitution = false
            configuration.promptsUserIfNeeded = false
            do {
                app = try await workspace.openApplication(at: installed, configuration: configuration)
            } catch {
                try Task.checkCancellation()
                throw ExtensionWire.HostCallError.applicationUnavailable
            }
        } else {
            throw ExtensionWire.HostCallError.applicationUnavailable
        }
        guard app.bundleIdentifier == bundleID, !app.isTerminated, let bundleURL = app.bundleURL,
            installed == nil || bundleURL.resolvingSymlinksInPath() == installed
        else { throw ExtensionWire.HostCallError.applicationUnavailable }

        try await checkPermission(to: app.processIdentifier, requestPermission: requestPermission)
        try Task.checkCancellation()
        guard !app.isTerminated else { throw ExtensionWire.HostCallError.applicationUnavailable }
        let version =
            Bundle(url: bundleURL)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return .init(
            bundleID: bundleID, processIdentifier: app.processIdentifier,
            version: version.flatMap { $0.utf8.count <= 128 ? $0 : nil })
    }

    @concurrent
    static func checkPermission(to pid: pid_t, requestPermission: Bool) async throws {
        try Task.checkCancellation()
        let address = NSAppleEventDescriptor(processIdentifier: pid)
        let status = AEDeterminePermissionToAutomateTarget(
            address.aeDesc, AEEventClass(typeWildCard), AEEventID(typeWildCard), requestPermission)
        try Task.checkCancellation()
        switch status {
        case noErr: return
        case OSStatus(errAEEventNotPermitted), OSStatus(errAEEventWouldRequireUserConsent):
            throw ExtensionWire.HostCallError.permissionOff
        case OSStatus(procNotFound), OSStatus(connectionInvalid):
            throw ExtensionWire.HostCallError.applicationUnavailable
        default:
            throw ExtensionWire.HostCallError.failure(message: "macOS couldn't check Automation access.")
        }
    }
}
