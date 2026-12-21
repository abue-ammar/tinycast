import Foundation
import Testing

@testable import Tinycast

extension BackupSuite {
    @Suite("Settings")
    struct SettingsBackupTests {
        @Test @MainActor func importReportCarriesOnlyAffectedFeaturesAcrossProcesses() throws {
            var summary = BackupApplier.Summary()
            let empty = BackupActions.report(summary)
            #expect(empty.setup.isEmpty && empty.skipped.isEmpty)
            summary.settings = SettingsBackup.ApplySummary(windowLayouts: 1, windowRooms: 2)
            summary.notes = 3
            summary.duplicateSnippets = 1
            summary.skippedShortcuts.unsupportedHyperKey = true
            summary.skippedShortcuts.unsupported = 2
            summary.skippedShortcuts.unsupportedWindows = 1
            let report = BackupActions.report(summary)
            #expect(report.setup == [.pane(.notes), .pane(.snippets), .pane(.windowManagement), .hyperKey])
            #expect(report.skipped.count == 4)
            #expect(report.skipped.compactMap(\.destination) == [.hyperKey, .pane(.windowManagement)])
            let data = try JSONEncoder().encode(SettingsHandoff.backupReport(report))
            let decoded = try JSONDecoder().decode(SettingsHandoff.self, from: data)
            guard case .backupReport(let received) = decoded else {
                Issue.record("Expected an import report")
                return
            }
            #expect(received == report)
        }

        @Test @MainActor func reviewSeparatesConsentPermissionsAndOptionalResults() throws {
            let preferences = try ScratchDefaults("import-review")
            let settings = AppSettings(defaults: preferences.defaults, domain: preferences.name)
            let visibility = VisibilityStore(defaults: preferences.defaults)
            func review(
                _ feature: SetupFeature, access: Bool = true,
                index: FileIndexer.Status = .building(items: 1), hyper: HyperKeyManager.Status = .active,
                modifierTapsNeedAccessibility: Bool = false
            ) -> Bool {
                feature.needsReview(
                    settings: settings, visibility: visibility, hasAppControl: access,
                    fileIndex: index, hyperKey: hyper,
                    modifierTapsNeedAccessibility: modifierTapsNeedAccessibility)
            }
            #expect(review(.pane(.snippets)))
            #expect(!settings.snippetsEnabled)
            settings.snippetsEnabled = true
            #expect(review(.pane(.snippets), access: false))
            #expect(!review(.pane(.snippets)))
            settings.fileSearchEnabled = true
            settings.fileSearchShowInLauncher = false
            #expect(review(.pane(.fileSearch)))
            settings.fileSearchShowInLauncher = true
            #expect(review(.pane(.fileSearch), index: .needsAccess))
            #expect(!review(.pane(.fileSearch)))
            settings.hyperKey = .capsLock
            #expect(review(.hyperKey, hyper: .needsAccessibility))
            #expect(!review(.hyperKey))
            #expect(review(.modifierShortcuts, modifierTapsNeedAccessibility: true))
            #expect(!review(.modifierShortcuts, access: false))
        }

        @Test func everyPreferenceIsClassifiedExactlyOnce() {
            let keys = Set(AppSettingsKey.allCases.map(\.rawValue))
            let mirrored = SettingsBackupCoverage.mirrored.values.map(\.rawValue)
            let excluded = Set(SettingsBackupCoverage.deliberatelyExcluded.keys)
            #expect(keys.subtracting(mirrored).subtracting(excluded).isEmpty)
            #expect(excluded.subtracting(keys).isEmpty)
            #expect(excluded.isDisjoint(with: mirrored))
            #expect(Dictionary(grouping: mirrored, by: { $0 }).filter { $0.value.count > 1 }.keys.isEmpty)
        }

        @Test(arguments: [
            ("fileSearchEnabled", AppSettingsKey.fileSearchEnabled),
            ("fileSearchScopes", .fileSearchScopes),
            ("fileSearchIgnorePatterns", .fileSearchIgnorePatterns),
            ("fileSearchRemovedDefaultPatterns", .fileSearchRemovedDefaultPatterns),
            ("notesEnabled", .notesEnabled),
            ("compactBarCommands", .compactBarCommands),
            ("showWidgetsInCompactMode", .showWidgetsInCompactMode),
            ("notesRendersMarkdown", .notesRendersMarkdown),
            ("notesShowsFormattingBar", .notesShowsFormattingBar),
            ("notesShowsInMenuBar", .notesShowsInMenuBar),
            ("clipboardEnabled", .clipboardEnabled),
            ("emojiEnabled", .emojiEnabled),
            ("emojiGridColumns", .emojiGridColumns)
        ])
        func backedUpFieldsReadTheMatchingPreference(_ field: String, _ key: AppSettingsKey) {
            #expect(SettingsBackupCoverage.mirrored[field] == key)
        }

        @Test(arguments: [
            AppSettingsKey.snippetsEnabled, .calendarEnabled, .autoJoinMeetings,
            .cameraPreview, .quickActionsEnabled, .allowedDeepLinks, .extensionsEnabled,
            .extensionDeveloperMode
        ])
        func capabilityGrantsStayOutOfBackups(_ key: AppSettingsKey) {
            #expect(SettingsBackupCoverage.deliberatelyExcluded[key.rawValue] != nil)
            #expect(!SettingsBackupCoverage.mirrored.values.contains(key))
        }

        @Test(arguments: SettingsBackupCoverage.deliberatelyExcluded.sorted { $0.key < $1.key })
        func eachExclusionExplainsItsReason(_ key: String, _ reason: String) {
            let trimmed = reason.trimmingCharacters(in: .whitespaces)
            #expect(trimmed.count > key.count)
            #expect(trimmed.contains(" "))
        }

        @Test func externalFieldsHaveNoPreferenceKeyOrMirror() {
            let external = Set(SettingsBackupCoverage.externallySourced.keys)
            #expect(external.isDisjoint(with: SettingsBackupCoverage.mirrored.keys))
            #expect(external.isDisjoint(with: AppSettingsKey.allCases.map(\.rawValue)))
        }
    }
}
