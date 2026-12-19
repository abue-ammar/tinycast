import CoreGraphics
import Testing

@testable import Tinycast

extension PaletteSuite {
    @MainActor
    @Suite("Navigation")
    struct PaletteNavigationTests {
        nonisolated static let editors: [PaletteMode] = [
            .snippetEditor, .quicklinkEditor, .eventEditor, .customCommandEditor
        ]

        static func searchingLauncher() -> PaletteState {
            let state = PaletteState()
            state.prepare(mode: .launcher)
            state.query = "clipboard"
            state.selection = 3
            return state
        }

        // MARK: Screen motions

        @Test func aPreparedScreenIsARootWithNothingBehindIt() {
            #expect(!Self.searchingLauncher().canGoBack)
        }

        @Test(arguments: ["", "C++ & café"], [false, true])
        func returningToSearchUsesOnlyTheLauncherQuery(_ original: String, clear: Bool) {
            let state = Self.searchingLauncher()
            state.noteVisible(true)
            state.query = original
            state.push(mode: .clipboard)
            state.query = "another screen"
            state.push(mode: .extensionCommand)
            state.query = "extension search"
            state.extensionArgumentDraft = .init(
                entryID: "fixture", values: ["token": "secret"], launchContext: "{}")
            state.noteEditingField(true)
            let focus = state.focusToken

            state.returnToLauncher(clearQuery: clear)

            #expect(state.isVisible)
            #expect(state.mode == .launcher)
            #expect(!state.canGoBack)
            #expect(state.query == (clear ? "" : original))
            #expect(state.extensionArgumentDraft == nil)
            #expect(!state.isEditingField)
            #expect(state.focusToken != focus)
        }

        @Test func aDirectlyOpenedCommandReturnsToAnEmptySearch() {
            let state = Self.searchingLauncher()
            state.prepare(mode: .extensionCommand)
            state.query = "only in the command"
            state.returnToLauncher(clearQuery: false)
            #expect(state.mode == .launcher)
            #expect(state.query.isEmpty)
        }

        @Test func closingTheLauncherDiscardsExtensionInputEvenWhenTheQueryIsPreserved() {
            let state = Self.searchingLauncher()
            let id = ExtensionCommandID(extensionID: "fixture", command: "search").entryID
            state.noteVisible(true)
            state.argumentEntryID = id
            state.pendingArgumentEntryID = id
            state.extensionArgumentDraft = .init(
                entryID: id, values: ["query": "private"], launchContext: "{}")

            #expect(state.extensionDraft(for: id)?.values == ["query": "private"])
            #expect(state.extensionDraft(for: "other-command") == nil)
            state.noteVisible(false)

            #expect(state.extensionArgumentDraft == nil)
            #expect(state.argumentEntryID == nil)
            #expect(state.pendingArgumentEntryID == nil)
            #expect(state.query == "clipboard")
        }

        @Test func aPushedScreenOpensAsFreshAsAPreparedOne() {
            let state = Self.searchingLauncher()
            state.push(mode: .clipboard)
            #expect(state.mode == .clipboard)
            #expect(state.query.isEmpty)
            #expect(state.selection == 0)
            #expect(state.canGoBack, "the screen it was pushed over is still there to return to")
        }

        @Test func theBackStepRestoresTheScreenItsQueryAndItsSelection() {
            let state = Self.searchingLauncher()
            state.push(mode: .clipboard)
            state.emojiCategoryFilter = .pinned
            state.emojiGridColumnsOverride = .six

            #expect(state.pop())
            #expect(state.mode == .launcher)
            #expect(state.query == "clipboard")
            #expect(state.selection == 3)
            #expect(!state.canGoBack, "the restored screen is the root again")
            #expect(state.restoredSelection == 3)

            #expect(!state.pop(), "a root has nowhere left to go")
            #expect(state.mode == .launcher, "a refused back step leaves the screen untouched")
            #expect(state.query == "clipboard")
            state.query = "files"
            #expect(state.restoredSelection == nil)
        }

