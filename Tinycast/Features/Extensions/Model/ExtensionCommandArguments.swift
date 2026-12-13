import Foundation

nonisolated extension ExtensionManifest.Command {
    func missingArgument(in input: [String: String]) -> Argument? {
        arguments?.first { $0.isRequired && $0.value(in: input) == nil }
    }

    func suppliedArguments(in input: [String: String]) -> [String: String] {
        arguments?.reduce(into: [:]) { $0[$1.name] = $1.value(in: input) } ?? [:]
    }

    func acceptsLaunchArguments(_ values: [String: String]) -> Bool {
        values.allSatisfy { name, value in
            guard let field = arguments?.first(where: { $0.name == name }) else { return false }
            return field.kind == .text || (field.kind == .choice && field.accepts(value))
        }
    }

    func linkArguments(in draft: [String: String]) -> [String: String] {
        arguments?.reduce(into: [:]) { values, field in
            guard field.kind != .secure, let value = draft[field.name], field.accepts(value) else { return }
            values[field.name] = value
        } ?? [:]
    }
}

nonisolated extension ExtensionManifest.Command.Argument {
    func value(in input: [String: String]) -> String? {
        if let text = input[name], accepts(text) { return text }
        if let defaultValue, kind != .secure, accepts(defaultValue) { return defaultValue }
        return nil
    }

    fileprivate func accepts(_ text: String) -> Bool {
        guard text.contains(where: { !$0.isWhitespace }) else { return false }
        return kind != .choice || options?.contains(text) == true
    }
}
