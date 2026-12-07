import Foundation

nonisolated extension ExtensionManifest.Command {
    func missingArgument(in input: [String: String]) -> Argument? {
        arguments?.first { $0.isRequired && $0.value(in: input) == nil }
    }

    func suppliedArguments(in input: [String: String]) -> [String: String] {
        arguments?.reduce(into: [:]) { $0[$1.name] = $1.value(in: input) } ?? [:]
    }
}

nonisolated extension ExtensionManifest.Command.Argument {
    func value(in input: [String: String]) -> String? {
        if let text = input[name], accepts(text) { return text }
        if let defaultValue, kind != .secure, accepts(defaultValue) { return defaultValue }
        return nil
    }

    private func accepts(_ text: String) -> Bool {
        guard text.contains(where: { !$0.isWhitespace }) else { return false }
        return kind != .choice || options?.contains(text) == true
    }
}
