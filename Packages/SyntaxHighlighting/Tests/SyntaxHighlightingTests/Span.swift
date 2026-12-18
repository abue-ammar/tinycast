import Foundation

@testable import SyntaxHighlighting

struct Span: Equatable {
    let text: String
    let kind: SyntaxKind
}

func spans(in code: String, language: String) -> [Span] {
    let text = code as NSString
    return SyntaxHighlighter.tokens(in: code, language: language).map {
        Span(text: text.substring(with: $0.range), kind: $0.kind)
    }
}
