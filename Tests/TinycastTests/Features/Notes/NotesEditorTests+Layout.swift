import AppKit
import Testing
@testable import Tinycast

extension NotesSuite.NotesEditorTests {
    @Test(arguments: [false, true])
    func editingAndPastingChangeMeasuredHeightImmediately(rendering: Bool) throws {
        let editor = try EditorFixture(rendering: rendering, id: "Sizing.md", epoch: 0)
        let text = editor.text
        let empty = text.textHeight(upTo: .infinity)
        #expect(empty < text.frame.height)

        let lines = String(repeating: "A line of text\n", count: 20)
        editor.type(lines)
        let multiline = text.textHeight(upTo: .infinity)
        #expect(multiline > empty)

        editor.type(String(repeating: "wrapped words ", count: 80))
        let wrapped = text.textHeight(upTo: .infinity)
        #expect(wrapped > multiline)

        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        #expect(editor.paste("\n" + lines, from: board))
        #expect(text.textHeight(upTo: .infinity) > wrapped)

        text.selectAll(nil)
        text.deleteBackward(nil)
        #expect(text.textHeight(upTo: .infinity) == empty)
    }

    @Test(
        arguments: [
            "Ideas:\n- First\n- Second\n- Third",
            [
                "# Title", "Intro", "", "## Section", "- item", "- [ ] task", "1. one", "> quote", "---",
                "```",
                "let x = 1", "```", "| a | b |", "| --- | --- |", "| 1 | 2 |", "", "last"
            ].joined(separator: "\n"),
            "a\n- b\n"
        ], [true, false])
    func measuresTheFullHeightAfterEachEditBeforeDrawing(source: String, rendering: Bool) throws {
        let editor = try EditorFixture(source: source, rendering: rendering, id: "Heights.md", epoch: 0)
        let text = editor.text
        let limit = Theme.Size.noteWindowMaxHeight
        for edit in HeightEdit.allCases {
            switch edit {
            case .typeAtEnd:
                editor.caret(at: editor.length)
                editor.type("x")
            case .returnAtEnd:
                text.insertNewline(nil)
            case .returnInMiddle:
                editor.caret(at: editor.length / 2)
                text.insertNewline(nil)
            case .typeInMiddle:
                editor.type("y")
            case .deleteInMiddle, .deleteAtLineStart, .deleteAgain:
                text.deleteBackward(nil)
            case .returnAtStart:
                editor.caret(at: 0)
                text.insertNewline(nil)
            case .undo:
                editor.undo.undo()
            case .switchNote:
                editor.install(source: source, id: "Other.md", epoch: 0)
            case .deleteAll:
                text.selectAll(nil)
                text.deleteBackward(nil)
            }
            let measured = text.textHeight(upTo: limit)
            let laidOut = try editor.fullLayoutHeight()
            #expect(measured == laidOut, "\(edit)")
        }
    }

    @Test func heightMeasurementStopsOnceItPassesTheWindowLimit() throws {
        let editor = try EditorFixture(
            source: String(repeating: "- Item\n", count: 60), rendering: true, id: "Long.md", epoch: 0)
        let limit = Theme.Size.noteWindowMaxHeight

        let measured = editor.text.textHeight(upTo: limit)

        #expect(measured >= limit)
        #expect(try measured < editor.fullLayoutHeight())
    }

    @Test func consecutiveCheckboxesHaveRoomBetweenThem() throws {
        let editor = try EditorFixture(source: Self.taskSpacingSource, rendering: true, id: "Spacing.md")
        editor.caret(at: editor.length)
        let second = try editor.range(of: "- [x] second").location
        let fragments = try editor.fragments()
        let firstTask = try #require(fragments[0] as? NoteBlockLayoutFragment)
        let secondTask = try #require(fragments[second] as? NoteBlockLayoutFragment)
        let firstBox = editor.checkboxFrame(firstTask)
        let secondBox = editor.checkboxFrame(secondTask)

        #expect(secondBox.minY - firstBox.maxY >= Theme.Spacing.md)
    }

    @Test(arguments: ["- [ ] first", "- [x] second"])
    func tasksUseParagraphSpacingAndKeepNativeLineSpacing(line: String) throws {
        let editor = try EditorFixture(source: Self.taskSpacingSource, rendering: true, id: "Spacing.md")
        editor.caret(at: editor.length)
        let offset = try editor.range(of: line).location
        let style = try #require(editor.attribute(.paragraphStyle, at: offset) as? NSParagraphStyle)

        #expect(style.paragraphSpacing == Theme.Spacing.md)
        #expect(style.lineSpacing == 0)
    }

