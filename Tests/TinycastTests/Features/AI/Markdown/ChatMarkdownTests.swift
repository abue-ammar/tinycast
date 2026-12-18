import AppKit
import SwiftUI
import Testing

@testable import Tinycast

extension AISuite {
    @MainActor
    @Suite("Markdown")
    struct ChatMarkdownTests {
        private static let guide = "https://example.com/guide"
        private nonisolated static let reply = """
            # Apple notes

            An apple a day, says [the guide](https://example.com/guide). Another apple follows.

            - First apple
              - Nested apple
            - Second item

            3. Numbered apple

            > Quoted apple

            ```swift
            let apple = 1
            ```

            | Fruit | Apple? |
            | - | - |
            | One | apple |
            | Two | apple |

            ## Second section

            A final paragraph.
            """

        private enum SearchReply: CaseIterable {
            case formatted, withFormulas, streaming

            var text: String {
                switch self {
                case .formatted: ChatMarkdownTests.reply
                case .withFormulas: "An apple $\\alpha_{apple}$ then apple \\(x\\) apple."
                case .streaming: "An apple \\(y\\) then apple.\n\n$$\n\\frac{apple}{b"
                }
            }

            var count: Int {
                switch self {
                case .formatted: 11
                case .withFormulas: 3
                case .streaming: 2
                }
            }

            var isStreaming: Bool { self == .streaming }

            @MainActor var matches: [ChatFindOccurrence] {
                let message = ChatMessage(
                    role: .assistant, text: text, state: isStreaming ? .streaming : .complete)
                return ChatFindIndex.occurrences(of: "apple", in: [message])
            }
        }

        @Test(arguments: SearchReply.allCases)
        private func searchCountsOnlyVisibleMatches(_ reply: SearchReply) {
            #expect(reply.matches.count == reply.count)
        }

        private nonisolated static let searchStops = SearchReply.allCases.flatMap { reply in
            (0..<reply.count).map { (reply, $0) }
        }

        @Test(arguments: searchStops)
        private func currentSearchMatchLandsOnItsWord(_ reply: SearchReply, _ stop: Int) throws {
            let match = try #require(reply.matches.dropFirst(stop).first)
            let rendered = render(
                reply.text, midStream: reply.isStreaming, current: match,
                citations: reply == .formatted ? [Self.guide: 1] : [:])
            let range = try #require(rendered.current)
            let text = rendered.string.string as NSString
            try #require(NSMaxRange(range) <= text.length)
            #expect(text.substring(with: range).lowercased() == "apple")
        }

        @Test func everySearchMatchGetsABackgroundTint() {
            let marked = render(Self.reply).string
            let text = marked.string as NSString
            let wholeReply = NSRange(location: 0, length: marked.length)
            var tinted = 0
            marked.enumerateAttribute(.backgroundColor, in: wholeReply) { value, range, _ in
                if value != nil, text.substring(with: range).lowercased() == "apple" { tinted += 1 }
            }
            #expect(tinted == SearchReply.formatted.matches.count)
        }

        @Test func selectableReplyPreservesHeadingsListsCitationsAndCode() throws {
            let rendered = render(Self.reply, citations: [Self.guide: 1])
            let text = rendered.string.string
            #expect(text.hasPrefix("Apple notes\n"))
            #expect(text.contains("Second section\nA final paragraph"))
            #expect(
                text.contains("says the guide. [1]Another") || text.contains("says the guide.[1] Another"))
            #expect(text.contains("•\tFirst apple\n•\tNested apple"))
            #expect(text.contains("3.\tNumbered apple"))
            #expect(text.contains("let apple = 1"))
            #expect(!text.hasSuffix("\n"))
            #expect(rendered.codeBlocks.map(\.code) == ["let apple = 1"])
            let code = try #require(rendered.codeBlocks.first)
            #expect(code.language == "swift")
        }

