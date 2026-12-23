import Foundation

/// Stores → staged bundle: `plan` reads on the main actor, `write` does every byte of IO off it.
@MainActor
enum BackupComposer {
    /// Everything the writer needs, in `Sendable` form, so the heavy half can leave the actor.
    struct Plan: Sendable {
        struct File: Sendable {
            var data: Data
            var count: Int
        }

        var categories: Set<BackupCategory>
        var appVersion: String
        var files: [BackupCategory: File] = [:]
        var clipboardDatabase: URL?
        var snippetsDirectory: URL?
        var notesDirectory: URL?
        var defaultFolders: Set<BackupCategory> = []
        var learning: [BackupBundle.LearningPart: Data] = [:]
        var learningRecords = 0
    }

    struct Result: Sendable {
        var manifest: BackupManifest
        var unavailableClips: Int
    }

    enum ExportError: LocalizedError {
        case clipboardUnavailable

        var errorDescription: String? { String(localized: "Couldn't read Clipboard History.") }
    }

    static func plan(_ categories: Set<BackupCategory>, from core: AppCore) throws -> Plan {
        var plan = Plan(
            categories: categories,
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString")
                as? String ?? "unknown")
        let slices = SettingsBackup.sliceCategories.filter(categories.contains)
        if !slices.isEmpty {
            let backup = try SettingsBackup.gather(
                from: core, includingQuicklinks: categories.contains(.quicklinks))
            for category in slices {
                guard let slice = backup.slice(for: category) else { continue }
                let count = category == .configuration ? 1 : slice.contentCount
                plan.files[category] = Plan.File(data: try slice.encoded(), count: count)
            }
        }
        if categories.contains(.clipboard) { plan.clipboardDatabase = core.clipboardStore.dbURL }
        if categories.contains(.snippets) {
            plan.snippetsDirectory = core.snippetsStore.snippetsDirectory
            if core.settings.snippetsFolder == nil { plan.defaultFolders.insert(.snippets) }
        }
        if categories.contains(.notes) {
            plan.notesDirectory = core.notesStore.notesDirectory
            if core.settings.notesFolder == nil { plan.defaultFolders.insert(.notes) }
        }
        if categories.contains(.learning) {
            // From memory, not the files: the ranking store persists asynchronously.
            let encoder = BackupBundle.encoder
            plan.learning[.ranking] = try encoder.encode(core.launcherRanking.visits)
            plan.learning[.emoji] = try encoder.encode(core.frequentEmoji.records)
            plan.learning[.calculator] = try encoder.encode(core.calcHistory.entries)
            plan.learningRecords =
                core.launcherRanking.visits.count + core.frequentEmoji.records.count
                + core.calcHistory.entries.count
        }
        return plan
    }

    nonisolated static func write(_ plan: Plan, into bundle: BackupBundle) throws -> Result {
        try bundle.prepare(plan.categories)
        var counts: [String: Int] = [:]
        var unavailableClips = 0

        for (category, file) in plan.files {
            try bundle.write(file.data, to: bundle.location(of: category))
            counts[category.rawValue] = file.count
        }
        if let database = plan.clipboardDatabase {
            let outcome = try writeClipboard(from: database, into: bundle)
            counts[BackupCategory.clipboard.rawValue] = outcome.written
            unavailableClips = outcome.missing
        }
        if let directory = plan.snippetsDirectory {
            counts[BackupCategory.snippets.rawValue] = try copyDocuments(
                from: directory, to: bundle.snippetsDirectory,
                allowMissing: plan.defaultFolders.contains(.snippets))
        }
        if let directory = plan.notesDirectory {
            counts[BackupCategory.notes.rawValue] = try copyDocuments(
                from: directory, to: bundle.notesDirectory,
                allowMissing: plan.defaultFolders.contains(.notes))
        }
        if !plan.learning.isEmpty {
            for (part, data) in plan.learning { try bundle.write(data, to: bundle.learningURL(part)) }
            counts[BackupCategory.learning.rawValue] = plan.learningRecords
        }

        let manifest = BackupManifest(
            appVersion: plan.appVersion, createdAt: Date(), counts: counts)
        try bundle.writeManifest(manifest)
        return Result(manifest: manifest, unavailableClips: unavailableClips)
    }

    // MARK: - Parts

    private nonisolated static func writeClipboard(
        from database: URL, into bundle: BackupBundle
    )
        throws -> (written: Int, missing: Int)
    {
        let writer = try bundle.clipboardWriter()
        var written = 0
        var missing = 0
        var failure: Error?
        let complete = ClipboardStore.forEachStoredItem(inDatabaseAt: database) { item in
            guard failure == nil else { return }
            do {
                guard let portable = try portableItem(item, into: bundle) else {
                    missing += 1
                    return
                }
                try writer.write(portable)
                written += 1
            } catch {
                failure = error
            }
        }
        if let failure { throw failure }
        guard complete else { throw ExportError.clipboardUnavailable }
        return (written, missing)
    }

    /// A missing image or file reference skips the clip. Hardlink PNGs where possible.
    private nonisolated static func portableItem(
        _ item: ClipboardItem, into bundle: BackupBundle
    )
        throws -> BackupClipboardItem?
    {
        var imageName: String?
        if item.kind == .image {
            guard let path = item.imagePath,
                FileManager.default.fileExists(atPath: path)
            else { return nil }
            let source = URL(fileURLWithPath: path)
            // The stored blob's own name, so exporting twice names the same clip the same way.
            var name = source.lastPathComponent
            var destination = bundle.clipboardImagesDirectory.appendingPathComponent(name)
            if !BackupBundle.isSafeName(name)
                || FileManager.default.fileExists(atPath: destination.path)
            {
                name = UUID().uuidString + ".png"
                destination = bundle.clipboardImagesDirectory.appendingPathComponent(name)
            }
            if (try? FileManager.default.linkItem(at: source, to: destination)) == nil {
                try FileManager.default.copyItem(at: source, to: destination)
            }
            imageName = name
        }
        // A referenced file is exported as its path; a backup never carries bytes it never held.
        if item.kind == .file, item.filePath.map(FileManager.default.fileExists) != true {
            return nil
        }
        let kind: BackupClipboardItem.Kind
        switch item.kind {
        case .text: kind = .text
        case .image: kind = .image
        case .file: kind = .file
        }
        return BackupClipboardItem(
            kind: kind, text: item.text, imageName: imageName,
            createdAt: item.createdAt, sourceBundleID: item.sourceBundleID,
            pinnedAt: item.pinnedAt)
    }

    /// Markdown copied verbatim: both repositories read `.md` back, so a round trip loses nothing.
    private nonisolated static func copyDocuments(
        from source: URL, to destination: URL, allowMissing: Bool
    ) throws -> Int {
        let files = try BackupBundle.markdownFiles(in: source, allowMissing: allowMissing)
        for file in files {
            try FileManager.default.copyItem(at: file.url, to: destination.appending(path: file.name))
        }
        return files.count
    }
}
