import Foundation

@MainActor
@Observable
final class ExtensionFormSession {
    typealias Field = ExtensionUI.Form.Field
    typealias Value = ExtensionUI.Form.Value

    struct Validation {
        let id: UUID
        let message: String?
        var fieldErrors: [String: String]
    }

    private struct Submission {
        let id: UUID
        let values: [String: Value]
        let focusRequestID: UUID?
    }

    enum DateInput {
        case date, time

        static let calendar: Calendar = {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .gmt
            return calendar
        }()

        private var style: Date.VerbatimFormatStyle {
            let pattern: Date.FormatString =
                switch self {
                case .date: "\(year: .padded(4))-\(month: .twoDigits)-\(day: .twoDigits)"
                case .time:
                    "\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)"
                }
            return Date.VerbatimFormatStyle(
                format: pattern, locale: Locale(identifier: "en_US_POSIX"), timeZone: .gmt,
                calendar: Self.calendar)
        }

        func date(from value: String) -> Date? {
            let style = style
            guard let date = try? style.parseStrategy.parse(value), style.format(date) == value else {
                return nil
            }
            return date
        }

        func value(from date: Date) -> String { style.format(date) }
    }

    private(set) var fields: [Field]
    private(set) var values: [String: Value]
    private(set) var pickerTitles: [String: String] = [:]
    var focusedField: String? {
        didSet {
            if let oldValue, focusedField != oldValue { emit(.blur, for: oldValue) }
        }
    }
    private(set) var focusRequestID: UUID?
    private(set) var validation: Validation?
    private let allowsFileAccess: Bool
    private let onInput: (ExtensionFormSession, ExtensionWire.Input) -> Void
    private var submission: Submission?
    @ObservationIgnored private var editedFields: Set<String> = []

    var isSubmitting: Bool { submission != nil }

    func isCurrentSubmission(_ id: UUID) -> Bool {
        submission?.id == id && editedFields.isEmpty
    }

    init(
        _ form: ExtensionUI.Form, allowsFileAccess: Bool = true,
        onInput: @escaping (ExtensionFormSession, ExtensionWire.Input) -> Void = { _, _ in }
    ) {
        fields = form.fields
        values = form.fields.initialValues
        self.allowsFileAccess = allowsFileAccess
        self.onInput = onInput
        focusedField = fields.first(where: canFocus)?.id
        apply(form.focus)
    }

    func beginSubmission() -> UUID? {
        guard !isSubmitting else { return nil }
        let id = UUID()
        submission = Submission(id: id, values: values, focusRequestID: focusRequestID)
        validation = nil
        return id
    }

    func cancelSubmission() {
        submission = nil
        editedFields.removeAll()
    }

    func completeSubmission(_ reply: ExtensionWire.FormSubmission) {
        guard let submission, submission.id == reply.id else { return }
        let edited = editedFields
        cancelSubmission()
        if let rejection = reply.rejection {
            let currentErrors = rejection.fieldErrors.filter { id, message in
                !message.isEmpty && values[id] != nil
            }
            let fieldErrors = currentErrors.filter { id, _ in
                !edited.contains(id) && submission.values[id] == values[id]
            }
            let message =
                rejection.message.flatMap { $0.isEmpty ? nil : $0 }
                ?? (currentErrors.isEmpty ? String(localized: "Couldn’t submit the form. Try again.") : nil)
            guard message != nil || !fieldErrors.isEmpty else { return }
            validation = Validation(id: reply.id, message: message, fieldErrors: fieldErrors)
            if let invalid = fields.first(where: { fieldErrors[$0.id] != nil && canFocus($0) }) {
                focusedField = invalid.id
            }
        } else {
            var reset = fields.initialValues
            for id in edited { reset[id] = values[id] }
            values = reset
            pickerTitles = pickerTitles.filter { edited.contains($0.key) }
            if edited.isEmpty, submission.focusRequestID == focusRequestID {
                focusedField = fields.first(where: canFocus)?.id
            }
        }
    }

    func update(to form: ExtensionUI.Form, restoring: Bool = false) {
        if form.fields != fields {
            let previous = Dictionary(
                fields.map { ($0.id, $0.kind) }, uniquingKeysWith: { first, _ in first })
            var merged = form.fields.initialValues
            for field in form.fields {
                guard let old = previous[field.id], let entered = values[field.id],
                    old.isSecure == field.kind.isSecure, old.picker == field.kind.picker,
                    isSubmitting || restoring || field.kind.hasSameDefault(as: old),
                    let retained = field.kind.normalized(entered)
                else { continue }
                merged[field.id] = retained
            }
            if let validation, !validation.fieldErrors.isEmpty {
                self.validation?.fieldErrors = validation.fieldErrors.filter {
                    values[$0.key] == merged[$0.key]
                }
            }
            pickerTitles = pickerTitles.filter { merged[$0.key] != nil && merged[$0.key] == values[$0.key] }
            values = merged
            fields = form.fields
            if !fields.contains(where: { $0.id == focusedField && canFocus($0) }) {
                focusedField = fields.first(where: canFocus)?.id
            }
        }
        apply(form.focus)
    }

