import Foundation

/// One block of a reply; inline spans stay as source for `AttributedString` in the view.
enum MarkdownBlock: Equatable, Sendable {
    case heading(level: Int, text: String)
    case paragraph(String)
    case bulletList([Item])
    case numberedList(start: Int, items: [Item])
    case code(language: String?, text: String)
    case quote([MarkdownBlock])
    case table(Table)
    case math(MathFormula)
    /// A display equation still streaming in, held back until its closing delimiter arrives.
    case pendingMath
    case rule

    struct Item: Equatable, Sendable {
        let blocks: [MarkdownBlock]
        /// Set only by a task-list checkbox, so an ordinary bullet keeps its marker.
        let checked: Bool?
    }

    struct Table: Equatable, Sendable {
        enum Alignment: Equatable, Sendable {
            case leading
            case center
            case trailing
        }

        let header: [String]
        let alignments: [Alignment]
        let rows: [[String]]
    }

    /// One span's inline Markdown, parsed once here so what is drawn and what find counts agree.
    static func inline(
        _ source: String, sourcePositions: Bool = false, references: [String: String] = [:]
    ) -> AttributedString {
        let definitions = Document.definitions(for: source, in: references)
        let pieces = MarkdownMath.pieces(of: source)
        guard pieces.contains(where: { $0 != .text(source) }) else {
            return markdown(source, sourcePositions: sourcePositions, definitions: definitions)
        }
        var masked = ""
        var standIns: [Character: StandIn] = [:]
        for piece in pieces {
            let standIn: StandIn
            switch piece {
            case .text(let text):
                masked += text
                continue
            case .math(let tex, let display, let source):
                standIn =
                    MathFormula(tex: tex, source: source, display: display).map(StandIn.formula)
                    ?? .literal(source)
            case .unclosed(let source): standIn = .literal(source)
            }
            guard let key = standInKey(standIns.count) else {
                masked += standIn.source
                continue
            }
            standIns[key] = standIn
            masked.append(key)
        }
        return restoring(
            standIns, in: markdown(masked, sourcePositions: sourcePositions, definitions: definitions))
    }

    private static func markdown(
        _ source: String, sourcePositions: Bool, definitions: String
    ) -> AttributedString {
        var options = AttributedString.MarkdownParsingOptions()
        options.interpretedSyntax = definitions.isEmpty ? .inlineOnlyPreservingWhitespace : .full
        options.failurePolicy = .returnPartiallyParsedIfPossible
        options.appliesSourcePositionAttributes = sourcePositions
        let input = definitions.isEmpty ? source : source + definitions
        return (try? AttributedString(markdown: input, options: options))
            ?? AttributedString(source)
    }

    /// Math waits out Foundation's parse as a private-use character no Markdown rule touches.
    private enum StandIn {
        case formula(MathFormula)
        case literal(String)

        var source: String {
            switch self {
            case .formula(let formula): formula.source
            case .literal(let source): source
            }
        }
    }

    private static func standInKey(_ number: Int) -> Character? {
        Unicode.Scalar(0xE000 + number).flatMap { $0.value <= 0xF8FF ? Character($0) : nil }
    }

    /// Each stand-in back as a formula's one character, or as its source when it would not typeset.
    private static func restoring(
        _ standIns: [Character: StandIn], in parsed: AttributedString
    )
        -> AttributedString
    {
        var result = parsed
        let found = result.characters.indices.filter { standIns[result.characters[$0]] != nil }
        for position in found.reversed() {
            guard let standIn = standIns[result.characters[position]] else { continue }
            let range = position..<result.characters.index(after: position)
            let attributes = result[range].runs.first?.attributes ?? AttributeContainer()
            var replacement: AttributedString
            switch standIn {
            case .formula(let formula):
                replacement = AttributedString(String(MathFormula.placeholder), attributes: attributes)
                replacement[MathFormula.Attribute.self] = formula
            case .literal(let source):
                replacement = AttributedString(source, attributes: attributes)
            }
            result.replaceSubrange(range, with: replacement)
        }
        return result
    }

    /// Tolerates a stream's half-written text; `midStream` holds back an equation still arriving.
    static func parse(_ markdown: String, midStream: Bool = false) -> [MarkdownBlock] {
        let text = markdown.replacingOccurrences(of: "\r\n", with: "\n")
        var reader = MarkdownReader(lines: text.components(separatedBy: "\n"), endsMidStream: midStream)
        return reader.blocks()
    }

