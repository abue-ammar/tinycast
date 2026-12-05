import Foundation

@MainActor
@Observable
final class ExtensionFormSession {
    struct Validation {
        let id: UUID
        let message: String?
        var fieldErrors: [String: String]
    }

    private struct Submission {
        let id: UUID
        let values: [String: ExtensionWire.Value]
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

    private(set) var fields: [ExtensionUI.Form.Field]
    private(set) var values: [String: ExtensionWire.Value]
    var focusedField: String?
    private(set) var validation: Validation?
    private var submission: Submission?
    @ObservationIgnored private var editedFields: Set<String> = []

    var isSubmitting: Bool { submission != nil }

    init(_ form: ExtensionUI.Form) {
        fields = form.fields
        values = form.fields.initialValues
        focusedField = form.fields.first?.id
    }

    func beginSubmission() -> UUID? {
        guard !isSubmitting else { return nil }
        let id = UUID()
        submission = Submission(id: id, values: values)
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
            if let invalid = fields.first(where: { fieldErrors[$0.id] != nil }) {
                focusedField = invalid.id
            }
        } else {
            var reset = fields.initialValues
            for id in edited { reset[id] = values[id] }
            values = reset
            if edited.isEmpty { focusedField = fields.first?.id }
        }
    }

    func update(to form: ExtensionUI.Form) {
        guard form.fields != fields else { return }
        let previous = isSubmitting ? [:] : fields.initialValues
        var merged = form.fields.initialValues
        for field in form.fields where isSubmitting || previous[field.id] == merged[field.id] {
            if let entered = values[field.id], field.kind.accepts(entered) { merged[field.id] = entered }
        }
        if let validation, !validation.fieldErrors.isEmpty {
            self.validation?.fieldErrors = validation.fieldErrors.filter { values[$0.key] == merged[$0.key] }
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
        guard values[field] != value, fields.first(where: { $0.id == field })?.kind.accepts(value) == true
        else { return }
        values[field] = value
        if isSubmitting { editedFields.insert(field) }
        if validation?.fieldErrors[field] != nil { validation?.fieldErrors.removeValue(forKey: field) }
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
        case .date(let value):
            .text(ExtensionFormSession.DateInput.date.date(from: value) == nil ? "1970-01-01" : value)
        case .time(let value):
            .text(ExtensionFormSession.DateInput.time.date(from: value) == nil ? "00:00" : value)
        }
    }

    func accepts(_ value: ExtensionWire.Value) -> Bool {
        switch (self, value) {
        case (.text, .text), (.textArea, .text), (.checkbox, .bool): true
        case (.dropdown(let options, _), .text(let choice)):
            choice.isEmpty || options.contains { $0.value == choice }
        case (.date, .text(let date)): ExtensionFormSession.DateInput.date.date(from: date) != nil
        case (.time, .text(let time)): ExtensionFormSession.DateInput.time.date(from: time) != nil
        default: false
        }
    }
}
