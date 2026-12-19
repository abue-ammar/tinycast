import AppKit
import Testing
import XCUIAutomation

@MainActor
struct Desktop {
    let app: XCUIApplication
    let home: URL
    let support: URL

    func search(_ screen: String = "launcher") -> XCUIElement {
        app.textFields["palette.search.\(screen)"]
    }

    var note: XCUIElement { app.textViews["notes.editor"] }

    func key(_ key: XCUIKeyboardKey, _ modifiers: XCUIElement.KeyModifierFlags = []) {
        app.typeKey(key, modifierFlags: modifiers)
    }

    func command(_ letter: String, shift: Bool = false) {
        app.typeKey(letter, modifierFlags: shift ? [.command, .shift] : .command)
    }

    func launch(_ name: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
        try find(name, sourceLocation: sourceLocation)
        key(.return)
    }

    func find(_ name: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let field = search()
        try field.requireText("", sourceLocation: sourceLocation)
        app.typeText(name)
        try field.requireText(name, sourceLocation: sourceLocation)
        try app.staticTexts[name].requireVisible(sourceLocation: sourceLocation)
    }

    func button(startingWith title: String) -> XCUIElement {
        // SwiftUI appends the shortcut keycaps to the button title.
        app.buttons.matching(NSPredicate(format: "title BEGINSWITH %@ OR label BEGINSWITH %@", title, title))
            .firstMatch
    }

    func action(_ title: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
        command("k")
        let filter = app.textFields["Search for actions…"]
        try filter.requireText("", sourceLocation: sourceLocation)
        app.typeText(title)
        try filter.requireText(title, sourceLocation: sourceLocation)
        try button(startingWith: title).requireVisible(sourceLocation: sourceLocation)
        key(.return)
        try filter.requireGone(sourceLocation: sourceLocation)
    }

    func relaunch() throws {
        app.launch()
        try search().requireText("")
    }

    func openHistory() async throws {
        let url = try #require(URL(string: "tinycast-dev-e2e://command/calculator-history"))
        try await reopen(url: url)
    }

    func reopen(url: URL? = nil) async throws {
        let instances = NSRunningApplication.runningApplications(withBundleIdentifier: EndToEnd.bundleID)
        try #require(instances.count == 1)
        let bundle = try #require(instances.first?.bundleURL)
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        if let url {
            _ = try await NSWorkspace.shared.open(
                [url], withApplicationAt: bundle, configuration: configuration)
        } else {
            _ = try await NSWorkspace.shared.openApplication(at: bundle, configuration: configuration)
        }
    }
}

extension XCUIElement {
    func clickWhenReady(sourceLocation: SourceLocation = #_sourceLocation) throws {
        try requireVisible(sourceLocation: sourceLocation)
        try #require(isEnabled, sourceLocation: sourceLocation)
        click()
    }

    func requireVisible(sourceLocation: SourceLocation = #_sourceLocation) throws {
        if !exists { try #require(waitForExistence(timeout: 4), sourceLocation: sourceLocation) }
    }

    func requireGone(sourceLocation: SourceLocation = #_sourceLocation) throws {
        if exists { try #require(waitForNonExistence(timeout: 3), sourceLocation: sourceLocation) }
    }

    private var textValue: String? { value as? String }

    func requireText(_ expected: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
        try requireVisible(sourceLocation: sourceLocation)
        if textValue == expected { return }
        try #require(
            wait(for: \.textValue, toEqual: expected, timeout: 3),
            "Expected \"\(expected)\", got \"\(textValue ?? "nil")\" in \(identifier)",
            sourceLocation: sourceLocation)
    }
}
