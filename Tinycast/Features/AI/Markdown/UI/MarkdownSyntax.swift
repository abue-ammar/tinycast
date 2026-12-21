import SwiftUI
import SyntaxHighlighting

enum MarkdownSyntax {
    static func highlighted(_ text: String, language: String?) -> AttributedString {
        guard let language else { return AttributedString(text) }
        let body = NSMutableAttributedString(string: text)
        highlight(body, language: language)
        return AttributedString(body)
    }

    static func highlight(_ body: NSMutableAttributedString, language: String?) {
        var inks: [SyntaxKind: NSColor] = [:]
        for token in SyntaxHighlighter.tokens(in: body.string, language: language) {
            let ink = inks[token.kind] ?? NSColor(syntaxColor(token.kind))
            inks[token.kind] = ink
            body.addAttribute(.foregroundColor, value: ink, range: token.range)
        }
    }

    private static func syntaxColor(_ kind: SyntaxKind) -> Color {
        switch kind {
        case .keyword: Theme.Colors.Syntax.keyword
        case .string: Theme.Colors.Syntax.string
        case .number: Theme.Colors.Syntax.number
        case .comment: Theme.Colors.Syntax.comment
        case .type: Theme.Colors.Syntax.type
        case .function: Theme.Colors.Syntax.function
        case .constant: Theme.Colors.Syntax.constant
        case .attribute: Theme.Colors.Syntax.attribute
        case .property: Theme.Colors.Syntax.property
        case .inserted: Theme.Colors.Syntax.inserted
        case .deleted: Theme.Colors.Syntax.deleted
        }
    }
}
