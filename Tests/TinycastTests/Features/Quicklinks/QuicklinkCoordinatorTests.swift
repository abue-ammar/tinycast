import AppKit
import SwiftUI
import Testing

@testable import Tinycast

extension QuicklinksSuite {
    @MainActor
    @Suite("Coordinator", .timeLimit(.minutes(1)))
    struct QuicklinkCoordinatorTests {
        private static let selectionTemplate = "https://example.com/?q={selection}"
        private static let siteTemplate = #"https://example.com/?q={selection}&site={argument name="Site"}"#
        private static let queryTemplate = #"https://example.com/?q={argument name="Query"}"#
        private static let browser = "com.example.browser"
        private let scratch: ScratchDirectory

        init() throws {
            scratch = try ScratchDirectory("quicklink-coordinator")
        }

        private func makeScenario(template: String = selectionTemplate) throws -> Scenario {
            try Scenario(directory: scratch.url, template: template)
        }

        @Test func theCoordinatorLoadsOnlyItsScratchRanking() throws {
            let visit = LauncherVisit(anchor: .distantFuture, openedAt: .now, searchTerms: ["docs"])
            let ranking = ["fixture": visit]
            try JSONEncoder().encode(ranking).write(to: scratch.url.appending(path: "launcher-ranking.json"))
            let scenario = try makeScenario()
            #expect(scenario.ranking.visits == ranking)
        }

        @Test(arguments: ["selection", "selectedText"])
        func missingSelectionTriesCopyOnceAndReportsFailure(_ token: String) async throws {
            let scenario = try makeScenario(
                template: "https://de.wikipedia.org/w/index.php?search={\(token)}")

            await scenario.coordinator.openQuicklinkFromHotKey(id: scenario.quicklink.id)?.value

            #expect(scenario.interactions.launched.isEmpty)
            #expect(scenario.interactions.shownModes.isEmpty)
            #expect(scenario.interactions.messages == ["Couldn’t get the selected text"])
            #expect(scenario.interactions.copyWhileVisible == [false])
        }

        @Test func losingAccessDuringCopyExplainsThePermission() async throws {
            let scenario = try makeScenario()
            scenario.interactions.onCopySelection = { scenario.interactions.canControl = false }
            defer { scenario.interactions.onCopySelection = nil }

            await scenario.coordinator.openQuicklink(id: scenario.quicklink.id)?.value

            #expect(scenario.interactions.copyWhileVisible == [false])
            #expect(
                scenario.interactions.messages == [
                    "Allow Tinycast under “\(Permissions.appControlName)” in System Settings."
                ])
            #expect(scenario.interactions.launched.isEmpty)
        }

