import FileIndexing
import Foundation

/// A screen to return to, held with enough state that going back looks like never having left.
struct PaletteFrame: Equatable {
    let mode: PaletteMode
    let query: String
    let selection: Int
    var launcherRowID: String?
    var store: StorePaletteState?
}

@MainActor
@Observable
final class PaletteState {
    struct ExtensionArgumentDraft {
        let entryID: String
        var values: [String: String] = [:]
        let launchContext: String?
    }

    var mode: PaletteMode = .launcher {
        didSet {
            restoredRow = nil
            if oldValue != mode { clearExtensionArguments() }
            if oldValue.isStore, !mode.isStore {
                store = StorePaletteState()
                storeTopID = nil
            }
        }
    }
    /// The screens below `mode`, innermost last: a summon starts a new one, navigating pushes on.
    private(set) var backStack: [PaletteFrame] = []
    var query: String = "" {
        didSet {
            restoredRow = nil
            if oldValue != query {
                queryGeneration &+= 1
                clearExtensionArguments()
            }
        }
    }
    private(set) var queryGeneration: UInt64 = 0
    @ObservationIgnored var launchingEntryID: String?
    @ObservationIgnored private var restoredRow: (index: Int, launcherRowID: String?)?
    var restoredSelection: Int? { restoredRow?.index }
    var selection: Int = 0
    var selectedWidget: LauncherWidget?
    /// True while an IME holds marked text, which leaves `query` empty. The panel publishes it.
    var isComposing = false
    var clipboardFilter: ClipboardFilter = .all {
        didSet { if oldValue != clipboardFilter { restoredRow = nil } }
    }
    var fileSearchFilter: FileSearchFilter = .all
    var emojiCategoryFilter: EmojiCategoryFilter = .all
    var store = StorePaletteState()
    @ObservationIgnored var storeTopID: String?
    /// Nil means the configured default; zoom only overrides it for this picker session.
    var emojiGridColumnsOverride: EmojiGridColumns?
    /// Ordering out leaves the SwiftUI tree mounted, so a media preview needs this to stop playing.
    private(set) var isVisible = false
    /// A launcher reset while hidden has no selection to preserve on the next show.
    private(set) var isPoppedToRoot = false
    /// Changes every time the palette is shown so the search field can re-focus.
    var focusToken = UUID()
    /// Bumped when a screen opens fresh, so its list lands again even when nothing else changed.
    var resetToken = UUID()
    /// Bumped when an action reorders the list, so the highlight scrolls back into view.
    var followToken = UUID()
    /// Bumped when an action rewrites the query, so the field lands with the caret after it.
    private(set) var queryRewriteToken = UUID()
    /// AppKit binds ⌘. to `cancelOperation:`, so the field editor eats it before `onKeyPress`.
    private(set) var pinChordToken = UUID()
    /// Bumped when AppKit resolves ⌘1…⌘0 to a slot index from the physical number row.
    private(set) var favoriteSlotToken = UUID()
    private(set) var favoriteSlotIndex: Int?
    /// Bumped for ⌘0 / ⌘+ / ⌘-, which the panel claims before the field editor can.
    private(set) var emojiGridZoomToken = UUID()
    private(set) var emojiGridZoom: EmojiGridZoom?
    var forceExpanded = false
    /// The paste target, mirrored on every show; `prepare` resets the screen, not this.
    var pasteTarget: PasteTarget?
    /// Values typed into a row's inline argument fields, keyed by `argumentKey`.
    var commandArguments: [String: String] = [:]
    var extensionArgumentDraft: ExtensionArgumentDraft?
    /// Set when the palette opens to fill one row's fields; the header focuses the first empty one.
    var pendingArgumentEntryID: String?
    /// The row a shortcut opened root search onto, listed alone while the query is its name.
    var argumentEntryID: String?
    /// True once ⌘ has been *held*, which numbers the favorite rows. The panel is the only writer.
    private(set) var commandHeld = false
    /// A chord is a tap, so the numbering waits out the tap before it claims the trailing labels.
    @ObservationIgnored private var commandHoldTask: Task<Void, Never>?
    /// Set by a chord: the numbering stays hidden until ⌘ is let go.
    @ObservationIgnored private var commandChorded = false
    /// Set by the extension screen, whose one mode draws a Form as well as everything else.
    var showsExtensionForm = false
    /// True while a form fills the screen: the search field is hidden and the fields own the keys.
    var showsForm: Bool {
        mode.isNativeEditor || (mode == .extensionCommand && showsExtensionForm)
    }
    /// True while a form field owns the keyboard, so the palette's own text keys stay out of it.
    private(set) var isEditingField = false
    /// True only once the pointer has moved of its own accord; untracked, so it never re-renders.
    @ObservationIgnored private(set) var hoverHighlightArmed = false
    /// Bumped when the highlight drops, so a lit row clears even though the pointer never left it.
    private(set) var hoverDisarmToken = UUID()
    /// Where the pointer stood when the list last moved on its own; movement is measured from here.
    @ObservationIgnored private var hoverAnchor: CGPoint = .zero
    /// True while a palette menu is open. See docs/features/palette.md#menu-open-input-freeze.
    @ObservationIgnored var menuOpen = false { didSet { onMenuOpenChanged?(menuOpen) } }
    var menuQuery = ""
    /// Fired when `menuOpen` flips, so the panel can hide the caret without a focus swap.
    @ObservationIgnored var onMenuOpenChanged: ((Bool) -> Void)?
    /// A fresh presentation resets a long popover to the row it opens with.
    private(set) var menuPresentationToken = UUID()

