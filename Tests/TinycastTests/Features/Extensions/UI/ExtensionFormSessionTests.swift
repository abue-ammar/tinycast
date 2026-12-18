import Foundation
import Testing

@testable import Tinycast

extension ExtensionsSuite.UI {
    @MainActor
    @Suite("Forms")
    struct ExtensionFormSessionTests {
        private typealias Field = ExtensionUI.Form.Field

        private static let name = Field(id: "name", title: "Name", kind: .text(value: "Ada"))
        private static let note = Field(id: "note", title: "Note", kind: .textArea(value: ""))
        private static let isPublic = Field(id: "public", title: "Public", kind: .checkbox(true))
        private static let tone = Field(
            id: "tone", title: "Tone", kind: .dropdown(options: ["Warm", "Formal"], value: nil))

        private static func form(_ fields: Field...) -> ExtensionUI.Form {
            ExtensionUI.Form(fields: fields, actions: [])
        }

        // MARK: Values

        @Test func everyFieldStartsWithTheValueTheExtensionGaveIt() {
            let session = ExtensionFormSession(Self.form(Self.name, Self.note, Self.isPublic, Self.tone))
            #expect(
                session.values == [
                    "name": .text("Ada"), "note": .text(""), "public": .bool(true), "tone": .text("")
                ])
        }

        @Test func aRenderKeepsWhatTheUserEntered() {
            let session = ExtensionFormSession(Self.form(Self.name))
            session.set(.text("Grace"), for: "name")
            let renamed = Field(id: "name", title: "Full Name", kind: .text(value: "Ada"))
            session.update(to: Self.form(renamed))
            #expect(session.text(of: "name") == "Grace")
            #expect(session.fields.map(\.title) == ["Full Name"])
        }

        @Test func aValueTheExtensionChangesReplacesWhatTheUserEntered() {
            let session = ExtensionFormSession(Self.form(Self.name))
            session.set(.text("Grace"), for: "name")
            session.update(to: Self.form(Field(id: "name", title: "Name", kind: .text(value: "Alan"))))
            #expect(session.text(of: "name") == "Alan")
        }

