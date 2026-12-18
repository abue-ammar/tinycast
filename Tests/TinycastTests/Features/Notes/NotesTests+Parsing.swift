import Foundation
import Testing
@testable import Tinycast

extension NotesSuite.NotesTests {
    // A literal paragraph separator in a test name splits VS Code’s test event stream.
    enum LineSample: String, CaseIterable {
        case trailingNewline = "a\nb\n"
        case crlf = "a\r\nb"
        case blankLines = "\n\n"
        case singleLine = "x"
        case mixedSeparators = "a\u{2029}b\rc"
    }

    @Test(arguments: LineSample.allCases)
    func lineRangesTileTheSourceLikeFoundation(_ sample: LineSample) {
        let source = sample.rawValue
        let text = source as NSString
        let ranges = NoteMarkdownParser.parse(source).lines.map(\.range)
        let expected = ranges.reduce(into: [NSRange]()) { lines, _ in
            let offset = lines.last.map(NSMaxRange) ?? 0
            lines.append(text.lineRange(for: NSRange(location: offset, length: 0)))
        }

        #expect(ranges == expected)
        #expect(ranges.last.map(NSMaxRange) == text.length)
    }

    @Test(
        arguments: [
            ("", [.blank]),
            ("a\n", [.paragraph, .blank]),
            (
                "para\n\n# One\n###### Six\n- a\n* b\n+ c\n1. d\n12) e\n- [ ] f\n- [x] g\n> q\n>> r\n---",
                [
                    .paragraph, .blank, .heading(level: 1), .heading(level: 6), .bullet, .bullet, .bullet,
                    .ordered(number: 1), .ordered(number: 12), .task(checked: false), .task(checked: true),
                    .quote(depth: 1), .quote(depth: 2), .rule
                ]
            ),
            (
                "- - -\n***\n___\n#hashtag\n####### seven\n3.14 pi\n-\n#",
                [.rule, .rule, .rule, .paragraph, .paragraph, .paragraph, .paragraph, .heading(level: 1)]
            ),
            (
                "-\n- \n*\n* \n+\n+ \n1.\n1. \n12)\n12) ",
                [
                    .paragraph, .bullet, .paragraph, .bullet, .paragraph, .bullet, .paragraph,
                    .ordered(number: 1), .paragraph, .ordered(number: 12)
                ]
            ),
            (
                "   ---\n    ---\n    # not a heading\n    > not a quote",
                [.rule, .paragraph, .paragraph, .paragraph]
            ),
            ("> > nested", [.quote(depth: 2)])
        ] as [(String, [NoteMarkdown.Line.Kind])])
    func recognizesBlockSyntax(source: String, kinds: [NoteMarkdown.Line.Kind]) {
        #expect(NoteMarkdownParser.parse(source).lines.map(\.kind) == kinds)
    }

    @Test func crlfBelongsToTheLineRangeButNotItsContent() throws {
        let heading = try #require(NoteMarkdownParser.parse("# Hi\r\nnext").lines.first)
        #expect(heading.range == NSRange(location: 0, length: 6))
        #expect(heading.contentRange == NSRange(location: 2, length: 2))
    }

    @Test func closingHashesRemainPartOfHeadingContent() throws {
        let source = "## Title ##"
        let heading = try #require(NoteMarkdownParser.parse(source).lines.first)
        #expect(heading.markerRange == NSRange(location: 0, length: 3))
        #expect((source as NSString).substring(with: heading.contentRange) == "Title ##")
    }

    @Test func checkboxRangesCaptureTheBracketTriple() throws {
        let source = "- [ ] a\n- [x] b\n- [X] c\n-[ ] d\n- [y] e\n  - [ ]"
        let lines = NoteMarkdownParser.parse(source).lines
        try #require(lines.count == 6)
        #expect(lines[0].checkboxRange == NSRange(location: 2, length: 3))
        #expect((source as NSString).substring(with: try #require(lines[1].checkboxRange)) == "[x]")
        #expect((source as NSString).substring(with: try #require(lines[2].checkboxRange)) == "[X]")
        #expect(lines[5].checkboxRange == NSRange(location: 43, length: 3))
        #expect(lines[3].kind == .paragraph)
        #expect(lines[4].kind == .bullet)
        #expect(lines[4].checkboxRange == nil)
        #expect((source as NSString).substring(with: try #require(lines[0].markerRange)) == "- [ ] ")
        #expect((source as NSString).substring(with: lines[0].contentRange) == "a")
    }

