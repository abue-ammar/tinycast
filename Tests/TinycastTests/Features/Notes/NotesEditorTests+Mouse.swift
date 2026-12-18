import AppKit
import Testing
@testable import Tinycast

extension NotesSuite.NotesEditorTests {
    @Test(arguments: [
        ("- ", true, false, true), ("- ", true, true, true),
        ("12. ", true, false, true), ("- [ ] ", true, false, true),
        ("## ", true, false, true), ("> ", true, false, true),
        ("12. ", true, true, false), ("- ", false, false, false)
    ])
    func clickingAtALineStartSkipsOnlyHiddenPrefixes(
        prefix: String, rendering: Bool, revealed: Bool, hidden: Bool
    ) throws {
        let intro = "Intro\n"
        let source = intro + prefix + "this"
        let editor = try EditorFixture(source: source, rendering: rendering, id: "Click.md", epoch: 0)
        if revealed { editor.caret(at: source.utf16.count) }
        let start = intro.utf16.count
        let line = try editor.firstLine(at: start).bounds

        try editor.click(CGPoint(x: line.minX - 1, y: line.midY))

        let expected = start + (hidden ? prefix.utf16.count : 0)
        #expect(editor.text.selectedRange() == NSRange(location: expected, length: 0))
        editor.text.insertText("like ", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(editor.text.string == intro + (hidden ? prefix + "like this" : "like " + prefix + "this"))
    }

    @Test(arguments: [(5, 6), (11, 10)])
    func clickingInsideAnInlineDelimiterLandsAtTheTextEdge(hit: Int, edge: Int) throws {
        let intro = "Intro\n"
        let editor = try EditorFixture(
            source: intro + "Try **bold** text", rendering: true, id: "Click.md", epoch: 0)
        let lineStart = intro.utf16.count
        let (line, bounds) = try editor.firstLine(at: lineStart)
        let point = CGPoint(x: bounds.minX + line.locationForCharacter(at: hit).x, y: bounds.midY)

        try editor.click(point)

        #expect(editor.text.selectedRange() == NSRange(location: lineStart + edge, length: 0))
    }

    @Test(arguments: ["\n", "\r\n"])
    func repeatedClicksAndArrowKeysSkipTheHiddenBulletAcrossLineEndings(terminator: String) throws {
        let intro = "Intro" + terminator
        let editor = try EditorFixture(source: intro + "- this", rendering: true, id: "Bullet.md", epoch: 0)
        let line = try editor.firstLine(at: intro.utf16.count).bounds
        let point = CGPoint(x: line.minX - 1, y: line.midY)
        let content = NSRange(location: intro.utf16.count + 2, length: 0)

        try editor.click(point)
        #expect(editor.text.selectedRange() == content)
        try editor.click(point)
        #expect(editor.text.selectedRange() == content)

        editor.text.moveLeft(nil)
        #expect(editor.text.selectedRange() == NSRange(location: "Intro".utf16.count, length: 0))
        editor.text.moveRight(nil)
        #expect(editor.text.selectedRange() == content)
    }
}

private extension EditorFixture {
    func firstLine(at offset: Int) throws -> (NSTextLineFragment, bounds: CGRect) {
        let fragments = try fragments()
        let fragment = try #require(fragments[offset])
        let line = try #require(fragment.textLineFragments.first)
        let origin = text.textContainerOrigin
        let frame = fragment.layoutFragmentFrame
        return (line, line.typographicBounds.offsetBy(dx: frame.minX + origin.x, dy: frame.minY + origin.y))
    }

    func click(_ point: CGPoint) throws {
        let location = text.convert(point, to: nil)
        let timestamp = ProcessInfo.processInfo.systemUptime
        let down = try #require(
            NSEvent.mouseEvent(
                with: .leftMouseDown, location: location, modifierFlags: [], timestamp: timestamp,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        let up = try #require(
            NSEvent.mouseEvent(
                with: .leftMouseUp, location: location, modifierFlags: [], timestamp: timestamp,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0))
        window.pendingMouseUp = up
        text.mouseDown(with: down)
        try #require(window.pendingMouseUp == nil)
    }
}
