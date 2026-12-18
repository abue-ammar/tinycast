import SwiftUI

/// Inline markdown for one block. `Text` renders emphasis on its own but not code or strikethrough.
enum MarkdownInline {
    enum Part: Equatable {
        case text(AttributedString)
        case image(URL, altText: String?)
    }

    static func parts(_ source: String, _ metrics: InterfaceMetrics) -> [Part] {
        let text = attributed(source, metrics, sourcePositions: source.contains("!["))
        var parts: [Part] = []
        var start = text.startIndex
        for run in text.runs {
            guard let url = run.imageURL else { continue }
            if start < run.range.lowerBound {
                parts.append(.text(AttributedString(text[start..<run.range.lowerBound])))
            }
            let altText = String(text[run.range].characters)
            parts.append(.image(url, altText: altText == "\u{FFFC}" ? nil : altText))
            start = run.range.upperBound
        }
        if start < text.endIndex {
            parts.append(.text(AttributedString(text[start..<text.endIndex])))
        }
        return parts
    }

    static func attributed(
        _ source: String, _ metrics: InterfaceMetrics, sourcePositions: Bool = false
    ) -> AttributedString {
        var text = MarkdownBlock.inline(source, sourcePositions: sourcePositions)
        let formulas = text.runs.compactMap { run in run[MathFormula.Attribute.self].map { ($0, run.range) } }
        for (formula, range) in formulas.reversed() {
            text.replaceSubrange(range, with: AttributedString(formula.source))
        }
        let intents = text.runs.compactMap { run in run.inlinePresentationIntent.map { ($0, run.range) } }
        for (intent, range) in intents {
            if intent.contains(.code) {
                text[range].font = metrics.typography.inlineCode
                text[range].backgroundColor = Theme.Colors.controlSurface
            }
            if intent.contains(.strikethrough) { text[range].strikethroughStyle = .single }
        }
        return text
    }

    static func headingFont(_ level: Int, _ metrics: InterfaceMetrics) -> Font {
        switch level {
        case 1: metrics.typography.markdownHeading1
        case 2: metrics.typography.markdownHeading2
        default: metrics.typography.markdownHeading3
        }
    }
}
