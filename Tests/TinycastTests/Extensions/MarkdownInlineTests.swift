import Foundation
import Testing

@testable import Tinycast

@MainActor
struct MarkdownInlineTests {
    @Test(arguments: [("Area is $x^2$ here", "Area is $x^2$ here"), ("**Bold** text", "Bold text")])
    func mathShowsItsSource(_ source: String, _ expected: String) {
        #expect(String(MarkdownInline.attributed(source, .standard).characters) == expected)
    }

    @Test func severalFormulasEachShowTheirSource() {
        let text = MarkdownInline.attributed("$a$ plus $b$ is `code`", .standard)
        #expect(String(text.characters) == "$a$ plus $b$ is code")
    }
}
