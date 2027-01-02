import Foundation

/// An available update and the installed copy can have different compatibility.
struct ExtensionStoreListing {
    let entry: ExtensionIndexFile.Entry?
    let installed: ExtensionManifest?
    let isPinned: Bool
    let canRun: Bool
    let canUpdate: Bool
    let canInstall: Bool
    let needsAppUpdate: Bool
    private let status: ExtensionIndex.Status?
    private let installation: ExtensionInstallation?

    init(
        id: String, index: ExtensionIndex?, bundle: ExtensionBundle?, record: ExtensionRecord,
        installation: ExtensionInstallation?, ready: Bool = true
    ) {
        entry = index?.listing(for: id)
        installed = bundle?.manifest
        isPinned = record.isPinned
        self.installation = installation
        if let bundle, let api = bundle.manifest.api, bundle.origin == .store {
            let local = ExtensionIndex.Installed(
                id: id, version: bundle.manifest.version, api: api, isPinned: isPinned)
            status = index?.status(of: local)
        } else if bundle == nil, let entry {
            switch ExtensionIndex.compatibility(of: entry.api, with: .current) {
            case .needsNewerTinycast: status = .needsNewerTinycast
            case .needsNewerExtension: status = .needsNewerExtension
            case .supported: status = nil
            }
        } else {
            status = nil
        }
        canRun =
            ready && record.isEnabled && status != .revoked && installation != .removing
            && installed?.api.map(ExtensionAPIVersion.current.canRun) == true
        needsAppUpdate = status == .needsNewerTinycast
        switch status {
        case .update, .pinned: canUpdate = true
        default: canUpdate = false
        }
        let offered = bundle == nil ? entry.map { index?.canInstall($0) == true } == true : canUpdate
        switch installation {
        case .queued, .downloading, .verifying, .waitingForExit, .removing:
            canInstall = false
        case .installed where bundle == nil:
            canInstall = false
        default:
            canInstall = ready && offered
        }
    }

    var isInstalled: Bool { installed != nil }

    var downloadFraction: Double? {
        if case .downloading(let fraction) = installation { return fraction }
        return nil
    }

    var isQueued: Bool { installation == .queued }

    var canCancel: Bool {
        switch installation {
        case .queued, .downloading, .verifying, .waitingForExit: true
        default: false
        }
    }

    var actionTitle: String? {
        if canCancel { return String(localized: "Cancel") }
        guard canInstall else { return nil }
        if case .failed = installation { return String(localized: "Retry") }
        return canUpdate ? String(localized: "Update") : String(localized: "Install")
    }

    private var progress: String? {
        switch installation {
        case .queued: String(localized: "Queued")
        case .downloading: String(localized: "Downloading…")
        case .verifying: String(localized: "Verifying…")
        case .waitingForExit: String(localized: "Waiting for the command to finish…")
        case .removing: String(localized: "Uninstalling…")
        case .cancelled where canInstall: String(localized: "Cancelled")
        default: nil
        }
    }

    var badge: String? {
        if let downloadFraction { return downloadFraction.formatted(.percent.precision(.fractionLength(0))) }
        if let progress { return progress }
        if case .failed = installation, canInstall { return String(localized: "Retry") }
        switch status {
        case .revoked: return String(localized: "Revoked")
        case .needsNewerTinycast, .needsNewerExtension, .unlisted:
            return canRun ? String(localized: "Installed") : String(localized: "Unavailable")
        case .pinned: return String(localized: "Pinned")
        case .update: return String(localized: "Update")
        default: return isInstalled ? String(localized: "Installed") : nil
        }
    }

    var versionChange: String? {
        guard canUpdate, let installed, let entry else { return nil }
        return "\(installed.version) → \(entry.version)"
    }

    var installationMessage: String? {
        if let progress { return progress }
        if case .failed(let reason) = installation, canInstall {
            switch reason {
            case .download: return String(localized: "Check your connection and try downloading again.")
            case .invalidPackage, .invalidSignature:
                return String(localized: "Tinycast couldn’t verify this extension.")
            case .storage: return String(localized: "Tinycast couldn’t save this extension.")
            case .changed: return String(localized: "Review the updated listing before trying again.")
            }
        }
        return nil
    }

    var message: String? {
        if let installationMessage { return installationMessage }
        switch status {
        case .revoked: return String(localized: "This version has been revoked and can’t run.")
        case .unlisted: return String(localized: "Currently unavailable in the Store")
        case .needsNewerTinycast:
            return canRun
                ? String(localized: "The update needs a newer version of Tinycast.")
                : String(localized: "This extension needs a newer version of Tinycast.")
        case .needsNewerExtension:
            return String(localized: "No compatible update is available.")
        case .update, .pinned: return versionChange
        default: return nil
        }
    }
}