        @Test func aResetDropsWhatTheUserEntered() throws {
            let session = ExtensionFormSession(Self.form(Self.name, Self.isPublic))
            session.set(.text("Grace"), for: "name")
            session.advanceFocus(backwards: false)
            session.completeSubmission(.init(id: try #require(session.beginSubmission())))
            #expect(session.values == ["name": .text("Ada"), "public": .bool(true)])
            #expect(session.focusedField == "name")
        }

        @Test func aRenderAddsAndDropsFields() {
            let session = ExtensionFormSession(Self.form(Self.name, Self.isPublic))
            session.update(to: Self.form(Self.name, Self.tone))
            #expect(session.values == ["name": .text("Ada"), "tone": .text("")])
        }

        @Test(arguments: [(["Warm", "Formal", "Terse"], "Formal"), (["Warm"], "")])
        func aChoiceLastsWhileItIsOffered(_ options: [String], _ expected: String) {
            let session = ExtensionFormSession(Self.form(Self.tone))
            session.set(.text("Formal"), for: "tone")
            session.update(
                to: Self.form(
                    Field(
                        id: "tone", title: "Tone",
                        kind: .dropdown(options: options.map { .init(value: $0, title: $0) }, value: nil))))
            #expect(session.text(of: "tone") == expected)
        }

        @Test func aMultiSelectKeepsValidChoicesInOptionOrder() {
            let field = Field(id: "labels", title: "Labels", kind: .multiSelect(options: ["work", "home"]))
            let session = ExtensionFormSession(Self.form(field))
            session.set(.texts(["home", "work", "home", "unknown"]), for: field.id)
            #expect(session.values[field.id] == .texts(["work", "home"]))

            session.update(
                to: Self.form(
                    Field(id: field.id, title: field.title, kind: .multiSelect(options: ["home", "travel"]))))
            #expect(session.values[field.id] == .texts(["home"]))
        }

        @Test func eventsReportOptedInEditsAndBlurWithoutExposingSecureInput() {
            let name = Field(id: "name", title: "Name", kind: .text(value: ""), events: [.change, .blur])
            let secret = Field(id: "code", title: "Code", kind: .secureText(), events: [.change, .blur])
            let separator = Field(id: "divider", title: "", kind: .separator)
            var received: [ExtensionWire.Input] = []
            let session = ExtensionFormSession(Self.form(name, separator, secret)) { _, input in
                received.append(input)
            }
            session.set(.text("Ada"), for: name.id)
            session.set(.text("Ada"), for: name.id)
            session.advanceFocus(backwards: false)
            #expect(session.focusedField == secret.id)
            session.set(.text("test-code"), for: secret.id)
            session.advanceFocus(backwards: true)
            #expect(session.values[separator.id] == nil)
            #expect(session.values[secret.id] == .text("test-code"))
            #expect(
                received == [
                    .formChange(fieldID: "name", value: .text("Ada")),
                    .formBlur(fieldID: "name", value: .text("Ada"))
                ])
        }

        @Test func restoringAFormKeepsPickerValuesAndDoesNotRepeatItsFocusRequest() throws {
            let picker = Field(id: "report", title: "Report", kind: .picker(.file))
            let request = ExtensionUI.Form.FocusRequest(fieldID: picker.id)
            let tree = ExtensionUI.Form(fields: [Self.name, picker], actions: [], focus: request)
            let session = ExtensionFormSession(tree)
            #expect(session.focusedField == picker.id)
            session.setPickedValue("file:///var/tmp/report.txt", title: "report.txt", for: picker.id)
            session.set(.text("Grace"), for: Self.name.id)
            session.advanceFocus(backwards: true)

            let changedDefault = Field(id: Self.name.id, title: "Name", kind: .text(value: "Updated default"))
            session.update(
                to: .init(fields: [changedDefault, picker], actions: [], focus: request), restoring: true)
            #expect(session.focusedField == Self.name.id)
            #expect(session.text(of: Self.name.id) == "Grace")
            #expect(session.pickerTitles[picker.id] == "report.txt")

            let submit = try #require(session.beginSubmission())
            session.completeSubmission(.init(id: submit))
            #expect(session.values[picker.id] == .text(""))
            #expect(session.pickerTitles[picker.id] == nil)
        }

        @Test func aNewFocusRequestWinsOverAnAcceptedSubmit() throws {
            let session = ExtensionFormSession(Self.form(Self.name, Self.note))
            let submit = try #require(session.beginSubmission())
            session.update(
                to: .init(fields: session.fields, actions: [], focus: .init(fieldID: Self.note.id)))
            session.completeSubmission(.init(id: submit))
            #expect(session.focusedField == Self.note.id)
        }

        @Test func focusSkipsUnavailableFileAndFolderPickers() {
            let file = Field(id: "file", title: "File", kind: .picker(.file))
            let folder = Field(id: "folder", title: "Folder", kind: .picker(.folder))
            let app = Field(id: "app", title: "App", kind: .picker(.application))
            let tree = ExtensionUI.Form(
                fields: [file, Self.name, folder, app], actions: [], focus: .init(fieldID: folder.id))
            let session = ExtensionFormSession(tree, allowsFileAccess: false)
            #expect(session.focusedField == Self.name.id)
            session.advanceFocus(backwards: false)
            #expect(session.focusedField == app.id)
        }

        @Test func anAcceptedSubmitResetsToTheLatestDefaultsAndKeepsNewerEdits() throws {
            let session = ExtensionFormSession(Self.form(Self.name, Self.note, Self.isPublic))
            session.set(.text("Grace"), for: "name")
            session.set(.text("Original note"), for: "note")
            let id = try #require(session.beginSubmission())
            session.set(.text("New note"), for: "note")
            session.focusedField = "note"

            let updated = Field(id: "name", title: "Name", kind: .text(value: "Alan"))
            session.update(to: Self.form(updated, Self.note, Self.isPublic))
            #expect(session.text(of: "name") == "Grace")
            #expect(session.isSubmitting)
            session.completeSubmission(.init(id: id))

            #expect(
                session.values == ["name": .text("Alan"), "note": .text("New note"), "public": .bool(true)])
            #expect(session.focusedField == "note")
            #expect(!session.isSubmitting)
        }