    @Test(arguments: [
        ("- a\n  - b\n    - c\n- d", [0, 1, 2, 0]),
        ("1. a\n    1. b\n\t- c", [0, 1, 1]),
        ("- a\n  - b\n\n  - c", [0, 1, 0, 1]),
        ("- a\n  - b\npara\n  - c", [0, 1, 0, 0])
    ])
    func listNestingFollowsIndentationAndParagraphBreaks(source: String, levels: [Int]) {
        #expect(NoteMarkdownParser.parse(source).lines.map(\.level) == levels)
    }

    @Test func fencesKeepTheirCodeLiteralAndTrackBlockBounds() throws {
        let markdown = NoteMarkdownParser.parse("```swift\n# not heading\n**x**\n````\nafter\n~~~\ncode")
        #expect(
            markdown.lines.map(\.kind) == [
                .fenceOpen(language: "swift"), .code, .code, .fenceClose, .paragraph,
                .fenceOpen(language: nil), .code
            ])
        try #require(markdown.lines.count >= 3)
        #expect(markdown.inlines(of: markdown.lines[2]).isEmpty)
        #expect(markdown.fenceBlocks == [0...3, 5...6])
        #expect(markdown.lines[0].markerRange == NSRange(location: 0, length: 8))
        #expect(markdown.lines[0].contentRange.length == 0)
    }

    @Test(
        arguments: [
            ("````\n~~~~\n```\n````", [.fenceOpen(language: nil), .code, .code, .fenceClose]),
            ("``` a`b", [.paragraph]), ("~~~ a`b", [.fenceOpen(language: "a`b")])
        ] as [(String, [NoteMarkdown.Line.Kind])])
    func fenceDelimitersAndInfoStringsMustMatch(source: String, kinds: [NoteMarkdown.Line.Kind]) {
        #expect(NoteMarkdownParser.parse(source).lines.map(\.kind) == kinds)
    }

    struct InlineContent: Equatable, Sendable {
        let kind: NoteMarkdown.Inline.Kind
        let text: String
    }

    @Test(
        arguments: [
            (
                "**a** _b_ ***c*** ~~d~~",
                [
                    .init(kind: .strong, text: "a"), .init(kind: .emphasis, text: "b"),
                    .init(kind: .strongEmphasis, text: "c"), .init(kind: .strikethrough, text: "d")
                ]
            ),
            (
                "**bold _both_**",
                [.init(kind: .strong, text: "bold _both_"), .init(kind: .emphasis, text: "both")]
            ),
            ("**open and * alone ~~no", []),
            ("snake_case_name", []),
            ("a * b * c", []),
            ("\\*not\\* *yes*", [.init(kind: .emphasis, text: "yes")]),
            ("``a ` **b**`` `c`", [.init(kind: .code, text: "a ` **b**"), .init(kind: .code, text: "c")]),
            ("`open **b**", [.init(kind: .strong, text: "b")]),
            (
                "see [**a** b](https://x.com/(y)) now",
                [
                    .init(kind: .link(destination: "https://x.com/(y)"), text: "**a** b"),
                    .init(kind: .strong, text: "a")
                ]
            ),
            ("![alt **x**](a.png)", []),
            ("[a](b c)", []),
            (
                "go https://a.com/x. or (http://b.org/p_(1)), ok",
                [
                    .init(kind: .autolink, text: "https://a.com/x"),
                    .init(kind: .autolink, text: "http://b.org/p_(1)")
                ]
            ),
            (
                "`https://a.com` [https://b.com](https://c.com) xhttps://d.com",
                [
                    .init(kind: .code, text: "https://a.com"),
                    .init(kind: .link(destination: "https://c.com"), text: "https://b.com")
                ]
            )
        ] as [(String, [InlineContent])])
    func recognizesInlineSyntaxAndKeepsLiteralText(source: String, expected: [InlineContent]) throws {
        let markdown = NoteMarkdownParser.parse(source)
        let line = try #require(markdown.lines.first)
        let text = source as NSString
        let spans = markdown.inlines(of: line).map {
            InlineContent(kind: $0.kind, text: text.substring(with: $0.contentRange))
        }
        #expect(spans == expected)
    }

    @Test func emphasisSeparatesItsMarkersFromContent() throws {
        let markdown = NoteMarkdownParser.parse("x **a** y")
        let line = try #require(markdown.lines.first)
        let span = try #require(markdown.inlines(of: line).first)
        #expect(span.markerRanges == [NSRange(location: 2, length: 2), NSRange(location: 5, length: 2)])
        #expect(span.range == NSRange(location: 2, length: 5))
    }

    @Test func linkMarkersCoverTheBracketAndBalancedDestination() throws {
        let source = "see [**a** b](https://x.com/(y)) now"
        let markdown = NoteMarkdownParser.parse(source)
        let line = try #require(markdown.lines.first)
        let link = try #require(markdown.inlines(of: line).first)
        #expect(link.markerRanges.map((source as NSString).substring(with:)) == ["[", "](https://x.com/(y))"])
    }

    @Test func tableRowsExtendThroughTheLastPipeRowAndKeepInlineSyntaxLiteral() {
        let source = "| Folder | Holds |\n| --- | :---: |\n| `App/` | **root** |\nnot | a row\n\n| after |"
        let markdown = NoteMarkdownParser.parse(source)
        #expect(markdown.lines.map(\.kind) == [.table, .table, .table, .table, .blank, .paragraph])
        #expect(markdown.lines.allSatisfy { markdown.inlines(of: $0).isEmpty })
    }

    @Test(
        arguments: [
            ("a | b\n:-- | --:\nc | d", [.table, .table, .table]),
            ("| a | b |\n| c | d |", [.paragraph, .paragraph]),
            ("| a | b |\n| --- |", [.paragraph, .paragraph]),
            ("```\n| a |\n| --- |\n```", [.fenceOpen(language: nil), .code, .code, .fenceClose]),
            ("- | a |\n| --- |", [.bullet, .paragraph])
        ] as [(String, [NoteMarkdown.Line.Kind])])
    func tablesRequireAMatchingDelimiterAndAnEligibleHeader(source: String, kinds: [NoteMarkdown.Line.Kind]) {
        #expect(NoteMarkdownParser.parse(source).lines.map(\.kind) == kinds)
    }

    @Test func inlineRangesUseUTF16Offsets() throws {
        let source = "🧑🏽‍💻 **e\u{301}** 👍🏻"
        let markdown = NoteMarkdownParser.parse(source)
        let line = try #require(markdown.lines.first)
        let span = try #require(markdown.inlines(of: line).first)
        #expect((source as NSString).substring(with: span.range) == "**e\u{301}**")
        #expect((source as NSString).substring(with: span.contentRange) == "e\u{301}")
    }

    @Test(arguments: [(0, 0), (2, 0), (3, 1), (6, 2), (7, nil)] as [(Int, Int?)])
    func lineLookupIncludesTerminatorsAndTrailingEmptyLine(offset: Int, line: Int?) {
        #expect(NoteMarkdownParser.parse("ab\ncd\n").lineIndex(at: offset) == line)
    }

    @Test(arguments: [(2, 0, 0..<1), (0, 3, 0..<1), (1, 3, 0..<2)])
    func lineIntersectionStopsBeforeTheEndOfTheSelection(location: Int, length: Int, lines: Range<Int>) {
        let markdown = NoteMarkdownParser.parse("ab\ncd\n")
        #expect(markdown.lineIndexes(intersecting: NSRange(location: location, length: length)) == lines)
    }
}
