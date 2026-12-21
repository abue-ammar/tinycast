import Foundation

/// A chain can be drawn without a graph engine. Keep other Mermaid diagrams as source.
struct MarkdownFlow: Equatable {
    let horizontal: Bool
    let labels: [String]

    init?(_ text: String) {
        guard text.utf8.count <= 4096 else { return nil }
        let lines = text.split { $0.isNewline || $0 == ";" }
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard let heading = lines.first?.wholeMatch(of: /(?:graph|flowchart)\s+(LR|TD|TB)/) else {
            return nil
        }
        horizontal = heading.1 == "LR"
        var ids: [String] = []
        var names: [String: String] = [:]
        for line in lines.dropFirst() {
            let nodes = line.components(separatedBy: "-->")
            guard nodes.count > 1 else { return nil }
            for (index, node) in nodes.enumerated() {
                guard let match = node.wholeMatch(of: /\s*([a-zA-Z0-9_]+)(?:\[([^\[\]]+)\])?\s*/) else {
                    return nil
                }
                let id = String(match.1)
                if index == 0, !ids.isEmpty {
                    guard ids.last == id else { return nil }
                } else {
                    guard ids.count < 16, !ids.contains(id) else { return nil }
                    ids.append(id)
                }
                if let name = match.2 { names[id] = String(name) }
            }
        }
        guard !ids.isEmpty else { return nil }
        labels = ids.map { names[$0] ?? $0 }
    }
}
