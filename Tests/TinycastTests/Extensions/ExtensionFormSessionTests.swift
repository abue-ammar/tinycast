import Foundation
import Testing

@testable import Tinycast

@MainActor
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

    @Test func aResetDropsWhatTheUserEntered() {
        let session = ExtensionFormSession(Self.form(Self.name, Self.isPublic))
        session.set(.text("Grace"), for: "name")
        session.advanceFocus(backwards: false)
        session.reset(to: Self.form(Self.name, Self.isPublic))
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
            to: Self.form(Field(id: "tone", title: "Tone", kind: .dropdown(options: options, value: nil))))
        #expect(session.text(of: "tone") == expected)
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
