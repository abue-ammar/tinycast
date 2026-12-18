import AppKit
import Carbon.HIToolbox
import Testing
@testable import Tinycast

extension NotesSuite {
    @MainActor
    @Suite("Editor")
    struct NotesEditorTests {
        private static let nativeSource = "# Heading\n\nThis is **bold** and [linked](https://example.com)."

        @Test(arguments: [false, true])
        func findOpensAndClosesWithoutChangingMarkdown(rendering: Bool) throws {
            let editor = try EditorFixture(source: Self.nativeSource, rendering: rendering, id: "Literal.md")
            #expect(editor.text.string == Self.nativeSource)
            #expect(editor.text.usesFindBar)
            editor.text.find(.showFindInterface)
            #expect(editor.scroll.isFindBarVisible)
            editor.text.find(.hideFindInterface)
            #expect(!editor.scroll.isFindBarVisible)
            #expect(editor.text.string == Self.nativeSource)
        }

        @Test(arguments: [false, true])
        func nativePasteboardOperationsPreserveMarkdownAndPublishACut(rendering: Bool) throws {
            let editor = try EditorFixture(source: Self.nativeSource, rendering: rendering, id: "Literal.md")
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            try editor.select("**bold**")

            #expect(editor.copy(to: board))
            #expect(board.string(forType: .string) == "**bold**")
            #expect(editor.copy(to: board))
            editor.text.delete(nil)
            #expect(editor.changes.sources.count == 1)
            #expect(!editor.text.string.contains("**bold**"))

            editor.undo.undo()
            #expect(editor.text.string == Self.nativeSource)
            editor.undo.redo()
            #expect(editor.text.string == editor.changes.sources.last)

            editor.caret(at: editor.length)
            #expect(editor.paste(" [literal](url)", from: board))
            #expect(editor.text.string.hasSuffix(" [literal](url)"))

            let unicode = " 🧑🏽‍💻e\u{301}"
            editor.type(unicode)
            #expect(editor.text.string.hasSuffix(unicode))
            editor.caret(at: editor.length)
            editor.mark("語")
            editor.text.unmarkText()
            #expect(editor.text.string.hasSuffix("語"))
            #expect(editor.changes.sources.last == editor.text.string)
        }

        @Test(arguments: [false, true])
        func undoAndRedoShortcutsRouteThroughTheWindowAndPublishSourceAndCount(rendering: Bool) throws {
            let source = "# Heading\n🧑🏽‍💻e\u{301}"
            let editor = try EditorFixture(source: source, rendering: rendering, id: "Undo.md")
            let undo = try editor.key("z", code: kVK_ANSI_Z)
            let redo = try editor.key("Z", code: kVK_ANSI_Z, modifiers: [.command, .shift])
            editor.caret(at: source.utf16.count)
            editor.type(" edit")

            #expect(editor.window.performKeyEquivalent(with: undo))
            #expect(editor.text.string == source)
            #expect(editor.changes.sources == [source + " edit", source])
            #expect(editor.changes.counts.last?.count == source.utf16.count)
            #expect(editor.window.performKeyEquivalent(with: redo))
            #expect(editor.text.string == source + " edit")
            #expect(editor.changes.sources.last == source + " edit")
            #expect(editor.changes.counts.last?.count == (source + " edit").utf16.count)

            editor.undo.undo()
            #expect(editor.changes.sources.last == source)
            editor.undo.redo()
            #expect(editor.changes.sources.last == source + " edit")
        }

        @Test(arguments: [false, true])
        func newEditsDiscardRedoAndIgnoredShortcutsLeaveHistoryAlone(rendering: Bool) throws {
            let source = "# Heading\n🧑🏽‍💻e\u{301}"
            let editor = try EditorFixture(source: source, rendering: rendering, id: "Undo.md")
            let undo = try editor.key("z", code: kVK_ANSI_Z)
            let redo = try editor.key("Z", code: kVK_ANSI_Z, modifiers: [.command, .shift])
            editor.caret(at: source.utf16.count)
            editor.type(" edit")
            #expect(editor.window.performKeyEquivalent(with: undo))
            editor.type(" new")
            #expect(!editor.undo.canRedo)

            let updated = editor.text.string
            let changes = editor.changes.sources.count
            let repeatUndo = try editor.key("z", code: kVK_ANSI_Z, repeating: true)
            #expect(editor.window.performKeyEquivalent(with: repeatUndo))
            #expect(editor.text.string == updated)

            let option = try editor.key("z", code: kVK_ANSI_Z, modifiers: [.command, .option])
            let control = try editor.key("z", code: kVK_ANSI_Z, modifiers: [.command, .control])
            #expect(!editor.text.performKeyEquivalent(with: option))
            #expect(!editor.text.performKeyEquivalent(with: control))
            try #require(editor.window.makeFirstResponder(nil))
            #expect(!editor.text.performKeyEquivalent(with: undo))
            #expect(editor.text.string == updated)
            #expect(editor.changes.sources.count == changes)

            try #require(editor.window.makeFirstResponder(editor.text))
            #expect(editor.window.performKeyEquivalent(with: redo))
            #expect(editor.text.string == updated)
            #expect(editor.changes.sources.count == changes)
        }

