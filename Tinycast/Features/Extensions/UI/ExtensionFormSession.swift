import Foundation

/// What the user has entered in an extension's Form, kept across its renders until it is submitted.
@MainActor
@Observable
final class ExtensionFormSession {
    private(set) var fields: [ExtensionUI.Form.Field]
    private(set) var values: [String: ExtensionWire.Value]
    var focusedField: String?

    init(_ form: ExtensionUI.Form) {
        fields = form.fields
        values = Dictionary(
            form.fields.map { ($0.id, $0.kind.initialValue) }, uniquingKeysWith: { first, _ in first })
        focusedField = form.fields.first?.id
    }

    /// A render keeps what the user entered, unless the extension changed that field itself.
    func update(to form: ExtensionUI.Form) {
        guard form.fields != fields else { return }
        let previous = Dictionary(
            fields.map { ($0.id, $0.kind.initialValue) }, uniquingKeysWith: { first, _ in first })
        values = Dictionary(
            form.fields.map { field in
                let initial = field.kind.initialValue
                guard previous[field.id] == initial, let entered = values[field.id],
                    field.kind.accepts(entered)
                else { return (field.id, initial) }
                return (field.id, entered)
            }, uniquingKeysWith: { first, _ in first })
        fields = form.fields
        if !fields.contains(where: { $0.id == focusedField }) { focusedField = fields.first?.id }
    }

    func text(of field: String) -> String {
        guard case .text(let text)? = values[field] else { return "" }
        return text
    }

    func isOn(_ field: String) -> Bool { values[field] == .bool(true) }

    func set(_ value: ExtensionWire.Value, for field: String) {
        values[field] = value
    }

    func advanceFocus(backwards: Bool) {
        guard !fields.isEmpty else { return }
        let index = fields.firstIndex { $0.id == focusedField } ?? 0
        focusedField = fields[(index + (backwards ? fields.count - 1 : 1)) % fields.count].id
    }
}

private extension ExtensionUI.Form.Field.Kind {
    var initialValue: ExtensionWire.Value {
        switch self {
        case .text(let value, _), .textArea(let value, _): .text(value)
        case .checkbox(let isOn): .bool(isOn)
        case .dropdown(_, let value): .text(value ?? "")
        }
    }

    func accepts(_ value: ExtensionWire.Value) -> Bool {
        switch (self, value) {
        case (.text, .text), (.textArea, .text), (.checkbox, .bool): true
        case (.dropdown(let options, _), .text(let choice)): choice.isEmpty || options.contains(choice)
        default: false
        }
    }
}
