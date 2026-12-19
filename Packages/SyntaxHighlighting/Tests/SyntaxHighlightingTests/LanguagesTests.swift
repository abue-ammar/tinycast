import Foundation
import Testing

@testable import SyntaxHighlighting

@Suite("Languages")
struct LanguagesTests {
    private static let aliases: [(String, String, String, SyntaxKind)] =
        ["swift", "Swift", "SWIFT", "swift title=main.swift", "swift{1,3}"].map {
            ($0, "let x = 1", "let", .keyword)
        }
        + ["js", "javascript", "jsx", "mjs"].map {
            ($0, "const a = 1", "const", .keyword)
        }
        + ["ts", "tsx", "typescript"].map {
            ($0, "interface A {}", "interface", .keyword)
        }
        + ["sh", "bash", "zsh", "shell", "console"].map {
            ($0, "git status", "git", .function)
        }
        + ["c++", "cpp", "cc", "hpp"].map {
            ($0, "namespace a {}", "namespace", .keyword)
        }

    @Test(arguments: aliases)
    func fenceNamesSelectTheGrammar(_ name: String, _ source: String, _ text: String, _ kind: SyntaxKind) {
        #expect(spans(in: source, language: name).contains(Span(text: text, kind: kind)))
    }

    @Test(arguments: [nil, "", "text", "plaintext", "markdown", "klingon", "  "] as [String?])
    func unknownAndPlainTextFencesHaveNoTokens(_ name: String?) {
        #expect(SyntaxHighlighter.tokens(in: "let x = 1 // not code", language: name).isEmpty)
    }
}