        @Test func readableSelectionOpensInTheSavedBrowserWithoutAnArgumentField() async throws {
            let scenario = try makeScenario()
            scenario.interactions.selection = "selected text"

            #expect(try scenario.headerAccessory() == nil)
            await scenario.coordinator.openQuicklink(id: scenario.quicklink.id)?.value

            #expect(
                scenario.interactions.launched == [
                    Launch(destination: "https://example.com/?q=selected%20text", bundleID: Self.browser)
                ])
            #expect(scenario.interactions.shownModes.isEmpty)
            #expect(scenario.interactions.copyWhileVisible.isEmpty)
        }

        @Test func openingFromThePaletteReadsThePreviousTarget() async throws {
            let scenario = try makeScenario()
            scenario.interactions.selection = "selected text"
            let previousEditor = SelectionEditor()
            scenario.interactions.previousTarget = .ownEditor(previousEditor)
            await scenario.coordinator.openQuicklink(id: scenario.quicklink.id)?.value
            scenario.palette.noteVisible(true)

            await scenario.coordinator.openQuicklink(id: scenario.quicklink.id)?.value

            let targets = scenario.interactions.capturedTargets
            #expect(targets.map { $0?.externalApp?.processIdentifier } == [getpid(), nil])
            #expect(
                targets.map { $0?.ownEditor.map(ObjectIdentifier.init) } == [
                    nil, ObjectIdentifier(previousEditor)
                ])
            #expect(
                scenario.interactions.launched == [
                    Launch(destination: "https://example.com/?q=selected%20text", bundleID: Self.browser),
                    Launch(destination: "https://example.com/?q=selected%20text", bundleID: Self.browser)
                ])
        }

        @Test func aRefusedSelectionCannotReachCopyOrAURL() async throws {
            let scenario = try makeScenario()
            scenario.interactions.refusal = .denied
            scenario.interactions.copiedSelection = "private"
            await scenario.coordinator.openQuicklink(id: scenario.quicklink.id)?.value
            #expect(scenario.interactions.copyWhileVisible.isEmpty)
            #expect(scenario.interactions.launched.isEmpty)
            #expect(scenario.interactions.messages == [Permissions.appControlInstructions])
        }

        @Test func aSecureFieldDoesNotAskForAppControl() async throws {
            let scenario = try makeScenario()
            scenario.interactions.refusal = .secure
            scenario.interactions.canControl = false

            await scenario.coordinator.openQuicklinkFromHotKey(id: scenario.quicklink.id)?.value

            #expect(scenario.interactions.messages == ["Couldn’t get the selected text"])
            #expect(scenario.interactions.copyWhileVisible.isEmpty)
            #expect(scenario.interactions.launched.isEmpty)
        }

        @Test func copyFallbackHidesThePaletteBeforeReadingSelection() async throws {
            let scenario = try makeScenario()
            scenario.interactions.copiedSelection = "Swift & macOS"
            scenario.palette.noteVisible(true)

            await scenario.coordinator.openQuicklink(id: scenario.quicklink.id)?.value

            #expect(
                scenario.interactions.launched == [
                    Launch(destination: "https://example.com/?q=Swift%20%26%20macOS", bundleID: Self.browser)
                ])
            #expect(scenario.interactions.copyWhileVisible == [false])
            #expect(!scenario.palette.isVisible)
        }

        @Test func cancellingAnOpenBeforeLaunchKeepsTheDestinationClosed() async throws {
            let scenario = try makeScenario(template: "https://example.com/")
            let opening = try #require(scenario.coordinator.openQuicklink(id: scenario.quicklink.id))

            opening.cancel()
            await opening.value

            #expect(scenario.interactions.launched.isEmpty)
        }

        @Test func cancellationDuringSelectionCopyStopsTheOpen() async throws {
            let scenario = try makeScenario()
            scenario.interactions.copiedSelection = "Swift"
            let opening = try #require(scenario.coordinator.openQuicklink(id: scenario.quicklink.id))
            scenario.interactions.onCopySelection = { opening.cancel() }
            defer { scenario.interactions.onCopySelection = nil }

            await opening.value

            #expect(scenario.interactions.copyWhileVisible == [false])
            #expect(scenario.interactions.launched.isEmpty)
            #expect(scenario.interactions.messages.isEmpty)
        }

        @Test func requiredArgumentsArePromptedForBeforeSelectionIsRequired() async throws {
            let scenario = try makeScenario(template: Self.siteTemplate)

            await scenario.coordinator.openQuicklink(id: scenario.quicklink.id)?.value

            let accessory = try #require(try scenario.headerAccessory())
            #expect(accessory.firstIncompleteField == "Site")
            #expect(scenario.interactions.messages.isEmpty)
            #expect(scenario.interactions.copyWhileVisible.isEmpty)

            await scenario.coordinator.openQuicklink(
                id: scenario.quicklink.id, values: ["Site": "swift.org"])?
                .value

            #expect(scenario.interactions.launched.isEmpty)
            #expect(scenario.interactions.messages == ["Couldn’t get the selected text"])

            scenario.interactions.selection = "Swift"
            await scenario.coordinator.openQuicklink(
                id: scenario.quicklink.id, values: ["Site": "swift.org"])?
                .value

            #expect(
                scenario.interactions.launched == [
                    Launch(destination: "https://example.com/?q=Swift&site=swift.org", bundleID: Self.browser)
                ])
        }

        @Test func defaultBrowserOverrideSurvivesTheArgumentPrompt() async throws {
            let scenario = try makeScenario(template: Self.siteTemplate)
            scenario.interactions.selection = "Swift"

            await scenario.coordinator.openQuicklink(id: scenario.quicklink.id, forcingDefaultApp: true)?
                .value
            #expect(scenario.interactions.shownModes == [.quicklinks])
            await scenario.coordinator.openQuicklink(
                id: scenario.quicklink.id, values: ["Site": "swift.org"])?
                .value

            #expect(
                scenario.interactions.launched == [
                    Launch(destination: "https://example.com/?q=Swift&site=swift.org", bundleID: nil)
                ])
        }

        @Test func passingSelectedTextAsAnArgumentRequiresAnEnabledShortcutAndNonblankSelection() async throws
        {
            let scenario = try makeScenario(template: Self.queryTemplate)
            let expectedLaunch = Launch(
                destination: "https://example.com/?q=Swift%20%26%20macOS", bundleID: Self.browser)
            scenario.interactions.selection = "  Swift & macOS\n"

            await scenario.coordinator.openQuicklinkFromHotKey(id: scenario.quicklink.id)?.value
            #expect(scenario.interactions.launched.isEmpty)
            #expect(scenario.interactions.shownModes == [.quicklinks])

            scenario.settings.quicklinkPassesSelectedText = true
            await scenario.coordinator.openQuicklink(id: scenario.quicklink.id)?.value
            #expect(scenario.interactions.launched.isEmpty)
            #expect(scenario.interactions.shownModes == [.quicklinks, .quicklinks])

            scenario.palette.noteVisible(false)
            await scenario.coordinator.openQuicklinkFromHotKey(id: scenario.quicklink.id)?.value
            #expect(scenario.interactions.launched == [expectedLaunch])

            scenario.interactions.selection = " \n"
            await scenario.coordinator.openQuicklinkFromHotKey(id: scenario.quicklink.id)?.value
            #expect(scenario.interactions.launched == [expectedLaunch])
            #expect(scenario.interactions.shownModes == [.quicklinks, .quicklinks, .quicklinks])
        }

        @Test func shortcutFillsOnlyTheFirstArgumentFromSelection() async throws {
            let scenario = try makeScenario(
                template: #"https://example.com/?a={argument name="A"}&b={argument name="B"}"#)
            scenario.settings.quicklinkPassesSelectedText = true
            scenario.interactions.selection = "Swift"

            await scenario.coordinator.openQuicklinkFromHotKey(id: scenario.quicklink.id)?.value

            let accessory = try #require(try scenario.headerAccessory())
            #expect(
                scenario.palette.commandArguments == [
                    PaletteState.argumentKey(scenario.quicklink.entryID, "A"): "Swift"
                ])
            #expect(accessory.firstIncompleteField == "B")
        }

        @Test func shortcutDoesNotFillAnArgumentWithOptions() async throws {
            let scenario = try makeScenario(
                template: #"https://example.com/?e={argument name="Engine" options="web, news"}&q={argument}"#
            )
            scenario.settings.quicklinkPassesSelectedText = true
            scenario.interactions.selection = "Swift"

            await scenario.coordinator.openQuicklinkFromHotKey(id: scenario.quicklink.id)?.value

            #expect(scenario.palette.commandArguments.isEmpty)
        }

        @Test func shortcutCanFillAnArgumentFromCopiedSelection() async throws {
            let scenario = try makeScenario(template: Self.queryTemplate)
            scenario.settings.quicklinkPassesSelectedText = true
            scenario.interactions.copiedSelection = "Swift"

            await scenario.coordinator.openQuicklinkFromHotKey(id: scenario.quicklink.id)?.value

            #expect(
                scenario.interactions.launched == [
                    Launch(destination: "https://example.com/?q=Swift", bundleID: Self.browser)
                ])
            #expect(scenario.interactions.copyWhileVisible == [false])
        }

        @Test func shortcutCopiesAtMostOnceWhenBothArgumentAndSelectionArePresent() async throws {
            let scenario = try makeScenario(
                template: #"https://example.com/?q={argument name="Query" default="swift"}&t={selection}"#)
            scenario.settings.quicklinkPassesSelectedText = true

            await scenario.coordinator.openQuicklinkFromHotKey(id: scenario.quicklink.id)?.value

            #expect(scenario.interactions.copyWhileVisible == [false])
            #expect(scenario.interactions.messages == ["Couldn’t get the selected text"])
            #expect(scenario.interactions.launched.isEmpty)
        }

        @Test func shortcutTogglesOnlyWhenItsOwnRowIsSelected() throws {
            let scenario = try makeScenario(template: "https://example.com/?q={argument}")
            let rows = scenario.store.enabled
            let otherRow = try #require(rows.firstIndex { $0.id != scenario.quicklink.id })
            let quicklinkRow = try #require(rows.firstIndex(of: scenario.quicklink))

            #expect(scenario.coordinator.openQuicklinkFromHotKey(id: scenario.quicklink.id) == nil)
            #expect(scenario.palette.isVisible)
            #expect(scenario.coordinator.openQuicklinkFromHotKey(id: scenario.quicklink.id) == nil)
            #expect(!scenario.palette.isVisible)
            #expect(scenario.interactions.shownModes == [.quicklinks])

            #expect(scenario.coordinator.openQuicklinkFromHotKey(id: scenario.quicklink.id) == nil)
            scenario.palette.selection = otherRow
            #expect(scenario.coordinator.openQuicklinkFromHotKey(id: scenario.quicklink.id) == nil)
            #expect(scenario.palette.isVisible)
            #expect(scenario.palette.selection == quicklinkRow)
            #expect(scenario.interactions.shownModes == [.quicklinks, .quicklinks, .quicklinks])

            scenario.palette.query = "wiki"
            scenario.palette.selection = 0
            #expect(scenario.coordinator.openQuicklinkFromHotKey(id: scenario.quicklink.id) == nil)
            #expect(!scenario.palette.isVisible)
        }

        @Test func plainLinkOpensWithoutCopyingSelectionAfterReenablingQuicklinks() async throws {
            let scenario = try makeScenario(template: "https://example.com/")
            scenario.settings.quicklinksEnabled = false

            await scenario.coordinator.openQuicklink(id: scenario.quicklink.id)?.value
            #expect(scenario.interactions.launched.isEmpty)
            #expect(scenario.interactions.shownModes.isEmpty)

            scenario.settings.quicklinksEnabled = true
            await scenario.coordinator.openQuicklink(id: scenario.quicklink.id)?.value

            #expect(
                scenario.interactions.launched == [
                    Launch(destination: scenario.quicklink.link, bundleID: Self.browser)
                ])
            #expect(scenario.interactions.copyWhileVisible.isEmpty)
        }

        @Test(arguments: ["tinycast", "tinycast-dev"])
        func ownSchemeLinkRoutesInternallyWithTrustedSource(_ scheme: String) async throws {
            let scenario = try makeScenario(
                template: "\(scheme)://command/search-files?fallbackText={argument}")
            let destination = "\(scheme)://command/search-files?fallbackText=~%2FDownloads"
            scenario.interactions.handledDeepLink = URL(string: destination)

            await scenario.coordinator.openQuicklink(
                id: scenario.quicklink.id, values: ["Argument": "~/Downloads"])?.value

            #expect(scenario.interactions.launched.isEmpty)
            #expect(scenario.interactions.deepLinks.map(\.url.absoluteString) == [destination])
            #expect(scenario.interactions.deepLinks.map(\.source) == [.tinycast])
        }

        @Test(arguments: [true, false])
        func copyUsesTheSavedTemplateAndReportsTheWriteResult(_ writeSucceeds: Bool) throws {
            let template = "https://example.com/?q={argument}&selection={selection}"
            let scenario = try makeScenario(template: template)
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            scenario.interactions.writeText = { writeSucceeds && Paster.copyPlainText($0, to: board) }
            scenario.palette.noteVisible(true)

            scenario.coordinator.copyQuicklink(id: scenario.quicklink.id)

            #expect(scenario.interactions.copyWrites == [template])
            #expect(board.string(forType: .string) == (writeSucceeds ? template : nil))
            #expect(!scenario.palette.isVisible)
            #expect(scenario.interactions.launched.isEmpty)
            #expect(scenario.interactions.messages == [writeSucceeds ? "Link copied" : "Couldn’t copy link"])
            #expect(scenario.interactions.messageTones == [writeSucceeds ? .success : .danger])
        }

        @Test(arguments: InterfaceSize.allCases, ["en", "fr", "pt-BR"])
        func changingTheDestinationPreviewKeepsTheNameFieldInPlace(
            _ size: InterfaceSize, _ language: String
        ) throws {
            let scenario = try makeScenario()
            scenario.coordinator.editQuicklink(nil)
            let editor = try #require(scenario.coordinator.editor)
            let mounted = scenario.mountEditor(editor, metrics: size.metrics, language: language)
            let link = try #require(mounted.views(ofType: FormTextArea.InputView.self).first)
            let name = try #require(mounted.views(ofType: FormTextInput.InputView.self).first)
            let initialY = name.convert(name.bounds, to: mounted.hosting).minY
            let initialHeight = link.bounds.height

            for value in ["t", "tinycast:/", "example.com", "example.com/{argument}", ""] {
                editor.link = value
                mounted.render()
                #expect(link.string == value)
                let nameY = name.convert(name.bounds, to: mounted.hosting).minY
                #expect(nameY == initialY, "After entering '\(value)'")
            }

            editor.link = "https://example.com/" + String(repeating: "path/", count: 60)
            mounted.render()
            #expect(link.bounds.height > initialHeight)
        }

        @Test func replacingANamedArgumentKeepsTheCaretInsideTheQuotes() throws {
            let scenario = try makeScenario()
            scenario.coordinator.editQuicklink(nil)
            let editor = try #require(scenario.coordinator.editor)
            editor.link = "https://example.com/pages/?q="
            let mounted = scenario.mountEditor(editor)
            editor.insert(#"{argument name="Query"}"#)
            mounted.render()
            let field = try #require(mounted.views(ofType: FormTextArea.InputView.self).first)
            let query = try #require(field.string.range(of: "Query"))
            let selection = NSRange(query, in: field.string)
            field.setSelectedRange(selection)

            field.enabledTextCheckingTypes &= NSTextCheckingResult.CheckingType.quote.rawValue
            field.insertText("pag", replacementRange: field.selectedRange())
            field.checkTextInDocument(nil)
            #expect(
                field.selectedRange() == NSRange(location: selection.location + "pag".utf16.count, length: 0))
            field.insertText("e name", replacementRange: field.selectedRange())

            #expect(editor.link == #"https://example.com/pages/?q={argument name="page name"}"#)
        }

        @Test(arguments: [false, true])
        func savingUsesTheCurrentEnabledStateAndReturnsToTheCallingSurface(_ fromPalette: Bool) throws {
            let scenario = try makeScenario()
            if fromPalette {
                scenario.palette.query = "wiki"
                scenario.palette.selection = 1
                scenario.palette.noteVisible(true)
            }

            scenario.coordinator.editQuicklink(scenario.quicklink)
            let editor = try #require(scenario.coordinator.editor)
            #expect(scenario.palette.isVisible)
            #expect(scenario.palette.mode == .quicklinkEditor)
            #expect(editor.original == scenario.quicklink)
            editor.name = "Updated name"
            scenario.coordinator.setQuicklinkEnabled(false, id: scenario.quicklink.id)
            scenario.coordinator.saveQuicklink()

            let saved = try #require(scenario.store.quicklink(id: scenario.quicklink.id))
            #expect(saved.name == "Updated name")
            #expect(!saved.isEnabled)
            #expect(scenario.coordinator.editor == nil)
            #expect(scenario.palette.isVisible == fromPalette)
            #expect(scenario.palette.mode == .launcher)
            #expect(scenario.palette.query == (fromPalette ? "wiki" : ""))
            #expect(scenario.palette.selection == (fromPalette ? 1 : 0))
        }

        @Test func disabledFeatureBlocksOpeningAnEditorAndSavingAnExistingDraft() throws {
            let scenario = try makeScenario()
            scenario.settings.quicklinksEnabled = false

            scenario.coordinator.editQuicklink(nil)
            #expect(scenario.coordinator.editor == nil)

            scenario.settings.quicklinksEnabled = true
            scenario.coordinator.editQuicklink(nil)
            let editor = try #require(scenario.coordinator.editor)
            editor.name = "New link"
            editor.link = "https://example.com/new"
            scenario.settings.quicklinksEnabled = false
            scenario.coordinator.saveQuicklink()
            #expect(scenario.store.quicklinks.count == 2)

            scenario.settings.quicklinksEnabled = true
            scenario.coordinator.saveQuicklink()
            #expect(scenario.store.quicklinks.count == 3)
        }

        @Test(arguments: [false, true])
        func savingConfirmsCreationAndEditingButLeavesADeletedItemsDraftWithAnError(_ enabled: Bool) throws {
            let scenario = try makeScenario()
            scenario.coordinator.editQuicklink(nil)
            let creation = try #require(scenario.coordinator.editor)
            creation.name = "New link"
            creation.link = "https://example.com/new"
            scenario.coordinator.saveQuicklink()
            #expect(scenario.interactions.messages == ["Quicklink created"])

            scenario.coordinator.editQuicklink(scenario.quicklink)
            let edit = try #require(scenario.coordinator.editor)
            edit.name = "Updated name"
            scenario.coordinator.saveQuicklink()
            #expect(scenario.interactions.messages == ["Quicklink created", "Quicklink saved"])

            scenario.coordinator.setQuicklinkEnabled(enabled, id: scenario.quicklink.id)
            let saved = try #require(scenario.store.quicklink(id: scenario.quicklink.id))
            #expect(saved.isEnabled == enabled)
            scenario.coordinator.editQuicklink(scenario.quicklink)
            try scenario.store.remove(id: scenario.quicklink.id)
            scenario.coordinator.saveQuicklink()

            let draft = try #require(scenario.coordinator.editor)
            #expect(draft.original == scenario.quicklink)
            #expect(draft.errorMessage != nil)
            #expect(scenario.store.quicklink(id: scenario.quicklink.id) == nil)
            #expect(scenario.interactions.messages == ["Quicklink created", "Quicklink saved"])
        }

        @Test(arguments: [false, true])
        func settingsDeletionAlwaysConfirmsWhileLauncherUsesThePreference(
            _ confirmInLauncher: Bool
        ) async throws {
            let scenario = try makeScenario()
            scenario.settings.quicklinkConfirmsBeforeDelete = confirmInLauncher

            await scenario.coordinator.deleteQuicklink(id: scenario.quicklink.id, alwaysConfirm: true)
            #expect(scenario.interactions.confirmations == 1)
            #expect(scenario.store.quicklink(id: scenario.quicklink.id) != nil)

            await scenario.coordinator.deleteQuicklink(id: scenario.quicklink.id)

            #expect(scenario.interactions.confirmations == (confirmInLauncher ? 2 : 1))
            #expect((scenario.store.quicklink(id: scenario.quicklink.id) != nil) == confirmInLauncher)
        }

        @Test func confirmedSettingsDeletionAsksMainAppWithoutDeletingLocally() async throws {
            let scenario = try makeScenario()
            scenario.interactions.confirms = true
            scenario.interactions.canForwardDeletion = true

            await scenario.coordinator.deleteQuicklink(id: scenario.quicklink.id, alwaysConfirm: true)

            let forwardedDeletions = scenario.interactions.sentActions.map { action -> UUID? in
                guard case .deleteQuicklink(let id) = action else { return nil }
                return id
            }
            #expect(forwardedDeletions == [scenario.quicklink.id])
            #expect(scenario.store.quicklink(id: scenario.quicklink.id) != nil)
        }

        @Test func revealingAFolderSendsItsURLToFinderAndDismissesThePalette() throws {
            let scenario = try makeScenario(template: "/Applications")
            scenario.palette.noteVisible(true)

            #expect(scenario.coordinator.showQuicklinkInFinder(scenario.quicklink))

            #expect(scenario.interactions.revealed == [URL(fileURLWithPath: "/Applications")])
            #expect(!scenario.palette.isVisible)
        }

        @Test(arguments: ["https://example.com/", "~/Notes/{date}.md"])
        func nonliteralPathsLeaveThePaletteOpen(_ destination: String) throws {
            let scenario = try makeScenario(template: destination)
            scenario.palette.noteVisible(true)

            #expect(!scenario.coordinator.showQuicklinkInFinder(scenario.quicklink))

            #expect(scenario.interactions.revealed.isEmpty)
            #expect(scenario.palette.isVisible)
        }

        private struct Launch: Equatable {
            let destination: String
            let bundleID: String?
        }

        private final class SelectionEditor: NSTextView, InjectableTextView {}

        @MainActor
        private final class Interactions {
            let palette = PaletteState()
            var shownModes: [PaletteMode] = []
            var previousTarget = InjectionTarget.external(Fixture.hostApplication)
            var capturedTargets: [InjectionTarget?] = []
            var selection = ""
            var refusal: AccessibilityText.Refusal?
            var copiedSelection: String?
            var onCopySelection: (() -> Void)?
            var copyWhileVisible: [Bool] = []
            var canControl = true
            var handledDeepLink: URL?
            var deepLinks: [(url: URL, source: DeepLinkSource)] = []
            var launched: [Launch] = []
            var writeText: (String) -> Bool = { _ in false }
            var copyWrites: [String] = []
            var revealed: [URL] = []
            var messages: [String] = []
            var messageTones: [DialogTone] = []
            var confirms = false
            var confirmations = 0
            var canForwardDeletion = false
            var sentActions: [SettingsAction] = []

            func showPalette(_ mode: PaletteMode) {
                shownModes.append(mode)
                if palette.isVisible, palette.mode != mode {
                    palette.push(mode: mode)
                } else {
                    palette.prepare(mode: mode)
                }
                palette.noteVisible(true)
            }

            func context(
                target: InjectionTarget?, clipboardHistory: [String]
            ) -> TextInjector.Expansion {
                capturedTargets.append(target)
                let context = SnippetTemplateEngine.ExpansionContext(
                    clipboardHistory: clipboardHistory, selection: selection, now: .distantPast,
                    calendar: Calendar(identifier: .gregorian), locale: Locale(identifier: "en_US_POSIX"),
                    timeZone: .gmt)
                return TextInjector.Expansion(
                    context: context, copySource: refusal == nil ? target?.externalApp : nil,
                    selectionDenied: refusal == .denied)
            }

            var effects: QuicklinkCoordinator.Effects {
                QuicklinkCoordinator.Effects(
                    isPaletteVisible: { self.palette.isVisible },
                    showPalette: showPalette,
                    hidePalette: { _ in self.palette.noteVisible(false) },
                    currentTarget: { .external(Fixture.hostApplication) },
                    previousTarget: { self.previousTarget },
                    captureContext: context,
                    copySelection: { _ in
                        self.copyWhileVisible.append(self.palette.isVisible)
                        self.onCopySelection?()
                        return self.copiedSelection
                    },
                    canControl: { _ in self.canControl },
                    handlesDeepLink: { $0 == self.handledDeepLink },
                    openDeepLink: { self.deepLinks.append(($0, $1)) },
                    launch: { destination, bundleID, _ in
                        self.launched.append(Launch(destination: destination, bundleID: bundleID))
                    },
                    copyText: { text in
                        self.copyWrites.append(text)
                        return self.writeText(text)
                    },
                    reveal: { self.revealed.append($0) },
                    sendToMainApp: { action in
                        guard self.canForwardDeletion else { return false }
                        self.sentActions.append(action)
                        return true
                    },
                    confirm: { _, _, _, _, _, _ in
                        self.confirmations += 1
                        return self.confirms
                    },
                    showMessage: { message, tone in
                        self.messages.append(message)
                        self.messageTones.append(tone)
                    },
                    showNotice: { title, _, _, _ in self.messages.append(title) },
                    reportFailure: { _, _, _, _ in false })
            }
        }

        @MainActor
        private struct Scenario {
            let defaults: ScratchDefaults
            let settings: AppSettings
            let interactions = Interactions()
            let store: QuicklinkStore
            let quicklink: Quicklink
            let coordinator: QuicklinkCoordinator
            let appIndex: AppIndex
            let ranking: LauncherRankingStore

            var palette: PaletteState { interactions.palette }

            init(directory: URL, template: String) throws {
                defaults = try ScratchDefaults("quicklink-coordinator")
                let settings = AppSettings(defaults: defaults.defaults, domain: defaults.name)
                settings.quicklinksEnabled = true
                self.settings = settings
                let store = QuicklinkStore(directory: directory)
                self.store = store
                try store.add(Quicklink(name: "A different quicklink", link: "https://example.com/"))
                quicklink = try store.add(
                    Quicklink(name: "Wikipedia", link: template, openWithBundleID: browser))

                ranking = LauncherRankingStore(fileURL: directory.appending(path: "launcher-ranking.json"))
                let aliases = AliasStore(defaults: defaults.defaults)
                appIndex = AppIndex(ranking: ranking, aliases: aliases)
                coordinator = QuicklinkCoordinator(
                    store: store, settings: settings, appIndex: appIndex,
                    hotKeys: HotKeyManager(defaults: defaults.defaults, center: FakeHotKeyCenter()),
                    favorites: FavoritesStore(defaults: defaults.defaults),
                    visibility: VisibilityStore(defaults: defaults.defaults), ranking: ranking,
                    aliases: aliases, palette: interactions.palette, clipboardHistory: { ["clipboard text"] },
                    effects: interactions.effects)
            }

            func mountEditor(
                _ editor: QuicklinkEditorSession, metrics: InterfaceMetrics = .standard,
                language: String = "en"
            ) -> MountedView {
                let view = QuicklinkEditorView(
                    editor: editor, openMenuCorner: nil, openInputMenu: { _, _, _ in }
                )
                .environment(coordinator)
                .environment(appIndex)
                .environment(palette)
                .environment(\.metrics, metrics)
                .environment(\.locale, Locale(identifier: language))
                .frame(width: metrics.size.panelWidth, height: metrics.size.panelHeight)
                return MountedView(view, height: metrics.size.panelHeight)
            }

            func headerAccessory() throws -> PaletteHeaderAccessory? {
                var readings: [PaletteHeaderAccessory?] = []
                let hosting = NSHostingView(
                    rootView: HeaderProbe(quicklink: quicklink, palette: palette) {
                        readings.append($0)
                    })
                hosting.layoutSubtreeIfNeeded()
                return try #require(readings.last)
            }
        }

        private struct HeaderProbe: View {
            let quicklink: Quicklink
            let palette: PaletteState
            let read: (PaletteHeaderAccessory?) -> Void
            @FocusState private var field: String?

            var body: some View {
                read(
                    QuicklinkArgumentsAccessory.make(
                        quicklink: quicklink, vm: palette, metrics: .standard, focus: $field,
                        placement: .besideSearchField, onOpenOptions: { _ in }, onSubmit: {}))
                return Color.clear
            }
        }
    }
}