    @Test(arguments: [0, 6, 12])
    func listItemsHaveTheSameSpacingAsTasks(offset: Int) throws {
        let editor = try EditorFixture(
            source: "- one\n- two\n1. three\n2. four", rendering: true, id: "Lists.md", epoch: 2)
        editor.caret(at: editor.length)
        let style = try #require(editor.attribute(.paragraphStyle, at: offset) as? NSParagraphStyle)

        #expect(style.paragraphSpacing == Theme.Spacing.md)
    }

    @Test func emptyBulletKeepsItsDotHeightFontAndSpacing() throws {
        let editor = try EditorFixture(
            source: "- first\n- \n- third", rendering: true, id: "EmptyBullet.md", epoch: 3)
        editor.caret(at: 14)
        let fragments = try editor.fragments()
        let first = try #require(fragments[0]?.textLineFragments.first)
        let empty = try #require(fragments[8]?.textLineFragments.first)

        #expect(empty.typographicBounds.height == first.typographicBounds.height)
        #expect(editor.decoration(at: 8)?.shape == .bullet(level: 0))
        #expect(editor.font(at: 8) == NoteMarkdownTypography.body)
        #expect(
            (editor.attribute(.paragraphStyle, at: 8) as? NSParagraphStyle)?.paragraphSpacing
                == Theme.Spacing.md)

        editor.caret(at: 10)
        #expect(editor.decoration(at: 8)?.shape == .bullet(level: 0))
    }

    @Test func revealingAndRemovingATaskMarkerUpdatesParagraphSpacing() throws {
        let source = Self.taskSpacingSource
        let editor = try EditorFixture(source: source, rendering: true, id: "Spacing.md", epoch: 4)
        editor.caret(at: editor.length)
        let plain = try editor.range(of: "plain").location
        let code = try editor.range(of: "- [ ] code").location
        #expect(editor.attribute(.paragraphStyle, at: plain) == nil)
        #expect((editor.attribute(.paragraphStyle, at: code) as? NSParagraphStyle)?.paragraphSpacing == 0)

        editor.caret(at: 3)
        #expect(
            (editor.attribute(.paragraphStyle, at: 0) as? NSParagraphStyle)?.paragraphSpacing
                == Theme.Spacing.md)
        editor.text.setSelectedRange(NSRange(location: 0, length: 6))
        editor.type("")
        #expect(editor.attribute(.paragraphStyle, at: 0) == nil)

        editor.undo.undo()
        #expect(editor.text.string == source)
    }

    @Test(arguments: ["- bullet", "1. first", "- [ ] open", "> quoted", "---", "```swift", "let x"])
    func blockLinesUseDrawingFragments(line: String) throws {
        let editor = try EditorFixture(source: Self.everyConstruct, rendering: true, id: "Blocks.md")
        editor.caret(at: 0)
        let offset = try editor.range(of: line).location
        let fragments = try editor.fragments()

        #expect(try #require(fragments[offset]) is NoteBlockLayoutFragment)
    }

    @Test func paragraphsUsePlainFragmentsAndNestedItemsDrawBackToTheContainerEdge() throws {
        let editor = try EditorFixture(source: Self.everyConstruct, rendering: true, id: "Blocks.md")
        editor.caret(at: 0)
        let fragments = try editor.fragments()
        let paragraphOffset = try editor.range(of: "Some").location
        let nestedOffset = try editor.range(of: "    - nested").location
        let paragraph = try #require(fragments[paragraphOffset])
        let nested = try #require(fragments[nestedOffset])
        let container = try #require(editor.text.textContainer)

        #expect(!(paragraph is NoteBlockLayoutFragment))
        #expect(nested.renderingSurfaceBounds.minX <= -2 * Theme.Size.markdownListMarker)
        #expect(nested.renderingSurfaceBounds.width >= container.size.width)
    }

    @Test func consecutiveCodeFragmentsAbut() throws {
        let editor = try EditorFixture(source: Self.everyConstruct, rendering: true, id: "Blocks.md")
        editor.caret(at: 0)
        let fragments = try editor.fragments()
        let fenceOffset = try editor.range(of: "```swift").location
        let codeOffset = try editor.range(of: "let x").location
        let fence = try #require(fragments[fenceOffset])
        let code = try #require(fragments[codeOffset])

        #expect(fence.layoutFragmentFrame.maxY == code.layoutFragmentFrame.minY)
    }

    @Test func taskDrawingSurfaceContainsItsCheckbox() throws {
        let editor = try EditorFixture(source: Self.everyConstruct, rendering: true, id: "Blocks.md")
        editor.caret(at: 0)
        let offset = try editor.range(of: "- [ ] open").location
        let fragments = try editor.fragments()
        let task = try #require(fragments[offset] as? NoteBlockLayoutFragment)
        let box = NoteCheckboxGeometry.rect(
            level: 0, firstLineHeight: task.firstLine.height,
            bodyPointSize: NoteMarkdownTypography.body.pointSize)

        #expect(task.renderingSurfaceBounds.offsetBy(dx: task.layoutFragmentFrame.minX, dy: 0).contains(box))
    }

    @Test func listMarkersAndCheckboxHitTestFollowAWrappedFirstWord() throws {
        let word = String(repeating: "wrap", count: 40)
        let editor = try EditorFixture(
            source: "- \(word)\n- [ ] \(word)\n1. \(word)", rendering: true, id: "LongWords.md", epoch: 0)
        let taskOffset = try editor.range(of: "- [ ]").location
        let orderedOffset = try editor.range(of: "1. ").location
        let fragments = try editor.fragments()
        let bullet = try #require(fragments[0] as? NoteBlockLayoutFragment)
        let task = try #require(fragments[taskOffset] as? NoteBlockLayoutFragment)
        let ordered = try #require(fragments[orderedOffset] as? NoteBlockLayoutFragment)
        try #require([bullet, task, ordered].allSatisfy { $0.textLineFragments.count > 1 })

        #expect(bullet.textLineFragments[0].typographicBounds.height < 1)
        #expect(bullet.firstLine == bullet.textLineFragments[1].typographicBounds)
        let orderedText = ordered.textLineFragments[1]
        #expect(ordered.firstBaseline == orderedText.typographicBounds.minY + orderedText.glyphOrigin.y)

        let taskText = task.textLineFragments[1].typographicBounds
        let box = NoteCheckboxGeometry.rect(
            level: 0, firstLineHeight: taskText.height, bodyPointSize: NoteMarkdownTypography.body.pointSize)
        let lowerEdge = CGPoint(x: box.midX, y: task.layoutFragmentFrame.minY + taskText.minY + box.maxY - 1)
        #expect(editor.text.toggleTask(atContainerPoint: lowerEdge))
        #expect(editor.changes.sources.last?.contains("- [x] ") == true)
    }

    private static let taskSpacingSource = "- [ ] first\n- [x] second\nplain\n```\n- [ ] code\n```"

    private enum HeightEdit: CaseIterable {
        case typeAtEnd, returnAtEnd, returnInMiddle, typeInMiddle
        case deleteInMiddle, deleteAtLineStart, deleteAgain, returnAtStart, undo, switchNote, deleteAll
    }
}

