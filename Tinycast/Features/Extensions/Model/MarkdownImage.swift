import Foundation

struct MarkdownImage: Hashable {
    let url: URL
    let altText: String?
    private(set) var width: Int?
    private(set) var height: Int?
    private(set) var tint: ExtensionUI.Color?

    init(_ url: URL, altText: String?) {
        self.url = url
        self.altText = altText
        for item in URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [] {
            guard let value = item.value else { continue }
            switch item.name {
            case "width", "raycast-width": width = Self.dimension(value)
            case "height", "raycast-height": height = Self.dimension(value)
            case "tint", "raycast-tint-color": tint = .init(rawValue: value)
            default: break
            }
        }
    }

    /// Recognize a standalone image, never evaluate HTML or allow it to load resources.
    init?(tag: String) {
        guard tag.hasPrefix("<img "), tag.hasSuffix(">") else { return nil }
        var body = tag.dropFirst(4).dropLast()
        if body.last == "/" { body.removeLast() }
        var fields: [String: String] = [:]
        while !body.allSatisfy(\.isWhitespace) {
            guard let match = body.prefixMatch(of: /\s+(src|alt|width|height)\s*=\s*(?:"([^"]*)"|'([^']*)')/),
                fields[String(match.1)] == nil, let value = match.2 ?? match.3
            else { return nil }
            fields[String(match.1)] = String(value)
            body = body[match.range.upperBound...]
        }
        guard let source = fields["src"], !source.isEmpty, let url = URL(string: source) else { return nil }
        self.init(url, altText: fields["alt"])
        if let value = fields["width"] { width = Self.dimension(value) }
        if let value = fields["height"] { height = Self.dimension(value) }
    }

    private static func dimension(_ text: String) -> Int? {
        guard let number = Int(text), number > 0 else { return nil }
        return min(number, 512)
    }
}