        @Test(arguments: [false, true])
        func aSourceEchoKeepsUndoAndAnEmptyUndoPublishesNothing(rendering: Bool) throws {
            let source = "# Heading\n🧑🏽‍💻e\u{301}"
            let editor = try EditorFixture(source: source, rendering: rendering, id: "Undo.md")
            let undo = try editor.key("z", code: kVK_ANSI_Z)
            editor.caret(at: source.utf16.count)
            editor.type(" edit")
            #expect(editor.window.performKeyEquivalent(with: undo))
            editor.type(" new")

            editor.install(source: editor.text.string, id: "Undo.md", epoch: 1)

            #expect(editor.undo.canUndo)
            #expect(editor.window.performKeyEquivalent(with: undo))
            #expect(editor.text.string == source)
            #expect(editor.changes.sources.last == source)
            let changes = editor.changes.sources.count
            #expect(editor.window.performKeyEquivalent(with: undo))
            #expect(editor.changes.sources.count == changes)
        }

        @Test(arguments: [false, true])
        func switchingNotesAndExternalReloadClearThePrivateUndoHistory(afterUndo: Bool) throws {
            let editor = try EditorFixture(source: "First", id: "First.md")
            editor.caret(at: 5)
            editor.type(" edit")
            #expect(editor.undo.canUndo)
            if afterUndo {
                editor.undo.undo()
                #expect(editor.undo.canRedo)
            }

            editor.install(source: "Second", id: "Second.md", epoch: 2)
            #expect(editor.text.string == "Second")
            #expect(!editor.undo.canUndo)
            #expect(!editor.undo.canRedo)
            editor.undo.undo()
            editor.undo.redo()
            #expect(editor.text.string == "Second")

            editor.caret(at: 6)
            editor.type(" draft")
            editor.install(source: "External", id: "Second.md", epoch: 3)
            #expect(editor.text.string == "External")
            #expect(!editor.undo.canUndo)
            #expect(!editor.undo.canRedo)
        }

        @Test func quickActionsReplaceOnlyTheOriginalSelectionAndSource() throws {
            let source = "The cat are here."
            let editor = try EditorFixture(source: source, id: "Action.md")
            let range = try editor.select("cat are")
            #expect(editor.text.injectableSelection == "cat are")
            #expect(editor.text.replaceUnchangedSelection(with: "cats are", source: source, range: range))
            #expect(editor.text.string == "The cats are here.")
            #expect(editor.changes.sources.last == editor.text.string)
            editor.undo.undo()
            #expect(editor.text.string == source)

            editor.text.setSelectedRange(NSRange(location: 0, length: 3))
            #expect(!editor.text.replaceUnchangedSelection(with: "wrong", source: source, range: range))

            editor.text.insertText("!", replacementRange: NSRange(location: 0, length: 0))
            editor.text.setSelectedRange(range)
            #expect(!editor.text.replaceUnchangedSelection(with: "wrong", source: source, range: range))
        }

        @Test func characterCountFollowsTextStorageAndIdentifiesTheCurrentNote() throws {
            let editor = try EditorFixture(source: "First", id: "First.md")
            #expect(editor.changes.counts.last?.count == 5)

            editor.text.selectAll(nil)
            editor.type("Twelve chars")
            #expect(editor.changes.counts.last?.count == 12)
            editor.text.selectAll(nil)
            editor.type("🇬🇧")
            let storage = try #require(editor.text.textStorage)
            #expect(editor.changes.counts.last?.count == storage.length)

            editor.install(source: "Second", id: "Second.md", epoch: 2)
            #expect(editor.changes.counts.last?.input.id == NoteID(rawValue: "Second.md"))
            #expect(editor.changes.counts.last?.count == 6)
        }
    }
}

