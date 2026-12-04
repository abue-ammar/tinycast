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
    fileprivate func value(in input: [String: String]) -> String? {
        guard let text = input[name], text.contains(where: { !$0.isWhitespace }) else { return nil }
        return text
    }
}
