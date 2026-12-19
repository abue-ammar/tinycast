import AppKit
import Testing
@testable import Tinycast

extension NotesSuite.NotesEditorTests {
    private static let fencedTasks = "- [ ] 🧑🏽‍💻 first\n* [X] done\n```md\n- [ ] code\n```\n~~~\n- [x] code\n~~~"

    @Test func fencedTasksStayLiteralAndTaskContentPreservesUnicode() throws {
        let source = Self.fencedTasks
        let tasks = NoteMarkdownParser.parse(source).lines.filter {
            if case .task = $0.kind { return true }
            return false
        }

        try #require(tasks.count == 2)
        #expect(tasks.last?.kind == .task(checked: true))
        let first = try #require(tasks.first)
        #expect((source as NSString).substring(with: first.contentRange) == "🧑🏽‍💻 first")
    }

    @Test func incompleteAndInlineBoxesStayLiteral() {
        let markdown = NoteMarkdownParser.parse("inline - [ ] task\n- [] task\n- [q] task")
        #expect(
            markdown.lines.allSatisfy {
                if case .task = $0.kind { return false }
                return true
            })
    }

    @Test func indentedCRLFTaskKeepsItsCheckboxOffset() throws {
        let lines = NoteMarkdownParser.parse("hello\r\n  + [ ] task\r\n").lines
        try #require(lines.count == 3)
        #expect(lines[1].checkboxRange == NSRange(location: 11, length: 3))
    }

    @Test func copyingRenderedTasksPreservesTheirOriginalMarkdown() throws {
        let source = Self.fencedTasks
        let editor = try EditorFixture(source: source, rendering: true, id: "Tasks.md")
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        #expect(editor.text.string == source)
        editor.text.selectAll(nil)

        #expect(editor.copy(to: board))
        #expect(board.string(forType: .string) == source)
    }

    @Test func clickingATaskCheckboxIsUndoableAndReturnContinuesItUnchecked() throws {
        let source = Self.fencedTasks
        let editor = try EditorFixture(source: source, rendering: true, id: "Tasks.md")
        let caret = try editor.range(of: "* [X] done").upperBound
        editor.caret(at: caret)
        let fragments = try editor.fragments()
        let first = try #require(fragments[0] as? NoteBlockLayoutFragment)
        let box = editor.checkboxFrame(first)

        #expect(editor.text.toggleTask(atContainerPoint: CGPoint(x: box.midX, y: box.midY)))
        #expect(editor.changes.sources.last?.hasPrefix("- [x] ") == true)
        #expect(editor.text.selectedRange() == NSRange(location: caret, length: 0))
        editor.undo.undo()
        #expect(editor.text.string == source)
        editor.undo.redo()
        #expect(editor.text.string.hasPrefix("- [x] "))

        editor.caret(at: try editor.range(of: "first").upperBound)
        editor.text.insertNewline(nil)
        #expect(editor.text.string.contains("first\n- [ ] \n"))
        editor.text.insertNewline(nil)
        #expect(editor.text.string.contains("first\n\n"))
    }

    @Test func secondCheckboxChangesOnlyItsStateAndLeavesCaretAndRevealAlone() throws {
        let source = "- [ ] first\n- [ ] second\nend"
        let editor = try EditorFixture(source: source, rendering: true, id: "Boxes.md", epoch: 2)
        let caret = NSRange(location: source.utf16.count, length: 0)
        editor.caret(at: caret.location)
        let fragments = try editor.fragments()
        let secondOffset = try editor.range(of: "- [ ] second").location
        let second = try #require(fragments[secondOffset] as? NoteBlockLayoutFragment)
        let frame = editor.checkboxFrame(second)
        let center = CGPoint(x: frame.midX, y: frame.midY)

        #expect(editor.text.toggleTask(atContainerPoint: center))
        #expect(editor.text.string == "- [ ] first\n- [x] second\nend")
        #expect(editor.text.selectedRange() == caret)
        #expect(!editor.coordinator.renderer.revealed.contains(1))
        editor.undo.undo()
        #expect(editor.text.string == source)
        #expect(!editor.text.toggleTask(atContainerPoint: CGPoint(x: center.x + 60, y: center.y)))
    }

    @Test func spaceAfterPreloadedBracketsPublishesTaskMarkdown() throws {
        let editor = try EditorFixture(source: "[]", rendering: true, id: "Tasks.md")
        editor.caret(at: 2)

        editor.type(" ")

        #expect(editor.text.string == "- [ ] ")
        #expect(editor.changes.sources.last == "- [ ] ")
    }

    @Test func spaceAfterBracketsPublishesTaskMarkdownAndKeepsFollowingTextVisible() throws {
        let editor = try EditorFixture(rendering: true, id: "Tasks.md")
        editor.type("[]")
        editor.type(" ")
        #expect(editor.text.string == "- [ ] ")
        #expect(editor.changes.sources.last == "- [ ] ")

        editor.type("new")
        #expect(editor.color(at: 6) == NoteMarkdownStyler.literal[.foregroundColor] as? NSColor)
    }

    @Test func bracketsInsideAnOpenFenceStayLiteralAndSwitchingNotesClearsUndo() throws {
        let editor = try EditorFixture(source: Self.fencedTasks, rendering: true, id: "Tasks.md")
        editor.text.selectAll(nil)
        editor.type("```\n[]")
        editor.type(" ")
        #expect(editor.text.string == "```\n[] ")

        editor.install(source: "plain", id: "Other.md", epoch: 2)
        #expect(!editor.undo.canUndo)
    }

    @Test func editingTaskAndCodeLinesKeepsTheCorrectDecorations() throws {
        let editor = try EditorFixture(source: Self.taskEditsSource, rendering: true, id: "Edits.md")
        editor.caret(at: 11)
        editor.type(" longer")
        editor.caret(at: editor.length)

        #expect(try editor.hasTaskDecoration(for: "- [ ]    "))
        #expect(try !editor.hasTaskDecoration(for: "literal"))

        editor.text.insertText("code", replacementRange: try editor.range(of: "literal"))
        #expect(try !editor.hasTaskDecoration(for: "- [ ] code"))
        editor.undo.undo()
        #expect(editor.text.string.contains("literal"))

        editor.text.insertText("plain", replacementRange: try editor.range(of: "```"))
        editor.caret(at: 0)
        #expect(try editor.hasTaskDecoration(for: "- [ ] literal"))
        editor.undo.undo()
        editor.caret(at: 0)
        #expect(try !editor.hasTaskDecoration(for: "- [ ] literal"))
    }

    @Test func typingATaskAtTheEndOfAnOpenFenceStaysLiteral() throws {
        let editor = try EditorFixture(source: Self.taskEditsSource, rendering: true, id: "Edits.md")
        editor.text.selectAll(nil)
        editor.type("```\n")
        editor.type("- [ ] hidden")
        editor.caret(at: 0)
        #expect(try !editor.hasTaskDecoration(for: "hidden"))
    }

    private static let taskEditsSource = "- [ ] first\n- [ ]    \n```\n- [ ] literal\n```\n- [x] last"
}

private extension EditorFixture {
    func hasTaskDecoration(for string: String) throws -> Bool {
        let lineStart = try (text.string as NSString).lineRange(for: range(of: string)).location
        if case .task = decoration(at: lineStart)?.shape { return true }
        return false
    }
}