    /// A complete document can resolve later definitions and underlines without reflowing a stream.
    struct Document {
        let blocks: [MarkdownBlock]
        let references: [String: String]

        init(_ markdown: String, reflow: Bool = false) {
            let text = markdown.replacingOccurrences(of: "\r\n", with: "\n")
            var reader = MarkdownReader(
                lines: text.components(separatedBy: "\n"), endsMidStream: false, references: [:],
                reflow: reflow)
            blocks = reader.blocks()
            references = reader.references ?? [:]
        }

        /// Foundation needs the definitions in the input. Only repeat the ones this span can use.
        fileprivate static func definitions(for source: String, in references: [String: String]) -> String {
            guard !references.isEmpty, source.contains("[") else { return "" }
            var included: Set<String> = []
            var definitions = ""
            for match in source.matches(of: /\[([^\[\]]+)\]/) {
                let key = match.1.lowercased()
                if let definition = references[key], included.insert(key).inserted {
                    definitions += "\n\n" + definition
                }
            }
            return definitions
        }
    }
}

private struct MarkdownReader {
    let lines: [String]
    /// These lines run to where a reply still streaming currently ends.
    let endsMidStream: Bool
    /// Nil for replies, where a later line must not reinterpret already visible prose.
    var references: [String: String]?
    var reflow = false
    var index = 0

    /// Past the last text of a reply still streaming, where an open equation may yet close.
    private var isAtStreamEnd: Bool { endsMidStream && onlyBlankLines(from: index) }

    /// A stream that has just sent a newline ends on an empty line, which proves nothing yet.
    private func onlyBlankLines(from position: Int) -> Bool {
        lines[min(position, lines.count)...].allSatisfy(\.isBlankLine)
    }

    private func heldBack(_ text: String) -> String {
        isAtStreamEnd ? MarkdownMath.holdingBackUnclosed(text) : text
    }