        @Test func disablingEmojiClosesThePickerAndSkipsItOnTheWayBack() {
            let state = Self.searchingLauncher()
            state.push(mode: .emoji)
            state.push(mode: .clipboard)
            state.query = "copy"
            state.removeScreen(.emoji)
            #expect(state.mode == .clipboard)
            #expect(state.query == "copy")
            #expect(state.pop())
            #expect(state.mode == .launcher)
            #expect(state.query == "clipboard")
            state.push(mode: .emoji)
            state.removeScreen(.emoji)
            #expect(state.mode == .launcher)
            #expect(!state.canGoBack)
        }

        @Test func aFreshEmojiScreenRestoresAllCategoriesAndTheConfiguredGrid() {
            let state = Self.searchingLauncher()
            state.emojiCategoryFilter = .category(.flags)
            state.emojiGridColumnsOverride = .ten
            state.prepare(mode: .emoji)
            #expect(state.emojiCategoryFilter == .all)
            #expect(state.emojiGridColumnsOverride == nil)
        }

        /// A list snapped to the top would throw away the very selection being restored.
        @Test func aBackStepScrollsTheRestoredRowIntoViewInsteadOfToTheTop() {
            let state = Self.searchingLauncher()
            state.push(mode: .emoji)
            let reset = state.resetToken
            let follow = state.followToken
            #expect(state.pop())
            #expect(state.resetToken == reset)
            #expect(state.followToken != follow)
        }

        @Test func historyReturnsToTheChatDraftAndChatToTheSearchThatFoundIt() {
            let state = Self.searchingLauncher()
            state.push(mode: .ai)
            state.query = "why is the sky blue"
            state.push(mode: .aiHistory)
            #expect(state.pop())
            #expect(state.mode == .ai)
            #expect(state.query == "why is the sky blue")
            #expect(state.pop())
            #expect(state.mode == .launcher)
            #expect(state.query == "clipboard")
        }

        /// `replace` is for a screen swapping its own contents, which is not a step of its own.
        @Test func startingANewChatIsNotAStepOfItsOwn() {
            let state = Self.searchingLauncher()
            state.push(mode: .ai)
            state.replace(mode: .ai)
            #expect(state.canGoBack, "whatever chat was opened over is kept")
            #expect(state.pop())
            #expect(state.mode == .launcher, "one back step still lands on the launcher")
        }

        @Test func aSummonIsANewRootNotAStepOntoTheOldStack() {
            let state = Self.searchingLauncher()
            state.push(mode: .clipboard)
            state.prepare(mode: .emoji)
            #expect(!state.canGoBack)
        }

        @Test func closingTheTabRingDropsTheStackWithoutDisturbingTheScreen() {
            let state = Self.searchingLauncher()
            state.push(mode: .clipboard)
            state.resetNavigation()
            #expect(!state.canGoBack)
            #expect(state.mode == .clipboard)
        }

        @Test func aRingHopCarriesTheQueryAndRowAndStepsBackAcross() {
            let state = Self.searchingLauncher()
            state.pushCarryingQuery(mode: .clipboard)
            #expect(state.mode == .clipboard)
            #expect(state.query == "clipboard")
            #expect(state.selection == 3)
            #expect(state.pop())
            #expect(state.mode == .launcher)
            #expect(state.query == "clipboard")
        }

        @Test func tabbingOutOfChatLeavesTheDraftToComeBackTo() {
            let state = Self.searchingLauncher()
            state.push(mode: .ai)
            state.query = "why is the sky blue"
            state.push(mode: .clipboard)
            #expect(state.pop())
            #expect(state.mode == .ai)
            #expect(state.query == "why is the sky blue")
            #expect(state.pop())
            #expect(state.mode == .launcher, "a second step reaches the launcher the ring started on")
        }

        // MARK: Editors

