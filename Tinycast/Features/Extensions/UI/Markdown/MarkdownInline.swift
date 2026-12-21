import SwiftUI

extension EnvironmentValues {
    @Entry var markdownReferences: [String: String] = [:]
}

extension MarkdownImage {
    var color: Color? { tint.flatMap(\.nsColor).map(Color.init(nsColor:)) }

    var inlineSize: CGSize? {
        let limit = Theme.Size.extensionInlineImageLimit
        guard let side = height ?? width, CGFloat(side) <= limit.height, CGFloat(width ?? side) <= limit.width
        else { return nil }
        return CGSize(width: width ?? side, height: side)
    }
}

/// Inline markdown for one block. `Text` renders emphasis on its own but not code or strikethrough.
enum MarkdownInline {
    enum Part: Equatable {
        case text(AttributedString)
        case image(MarkdownImage)
        case formula(MathFormula)
    }

    enum Row: Equatable {
        case line([Part])
        case picture(MarkdownImage)
    }

    static func rows(_ parts: [Part]) -> [Row] {
        var rows: [Row] = []
        var line: [Part] = []
        for part in parts {
            if case .image(let image) = part, image.inlineSize == nil || parts.count == 1 {
                if !line.isEmpty {
                    rows.append(.line(line))
                    line = []
                }
                rows.append(.picture(image))
            } else {
                line.append(part)
            }
        }
        if !line.isEmpty { rows.append(.line(line)) }
        return rows
    }

    @MainActor
    static func typeset(
        _ parts: [Part], _ metrics: InterfaceMetrics, images: [MarkdownImage: Image] = [:]
    ) -> Text {
        var line = LocalizedStringKey.StringInterpolation(literalCapacity: 0, interpolationCount: parts.count)
        var engine: MathLayoutEngine?
        for part in parts {
            switch part {
            case .text(let text): line.appendInterpolation(text)
            case .image(let image):
                if let badge = images[image] {
                    let tint = image.color
                    let icon = Text(badge.renderingMode(tint == nil ? .original : .template))
                    line.appendInterpolation(
                        icon.foregroundStyle(tint ?? .primary).baselineOffset(-metrics.spacing.xxs))
                } else {
                    line.appendInterpolation(
                        image.altText.map(Text.init(verbatim:)) ?? Text(Image(systemName: "photo")))
                }
            case .formula(let formula):
                if engine == nil {
                    let font = metrics.typography.textNSFont(.body)
                    engine = MathLayoutEngine(size: MathFont.size(matchingXHeightOf: font))
                }
                if let box = engine?.layout(formula), box.width > 0, box.height > 0 {
                    line.appendInterpolation(box.text(label: formula.source))
                } else {
                    line.appendInterpolation(Text(verbatim: formula.source))
                }
            }
        }
        return Text(LocalizedStringKey(stringInterpolation: line))
    }

    static func parts(
        _ source: String, _ metrics: InterfaceMetrics, references: [String: String] = [:]
    ) -> [Part] {
        if let image = MarkdownImage(tag: source) { return [.image(image)] }
        let text = attributed(source, metrics, references: references)
        var parts: [Part] = []
        var start = text.startIndex
        for run in text.runs {
            let formula = run[MathFormula.Attribute.self]
            guard run.imageURL != nil || formula != nil else { continue }
            if start < run.range.lowerBound {
                parts.append(.text(AttributedString(text[start..<run.range.lowerBound])))
            }
            if let url = run.imageURL {
                let altText = String(text[run.range].characters)
                parts.append(.image(MarkdownImage(url, altText: altText == "\u{FFFC}" ? nil : altText)))
            } else if let formula {
                for _ in text[run.range].characters { parts.append(.formula(formula)) }
            }
            start = run.range.upperBound
        }
        if start < text.endIndex {
            parts.append(.text(AttributedString(text[start..<text.endIndex])))
        }
        return parts
    }

    static func attributed(
        _ source: String, _ metrics: InterfaceMetrics, references: [String: String] = [:]
    ) -> AttributedString {
        var text = MarkdownBlock.inline(
            source, sourcePositions: source.contains("!["), references: references)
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

private extension MathBox {
    func text(label: String) -> Text {
        let size = CGSize(width: width, height: height)
        let image = Image(size: size, label: Text(verbatim: label)) { context in
            context.withCGContext { graphics in
                graphics.translateBy(x: 0, y: ascent)
                graphics.scaleBy(x: 1, y: -1)
                draw(in: graphics)
            }
        }
        return Text(image.renderingMode(.template)).baselineOffset(-descent)
    }
}
