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
        values = form.fields.initialValues
        focusedField = form.fields.first?.id
    }

    /// Starts over, as after a submit.
    func reset(to form: ExtensionUI.Form) {
        fields = form.fields
        values = form.fields.initialValues
        focusedField = form.fields.first?.id
    }

    /// A render keeps what the user entered, unless the extension changed that field itself.
    func update(to form: ExtensionUI.Form) {
        guard form.fields != fields else { return }
        let previous = fields.initialValues
        var merged = form.fields.initialValues
        for field in form.fields where previous[field.id] == merged[field.id] {
            if let entered = values[field.id], field.kind.accepts(entered) { merged[field.id] = entered }
        }
        values = merged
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

private extension [ExtensionUI.Form.Field] {
    var initialValues: [String: ExtensionWire.Value] {
        Dictionary(map { ($0.id, $0.kind.initialValue) }, uniquingKeysWith: { first, _ in first })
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