    func noteVisible(_ visible: Bool) {
        isVisible = visible
        if visible {
            isPoppedToRoot = false
        } else {
            clearExtensionArguments()
        }
    }

    func extensionDraft(for entryID: String) -> ExtensionArgumentDraft? {
        guard extensionArgumentDraft?.entryID == entryID else { return nil }
        return extensionArgumentDraft
    }

    func clearExtensionArguments() {
        guard let draft = extensionArgumentDraft else { return }
        extensionArgumentDraft = nil
        if argumentEntryID == draft.entryID {
            argumentEntryID = nil
            pendingArgumentEntryID = nil
        }
    }

    var canGoBack: Bool { !backStack.isEmpty }

    func clampedSelection(rowCount: Int) -> Int {
        rowCount == 0 ? 0 : min(max(selection, 0), rowCount - 1)
    }

    func prepare(mode: PaletteMode) {
        isPoppedToRoot = !isVisible && mode == .launcher
        selectedWidget = nil
        backStack.removeAll()
        replace(mode: mode)
    }

    func returnToLauncher(clearQuery: Bool) {
        let original = clearQuery ? nil : backStack.last(where: { $0.mode == .launcher })?.query
        prepare(mode: .launcher)
        if let original, !original.isEmpty { rewriteQuery(original) }
    }

    /// A disabled screen can also be underneath a second command opened by shortcut.
    func removeScreen(_ mode: PaletteMode) {
        if self.mode == mode {
            prepare(mode: .launcher)
        } else {
            backStack.removeAll { $0.mode == mode }
        }
    }

    /// Swap the screen in place, leaving whatever it was opened over still behind it.
    func replace(mode: PaletteMode) {
        openScreen(mode)
        resetToken = UUID()
    }

    func push(mode: PaletteMode) {
        if !self.mode.isNativeEditor {
            backStack.append(
                PaletteFrame(
                    mode: self.mode, query: query, selection: selection,
                    launcherRowID: self.mode == .launcher ? launchingEntryID : nil,
                    store: self.mode.isStore ? store : nil))
        }
        replace(mode: mode)
    }

    func pop(preservingSelection: Bool = false) -> Bool {
        guard let frame = backStack.popLast() else { return false }
        openScreen(frame.mode)
        if let store = frame.store { self.store = store }
        query = frame.query
        selection = frame.selection
        if preservingSelection || frame.mode == .launcher || frame.mode == .extensionStore {
            restoredRow = (selection, frame.launcherRowID)
        }
        // Not `resetToken`: landing the list again would throw away the selection restored here.
        followToken = UUID()
        return true
    }