        @Test func rejectionSkipsErrorsForEditedFieldsAndDoesNotTakeTheirFocus() throws {
            let session = ExtensionFormSession(Self.form(Self.name, Self.note))
            session.focusedField = "note"
            let id = try #require(session.beginSubmission())
            session.set(.text("Grace"), for: "name")
            session.set(.text("Ada"), for: "name")
            session.completeSubmission(
                .init(id: id, rejection: .init(fieldErrors: ["name": "Enter a name."])))
            #expect(session.validation == nil)
            #expect(session.focusedField == "note")
            #expect(session.text(of: "name") == "Ada")
            #expect(!session.isSubmitting)
        }

        @Test func anAbandonedReplyCannotCompleteANewerSubmit() throws {
            let session = ExtensionFormSession(Self.form(Self.name))
            let old = try #require(session.beginSubmission())
            session.cancelSubmission()
            let current = try #require(session.beginSubmission())
            session.set(.text("New name"), for: "name")
            session.completeSubmission(.init(id: old, rejection: .init(message: "Old failure")))
            #expect(session.isSubmitting)
            #expect(session.validation == nil)
            session.completeSubmission(.init(id: current))
            #expect(session.text(of: "name") == "New name")
            #expect(!session.isSubmitting)
        }

        @Test(arguments: [
            (ExtensionFormSession.DateInput.date, "2026-03-08", "2026-11-01", "2026-02-29"),
            (.time, "01:30", "02:30", "24:00")
        ])
        func calendarInputsRoundTripLocalComponents(
            _ input: ExtensionFormSession.DateInput, _ first: String, _ second: String, _ invalid: String
        ) throws {
            #expect(input.value(from: try #require(input.date(from: first))) == first)
            #expect(input.value(from: try #require(input.date(from: second))) == second)
            #expect(input.date(from: invalid) == nil)
        }

        @Test func calendarEditsLastThroughRejectionAndResetOnSuccess() throws {
            let date = Field(id: "date", title: "Due date", kind: .date(value: "2028-02-28"))
            let time = Field(id: "time", title: "Due time", kind: .time(value: "23:59"))
            let form = ExtensionFormSession(Self.form(date, time))
            form.set(.text("2028-02-29"), for: date.id)
            form.set(.text("00:00"), for: time.id)
            form.set(.text("2028-02-30"), for: date.id)
            form.set(.text("24:00"), for: time.id)
            form.focusedField = time.id
            let rejected = try #require(form.beginSubmission())
            form.completeSubmission(
                .init(id: rejected, rejection: .init(fieldErrors: [date.id: "Review the date."])))
            #expect(form.focusedField == date.id)
            #expect(form.values == [date.id: .text("2028-02-29"), time.id: .text("00:00")])

            let accepted = try #require(form.beginSubmission())
            form.completeSubmission(.init(id: accepted))
            #expect(form.values == [date.id: .text("2028-02-28"), time.id: .text("23:59")])
        }

        // MARK: Focus

        @Test func focusStartsOnTheFirstFieldAndWraps() {
            let session = ExtensionFormSession(Self.form(Self.name, Self.isPublic))
            #expect(session.focusedField == "name")
            session.advanceFocus(backwards: false)
            #expect(session.focusedField == "public")
            session.advanceFocus(backwards: false)
            #expect(session.focusedField == "name")
            session.advanceFocus(backwards: true)
            #expect(session.focusedField == "public")
        }

        @Test func focusLeavesAFieldThatIsGone() {
            let session = ExtensionFormSession(Self.form(Self.name, Self.isPublic))
            session.focusedField = "public"
            session.update(to: Self.form(Self.name))
            #expect(session.focusedField == "name")
        }
    }
}
