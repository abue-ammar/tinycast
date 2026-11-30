import Foundation
import Testing

@testable import Tinycast

extension AIChatTests {
    // MARK: Blocks

    @Test func aHeadingAListAndAnOpenStreamingFenceBecomeBlocks() throws {
        let blocks = MarkdownBlock.parse("# Heading\n\n- first\n- [x] done\n\n```swift\nlet answer = 42")
        try #require(blocks.count == 3)
        #expect(blocks.first == .heading(level: 1, text: "Heading"))
        #expect(
            blocks.last == .code(language: "swift", text: "let answer = 42"),
            "an open fence closes at the end")
    }

    nonisolated private static let blockCases: [(source: String, blocks: [MarkdownBlock])] = [
        (
            "| Name | Qty |\n|:-----|----:|\n| a \\| b | 1 |\n| short |",
            [
                .table(
                    .init(
                        header: ["Name", "Qty"], alignments: [.leading, .trailing],
                        rows: [["a \\| b", "1"], ["short", ""]]))
            ]
        ),
        ("prose\n---", [.paragraph("prose"), .rule]),
        (
            "> quoted\n> - item\nlazy",
            [
                .quote([
                    .paragraph("quoted"),
                    .bulletList([.init(blocks: [.paragraph("item\nlazy")], checked: nil)])
                ])
            ]
        ),
        (
            "- parent\n  - child\n- [ ] open\n- [x] closed\n\n3. three\n4. four",
            [
                .bulletList([
                    .init(
                        blocks: [
                            .paragraph("parent"),
                            .bulletList([.init(blocks: [.paragraph("child")], checked: nil)])
                        ],
                        checked: nil),
                    .init(blocks: [.paragraph("open")], checked: false),
                    .init(blocks: [.paragraph("closed")], checked: true)
                ]),
                .numberedList(
                    start: 3,
                    items: [
                        .init(blocks: [.paragraph("three")], checked: nil),
                        .init(blocks: [.paragraph("four")], checked: nil)
                    ])
            ]
        ),
        (
            "- a\n\n  b\n- c",
            [
                .bulletList([
                    .init(blocks: [.paragraph("a"), .paragraph("b")], checked: nil),
                    .init(blocks: [.paragraph("c")], checked: nil)
                ])
            ]
        ),
        (
            "# C#\n## Title ##\n####### seven",
            [.heading(level: 1, text: "C#"), .heading(level: 2, text: "Title"), .paragraph("####### seven")]
        ),
        ("text\n2. two", [.paragraph("text\n2. two")]),
        (
            "text\n1. one",
            [
                .paragraph("text"),
                .numberedList(start: 1, items: [.init(blocks: [.paragraph("one")], checked: nil)])
            ]
        ),
        ("~~~\nlet x = `y`\n~~~\nafter", [.code(language: nil, text: "let x = `y`"), .paragraph("after")]),
        ("````\n```\n````", [.code(language: nil, text: "```")]),
        ("one\ntwo\n\nthree", [.paragraph("one\ntwo"), .paragraph("three")])
    ]

    /// Tables, rules, lazy quotes, nested and task lists, fences and CommonMark's heading edges.
    @Test(arguments: blockCases)
    func markdownParsesBlocksTheWayCommonMarkDoes(_ source: String, _ blocks: [MarkdownBlock]) {
        #expect(MarkdownBlock.parse(source) == blocks)
    }

    // MARK: Math

    @Test func inlineMathIsFoundWhilePricesAnEscapedDollarAndCodeStayText() {
        #expect(
            MarkdownMath.pieces(of: #"Roots \(x^2\) and $y$, at $5 or $10, \$3, `$z$`."#) == [
                .text("Roots "), .math(tex: "x^2", display: false, source: #"\(x^2\)"#), .text(" and "),
                .math(tex: "y", display: false, source: "$y$"), .text(#", at $5 or $10, \$3, `$z$`."#)
            ])
    }

    @Test(arguments: ["US$5 and US$6", "$x$5"])
    func aDollarPairAroundProseOrBeforeADigitIsCurrency(_ text: String) {
        #expect(MarkdownMath.pieces(of: text) == [.text(text)])
    }

    @Test func anEquationStillStreamingInShowsAsItsSource() {
        #expect(
            MarkdownMath.pieces(of: #"so \(x + \frac{1}{"#) == [.text("so "), .unclosed(#"\(x + \frac{1}{"#)])
    }

    /// A formula that won't typeset stays its source.
    @Test func aFormulaIsOneCharacterInEmphasisOrALinkAndKeepsTheLink() {
        let inline = MarkdownBlock.inline(#"**Bold \(x\)** and $\foo$ and [$y$](https://example.com)"#)
        #expect(String(inline.characters) == "Bold \u{FFFC} and $\\foo$ and \u{FFFC}")
        #expect(inline.runs.compactMap { $0[MathFormula.Attribute.self]?.source } == [#"\(x\)"#, "$y$"])
        #expect(inline.runs.contains { $0[MathFormula.Attribute.self] != nil && $0.link != nil })
    }

    @Test func displayMathTakesItsLinesWithTheirDelimitersAndTheProseAroundItStaysProse() throws {
        let blocks = MarkdownBlock.parse("The formula:\n$$\nx = \\frac{a}{b}\n$$\nwhere $b \\ne 0$.")
        try #require(blocks.count == 3)
        guard case .math(let formula) = blocks[1] else {
            Issue.record("a $$ block splits its paragraph, got \(blocks)")
            return
        }
        #expect(formula.display)
        #expect(formula.source == "$$\nx = \\frac{a}{b}\n$$")
        #expect(blocks[0] == .paragraph("The formula:"))
        #expect(blocks[2] == .paragraph("where $b \\ne 0$."))
    }

    /// Outside the subset, unclosed, followed by prose on its line, or inside a fence.
    @Test(
        arguments: [
            (#"\[ \unknown{x} \]"#, [.code(language: "latex", text: #"\unknown{x}"#)]),
            ("$$\n\\frac{a}{b", [.paragraph("$$\n\\frac{a}{b")]),
            ("$$x$$ is small", [.paragraph("$$x$$ is small")]),
            ("```\n$$x$$\n```", [.code(language: nil, text: "$$x$$")])
        ] as [(String, [MarkdownBlock])])
    func displayMathThatCannotRenderIsNotAMathBlock(_ source: String, _ blocks: [MarkdownBlock]) {
        #expect(MarkdownBlock.parse(source) == blocks)
    }

    nonisolated private static let supportedTeX = [
        #"\frac{-b \pm \sqrt{b^2 - 4ac}}{2a}"#, #"\sum_{i=1}^{n} i"#, #"\int_0^\infty e^{-x^2}\,dx"#,
        #"\lim_{x \to 0} \frac{\sin x}{x}"#, #"\left( \frac{a}{b} \right)^2"#, #"\binom{n}{k}"#,
        #"\begin{pmatrix} a & b \\ c & d \end{pmatrix}"#, #"\sqrt[3]{8}"#, #"f''(x)"#,
        #"\begin{cases} x & \text{if } x > 0 \\ -x & \text{else} \end{cases}"#,
        #"\begin{aligned} a &= b \\ &= c \end{aligned}"#, #"\mathbb{R}^n \vec{v} \hat{x}"#,
        #"\boxed{x = 5} \overline{AB} \not= \operatorname{rank}(A)"#,
        "a & b", #"a \\ b"#
    ]

    /// A top-level `&` or `\\` lays out as aligned or gathered rows.
    @Test(arguments: supportedTeX)
    func theSupportedSubsetTypesets(_ tex: String) {
        #expect(MathNode.parse(tex) != nil)
    }

    @Test(arguments: [
        #"\foo{x}"#, "x^2^3", #"\frac{1}{"#, #"\left( x"#, #"\begin{tikzcd}\end{tikzcd}"#,
        String(repeating: "{", count: 60) + String(repeating: "}", count: 60),
        String(repeating: "x", count: MathNode.maximumLength + 1)
    ])
    func anythingElseIsRefusedAndShowsAsSource(_ tex: String) {
        #expect(MathNode.parse(tex) == nil)
    }

    @Test func lettersTakeTheMathItalicAndMathbbItsDoubleStruckForm() {
        #expect(
            MathNode.parse(#"\alpha x \mathbb{R}"#)
                == .row([.symbol("𝛼", .ord), .symbol("𝑥", .ord), .row([.symbol("ℝ", .ord)])]))
    }

    nonisolated private static let arrivingMath:
        [(source: String, midStream: Bool, blocks: [MarkdownBlock])] = [
            ("The formula:\n$$\n\\frac{a}{b", true, [.paragraph("The formula:"), .pendingMath]),
            (
                "The formula:\n$$\n\\frac{a}{b", false,
                [.paragraph("The formula:"), .paragraph("$$\n\\frac{a}{b")]
            ),
            ("Roots \\(x + \\frac{1}{", true, [.paragraph("Roots ")]),
            ("\\(x", true, []),
            ("Roots \\(x + \\frac{1}{", false, [.paragraph("Roots \\(x + \\frac{1}{")]),
            ("It costs $5 and $x", true, [.paragraph("It costs $5 and $x")]),
            ("A stray \\( here\n\nMore \\(y", true, [.paragraph("A stray \\( here"), .paragraph("More ")]),
            ("$$\nx\n\nafter", true, [.paragraph("$$\nx"), .paragraph("after")]),
            ("Text\n$$\nx = \\frac{a}{b}.\n", true, [.paragraph("Text"), .pendingMath]),
            ("$$\nx\n\n", true, [.pendingMath]),
            ("Roots \\(x +\n", true, [.paragraph("Roots ")]),
            (
                "Text\n$$\nx = \\frac{a}{b}.\n", false,
                [.paragraph("Text"), .paragraph("$$\nx = \\frac{a}{b}.")]
            ),
            (
                "- item\n  $$\n  x", true,
                [.bulletList([.init(blocks: [.paragraph("item"), .pendingMath], checked: nil)])]
            ),
            (
                "- a\n  $$\n  x\n- b", true,
                [
                    .bulletList([
                        .init(blocks: [.paragraph("a"), .paragraph("$$\nx")], checked: nil),
                        .init(blocks: [.paragraph("b")], checked: nil)
                    ])
                ]
            ),
            ("## Area \\(\\pi r", true, [.heading(level: 2, text: "Area ")]),
            (
                "| A | B |\n| - | - |\n| 1 | \\(x", true,
                [.table(.init(header: ["A", "B"], alignments: [.leading, .leading], rows: [["1", ""]]))]
            )
        ]

    /// A lone dollar may be a price, so nothing after it is ever held back.
    @Test(arguments: arrivingMath)
    func mathStillArrivingIsHeldBackOnlyAtTheEnd(
        _ source: String, _ midStream: Bool, _ blocks: [MarkdownBlock]
    ) {
        #expect(MarkdownBlock.parse(source, midStream: midStream) == blocks)
    }

    @Test func anEquationThatHasClosedRendersMidStream() throws {
        let first = try #require(MarkdownBlock.parse("$$x$$", midStream: true).first)
        guard case .math = first else {
            Issue.record("a closed display equation is math mid-stream, got \(first)")
            return
        }
        #expect(MarkdownBlock.inline("Roots \\(x\\)").runs.contains { $0[MathFormula.Attribute.self] != nil })
    }

    @Test func findSearchesTheProseNeverAnEquationsSource() {
        let message = ChatMessage(role: .assistant, text: "apple $a$\n\n$$apple$$\n\napple")
        #expect(ChatFindIndex.occurrences(of: "apple", in: [message]).count == 2)
    }

    @Test func findSkipsAnEquationStillArrivingAndSearchesItsSourceOnceFinished() {
        var message = ChatMessage(role: .assistant, text: "apple\n$$\napple", state: .streaming)
        #expect(ChatFindIndex.occurrences(of: "apple", in: [message]).count == 1)
        message.state = .complete
        #expect(ChatFindIndex.occurrences(of: "apple", in: [message]).count == 2)
    }

    @Test func onlyTheLastSegmentOfAStreamingReplyIsStillArriving() {
        var finished = ChatMessage(role: .assistant, text: "apple\n$$\napple", state: .streaming)
        finished.state = .complete
        let streaming = ChatMessage(role: .assistant, text: "", state: .streaming)
        #expect(!finished.isArriving(segmentAt: 0, of: 1))
        #expect(streaming.isArriving(segmentAt: 1, of: 2))
        #expect(!streaming.isArriving(segmentAt: 0, of: 2))
    }

    // MARK: Choices

    @Test func aFencesLinesAreTheChoicesAndTheFenceNeverShowsAsProse() {
        let split = ChatChoices.split(
            "Which one?\n\n```choices\n- Summarise it\n2. Translate it\n\n```\nThanks.")
        #expect(split.choices == ["Summarise it", "Translate it"])
        #expect(split.text == "Which one?\n\nThanks.")
    }

    nonisolated private static let choiceLists: [(reply: String, choices: [String], text: String?)] = [
        ("Pick:\n```choices\nA\nB", ["A", "B"], "Pick:"),
        (
            "Here are a few ways I can help:\n\n* Open it\n\nchoices\n\n- Open Quick AI\n- Open AI Chat\n",
            ["Open Quick AI", "Open AI Chat"], "Here are a few ways I can help:\n\n* Open it"
        ),
        ("**Choices:**\n1. Yes\n2. No", ["Yes", "No"], nil),
        (
            "```markdown\n- Intro\n```\n```\nchoices\n1. Open it\n2. Close it\n```\n```",
            ["Open it", "Close it"], "```markdown\n- Intro\n```"
        ),
        ("Intro\n```\nchoices\n- A", ["A"], "Intro"),
        ("Pick:\n```choices\nA\nB\n```\n```", ["A", "B"], "Pick:"),
        ("Use:\n```swift\nlet a = 1\n```\n\n```choices\nA\n```", ["A"], "Use:\n```swift\nlet a = 1\n```"),
        ("````markdown\n```\n````\n```choices\nA\n```", ["A"], "````markdown\n```\n````"),
        ("````markdown\n```\n````\nchoices\n- A\n- B", ["A", "B"], "````markdown\n```\n````")
    ]

    /// Apple Intelligence writes no fence, only a `choices` label over a closing list.
    @Test(arguments: choiceLists)
    func aChoiceListComesOutOfTheReply(_ reply: String, _ choices: [String], _ text: String?) {
        let split = ChatChoices.split(reply)
        #expect(split.choices == choices)
        if let text { #expect(split.text == text) }
    }

    @Test(arguments: [
        "Use this:\n```swift\nlet choices = 1\n```", "Say ```choices``` to me",
        "```python\nx = 1\nchoices\n- a",
        "choices\n- A\n- B\n\nThat is all.", "Your choices matter.\n- A"
    ])
    func whatOnlyLooksLikeAChoiceListIsNotOne(_ reply: String) {
        #expect(ChatChoices.split(reply).choices.isEmpty)
    }

    @Test func anExampleOfTheLabelInsideALanguageFenceStaysCode() {
        let example = "```markdown\nchoices\n- A\n- B\n```"
        let split = ChatChoices.split(example)
        #expect(split.choices.isEmpty)
        #expect(split.text == example)
    }

    // MARK: References and citations

    @Test func referencesAreTheLinksAReplyCites() throws {
        let reply = """
            See [the Swift book](https://www.swift.org/documentation/tspl/) and \
            https://forums.swift.org/t/example/42. Also https://www.swift.org/documentation/tspl.

            ```sh
            curl https://example.com/not-a-source
            ```
            """
        let references = ChatReferences.extract(from: reply)
        #expect(references.count == 2, "a page cited twice is one source")
        let first = try #require(references.first)
        #expect(first.title == "the Swift book")
        #expect(first.host == "swift.org")
        #expect(
            references.last?.url.absoluteString == "https://forums.swift.org/t/example/42", "no full stop")
        #expect(
            !references.contains { $0.host == "example.com" }, "a URL inside a code sample is not a source")
    }

    @Test func plainProseCitesNothing() {
        #expect(ChatReferences.extract(from: "No links here.").isEmpty)
    }

    @Test func aCitationLandsAfterTheFullStopOfTheSentenceThatCitedIt() throws {
        let text = MarkdownBlock.inline(
            "Read [the guide](https://example.com/guide) first. Then see https://example.org/faq.")
        let numbers = ChatReferences.numbers(
            for: ChatReferences.extract(from: "[g](https://example.com/guide) https://example.org/faq"))
        let anchors = ChatCitations.anchors(in: text, numbers: numbers)
        let plain = String(text.characters)
        let firstSentence = try #require(plain.range(of: "first."))
        #expect(anchors.map(\.number) == [1, 2], "each source is numbered as its chip is")
        #expect(
            anchors.map(\.offset) == [
                plain.distance(from: plain.startIndex, to: firstSentence.upperBound), plain.count
            ])
        #expect(
            ChatCitations.anchors(in: text, numbers: [:]).isEmpty, "a reply with no sources gets no numbers")
    }

    // MARK: Find

    @Test func findStopsAtEveryWordInReadingOrderThinkingFirst() throws {
        let (messages, reply) = Self.appleChat()
        let find = ChatFindState()
        find.query = " apple "
        let found = find.occurrences(in: messages)
        try #require(found.count == 5, "every word is a stop of its own, not every message")
        #expect(found.map(\.messageID) == [messages[0].id] + Array(repeating: reply.id, count: 4))
        #expect(found[1].leaf == [0])
        #expect(found[2].leaf == [1, 0])
        #expect(found[3] == ChatFindOccurrence(messageID: reply.id, leaf: [1, 0], index: 1))
        #expect(found[4].leaf == [1, 1, 0, 0])
    }

    @Test func identicalTableCellsAreTwoMatches() {
        let table = ChatMessage(role: .assistant, text: "| Q | A |\n| - | - |\n| One | Yes |\n| Two | Yes |")
        #expect(ChatFindIndex.occurrences(of: "yes", in: [table]).map(\.leaf) == [[0, 0, 1, 1], [0, 0, 2, 1]])
    }

    @Test func aReplyThatGrowsIsSearchedAgainWhileTheRestComeFromTheCache() {
        let (messages, _) = Self.appleChat()
        let find = ChatFindState()
        find.query = " apple "
        #expect(find.occurrences(in: messages).count == 5)
        var grown = messages
        grown[1].text += " and apples"
        #expect(find.occurrences(in: grown).count == 6)
        #expect(find.occurrences(in: messages).count == 5)
    }

    @Test func steppingBackFromTheFirstMatchWraps() {
        let (messages, _) = Self.appleChat()
        let find = ChatFindState()
        find.query = " apple "
        let found = find.occurrences(in: messages)
        find.step(-1, in: messages)
        #expect(find.currentOccurrence(in: found) == found.last)
    }

    @Test func aChoicesFenceIsNotTextFindCanSeeAndANewQueryStartsAtItsFirstMatch() {
        let (messages, _) = Self.appleChat()
        let find = ChatFindState()
        find.query = " apple "
        find.step(-1, in: messages)
        find.query = "more apples"
        #expect(find.occurrences(in: messages).isEmpty)
        #expect(find.current == 0)
    }

    // MARK: Sidebar and tools

    @Test func pinsLeadTheSidebarAndRecencyHolds() {
        let (newest, pinned, oldest) = Self.sidebar()
        #expect([newest, pinned, oldest].pinnedFirst.map(\.id) == [pinned.id, newest.id, oldest.id])
    }

    /// An unsaved chat steps to the top, or back to the bottom; the ends wrap.
    @Test(arguments: [(0, 1, 1), (2, 1, 0), (0, -1, 2), (nil, 1, 0), (nil, -1, 2)] as [(Int?, Int, Int)])
    func chatStepsFollowTheSidebarAndWrap(_ from: Int?, _ step: Int, _ to: Int) {
        let (newest, pinned, oldest) = Self.sidebar()
        let ordered = [newest, pinned, oldest].pinnedFirst
        let id = from.map { ordered[$0].id } ?? UUID()
        #expect(ordered.adjacent(to: id, step: step) == ordered[to])
    }

    @Test func aLoneChatOrNoChatsTakesNoStep() {
        let (_, pinned, _) = Self.sidebar()
        #expect([pinned].adjacent(to: pinned.id, step: 1) == nil)
        #expect([ChatConversation]().adjacent(to: UUID(), step: 1) == nil)
    }

    @Test func aChatsToolScopeSwitchesServersOneAtATimeOrAllOff() {
        var scope = ChatToolScope()
        #expect(scope.allows("files"), "a new chat may call every connected server")
        scope.toggle("files")
        #expect(!scope.allows("files"))
        #expect(scope.allows("web"))
        scope.toggle("files")
        scope.isEnabled = false
        #expect(!scope.allows("web"))
    }

    // MARK: Fixtures

    private static func appleChat() -> (messages: [ChatMessage], reply: ChatMessage) {
        let reply = ChatMessage(
            role: .assistant,
            text: "**Apples** and apples.\n\n- An apple a day\n\n```choices\nMore apples\n```",
            reasoning: [ChatReasoning(text: "Think of apples", textOffset: 0, duration: 1)])
        let messages = [
            ChatMessage(role: .user, text: "Tell me about apples"),
            ChatMessage(role: .assistant, text: "Pears are nice"), reply
        ]
        return (messages, reply)
    }

    private static func sidebar() -> (
        newest: ChatConversation, pinned: ChatConversation, oldest: ChatConversation
    ) {
        func conversation(pinned: Bool = false) -> ChatConversation {
            ChatConversation(
                id: UUID(), title: "", preview: "", createdAt: .distantPast, updatedAt: .distantPast,
                messageCount: 2, isPinned: pinned)
        }
        return (conversation(), conversation(pinned: true), conversation())
    }
}
