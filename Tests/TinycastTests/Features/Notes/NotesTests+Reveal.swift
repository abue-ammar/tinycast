import Foundation
import Testing
@testable import Tinycast

extension NotesSuite.NotesTests {
    @Test(arguments: [
        (5, 0, true, [1]), (3, 0, true, [0]), (1, 5, true, [0, 1]),
        (17, 0, true, [2, 3, 4]), ("# a\nb **c**\n```\ncode\n```\nd\n".utf16.count, 0, true, [6]),
        (5, 0, false, [])
    ])
    func revealsTouchedLinesAndEntireCodeBlocks(location: Int, length: Int, focused: Bool, lines: [Int]) {
        let markdown = NoteMarkdownParser.parse("# a\nb **c**\n```\ncode\n```\nd\n")
        let selection = NSRange(location: location, length: length)
        let revealed = NoteRevealPolicy.revealedLines(
            selection: selection, markdown: markdown, isFocused: focused)
        #expect(Array(revealed) == lines)
    }

    @Test func caretAtUnterminatedEndRevealsTheLastLine() {
        let markdown = NoteMarkdownParser.parse("a\nb")
        let selection = NSRange(location: 3, length: 0)
        let revealed = NoteRevealPolicy.revealedLines(
            selection: selection, markdown: markdown, isFocused: true)
        #expect(Array(revealed) == [1])
    }

    @Test(arguments: [
        ([1, 4], 0..<1, 0..<2, [0, 1, 2, 5]),
        ([1, 4], 1..<3, 1..<2, [1, 3]),
        ([1], 1..<2, 1..<4, [1, 2, 3])
    ])
    func editsShiftRevealedLinesAndRevealReplacementLines(
        before: [Int], oldLines: Range<Int>, newLines: Range<Int>, after: [Int]
    ) {
        #expect(
            NoteRevealPolicy.shifted(
                IndexSet(before), editedOldLines: oldLines, editedNewLines: newLines) == IndexSet(after))
    }

    @Test(arguments: [
        (2, 0, false, [], 4), (3, 0, false, [], 4), (2, 5, false, [1], 4),
        (3, 4, true, [1], 1), (3, 4, false, [1], 4), (2, 1, true, [], 4),
        (6, 9, false, [2], 6), (7, 0, false, [], 9), (11, 0, false, [], 13), (5, 0, false, [], 5)
    ])
    func caretSkipsHiddenBlockMarkers(
        proposed: Int, previous: Int, stepping: Bool, revealed: [Int], offset: Int
    ) {
        let markdown = NoteMarkdownParser.parse("a\n- b\n1. c\n# d\n")
        #expect(
            NoteRevealPolicy.restingCaret(
                proposed, from: previous, steppingByCharacter: stepping, markdown: markdown,
                revealed: IndexSet(revealed)) == offset)
    }

    @Test(arguments: [("a\r\n- b", 4, 5, [1], 1), ("- x", 1, 2, [0], 2)])
    func steppingLeftFromBulletContentStopsBeforeThePriorLineEnding(
        source: String, proposed: Int, previous: Int, revealed: [Int], offset: Int
    ) {
        #expect(
            NoteRevealPolicy.restingCaret(
                proposed, from: previous, steppingByCharacter: true,
                markdown: NoteMarkdownParser.parse(source),
                revealed: IndexSet(revealed)) == offset)
    }

    @Test(arguments: [(7, [], 8), (13, [], 12), (6, [], 6), (7, [1], 7)])
    func caretSnapsToTheNearestEdgeOfHiddenInlineDelimiters(proposed: Int, revealed: [Int], offset: Int) {
        let markdown = NoteMarkdownParser.parse("a\nTry **bold** text\n")
        #expect(
            NoteRevealPolicy.restingCaret(
                proposed, from: 0, steppingByCharacter: false, markdown: markdown,
                revealed: IndexSet(revealed)) == offset)
    }

    @Test(arguments: [(1, true, true), (2, true, false), (0, false, false)])
    func revealedBulletsKeepTheirMarkerHidden(line: Int, revealed: Bool, hidden: Bool) throws {
        let lines = NoteMarkdownParser.parse("a\n- b\n1. c\n# d\n").lines
        try #require(lines.indices.contains(line))
        #expect(NoteRevealPolicy.hidesMarker(of: lines[line], isRevealed: revealed) == hidden)
    }
}
