import AppKit
import Testing
@testable import Tinycast

extension NotesSuite.NotesEditorTests {
    static let everyConstruct = """
        # Heading
        Some **bold**, _italic_, ~~gone~~, `code` and [a link](https://example.com) or https://a.com.
        - bullet
            - nested
        1. first
        - [ ] open task
        - [x] done task
        > quoted
        ---
        ```swift
        let x = 1
        ```
        """

    @Test func restylingKeepsItsSourceAndNeverRegistersUndo() throws {
        let source = Self.everyConstruct
        let editor = try EditorFixture(source: source, rendering: true, id: "All.md")
        #expect(editor.text.string == source)
        #expect(!editor.undo.canUndo)

        editor.caret(at: source.utf16.count)
        #expect(!editor.undo.canUndo)
        #expect(editor.changes.sources.isEmpty)

        editor.coordinator.setRendersMarkdown(false)
        editor.coordinator.setRendersMarkdown(true)
        #expect(editor.text.string == source)
        #expect(!editor.undo.canUndo)
        #expect(editor.changes.sources.isEmpty)

        editor.type("!")
        editor.type("?")
        #expect(editor.changes.sources.count == 2)
        #expect(editor.changes.sources.last == editor.text.string)
    }

    @Test func movingTheCaretRevealsInlineMarkersInADimmedBodyFont() throws {
        let editor = try EditorFixture(
            source: "Title\n\nplain **bold** text", rendering: true, id: "Reveal.md")
        editor.caret(at: 0)
        let marker = try editor.range(of: "**").location
        let content = try editor.range(of: "bold").location
        let bold = try #require(editor.font(at: content))

        #expect(editor.font(at: marker)?.pointSize == 0.01)
        #expect(bold.fontDescriptor.symbolicTraits.contains(.bold))

        editor.caret(at: content)
        let markerColor = try #require(editor.color(at: marker))
        #expect(editor.font(at: marker)?.pointSize == NoteMarkdownTypography.body.pointSize)
        #expect(markerColor != NSColor.clear)
        #expect(markerColor != editor.color(at: content))
    }

    @Test func leavingAHeadingResetsTypingStyleAndLosingFocusHidesMarkers() throws {
        let editor = try EditorFixture(source: "# Big\n\nbody", rendering: true, id: "Heading.md", epoch: 2)
        editor.caret(at: 3)
        editor.caret(at: 8)

        let typing = editor.text.typingAttributes
        #expect(typing[.font] as? NSFont == NoteMarkdownTypography.body)
        #expect(typing.count == NoteMarkdownStyler.literal.count)

        try #require(editor.window.makeFirstResponder(nil))
        #expect(editor.coordinator.renderer.revealed.isEmpty)
        #expect(editor.font(at: 0)?.pointSize == 0.01)
    }

    @Test func addingAndRemovingAnOpeningFenceRestylesLaterLines() throws {
        let source = "top\nplain **b**\nend"
        let editor = try EditorFixture(source: source, rendering: true, id: "Fence.md")
        editor.caret(at: 0)
        editor.type("```\n")
        let bold = try editor.range(of: "**b**").location

        #expect(editor.font(at: bold) == NoteMarkdownTypography.codeBlock)
        #expect(editor.decoration(at: bold) != nil)

        editor.caret(at: 4)
        for _ in 0..<4 { editor.text.deleteBackward(nil) }
        let restored = try editor.range(of: "**b**").location
        #expect(editor.text.string == source)
        #expect(editor.decoration(at: restored) == nil)
        #expect(editor.font(at: restored)?.pointSize == 0.01)
    }

    @Test func undoRestylesAFormerListLine() throws {
        let source = "top\nplain **b**\nend"
        let editor = try EditorFixture(source: source, rendering: true, id: "Fence.md")
        editor.caret(at: 0)
        editor.type("- ")
        editor.caret(at: editor.length)
        #expect(editor.decoration(at: 0) != nil)

        editor.undo.undo()

        #expect(editor.text.string == source)
        #expect(editor.decoration(at: 0) == nil)
    }