        @Test func leavingASnippetEditorRestoresItsBrowserAndReleasesTheKeyboard() {
            let state = Self.searchingLauncher()
            state.push(mode: .snippets)
            state.query = "sign-off"
            state.selection = 2
            state.push(mode: .snippetEditor)
            #expect(state.query.isEmpty, "the editor does not inherit the browser query")
            state.noteEditingField(true)

            #expect(state.pop(preservingSelection: true))
            #expect(state.mode == .snippets)
            #expect(state.query == "sign-off")
            #expect(state.selection == 2)
            #expect(state.restoredSelection == 2)
            #expect(!state.isEditingField)

            state.query = "new search"
            #expect(state.restoredSelection == nil, "typing a new query releases the restored row")
            #expect(state.pop())
            #expect(state.mode == .launcher, "the browser still returns to the launcher search")
            #expect(state.query == "clipboard")
        }

        @Test func aFreshSummonReleasesTheRestoredSelection() {
            let state = Self.searchingLauncher()
            state.push(mode: .snippets)
            state.selection = 2
            state.push(mode: .snippetEditor)
            #expect(state.pop(preservingSelection: true))
            #expect(state.restoredSelection == 2)
            state.prepare(mode: .snippets)
            #expect(state.restoredSelection == nil)
        }

        @Test func leavingAQuicklinkEditorRestoresItsBrowserQueryAndRow() {
            let state = Self.searchingLauncher()
            state.push(mode: .quicklinks)
            state.query = "GitHub"
            state.selection = 1
            state.push(mode: .quicklinkEditor)
            #expect(state.mode.isNativeEditor)
            #expect(state.query.isEmpty, "the editor does not inherit the browser query")

            #expect(state.pop(preservingSelection: true))
            #expect(state.mode == .quicklinks)
            #expect(state.query == "GitHub")
            #expect(state.restoredSelection == 1)

            state.pushCarryingQuery(mode: .launcher)
            #expect(state.restoredSelection == nil, "a ring hop does not carry the restored row along")
        }

        @Test(arguments: [PaletteMode.extensionCommand, .quicklinks])
        func nativeEditorKeyboardRoutingExcludesExtensionsAndBrowsers(_ mode: PaletteMode) {
            #expect(!mode.isNativeEditor)
        }

        @Test(arguments: PaletteMode.allCases)
        func aFormIsShownByANativeEditorOrAnExtensionsForm(_ mode: PaletteMode) {
            let state = PaletteState()
            state.mode = mode
            #expect(state.showsForm == mode.isNativeEditor)
            state.showsExtensionForm = true
            #expect(state.showsForm == (mode.isNativeEditor || mode == .extensionCommand))
        }

        @Test func leavingAnEventEditorRestoresTheLauncherQueryAndRow() {
            let state = Self.searchingLauncher()
            state.query = "Create Event"
            state.push(mode: .eventEditor)
            state.noteEditingField(true)
            #expect(state.mode.isNativeEditor)
            #expect(state.query.isEmpty, "the editor does not inherit the launcher query")

            #expect(state.pop(preservingSelection: true))
            #expect(state.mode == .launcher)
            #expect(state.query == "Create Event")
            #expect(state.restoredSelection == 3)
            #expect(!state.isEditingField)
        }

        @Test func leavingACommandEditorRestoresTheLauncherQueryAndRow() {
            let state = Self.searchingLauncher()
            state.query = "Create Custom Command"
            state.push(mode: .customCommandEditor)
            state.noteEditingField(true)
            #expect(state.mode.isNativeEditor)
            #expect(state.query.isEmpty, "the editor does not inherit the launcher query")

            #expect(state.pop(preservingSelection: true))
            #expect(state.mode == .launcher)
            #expect(state.query == "Create Custom Command")
            #expect(state.restoredSelection == 3)
            #expect(!state.isEditingField)
        }