@MainActor
final class EditorFixture {
    let window: EditorWindow
    let scroll: NSScrollView
    let text: NoteTextView
    let coordinator: NoteEditorView.Coordinator
    let changes = EditorChanges()

    var undo: UndoManager { coordinator.editorUndoManager }
    var length: Int { text.string.utf16.count }

    init(source: String = "", rendering: Bool = false, id: String = "Note.md", epoch: Int = 1) throws {
        let input = NoteEditorInput(id: NoteID(rawValue: id), source: source, epoch: epoch)
        coordinator = NoteEditorView.Coordinator(parent: changes.view(for: input, rendering: rendering))
        text = NoteTextView(usingTextLayoutManager: true)
        NoteEditorView.configure(text)
        text.editorUndoManager = coordinator.editorUndoManager
        text.delegate = coordinator
        text.setFrameSize(NSSize(width: 320, height: 1))

        scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 320, height: 180))
        scroll.documentView = text

        window = EditorWindow(
            contentRect: scroll.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = scroll
        coordinator.textView = text
        coordinator.install(input, resetUndo: false)
        try #require(window.makeFirstResponder(text))
    }

    isolated deinit {
        window.close()
    }

    func install(source: String, id: String, epoch: Int) {
        let input = NoteEditorInput(id: NoteID(rawValue: id), source: source, epoch: epoch)
        coordinator.parent = changes.view(for: input, rendering: coordinator.rendersMarkdown)
        coordinator.update(input)
    }

    func type(_ input: String) {
        text.insertText(input, replacementRange: text.selectedRange())
    }

    func caret(at offset: Int) {
        text.setSelectedRange(NSRange(location: offset, length: 0))
    }

    @discardableResult
    func select(_ string: String) throws -> NSRange {
        let range = try range(of: string)
        text.setSelectedRange(range)
        return range
    }

    func range(of string: String) throws -> NSRange {
        let range = (text.string as NSString).range(of: string)
        try #require(range.location != NSNotFound)
        return range
    }

    func mark(_ input: String) {
        text.setMarkedText(
            input, selectedRange: NSRange(location: input.utf16.count, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    func key(
        _ characters: String, code: Int, modifiers: NSEvent.ModifierFlags = .command, repeating: Bool = false
    ) throws -> NSEvent {
        try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: characters,
                charactersIgnoringModifiers: characters, isARepeat: repeating, keyCode: UInt16(code)))
    }

    func copy(to board: NSPasteboard) -> Bool {
        let types = text.writablePasteboardTypes
        board.declareTypes(types, owner: nil)
        return text.writeSelection(to: board, types: types)
    }

    func paste(_ source: String, from board: NSPasteboard) -> Bool {
        board.clearContents()
        return board.setString(source, forType: .string) && text.readSelection(from: board)
    }
}

@MainActor
final class EditorChanges {
    private(set) var sources: [String] = []
    private(set) var counts: [(input: NoteEditorInput, count: Int)] = []
    private(set) var formatting: [(input: NoteEditorInput, formatting: NoteFormatting)] = []

    func view(for input: NoteEditorInput, rendering: Bool) -> NoteEditorView {
        NoteEditorView(
            input: input, rendersMarkdown: rendering, onSourceChange: { self.sources.append($0) },
            onCharacterCountChange: { self.counts.append(($0, $1)) },
            onFormattingChange: { self.formatting.append(($0, $1)) }, onReady: { _ in })
    }
}

final class EditorWindow: NSWindow {
    var pendingMouseUp: NSEvent?
    override var isKeyWindow: Bool { true }

    override func nextEvent(
        matching mask: NSEvent.EventTypeMask, until expiration: Date?, inMode mode: RunLoop.Mode,
        dequeue flag: Bool
    ) -> NSEvent? {
        // Polling AppKit's queue during tracking can stop the SwiftPM runner's main run loop.
        guard mask.contains(.leftMouseUp), let event = pendingMouseUp else {
            return super.nextEvent(matching: mask, until: expiration, inMode: mode, dequeue: flag)
        }
        if flag { pendingMouseUp = nil }
        return event
    }
}
