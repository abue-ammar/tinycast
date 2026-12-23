import AppKit
import UniformTypeIdentifiers

extension UTType {
    /// Not per-channel: a UTI names an interchange format, so Dev must read stable's exports.
    static let tinycastBackup = UTType(exportedAs: "com.tinycast.backup")
}

@MainActor
enum BackupActions {
    // MARK: - Tinycast native (own file panels; dialogs come from `AppCore`)

    /// The shared save panel; an accessory app must activate first or it opens behind.
    static func chooseSaveLocation(named base: String, type: UTType = .json) -> URL? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [type]
        let ext = type.preferredFilenameExtension ?? "json"
        panel.nameFieldStringValue = "\(base)-\(dateStamp()).\(ext)"
        panel.canCreateDirectories = true
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }

    static func chooseJSONFile() -> URL? { chooseFile(ofType: .json) }

    static func chooseBackupFile() -> URL? { chooseFile(ofType: .tinycastBackup) }

    private static func chooseFile(ofType type: UTType) -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [type]
        panel.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }

    // MARK: - Tinycast backups

    /// Composes off-main, then seals — a clipboard history runs to gigabytes.
    static func exportBackup(
        core: AppCore, categories: Set<BackupCategory>, to destination: URL
    ) async throws -> BackupComposer.Result {
        let plan = try BackupComposer.plan(categories, from: core)
        return try await Task.detached(priority: .userInitiated) {
            let staging = try BackupStaging()
            defer { staging.discard() }
            let result = try BackupComposer.write(plan, into: staging.bundle)
            try BackupArchive.seal(directory: staging.root, into: destination)
            return result
        }.value
    }

    static func openBackup(at file: URL, id: UUID = UUID()) async throws -> (BackupStaging, BackupPreview) {
        try await Task.detached(priority: .userInitiated) {
            let staging = try BackupStaging()
            do {
                try BackupArchive.open(file: file, into: staging.root)
                let bundle = staging.bundle
                let manifest = try bundle.readManifest()
                let commands =
                    manifest.categories.contains(.customCommands)
                    ? SettingsBackup.read(.customCommands, from: bundle) : nil
                let preview = BackupPreview(
                    id: id, manifest: manifest, customCommands: commands?.customCommands?.count ?? 0,
                    globalShortcuts: commands?.hotkeys?.customCommands?.count ?? 0)
                return (staging, preview)
            } catch {
                staging.discard()
                throw error
            }
        }.value
    }

    static func runExportCommand(core: AppCore) async {
        guard let destination = chooseSaveLocation(named: "Tinycast", type: .tinycastBackup) else { return }
        do {
            let result = try await exportBackup(core: core, categories: BackupCategory.all, to: destination)
            await present(
                core: core, title: String(localized: "Backup Exported"), message: exportText(result),
                symbol: exportSymbol, tone: .success)
        } catch is CancellationError {
        } catch {
            await present(
                core: core, title: String(localized: "Export Failed"),
                message: error.localizedDescription, symbol: exportSymbol)
        }
    }

    static func runImportCommand(core: AppCore) async {
        guard let file = chooseBackupFile() else { return }
        do {
            let (staging, preview) = try await openBackup(at: file)
            defer { staging.discard() }
            guard
                await confirmExecutableImport(
                    core: core, commands: preview.customCommands, shortcuts: preview.globalShortcuts)
            else { return }
            let summary = await BackupApplier.apply(
                preview.manifest.categories, from: staging.bundle, to: core)
            let report = report(summary)
            let hasAppControl = Permissions.isAccessibilityTrusted()
            let needsSetup = report.setup.contains {
                $0.needsReview(
                    settings: core.settings, visibility: core.visibility, hasAppControl: hasAppControl,
                    fileIndex: core.fileIndexer.status, hyperKey: core.hyperKey.status,
                    modifierTapsNeedAccessibility: core.hotKeys.modifierTapMonitor.needsAccessibility)
            }
            if !needsSetup && report.skipped.isEmpty {
                await present(
                    core: core, title: String(localized: "Backup Imported"),
                    message: report.message, symbol: importSymbol, tone: .success)
            } else {
                core.settingsCoordinator.showSettings(
                    tab: .backup, revealing: .section(.backupReport), handoff: .backupReport(report))
            }
        } catch {
            await present(
                core: core, title: String(localized: "Import Failed"),
                message: error.localizedDescription, symbol: importSymbol)
        }
    }

    // MARK: - Raycast (the pane owns the passphrase field + inline status)

    static func importRaycast(
        core: AppCore, file: URL, passphrase: String, options: RaycastImportOptions = .all
    ) async throws -> BackupReport {
        // Off-main in an autoreleasepool, so the large JSON tree drains at once.
        let result = try await Task.detached(priority: .userInitiated) {
            try autoreleasepool {
                try RaycastImportReader.read(file: file, passphrase: passphrase).selecting(options)
            }
        }.value
        try Task.checkCancellation()
        var summary = BackupApplier.Summary()
        summary.skippedShortcuts = result.skipped
        summary.missingImages = result.missingImages
        await BackupApplier.importSnippets(result.snippets, to: core, into: &summary)
        try Task.checkCancellation()
        var settings = SettingsBackup.ApplySummary()
        if !result.quicklinks.isEmpty {
            if core.quicklinks.isAvailable {
                let links = core.quicklinkCoordinator.addImportedQuicklinks(result.quicklinks)
                settings.quicklinks = links.added.count
                summary.duplicateQuicklinks = links.skipped
                if settings.quicklinks > 0 { core.settings.quicklinksEnabled = true }
            }
            if settings.quicklinks + summary.duplicateQuicklinks < result.quicklinks.count,
                let problem = QuicklinkError.storageUnavailable.errorDescription
            {
                summary.problems.append(String(localized: "Couldn’t import quicklinks: \(problem)"))
            }
        }
        result.backup.apply(to: core, into: &settings)
        summary.settings = settings
        if !result.clipboard.isEmpty {
            let inserted = await core.clipboardStore.importEntries(result.clipboard)
            try Task.checkCancellation()
            summary.recordClipboardImport(inserted)
        }
        return report(summary, raycast: true)
    }

    /// Every Raycast channel (stable, beta, alpha, internal) shares this bundle-id prefix.
    static let raycastBundleIDPrefix = "com.raycast"

    static func isRaycastBundleID(_ id: String) -> Bool { id.hasPrefix(raycastBundleIDPrefix) }

    /// Quit any running Raycast so its hotkeys stop clashing; background helpers stay.
    static func quitRaycast() {
        for app in NSWorkspace.shared.runningApplications
        where app.bundleIdentifier.map(isRaycastBundleID) == true
            && app.activationPolicy != .prohibited
        {
            app.terminate()
        }
    }

    static func pickRaycastFile() -> URL? {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        NSApp.activate(ignoringOtherApps: true)
        return panel.runModal() == .OK ? panel.url : nil
    }

    /// Reads only the leading bytes, mapped, so a file is labelled before a passphrase is typed.
    static func isRaycastExport(_ file: URL) -> Bool {
        guard let raw = try? Data(contentsOf: file, options: .mappedIfSafe) else { return false }
        return RaycastDecoder.isExport(raw)
    }

    // MARK: - Helpers

    /// One sentence per category that actually moved, so an import is never silent.
    static func report(_ summary: BackupApplier.Summary, raycast: Bool = false) -> BackupReport {
        var parts: [String] = []
        if let settings = summary.settings, let applied = appliedText(settings) {
            parts.append(applied)
        }
        var imported: [String] = []
        if summary.clipboard > 0 { imported.append(String(localized: "\(summary.clipboard) clips")) }
        if summary.snippets > 0 { imported.append(String(localized: "\(summary.snippets) snippets")) }
        if summary.notes > 0 { imported.append(String(localized: "\(summary.notes) notes")) }
        if summary.learning > 0 {
            imported.append(String(localized: "\(summary.learning) learning records"))
        }
        if !imported.isEmpty {
            parts.append(String(localized: "Imported \(imported.formatted(.list(type: .and)))."))
        }
        if raycast && !parts.isEmpty {
            parts.append(String(localized: "Quit and reopen Tinycast to finish."))
        }

        let settings = summary.settings ?? SettingsBackup.ApplySummary()
        var setup = settings.setup
        if summary.snippets + summary.duplicateSnippets > 0 { setup.insert(.pane(.snippets)) }
        if summary.notes > 0 { setup.insert(.pane(.notes)) }
        if summary.clipboard > 0 { setup.insert(.pane(.clipboard)) }
        if settings.quicklinks + summary.duplicateQuicklinks > 0 { setup.insert(.pane(.quicklinks)) }
        if settings.customCommands > 0 { setup.insert(.customCommands) }
        if settings.windowLayouts + settings.windowRooms + settings.customWindowSizes > 0 {
            setup.insert(.pane(.windowManagement))
        }

        var skipped = summary.problems.map { BackupReport.Skipped(reason: $0) }
        let shortcuts = summary.skippedShortcuts
        if shortcuts.unsupportedHyperKey {
            setup.insert(.hyperKey)
            skipped.append(
                .init(
                    reason: String(localized: "Choose a supported Hyper Key in General."),
                    destination: .hyperKey))
        }
        if shortcuts.unsupportedWindows > 0 {
            skipped.append(
                .init(
                    reason: String(localized: "Unsupported shortcuts: \(shortcuts.unsupportedWindows)"),
                    destination: .pane(.windowManagement)))
        }
        if shortcuts.unsupported > 0 {
            skipped.append(
                .init(reason: String(localized: "Unsupported shortcuts: \(shortcuts.unsupported)")))
        }
        if shortcuts.unavailableApps > 0 {
            skipped.append(
                .init(
                    reason: String(
                        localized: "App shortcuts unavailable on this Mac: \(shortcuts.unavailableApps)")))
        }
        if settings.missingTargets > 0 {
            skipped.append(
                .init(
                    reason: String(localized: "Shortcuts with missing targets: \(settings.missingTargets)")))
        }
        skipped.append(contentsOf: settings.conflicts)
        let duplicates = summary.duplicateSnippets + summary.duplicateQuicklinks + shortcuts.duplicates
        if duplicates > 0 { skipped.append(.init(reason: String(localized: "Duplicates: \(duplicates)"))) }
        if summary.missingImages > 0 {
            skipped.append(
                .init(
                    reason: String(localized: "\(summary.missingImages) images were unavailable and skipped.")
                ))
        }
        return BackupReport(
            message: parts.isEmpty ? nothingImportedText : parts.joined(separator: " "),
            skipped: skipped, setup: setup)
    }

    static func exportText(_ result: BackupComposer.Result) -> String {
        let labels = BackupCategory.ordered(result.manifest.categories).map(\.descriptor.label)
        var text =
            labels.isEmpty
            ? String(localized: "Nothing was selected.")
            : String(localized: "Saved \(labels.formatted(.list(type: .and))).")
        if result.unavailableClips > 0 {
            let skipped = String(
                localized: "\(result.unavailableClips) clipboard items were unavailable and skipped.")
            text += " " + skipped
        }
        return text
    }

    static let nothingImportedText = String(localized: "Nothing to import from this file.")

    /// nil when no settings applied, so a caller can compose one combined sentence.
    static func appliedText(_ s: SettingsBackup.ApplySummary) -> String? {
        var parts: [String] = []
        if s.settingsFields > 0 { parts.append(String(localized: "\(s.settingsFields) settings")) }
        if s.hotkeys > 0 { parts.append(String(localized: "\(s.hotkeys) shortcuts")) }
        if s.favorites > 0 { parts.append(String(localized: "\(s.favorites) favorites")) }
        if s.hiddenItems > 0 { parts.append(String(localized: "\(s.hiddenItems) hidden items")) }
        if s.aliases > 0 { parts.append(String(localized: "\(s.aliases) aliases")) }
        if s.pinnedEmoji > 0 {
            parts.append(String(localized: "\(s.pinnedEmoji) pinned emoji and symbols"))
        }
        if s.customCommands > 0 {
            parts.append(String(localized: "\(s.customCommands) custom commands"))
        }
        if s.quicklinks > 0 { parts.append(String(localized: "\(s.quicklinks) quicklinks")) }
        if s.windowLayouts > 0 { parts.append(String(localized: "\(s.windowLayouts) window layouts")) }
        if s.windowRooms > 0 { parts.append(String(localized: "\(s.windowRooms) rooms")) }
        if s.customWindowSizes > 0 {
            parts.append(String(localized: "\(s.customWindowSizes) custom window sizes"))
        }
        guard !parts.isEmpty else { return nil }
        return String(localized: "Applied \(parts.formatted(.list(type: .and))).")
    }

    // MARK: - Settings file

    static var settingsFilePath: String {
        (AppPaths.settingsFile().path as NSString).abbreviatingWithTildeInPath
    }

    /// Turning the mirror on over a file that already exists asks which side wins; nil is Cancel.
    static func settingsFileChange(enabling enabled: Bool, core: AppCore) async -> SettingsFileChange? {
        guard enabled else { return .stop }
        guard FileManager.default.fileExists(atPath: AppPaths.settingsFile().path) else {
            return .start(importing: false)
        }
        let choice = await core.choose(
            title: String(localized: "Import the existing settings file?"),
            message: String(
                localized: """
                    \(settingsFilePath) already exists. Import applies its settings here; Replace \
                    overwrites it with the current ones.
                    """),
            symbol: importSymbol,
            options: [
                DialogAction(title: String(localized: "Import")),
                DialogAction(title: String(localized: "Replace"), role: .destructive),
                DialogAction(title: String(localized: "Cancel"), role: .cancel)
            ],
            defaultIndex: 0)
        switch choice {
        case 0: return .start(importing: true)
        case 1: return .start(importing: false)
        default: return nil
        }
    }

    static func revealSettingsFile() {
        AppLauncher.showInFinder(AppPaths.settingsFile())
    }

    static func confirmExecutableImport(
        core: AppCore, commands: Int, shortcuts: Int
    ) async
        -> Bool
    {
        guard commands > 0 || shortcuts > 0 else { return true }
        // Red glyph for a real warning, plain button: importing destroys nothing.
        return await core.confirm(
            title: String(localized: "Import executable commands?"),
            message: String(
                localized: """
                    This backup contains \(commands) custom commands and \(shortcuts) global shortcuts. \
                    Custom commands can run arbitrary shell code. Only import files you trust.
                    """),
            symbol: importSymbol, confirmTitle: String(localized: "Import"), confirmRole: .standard)
    }

    private static func dateStamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }

    /// Every import dialog carries the same glyph, so the flow reads as one thing.
    private static let importSymbol = "square.and.arrow.down"
    private static let exportSymbol = "square.and.arrow.up"

    private static func present(
        core: AppCore, title: String, message: String, symbol: String, tone: DialogTone = .danger
    ) async {
        await core.showNotice(title: title, message: message, symbol: symbol, tone: tone)
    }
}