        @Test func failureTintAppliesOnlyToTheCancellationNote() throws {
            let reply = "The partial answer.\n\nCancelled"
            let failed = render(reply, failedFrom: 1).string
            let plain = render(reply).string
            try #require(failed.length > 0 && plain.length > 0)
            #expect(failed.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor == .labelColor)
            #expect(
                failed.attribute(.foregroundColor, at: failed.length - 1, effectiveRange: nil) as? NSColor
                    == NSColor(Theme.Colors.destructive))
            #expect(
                plain.attribute(.foregroundColor, at: plain.length - 1, effectiveRange: nil) as? NSColor
                    == .labelColor)
            #expect(plain.string == failed.string)
        }

        @Test func onlyWebAndMailRemainClickable() {
            let text = """
                [web](https://example.com) [mail](mailto:a@example.com) \
                [file](file:///Applications/Calculator.app) [app](x-apple.systempreferences:security)
                """
            let rendered = render(text).string
            var links: [String] = []
            let range = NSRange(location: 0, length: rendered.length)
            rendered.enumerateAttribute(.link, in: range) { value, _, _ in
                if let url = value as? URL { links.append(url.absoluteString) }
            }
            #expect(links == ["https://example.com", "mailto:a@example.com"])
        }

        @Test func supportedFormulasAreSingleAccessibleAttachmentsWithTheirSource() throws {
            let reply = "Roots \\(x^2\\) and $y$.\n\n$$\\frac{a}{b}$$\n\nAt $5 or $10, $\\foo$."
            let rendered = render(reply).string
            let wholeReply = NSRange(location: 0, length: rendered.length)
            var ranges: [NSRange] = []
            var cells: [NSTextAttachmentCellProtocol?] = []
            rendered.enumerateAttribute(.attachment, in: wholeReply) { value, range, _ in
                if let attachment = value as? NSTextAttachment {
                    ranges.append(range)
                    cells.append(attachment.attachmentCell)
                }
            }
            #expect(ranges.count == 3)
            #expect(ranges.allSatisfy { $0.length == 1 })
            #expect(cells.allSatisfy { $0 is MathAttachmentCell })
            let mathCells = cells.compactMap { $0 as? MathAttachmentCell }
            #expect(mathCells.map { $0.accessibilityRole() } == [.image, .image, .image])
            let inline = try #require(mathCells.first)
            #expect(inline.accessibilityLabel() == "\\(x^2\\)")
            let sources = ranges.map {
                rendered.attribute(ChatMarkdownRenderer.mathSource, at: $0.location, effectiveRange: nil)
                    as? String
            }
            #expect(sources == ["\\(x^2\\)", "$y$", "$$\\frac{a}{b}$$"])
            #expect(rendered.string.contains("At $5 or $10, $\\foo$."))
            let display = try #require(ranges.dropFirst(2).first)
            #expect(paragraphAlignment(in: rendered, at: display.location) == .center)
        }

        @Test func aFractionExtendsAboveAndBelowItsBaseline() throws {
            let engine = try #require(MathLayoutEngine(size: 20))
            let fraction = try #require(MathFormula(tex: #"\frac{a}{b}"#, source: "", display: true))
            let letter = try #require(MathFormula(tex: "a", source: "", display: true))
            let stacked = engine.layout(fraction)
            let plain = engine.layout(letter)
            #expect(stacked.ascent > plain.ascent)
            #expect(stacked.descent > plain.descent)
        }

        @Test func aSuperscriptAddsHeightAndWidth() throws {
            let engine = try #require(MathLayoutEngine(size: 20))
            let squared = try #require(MathFormula(tex: "a^2", source: "", display: false))
            let letter = try #require(MathFormula(tex: "a", source: "", display: true))
            let power = engine.layout(squared)
            let plain = engine.layout(letter)
            #expect(power.ascent > plain.ascent)
            #expect(power.width > plain.width)
        }

        @Test func parenthesesGrowAroundNestedFractions() throws {
            let engine = try #require(MathLayoutEngine(size: 20))
            let fraction = try #require(MathFormula(tex: #"\frac{a}{b}"#, source: "", display: true))
            let nested = try #require(
                MathFormula(tex: #"\left( \frac{\frac{a}{b}}{c} \right)"#, source: "", display: true))
            #expect(engine.layout(nested).height > engine.layout(fraction).height)
        }

        @Test func binaryPlusGetsMoreSpaceThanUnaryMinus() throws {
            let engine = try #require(MathLayoutEngine(size: 20))
            let binary = try #require(MathFormula(tex: "a+b", source: "", display: false))
            let unary = try #require(MathFormula(tex: "-b", source: "", display: false))
            #expect(engine.layout(binary).width > engine.layout(unary).width)
        }

        @Test func aRowBreakInsideParenthesesIsRejected() {
            #expect(MathFormula(tex: #"\left( a \\ b \right)"#, source: "", display: true) == nil)
        }

        @Test func aWideFormulaShrinksToTheLineWithoutDistortion() throws {
            let engine = try #require(MathLayoutEngine(size: 20))
            let formula = try #require(
                MathFormula(tex: String(repeating: "a + ", count: 40) + "a", source: "", display: true))
            let box = engine.layout(formula)
            let cell = MathAttachmentCell(box: box, color: .labelColor, label: "")
            let container = NSTextContainer(size: CGSize(width: 200, height: 1000))
            container.lineFragmentPadding = 0
            let frame = cell.cellFrame(
                for: container, proposedLineFragment: CGRect(x: 0, y: 0, width: 200, height: 20),
                glyphPosition: .zero, characterIndex: 0)
            #expect(box.width > 200)
            #expect(abs(frame.width - 200) < 0.5)
            #expect(abs(frame.height / frame.width - box.height / box.width) < 0.001)
        }

        @Test func anUnfinishedDisplayEquationHasACentredPlaceholder() throws {
            let rendered = render(SearchReply.streaming.text, midStream: true).string
            #expect(rendered.string.hasSuffix("then apple.\n…"))
            #expect(!rendered.string.contains("frac"))
            let dots = (rendered.string as NSString).range(of: "…")
            try #require(dots.location != NSNotFound)
            #expect(paragraphAlignment(in: rendered, at: dots.location) == .center)
        }

        @Test func anUnfinishedInlineEquationIsWithheld() {
            let rendered = render("Roots are \\(x = \\frac{1}{", midStream: true)
            #expect(rendered.string.string == "Roots are ")
        }

        private func render(
            _ text: String, midStream: Bool = false, current: ChatFindOccurrence? = nil,
            citations: [String: Int] = [:], failedFrom: Int? = nil
        ) -> ChatRenderedText {
            let source = ChatMarkdownSource(
                blocks: MarkdownBlock.parse(text, midStream: midStream),
                highlight: ChatTextHighlight(query: "apple", current: current),
                citations: citations, prefix: [0], failedFrom: failedFrom, metrics: .standard)
            return ChatMarkdownRenderer(source).render()
        }

        private func paragraphAlignment(in text: NSAttributedString, at index: Int) -> NSTextAlignment? {
            (text.attribute(.paragraphStyle, at: index, effectiveRange: nil) as? NSParagraphStyle)?.alignment
        }
    }
}