    private func apply(_ request: ExtensionUI.Form.FocusRequest?) {
        guard let request, request.id != focusRequestID,
            fields.contains(where: { $0.id == request.fieldID && canFocus($0) })
        else { return }
        focusRequestID = request.id
        focusedField = request.fieldID
    }

    func text(of field: String) -> String {
        guard case .text(let text)? = values[field] else { return "" }
        return text
    }

    func isOn(_ field: String) -> Bool { values[field] == .bool(true) }

    func choices(in field: String) -> [String] {
        guard case .texts(let choices)? = values[field] else { return [] }
        return choices
    }

    func set(_ value: Value, for id: String) {
        guard let field = fields.first(where: { $0.id == id }),
            let value = field.kind.normalized(value), values[id] != value
        else { return }
        values[id] = value
        if isSubmitting { editedFields.insert(id) }
        if validation?.fieldErrors[id] != nil { validation?.fieldErrors.removeValue(forKey: id) }
        emit(.change, for: id)
    }

    func setPickedValue(_ value: String, title: String?, for id: String) {
        pickerTitles[id] = title
        set(.text(value), for: id)
    }

    private func emit(_ event: Field.Event, for id: String) {
        guard let field = fields.first(where: { $0.id == id }), !field.kind.isSecure,
            field.events?.contains(event) == true, let value = values[id]
        else { return }
        switch event {
        case .change: onInput(self, .formChange(fieldID: id, value: value))
        case .blur: onInput(self, .formBlur(fieldID: id, value: value))
        }
    }

    func advanceFocus(backwards: Bool) {
        let ids = fields.filter(canFocus).map(\.id)
        guard !ids.isEmpty else { return }
        guard let index = ids.firstIndex(where: { $0 == focusedField }) else {
            focusedField = backwards ? ids.last : ids.first
            return
        }
        focusedField = ids[(index + (backwards ? ids.count - 1 : 1)) % ids.count]
    }

    private func canFocus(_ field: Field) -> Bool {
        switch field.kind {
        case .separator: false
        case .picker(.file), .picker(.folder): allowsFileAccess
        default: true
        }
    }
}

private extension [ExtensionUI.Form.Field] {
    var initialValues: [String: ExtensionUI.Form.Value] {
        Dictionary(
            compactMap { field in field.kind.initialValue.map { (field.id, $0) } },
            uniquingKeysWith: { first, _ in first })
    }
}

private extension ExtensionUI.Form.Field.Kind {
    var isSecure: Bool {
        if case .secureText = self { return true }
        return false
    }

    var picker: ExtensionUI.Form.Picker? {
        if case .picker(let kind) = self { return kind }
        return nil
    }

    var initialValue: ExtensionUI.Form.Value? {
        switch self {
        case .text(let value, _), .textArea(let value, _): .text(value)
        case .secureText, .picker: .text("")
        case .checkbox(let isOn): .bool(isOn)
        case .dropdown(_, let value): normalized(.text(value ?? "")) ?? .text("")
        case .multiSelect(_, let values): normalized(.texts(values))
        case .date(let value):
            .text(ExtensionFormSession.DateInput.date.date(from: value) == nil ? "1970-01-01" : value)
        case .time(let value):
            .text(ExtensionFormSession.DateInput.time.date(from: value) == nil ? "00:00" : value)
        case .separator: nil
        }
    }

    func hasSameDefault(as previous: Self) -> Bool {
        switch (self, previous) {
        case (.dropdown(_, let value), .dropdown(_, let old)):
            (value ?? "") == (old ?? "")
        case (.multiSelect(_, let values), .multiSelect(_, let old)):
            values == old
        default:
            initialValue == previous.initialValue
        }
    }

    func normalized(_ value: ExtensionUI.Form.Value) -> ExtensionUI.Form.Value? {
        switch (self, value) {
        case (.text, .text), (.textArea, .text), (.secureText, .text), (.picker, .text), (.checkbox, .bool):
            value
        case (.dropdown(let options, _), .text(let choice)):
            choice.isEmpty || options.contains { $0.value == choice } ? value : nil
        case (.multiSelect(let options, _), .texts(let choices)):
            orderedChoices(choices, in: options)
        case (.date, .text(let date)):
            ExtensionFormSession.DateInput.date.date(from: date) != nil ? value : nil
        case (.time, .text(let time)):
            ExtensionFormSession.DateInput.time.date(from: time) != nil ? value : nil
        default: nil
        }
    }

    private func orderedChoices(
        _ choices: [String], in options: [ExtensionUI.Form.Option]
    ) -> ExtensionUI.Form.Value {
        var selected = Set(choices)
        return .texts(options.compactMap { selected.remove($0.value) })
    }
}
