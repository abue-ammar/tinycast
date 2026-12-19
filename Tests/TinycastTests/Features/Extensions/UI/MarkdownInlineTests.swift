import Foundation
import Testing

@testable import Tinycast

extension ExtensionsSuite.UI {
    @MainActor
    @Suite("Inline Markdown")
    struct MarkdownInlineTests {
        @Test(arguments: [("Area is $x^2$ here", "Area is $x^2$ here"), ("**Bold** text", "Bold text")])
        func mathShowsItsSource(_ source: String, _ expected: String) {
            #expect(String(MarkdownInline.attributed(source, .standard).characters) == expected)
        }

        @Test func severalFormulasEachShowTheirSource() {
            let text = MarkdownInline.attributed("$a$ plus $b$ is `code`", .standard)
            #expect(String(text.characters) == "$a$ plus $b$ is code")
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
                    .image(url, altText: "First chart"), .image(url, altText: "Second chart"),
                    .image(url, altText: nil)
                ])
            guard case .text(let first) = parts.first, case .text(let last) = parts.last else {
                Issue.record("Expected the text around the images.")
                return
            }
            #expect(String(first.characters) == "Report ")
            #expect(first.runs.first?.inlinePresentationIntent == .stronglyEmphasized)
            #expect(String(last.characters) == " ![code](assets/chart.png)")
        }
    }
}