    mutating func blocks() -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        while let line = peek() {
            if line.isBlankLine {
                index += 1
            } else if references != nil, MarkdownLine.codeIndent(line) != nil {
                blocks.append(indentedCode())
            } else if references != nil, let key = MarkdownLine.reference(line) {
                if references?[key] == nil { references?[key] = line }
                index += 1
            } else if let fence = MarkdownLine.fence(line) {
                blocks.append(code(fence))
            } else if let math = math() {
                blocks.append(math)
            } else if MarkdownLine.isRule(line) {
                index += 1
                blocks.append(.rule)
            } else if case .heading(let level, let text)? = MarkdownLine.heading(line) {
                index += 1
                blocks.append(.heading(level: level, text: heldBack(text)))
            } else if MarkdownLine.isQuote(line) {
                blocks.append(quote())
            } else if let table = table() {
                blocks.append(table)
            } else if let marker = MarkdownLine.listMarker(line) {
                blocks.append(list(from: marker))
            } else if let paragraph = paragraph() {
                blocks.append(paragraph)
            }
        }
        return blocks
    }

    private func peek(_ offset: Int = 0) -> String? {
        let target = index + offset
        return lines.indices.contains(target) ? lines[target] : nil
    }

    private mutating func code(_ fence: MarkdownLine.Fence) -> MarkdownBlock {
        index += 1
        var body: [String] = []
        while let line = peek(), !MarkdownLine.closes(line, fence) {
            body.append(MarkdownLine.dedent(line, by: fence.indent))
            index += 1
        }
        if peek() != nil { index += 1 }
        while body.last?.isBlankLine == true { body.removeLast() }
        return .code(language: fence.language, text: body.joined(separator: "\n"))
    }

    private mutating func indentedCode() -> MarkdownBlock {
        var body: [String] = []
        while let line = peek() {
            if let indent = MarkdownLine.codeIndent(line) {
                body.append(String(line.dropFirst(indent)))
            } else if line.isBlankLine {
                body.append("")
            } else {
                break
            }
            index += 1
        }
        while body.last?.isBlankLine == true { body.removeLast() }
        return .code(language: nil, text: body.joined(separator: "\n"))
    }

    /// `$$` or `\[` opening a line; unclosed, a stray one stays a paragraph showing its source.
    private mutating func math() -> MarkdownBlock? {
        guard let first = peek(), let fence = MarkdownLine.mathFence(first) else { return nil }
        var rest = fence.rest
        var body: [String] = []
        var offset = 0
        while true {
            if let close = rest.range(of: fence.closer) {
                guard rest[close.upperBound...].allSatisfy(\.isWhitespace) else { return nil }
                body.append(String(rest[..<close.lowerBound]))
                break
            }
            body.append(rest)
            offset += 1
            if endsMidStream, onlyBlankLines(from: index + offset) {
                index = lines.count
                return .pendingMath
            }
            // Text after a blank line proves the opener stray: display math never spans one.
            guard let line = peek(offset), !line.isBlankLine else { return nil }
            rest = line
        }
        let source = lines[index...index + offset].joined(separator: "\n")
            .trimmingCharacters(in: .whitespaces)
        index += offset + 1
        let tex = body.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !tex.isEmpty else { return .paragraph(source) }
        return MathFormula(tex: tex, source: source, display: true).map(MarkdownBlock.math)
            ?? .code(language: "latex", text: tex)
    }

    private mutating func quote() -> MarkdownBlock {
        var inner: [String] = []
        while let line = peek() {
            if MarkdownLine.isQuote(line) {
                inner.append(MarkdownLine.strippingQuoteMarker(line))
            } else if line.isBlankLine || MarkdownLine.startsBlock(line, interrupting: false) {
                break
            } else {
                inner.append(line)
            }
            index += 1
        }
        return .quote(nested(inner))
    }

    private mutating func nested(_ lines: [String]) -> [MarkdownBlock] {
        var reader = MarkdownReader(
            lines: lines, endsMidStream: isAtStreamEnd, references: references, reflow: reflow)
        let blocks = reader.blocks()
        references = reader.references
        return blocks
    }

    private mutating func table() -> MarkdownBlock? {
        guard let header = peek(), header.contains("|"), let delimiter = peek(1),
            let alignments = MarkdownLine.tableAlignments(delimiter)
        else { return nil }
        let titles = MarkdownLine.tableCells(header)
        guard titles.count == alignments.count else { return nil }
        index += 2
        var rows: [[String]] = []
        while let line = peek(), !line.isBlankLine, line.contains("|") {
            var cells = MarkdownLine.tableCells(line)
            index += 1
            // Only the cell the stream is writing into can end mid-equation.
            if let last = cells.indices.last { cells[last] = heldBack(cells[last]) }
            rows.append(cells.resized(to: titles.count))
        }
        return .table(.init(header: titles, alignments: alignments, rows: rows))
    }

    private mutating func list(from first: MarkdownLine.Marker) -> MarkdownBlock {
        var items: [MarkdownBlock.Item] = []
        while let line = peek(), let marker = MarkdownLine.listMarker(line),
            marker.isOrdered == first.isOrdered, marker.indent <= first.indent + 1
        {
            index += 1
            items.append(item(startingWith: line, marker: marker))
        }
        guard first.isOrdered else { return .bulletList(items) }
        return .numberedList(start: first.number, items: items)
    }

    private mutating func item(
        startingWith line: String, marker: MarkdownLine.Marker
    )
        -> MarkdownBlock.Item
    {
        var body = [String(line.dropFirst(min(marker.contentIndent, line.count)))]
        while let line = peek() {
            if line.isBlankLine {
                guard let next = peek(1), !next.isBlankLine, next.indent >= marker.contentIndent
                else { break }
            } else if line.indent < marker.contentIndent,
                MarkdownLine.startsBlock(line, interrupting: false)
            {
                break
            }
            body.append(MarkdownLine.dedent(line, by: marker.contentIndent))
            index += 1
        }
        var blocks = nested(body)
        guard case .paragraph(let text) = blocks.first, let task = MarkdownLine.taskBox(text) else {
            return .init(blocks: blocks, checked: nil)
        }
        blocks[0] = .paragraph(task.rest)
        return .init(blocks: blocks, checked: task.checked)
    }

    /// Nil when all it holds so far is an equation still arriving.
    private mutating func paragraph() -> MarkdownBlock? {
        var body = ""
        while let line = peek(), !line.isBlankLine {
            if references != nil, !body.isEmpty, let level = MarkdownLine.underline(line) {
                index += 1
                return .heading(level: level, text: body)
            }
            if !body.isEmpty, MarkdownLine.startsBlock(line, interrupting: true) || startsTable() {
                break
            }
            if !body.isEmpty {
                // Only explicit Markdown breaks should interrupt a paragraph in a narrow pane.
                if reflow, lines[index - 1].hasSuffix("\\") {
                    body.removeLast()
                    body.append("\n")
                } else {
                    body.append(reflow && !lines[index - 1].hasSuffix("  ") ? " " : "\n")
                }
            }
            body += line.trimmingCharacters(in: .whitespaces)
            index += 1
        }
        let text = heldBack(body)
        return text.allSatisfy(\.isWhitespace) ? nil : .paragraph(text)
    }

    private func startsTable() -> Bool {
        guard let header = peek(), header.contains("|"), let delimiter = peek(1) else { return false }
        return MarkdownLine.tableAlignments(delimiter) != nil
    }
}