    /// Tab's step deeper into the ring: the screen crossed from is the step back, query and all.
    func pushCarryingQuery(mode: PaletteMode) {
        backStack.append(PaletteFrame(mode: self.mode, query: query, selection: selection))
        self.mode = mode
    }

    /// The search field is one line, so pasted line breaks become spaces; true when it rewrote.
    func collapseQueryLineBreaks() -> Bool {
        guard query.contains(where: \.isNewline) else { return false }
        query = query.split(whereSeparator: \.isNewline).joined(separator: " ")
        return true
    }

    /// Tab closing the ring on the launcher, which is its root: nothing is left behind it.
    func resetNavigation() {
        backStack.removeAll()
    }

    private func openScreen(_ mode: PaletteMode) {
        self.mode = mode
        if mode == .extensionStore {
            store = StorePaletteState()
            storeTopID = nil
        }
        query = ""
        selection = 0
        isComposing = false
        isEditingField = false
        commandArguments = [:]
        extensionArgumentDraft = nil
        pendingArgumentEntryID = nil
        argumentEntryID = nil
        clipboardFilter = .all
        fileSearchFilter = .all
        emojiCategoryFilter = .all
        emojiGridColumnsOverride = nil
        forceExpanded = false
        dropHoverHighlight()
        menuOpen = false
        menuQuery = ""
        focusToken = UUID()
    }

    /// Long enough that ⌘↵ or ⌘K never flashes the numbering, short enough to feel like a reveal.
    private static let commandHoldDelay = Duration.milliseconds(400)

    /// U+0001 can't appear in an entry id or an argument name, so the halves stay unambiguous.
    nonisolated static func argumentKey(_ entryID: String, _ name: String) -> String {
        entryID + "\u{1}" + name
    }

    func notePinChord() {
        pinChordToken = UUID()
    }

    func noteMenuPresentation() {
        menuPresentationToken = UUID()
    }

    func rewriteQuery(_ text: String) {
        query = text
        queryRewriteToken = UUID()
    }

    func preserveSelection() {
        restoredRow = (selection, nil)
    }

    func restoredLauncherSelection<Row: Identifiable>(in rows: [Row]) -> Int? where Row.ID == String {
        guard let id = restoredRow?.launcherRowID else { return restoredSelection }
        return rows.firstIndex { $0.id == id }
    }

    func noteFavoriteSlot(_ index: Int) {
        favoriteSlotIndex = index
        favoriteSlotToken = UUID()
    }

    func noteEmojiGridZoom(_ zoom: EmojiGridZoom) {
        emojiGridZoom = zoom
        emojiGridZoomToken = UUID()
    }

    func noteCommandHeld(_ held: Bool) {
        commandHoldTask?.cancel()
        commandHoldTask = nil
        guard held else {
            commandHeld = false
            commandChorded = false
            return
        }
        guard !commandHeld, !commandChorded else { return }
        commandHoldTask = Task { [weak self] in
            try? await Task.sleep(for: Self.commandHoldDelay)
            guard !Task.isCancelled else { return }
            self?.commandHeld = true
        }
    }

    /// A chord's own work, such as Settings starting up, can outlast the hold delay.
    func noteCommandChord() {
        commandHoldTask?.cancel()
        commandHoldTask = nil
        commandChorded = true
        commandHeld = false
    }

    func noteEditingField(_ editing: Bool) {
        guard editing != isEditingField else { return }
        isEditingField = editing
    }

    func notePointerMoved(to location: CGPoint) {
        guard !hoverHighlightArmed, HoverArming.isDeliberate(location, from: hoverAnchor) else {
            return
        }
        hoverHighlightArmed = true
    }

    /// Movement is measured from where the pointer stands now: drift is not a new choice.
    func disarmHoverHighlight(pointerAt location: CGPoint) {
        hoverAnchor = location
        dropHoverHighlight()
    }

    private func dropHoverHighlight() {
        guard hoverHighlightArmed else { return }
        hoverHighlightArmed = false
        hoverDisarmToken = UUID()
    }
}
