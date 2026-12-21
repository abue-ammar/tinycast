import AppKit
import Testing

@testable import Tinycast

extension ExtensionsSuite.UI {
    @MainActor
    @Suite("Inline Markdown")
    struct MarkdownInlineTests {
        @Test(arguments: [
            ("Area is $x^2$ here", "Area is \u{FFFC} here"), ("**Bold** text", "Bold text"),
            (#"Area is $\unknown$ here"#, #"Area is $\unknown$ here"#)
        ])
        func mathHoldsItsPlaceAndUnknownEquationsStayLiteral(_ source: String, _ expected: String) {
            #expect(String(MarkdownInline.attributed(source, .standard).characters) == expected)
        }

        @Test func severalFormulasKeepTheirSourceAndInlineCode() {
            let parts = MarkdownInline.parts("$a$ plus $b$ is `code`", .standard)
            #expect(
                parts.compactMap { part -> String? in
                    if case .formula(let formula) = part { return formula.source }
                    return nil
                } == ["$a$", "$b$"])
            guard case .text(let end) = parts.last else {
                Issue.record("Missing prose after math.")
                return
            }
            #expect(String(end.characters) == " is code")
            #expect(end.runs.last?.inlinePresentationIntent == .code)
        }

        @Test func imagesRetainTheirOwnAltTextAndLeaveInlineCodeAlone() throws {
            let url = try #require(URL(string: "assets/chart.png"))
            let source =
                "**Report** ![First *chart*](assets/chart.png)![Second chart](assets/chart.png)"
                + "![](assets/chart.png) `![code](assets/chart.png)`"
            let parts = MarkdownInline.parts(source, .standard)
            #expect(parts.count == 5)
            #expect(
                Array(parts.dropFirst().dropLast()) == [
                    .image(.init(url, altText: "First chart")), .image(.init(url, altText: "Second chart")),
                    .image(.init(url, altText: nil))
                ])
            guard case .text(let first) = parts.first, case .text(let last) = parts.last else {
                Issue.record("Expected the text around the images.")
                return
            }
            #expect(String(first.characters) == "Report ")
            #expect(first.runs.first?.inlinePresentationIntent == .stronglyEmphasized)
            #expect(String(last.characters) == " ![code](assets/chart.png)")
        }

        @Test func badgeStaysWithTheTextButAnIllustrationGetsItsOwnRow() throws {
            let parts = MarkdownInline.parts(
                "Build ![Open](status.png?raycast-width=16&raycast-height=16) is ready.", .standard)
            #expect(MarkdownInline.rows(parts) == [.line(parts)])
            let image = try #require(MarkdownImage(tag: #"<img alt="Open" src="status.gif" height="200" />"#))
            #expect(image.height == 200)
            #expect(image.altText == "Open")
            #expect(MarkdownInline.rows(parts + [.image(image)]) == [.line(parts), .picture(image)])
        }

        @Test func imageTagsAreLimitedToPictures() {
            #expect(MarkdownImage(tag: #"<img src="picture" onload="open()"/>"#) == nil)
            #expect(MarkdownImage(tag: #"<img src="a"><img src="b">"#) == nil)
            #expect(MarkdownImage(tag: #"<img src="a" width="0" height="50000">"#)?.width == nil)
            #expect(MarkdownImage(tag: #"<img src="a" height="50000">"#)?.height == 512)
        }

        @Test func codeColorsDoNotChangeTheTextOrPlainCode() {
            let source = "let title = \"🧭\""
            let code = MarkdownSyntax.highlighted(source, language: "swift")
            #expect(String(code.characters) == source)
            #expect(code.runs.first?.appKit.foregroundColor != nil)
            #expect(MarkdownSyntax.highlighted(source, language: nil) == AttributedString(source))
        }

        @Test func simpleFlowsFollowTheArrowsWithoutGuessingAtOtherDiagrams() throws {
            let graph = try #require(MarkdownFlow("graph LR\nA[Build] --> B[Test]\nB --> C[Deploy]"))
            #expect(graph.horizontal)
            #expect(graph.labels == ["Build", "Test", "Deploy"])
            #expect(MarkdownFlow("flowchart TD; A --> B")?.horizontal == false)
            #expect(MarkdownFlow("graph LR\nA --> B\nA --> C") == nil)
            #expect(MarkdownFlow("graph TD\nA --> A") == nil)
            #expect(MarkdownFlow("sequenceDiagram\nA->>B: Hi") == nil)
        }

        @Test func documentsRecognizeUnderlinesIndentedCodeAndReferencesOutsideFences() {
            let source = """
                Title
                =====

                Read [the docs][guide] or `[a][guide]`

                    let count = 42

                ```
                [guide]: https://example.org/wrong
                ```

                [Guide]: https://example.org/right
                """
            let document = MarkdownBlock.Document(source)
            #expect(
                document.blocks == [
                    .heading(level: 1, text: "Title"), .paragraph("Read [the docs][guide] or `[a][guide]`"),
                    .code(language: nil, text: "let count = 42"),
                    .code(language: nil, text: "[guide]: https://example.org/wrong")
                ])
            let text = MarkdownInline.attributed(
                "Read [the docs][guide] or `[a][guide]`", .standard, references: document.references)
            #expect(String(text.characters) == "Read the docs or [a][guide]")
            #expect(text.runs.compactMap { $0.link?.absoluteString } == ["https://example.org/right"])
            #expect(MarkdownBlock.Document("Intro\n---").blocks == [.heading(level: 2, text: "Intro")])
            #expect(MarkdownBlock.parse("Intro\n---") == [.paragraph("Intro"), .rule])
        }

        @Test func onlyWideDocumentsWithBothPartsGetASidebar() {
            typealias Placement = ExtensionDetailView.Placement
            let fields = [ExtensionUI.Detail.Metadata(label: "Status", value: "Open")]
            let page = ExtensionUI.Detail(markdown: "# Issue", metadata: fields)
            #expect(Placement(page, width: 750, metrics: .standard) == .sidebar)
            #expect(Placement(page, width: 459, metrics: .standard) == .disclosure)
            #expect(Placement(page, width: 750, metrics: .init(scale: 1.5)) == .disclosure)
            #expect(
                Placement(.init(markdown: " ", metadata: fields), width: 750, metrics: .standard) == .single)
            #expect(Placement(.init(markdown: "# Issue"), width: 750, metrics: .standard) == .single)
        }
    }
}