/// Pure line classification: everything the reader has to recognise before it can consume a block.
private enum MarkdownLine {
    static func codeIndent(_ line: String) -> Int? {
        var spaces = 0
        for character in line {
            if character == "\t" { return spaces + 1 }
            guard character == " " else { return nil }
            spaces += 1
            if spaces == 4 { return spaces }
        }
        return nil
    }

    static func underline(_ line: String) -> Int? {
        let indent = line.indent
        guard indent <= 3, let first = line.dropFirst(indent).first, first == "=" || first == "-" else {
            return nil
        }
        let body = line.trimmingCharacters(in: .whitespaces)
        guard body.allSatisfy({ $0 == first }) else { return nil }
        return first == "=" ? 1 : 2
    }

    static func reference(_ line: String) -> String? {
        guard line.contains("]:"),
            let match = line.wholeMatch(of: /[ ]{0,3}\[([^\[\]]+)\]:\s*(?:<[^>]+>|\S+)(?:\s+"[^"]*")?\s*/)
        else {
            return nil
        }
        return match.1.lowercased()
    }

    struct Fence {
        let character: Character
        let length: Int
        let indent: Int
        let language: String?
    }

    struct Marker {
        let indent: Int
        /// Column the item's own content starts at, and the amount its later lines are dedented by.
        let contentIndent: Int
        let isOrdered: Bool
        let number: Int
    }

    static func fence(_ line: String) -> Fence? {
        let indent = line.indent
        let body = line.dropFirst(indent)
        guard let character = body.first, character == "`" || character == "~" else { return nil }
        let length = body.prefix(while: { $0 == character }).count
        guard length >= 3 else { return nil }
        let info = body.dropFirst(length).trimmingCharacters(in: .whitespaces)
        guard character == "~" || !info.contains("`") else { return nil }
        let language = info.split(separator: " ").first.map(String.init)
        return Fence(character: character, length: length, indent: indent, language: language)
    }

    static func closes(_ line: String, _ fence: Fence) -> Bool {
        let body = line.dropFirst(line.indent)
        let run = body.prefix(while: { $0 == fence.character }).count
        return run >= fence.length && body.dropFirst(run).allSatisfy(\.isWhitespace)
    }

    static func isRule(_ line: String) -> Bool {
        let body = line.filter { !$0.isWhitespace }
        guard let character = body.first, "-*_".contains(character) else { return false }
        return body.count >= 3 && body.allSatisfy { $0 == character }
    }

    static func heading(_ line: String) -> MarkdownBlock? {
        let body = line.dropFirst(line.indent)
        let level = body.prefix(while: { $0 == "#" }).count
        let rest = body.dropFirst(level)
        guard (1...6).contains(level), rest.isEmpty || rest.first == " " else { return nil }
        return .heading(level: level, text: strippingClosingHashes(rest))
    }

    static func isQuote(_ line: String) -> Bool { line.dropFirst(line.indent).first == ">" }

    /// The delimiter a display equation opens its line with, and what follows it on that line.
    static func mathFence(_ line: String) -> (closer: String, rest: String)? {
        let body = line.trimmingCharacters(in: .whitespaces)
        if body.hasPrefix("$$") { return ("$$", String(body.dropFirst(2))) }
        if body.hasPrefix("\\[") { return ("\\]", String(body.dropFirst(2))) }
        return nil
    }

    /// A line that closes its own equation and then carries on is prose, not a display block.
    static func opensMath(_ line: String) -> Bool {
        guard let fence = mathFence(line) else { return false }
        guard let close = fence.rest.range(of: fence.closer) else { return true }
        return fence.rest[close.upperBound...].allSatisfy(\.isWhitespace)
    }

    static func strippingQuoteMarker(_ line: String) -> String {
        var body = line.dropFirst(line.indent).dropFirst()
        if body.first == " " { body = body.dropFirst() }
        return String(body)
    }

    static func listMarker(_ line: String) -> Marker? {
        let indent = line.indent
        let body = line.dropFirst(indent)
        guard let character = body.first else { return nil }
        var isOrdered = false
        var number = 1
        var width = 1
        if !"-*+".contains(character) {
            let digits = body.prefix(while: \.isNumber)
            guard digits.count <= 9, let value = Int(digits),
                let delimiter = body.dropFirst(digits.count).first, delimiter == "." || delimiter == ")"
            else { return nil }
            isOrdered = true
            number = value
            width = digits.count + 1
        }
        let rest = body.dropFirst(width)
        let gap = rest.prefix(while: { $0 == " " }).count
        guard rest.isEmpty || gap > 0 else { return nil }
        return Marker(
            indent: indent, contentIndent: indent + width + max(gap, 1), isOrdered: isOrdered,
            number: number)
    }

    /// `interrupting` is the CommonMark rule that only a `1.` may cut a paragraph short.
    static func startsBlock(_ line: String, interrupting: Bool) -> Bool {
        if fence(line) != nil || isRule(line) || heading(line) != nil || isQuote(line) || opensMath(line) {
            return true
        }
        guard let marker = listMarker(line) else { return false }
        return !interrupting || (!marker.isOrdered || marker.number == 1)
    }

    static func taskBox(_ text: String) -> (checked: Bool, rest: String)? {
        guard text.count >= 3, text.hasPrefix("["), text.dropFirst(2).first == "]" else { return nil }
        let box = text.dropFirst().first
        guard box == " " || box == "x" || box == "X" else { return nil }
        let rest = text.dropFirst(3)
        guard rest.isEmpty || rest.first == " " else { return nil }
        return (box != " ", String(rest.dropFirst(rest.isEmpty ? 0 : 1)))
    }

    static func tableCells(_ line: String) -> [String] {
        var body = Substring(line.trimmingCharacters(in: .whitespaces))
        if body.first == "|" { body = body.dropFirst() }
        if body.hasSuffix("|"), !body.hasSuffix("\\|") { body = body.dropLast() }
        var cells: [String] = []
        var current = ""
        var isEscaped = false
        for character in body {
            if isEscaped || character == "\\" {
                isEscaped = !isEscaped && character == "\\"
                current.append(character)
            } else if character == "|" {
                cells.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            } else {
                current.append(character)
            }
        }
        cells.append(current.trimmingCharacters(in: .whitespaces))
        return cells
    }

    /// The pipe is required: without it a lone `---` under a line of prose is a rule, not a table.
    static func tableAlignments(_ line: String) -> [MarkdownBlock.Table.Alignment]? {
        guard line.contains("|") else { return nil }
        var alignments: [MarkdownBlock.Table.Alignment] = []
        for cell in tableCells(line) {
            let dashes = cell.trimmingCharacters(in: CharacterSet(charactersIn: ":"))
            guard !dashes.isEmpty, dashes.allSatisfy({ $0 == "-" }) else { return nil }
            let isLeading = cell.hasPrefix(":")
            let isTrailing = cell.hasSuffix(":")
            alignments.append(isLeading && isTrailing ? .center : isTrailing ? .trailing : .leading)
        }
        return alignments.isEmpty ? nil : alignments
    }

    static func dedent(_ line: String, by count: Int) -> String {
        var body = Substring(line)
        var remaining = count
        while remaining > 0, let character = body.first, character == " " || character == "\t" {
            body = body.dropFirst()
            remaining -= 1
        }
        return String(body)
    }

    /// A closing `###` run counts only when spaced off the text, so `# C#` keeps its hash.
    private static func strippingClosingHashes(_ text: Substring) -> String {
        let body = text.trimmingCharacters(in: .whitespaces)
        let hashes = body.reversed().prefix(while: { $0 == "#" }).count
        guard hashes > 0, hashes < body.count,
            body[body.index(body.endIndex, offsetBy: -hashes - 1)] == " "
        else { return body }
        return body.dropLast(hashes).trimmingCharacters(in: .whitespaces)
    }
}

extension StringProtocol {
    fileprivate var isBlankLine: Bool { allSatisfy(\.isWhitespace) }

    /// Leading whitespace measured in characters, so it also indexes back into the line.
    fileprivate var indent: Int { prefix(while: { $0 == " " || $0 == "\t" }).count }
}

extension [String] {
    fileprivate func resized(to count: Int) -> [String] {
        self.count >= count
            ? Array(prefix(count)) : self + Array(repeating: "", count: count - self.count)
    }
}
