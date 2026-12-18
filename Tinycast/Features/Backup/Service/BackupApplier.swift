import Foundation

/// Staged bundle → live stores. Everything merges except Launcher Learning, which replaces.
@MainActor
enum BackupApplier {
    struct Summary: Sendable {
        var settings: SettingsBackup.ApplySummary?
        var clipboard = 0
        var snippets = 0
        var duplicateSnippets = 0
        var notes = 0
        var skippedShortcuts = RaycastImport.SkippedShortcuts()
        var missingImages = 0
        var duplicateQuicklinks = 0
        var learning = 0
        /// Reported rather than thrown: a failure here must not abort the categories after it.
        var problems: [String] = []
    }

    static func apply(
        _ categories: Set<BackupCategory>, from bundle: BackupBundle, to core: AppCore
    ) async -> Summary {
        var summary = Summary()
        var settings = SettingsBackup.ApplySummary()
        var appliedSlice = false
        for category in SettingsBackup.sliceCategories where categories.contains(category) {
            guard let slice = SettingsBackup.read(category, from: bundle) else { continue }
            slice.apply(to: core, into: &settings)
            appliedSlice = true
        }
        if appliedSlice { summary.settings = settings }
        if categories.contains(.clipboard) {
            summary.clipboard = await importClipboard(bundle, into: core.clipboardStore)
            if summary.clipboard > 0 { core.clipboardStore.load() }
        }
        if categories.contains(.snippets) {
            let incoming = await readSnippets(bundle)
            await importSnippets(incoming, to: core, into: &summary)
        }
        if categories.contains(.notes) {
            summary.notes = await applyNotes(bundle, to: core)
        }
        if categories.contains(.learning) {
            summary.learning = applyLearning(bundle, to: core)
        }
        return summary
    }

    // MARK: - Parts

    /// Off-main and streamed: a restored history runs to hundreds of thousands of clips.
    private nonisolated static func importClipboard(
        _ bundle: BackupBundle, into store: ClipboardStore
    ) async -> Int {
        ClipboardStore.importStoredItems(
            inDatabaseAt: store.dbURL, adoptingImagesInto: store.imagesDir,
            bundle.clipboardItems().lazy.compactMap { staged($0, in: bundle) })
    }

    /// The row still points into staging; the store adopts the blob once it accepts the clip.
    private nonisolated static func staged(
        _ item: BackupClipboardItem, in bundle: BackupBundle
    ) -> ClipboardItem? {
        switch item.kind {
        case .text:
            guard let text = item.text else { return nil }
            return ClipboardItem(
                id: UUID(), kind: .text, text: text, imagePath: nil, createdAt: item.createdAt,
                sourceBundleID: item.sourceBundleID, pinnedAt: item.pinnedAt)
        case .image:
            guard let name = item.imageName, let url = bundle.clipboardImageURL(named: name) else {
                return nil
            }
            return ClipboardItem(
                id: UUID(), kind: .image, text: nil, imagePath: url.path,
                createdAt: item.createdAt, sourceBundleID: item.sourceBundleID,
                pinnedAt: item.pinnedAt)
        case .file:
            // A path from another Mac names nothing here, so the row is dropped rather than dead.
            guard let path = item.text, FileManager.default.fileExists(atPath: path) else {
                return nil
            }
            return ClipboardItem(
                id: UUID(), kind: .file, text: path, imagePath: nil, createdAt: item.createdAt,
                sourceBundleID: item.sourceBundleID, pinnedAt: item.pinnedAt)
        }
    }

    static func importSnippets(
        _ incoming: [Snippet], to core: AppCore, into summary: inout Summary
    ) async {
        guard !incoming.isEmpty else { return }
        do {
            if core.settings.snippetsEnabled { await core.snippetsStore.start() }
            summary.snippets = try await core.snippetsStore.importSnippets(incoming).count
            summary.duplicateSnippets = incoming.count - summary.snippets
        } catch {
            summary.problems.append(
                String(localized: "Couldn't import snippets: \(error.localizedDescription)"))
        }
    }

    @concurrent
    private static func readSnippets(_ bundle: BackupBundle) async -> [Snippet] {
        bundle.documents(in: bundle.snippetsDirectory, extension: "md").compactMap { document in
            try? SnippetMarkdownSerializer.parse(
                content: document.contents,
                fileURL: bundle.snippetsDirectory.appendingPathComponent(document.name))
        }
    }

    private static func applyNotes(_ bundle: BackupBundle, to core: AppCore) async -> Int {
        let documents = bundle.documents(in: bundle.notesDirectory, extension: "md")
        guard !documents.isEmpty else { return 0 }
        return await core.notesStore.importNotes(
            documents.map {
                NotesRepository.Incoming(
                    title: ($0.name as NSString).deletingPathExtension, source: $0.contents)
            })
    }

    private static func applyLearning(_ bundle: BackupBundle, to core: AppCore) -> Int {
        var applied = 0
        if let visits = bundle.decodeLearning(.ranking, as: [String: LauncherVisit].self) {
            let current = LegacyExtensionMigration.keepingCurrent(visits)
            core.launcherRanking.replace(current)
            applied += current.count
        }
        if let records = bundle.decodeLearning(.emoji, as: [FrequentEmoji].self) {
            core.frequentEmoji.replace(records)
            applied += records.count
        }
        if let entries = bundle.decodeLearning(.calculator, as: [CalcHistoryEntry].self) {
            core.calcHistory.replace(entries)
            applied += entries.count
        }
        return applied
    }
}