        @Test func closingACommandEditorRestoresItsBrowserThenTheRootSearch() {
            let state = Self.searchingLauncher()
            state.push(mode: .customCommands)
            state.query = "Screens"
            state.selection = 2
            state.push(mode: .customCommandEditor)
            state.noteEditingField(true)

            #expect(state.pop(preservingSelection: true))
            #expect(state.mode == .customCommands)
            #expect(state.query == "Screens")
            #expect(state.restoredSelection == 2)
            #expect(!state.isEditingField)
            #expect(state.pop())
            #expect(state.mode == .launcher)
        }

        @Test(arguments: [PaletteMode.eventEditor, .customCommandEditor])
        func anEditorSummonedDirectlyStartsWithoutAPreviousScreen(_ mode: PaletteMode) {
            let state = Self.searchingLauncher()
            state.prepare(mode: mode)
            #expect(!state.canGoBack)
        }

        @Test(arguments: editors)
        func switchingAwayFromAnEditorNeverRestoresItWithoutItsSession(_ editor: PaletteMode) {
            let state = Self.searchingLauncher()
            state.push(mode: editor)
            state.push(mode: .clipboard)
            #expect(state.pop())
            #expect(state.mode == .launcher)
            #expect(state.query == "clipboard")
            #expect(!state.canGoBack)
        }

        @Test(arguments: editors)
        func switchingBetweenEditorsPreservesOnlyTheOriginalBrowser(_ editor: PaletteMode) {
            let state = Self.searchingLauncher()
            state.push(mode: editor)
            state.push(mode: .quicklinkEditor)
            #expect(state.pop())
            #expect(state.mode == .launcher)
            #expect(!state.canGoBack)
        }

        @Test(arguments: editors)
        func aDirectlySummonedEditorLeavesNoDeadBackFrame(_ editor: PaletteMode) {
            let state = Self.searchingLauncher()
            state.prepare(mode: editor)
            state.push(mode: .clipboard)
            #expect(!state.canGoBack)
        }

        // MARK: Preserved selection

        static func preservedClipboard() -> PaletteState {
            let state = PaletteState()
            state.prepare(mode: .clipboard)
            state.query = "draft"
            state.clipboardFilter = .text
            state.query = ""
            state.clipboardFilter = .all
            state.selection = 2
            state.preserveSelection()
            return state
        }

        @Test func aProgrammaticChangeKeepsItsChosenRowThroughTheObservers() {
            let state = Self.preservedClipboard()
            state.clipboardFilter = .all
            #expect(state.selection == 2)
            #expect(state.restoredSelection == 2)
        }

        @Test func aNewTypeFilterReleasesThePreservedSelection() {
            let state = Self.preservedClipboard()
            state.clipboardFilter = .link
            #expect(state.restoredSelection == nil)
        }

        @Test func aNewQueryReleasesThePreservedSelection() {
            let state = Self.preservedClipboard()
            state.clipboardFilter = .link
            state.selection = 1
            state.preserveSelection()
            #expect(state.restoredSelection == 1)
            state.query = "another"
            #expect(state.restoredSelection == nil)
        }

        // MARK: Pasted queries

        @Test func aMultiLinePasteCollapsesToOneLineWithNoEdgeBreaks() {
            let state = Self.searchingLauncher()
            state.query = "\nfirst pasted row,\r\nsecond pasted row\u{2028}third\n"
            #expect(state.collapseQueryLineBreaks())
            #expect(state.query == "first pasted row, second pasted row third")
        }

        @Test func aSingleLineQueryIsLeftAlone() {
            let state = Self.searchingLauncher()
            state.query = "first pasted row, second pasted row third"
            #expect(!state.collapseQueryLineBreaks())
            #expect(state.query == "first pasted row, second pasted row third")
        }

        // MARK: Hover arming

        static let rest = CGPoint(x: 400, y: 300)

        static func shown() -> PaletteState {
            let state = PaletteState()
            state.disarmHoverHighlight(pointerAt: rest)
            return state
        }

        static func armed() -> PaletteState {
            let state = shown()
            state.notePointerMoved(to: CGPoint(x: rest.x + 40, y: rest.y))
            return state
        }