extension EditorFixture {
    func attribute(_ key: NSAttributedString.Key, at offset: Int) -> Any? {
        guard let storage = text.textStorage, offset < storage.length else { return nil }
        return storage.attribute(key, at: offset, effectiveRange: nil)
    }

    func font(at offset: Int) -> NSFont? {
        attribute(.font, at: offset) as? NSFont
    }

    func decoration(at offset: Int) -> NoteBlockDecoration? {
        attribute(.noteBlockDecoration, at: offset) as? NoteBlockDecoration
    }

    func fragments() throws -> [Int: NSTextLayoutFragment] {
        let layout = try #require(text.textLayoutManager)
        let content = try #require(text.textContentStorage)
        let document = content.documentRange.location
        var fragments: [Int: NSTextLayoutFragment] = [:]
        layout.enumerateTextLayoutFragments(from: document, options: [.ensuresLayout]) { fragment in
            let offset = content.offset(from: document, to: fragment.rangeInElement.location)
            fragments[offset] = fragment
            return true
        }
        return fragments
    }

    func fullLayoutHeight() throws -> CGFloat {
        let layout = try #require(text.textLayoutManager)
        layout.ensureLayout(for: layout.documentRange)
        var bottom: CGFloat?
        layout.enumerateTextLayoutFragments(from: layout.documentRange.endLocation, options: [.reverse]) {
            bottom = $0.layoutFragmentFrame.maxY
            return false
        }
        if let bottom { return bottom + text.textContainerInset.height * 2 }
        try #require(text.string.isEmpty)
        return text.textContainerInset.height * 2
    }

    func checkboxFrame(_ fragment: NoteBlockLayoutFragment) -> CGRect {
        let line = fragment.firstLine
        return NoteCheckboxGeometry.rect(
            level: 0, firstLineHeight: line.height, bodyPointSize: NoteMarkdownTypography.body.pointSize
        ).offsetBy(dx: 0, dy: fragment.layoutFragmentFrame.minY + line.minY)
    }
}