    @Test func typingATableDelimiterRestylesEveryRowAsLiteralMonospacedText() throws {
        let rows = "intro\n| `a` | **b** |\n| `c` | d |\n| e | f |\n| g | h |\n| i | j |\nend"
        let editor = try EditorFixture(source: rows, rendering: true, id: "Fence.md", epoch: 2)
        editor.caret(at: 0)
        let code = try editor.range(of: "`a`").location
        #expect(editor.font(at: code)?.pointSize == 0.01)

        editor.caret(at: try editor.range(of: "| `c`").location)
        editor.type("| --- | --- |\n")
        editor.caret(at: 0)

        #expect(editor.font(at: code) == NoteMarkdownTypography.codeBlock)
        #expect(editor.font(at: try editor.range(of: "| i").location) == NoteMarkdownTypography.codeBlock)
        #expect(editor.text.string.contains("| `c` | d |"))
    }

    @Test func disablingRenderingLeavesOnlyLiteralAttributesAndStopsParsing() throws {
        let editor = try EditorFixture(source: Self.everyConstruct, rendering: true, id: "Off.md")
        editor.coordinator.setRendersMarkdown(false)
        let storage = try #require(editor.text.textStorage)
        let whole = NSRange(location: 0, length: storage.length)

        storage.enumerateAttributes(in: whole) { attributes, range, _ in
            #expect(attributes.count == 2, "Range \(range)")
            #expect(attributes[.font] as? NSFont == NoteMarkdownTypography.body, "Range \(range)")
            #expect(attributes[.noteBlockDecoration] == nil, "Range \(range)")
        }

        editor.caret(at: 3)
        #expect(editor.coordinator.renderer.markdown.lines.isEmpty)
    }

    @Test(
        arguments: [
            ("- bullet", .bullet(level: 0)), ("    - nested", .bullet(level: 1)),
            ("1. first", .ordered(level: 0, label: "1.")), ("- [x] done", .task(level: 0, checked: true)),
            ("> quoted", .quote(depth: 1)), ("---", .rule), ("```swift", .code(.top, language: "swift")),
            ("let x", .code(.middle, language: nil)), ("Some", nil)
        ] as [(String, NoteBlockDecoration.Shape?)])
    func blockDecorationsCarryTheirOwnDrawingData(line: String, shape: NoteBlockDecoration.Shape?) throws {
        let editor = try EditorFixture(source: Self.everyConstruct, rendering: true, id: "Blocks.md")
        editor.caret(at: 0)
        let offset = try editor.range(of: line).location

        #expect(editor.decoration(at: offset)?.shape == shape)
    }

    @Test func listMarkersStayNeutralGrayWhenRevealed() throws {
        let editor = try EditorFixture(source: Self.everyConstruct, rendering: true, id: "Blocks.md")
        editor.caret(at: 0)
        let bullet = try editor.range(of: "- bullet").location
        let ordered = try editor.range(of: "1. first").location
        let task = try editor.range(of: "- [ ] open").location
        var gray: CGColor?
        editor.text.effectiveAppearance.performAsCurrentDrawingAppearance {
            gray = NSColor(Theme.Colors.textSecondary).cgColor
        }
        let neutral = try #require(gray)
        #expect(editor.decoration(at: bullet)?.fill.cgColor == neutral)
        editor.caret(at: ordered + 4)
        #expect(editor.color(at: ordered)?.cgColor == neutral)
        editor.caret(at: task + 6)
        #expect(editor.color(at: task)?.cgColor == neutral)
    }

    @Test func movingBetweenBulletsKeepsTheirDotsAndIndent() throws {
        let editor = try EditorFixture(source: Self.everyConstruct, rendering: true, id: "Blocks.md")
        editor.caret(at: 0)
        let bullet = try editor.range(of: "- bullet").location
        let nested = try editor.range(of: "    - nested").location
        let rendered = try #require(editor.attribute(.paragraphStyle, at: bullet) as? NSParagraphStyle)
        let indent = rendered.headIndent

        editor.caret(at: bullet + 3)
        let revealed = try #require(editor.attribute(.paragraphStyle, at: bullet) as? NSParagraphStyle)
        #expect(editor.decoration(at: bullet)?.shape == .bullet(level: 0))
        #expect(revealed.headIndent == indent)
        #expect(revealed.firstLineHeadIndent == indent)

        editor.caret(at: try editor.range(of: "nested").location)
        #expect(editor.decoration(at: bullet)?.shape == .bullet(level: 0))
        #expect(editor.decoration(at: nested)?.shape == .bullet(level: 1))
    }
}

extension EditorFixture {
    func color(at offset: Int) -> NSColor? {
        attribute(.foregroundColor, at: offset) as? NSColor
    }
}