        @Test func aPaletteJustShownIsDisarmed() {
            let state = Self.shown()
            #expect(!state.hoverHighlightArmed)
            state.notePointerMoved(to: Self.rest)
            #expect(!state.hoverHighlightArmed, "a mouse-moved event that has not moved arms nothing")
        }

        @Test func switchingModeDisarmsTheHighlightAgain() {
            let state = Self.armed()
            state.prepare(mode: .clipboard)
            #expect(!state.hoverHighlightArmed)
        }

        @Test func aPointerMovedAcrossThePanelArmsTheHighlight() {
            #expect(Self.armed().hoverHighlightArmed)
        }

        @Test func movementIsMeasuredAsADistanceNotPerAxis() {
            let state = Self.shown()
            state.notePointerMoved(to: CGPoint(x: Self.rest.x + 3, y: Self.rest.y + 3))
            #expect(state.hoverHighlightArmed)
        }

        @Test func movementAccumulatesWhileTheAnchorHolds() {
            let state = Self.shown()
            for step in 1...4 {
                state.notePointerMoved(to: CGPoint(x: Self.rest.x + CGFloat(step), y: Self.rest.y))
            }
            #expect(state.hoverHighlightArmed)
        }

        @Test func aScrollDropsTheHighlight() {
            let state = Self.armed()
            state.disarmHoverHighlight(pointerAt: Self.rest)
            #expect(!state.hoverHighlightArmed)
        }

        /// Each scroll event re-anchors, so pointer drift cannot accumulate into a deliberate move.
        @Test func aWheelNudgingThePointerStaysDisarmedForTheWholeGesture() {
            let state = Self.armed()
            for step in 1...20 {
                let nudged = CGPoint(x: Self.rest.x + CGFloat(step), y: Self.rest.y)
                state.disarmHoverHighlight(pointerAt: nudged)
                state.notePointerMoved(to: nudged)
            }
            #expect(!state.hoverHighlightArmed)
        }

        @Test func onlyARealMoveRearmsAfterAScroll() {
            let state = Self.armed()
            state.disarmHoverHighlight(pointerAt: Self.rest)
            // The mouse-moved AppKit delivers as the gesture ends carries the pointer it already had.
            state.notePointerMoved(to: Self.rest)
            #expect(!state.hoverHighlightArmed, "the gesture's own trailing mouse-moved")
            state.notePointerMoved(to: CGPoint(x: Self.rest.x + 2, y: Self.rest.y + 1))
            #expect(!state.hoverHighlightArmed, "a hand resting on the mouse jogging it a point")
            state.notePointerMoved(to: CGPoint(x: Self.rest.x + 12, y: Self.rest.y))
            #expect(state.hoverHighlightArmed)
        }

        @Test func disarmingBumpsTheTokenThatClearsLitRows() {
            let state = Self.armed()
            let token = state.hoverDisarmToken
            state.disarmHoverHighlight(pointerAt: Self.rest)
            #expect(state.hoverDisarmToken != token)
        }

        /// A scroll over a disarmed palette, so neither it nor arming may re-render rows.
        static func disarmedAgain() -> PaletteState {
            let state = armed()
            state.disarmHoverHighlight(pointerAt: rest)
            return state
        }

        @Test func anAlreadyDisarmedPaletteBumpsNothing() {
            let state = Self.disarmedAgain()
            let quiet = state.hoverDisarmToken
            state.disarmHoverHighlight(pointerAt: Self.rest)
            state.notePointerMoved(to: Self.rest)
            #expect(state.hoverDisarmToken == quiet)
        }

        @Test func armingIsSilentSoPointerMovementNeverRebuilds() {
            let state = Self.disarmedAgain()
            let quiet = state.hoverDisarmToken
            state.disarmHoverHighlight(pointerAt: Self.rest)
            state.notePointerMoved(to: Self.rest)
            state.notePointerMoved(to: CGPoint(x: Self.rest.x + 40, y: Self.rest.y))
            #expect(state.hoverDisarmToken == quiet)
        }
    }
}
