import AppKit
import SwiftUI
import Testing

@testable import Tinycast

extension PaletteSuite {
    @MainActor
    @Suite("Search Field")
    struct PaletteSearchFieldTests {
        @Test(arguments: InterfaceSize.allCases)
        func headerEditorsStayInsideTheirFields(_ size: InterfaceSize) throws {
            let metrics = size.metrics
            let view = MountedView(
                HeaderFields().environment(PaletteState()).environment(\.metrics, metrics),
                height: metrics.size.headerHeight)
            try checkEditorBounds(in: view, count: 3)
        }

        @Test(arguments: [PopoverMenu.Search.Placement.top, .bottom])
        func menuSearchKeepsTheTextCursorOutOfTheRows(_ placement: PopoverMenu.Search.Placement) throws {
            let menu = PopoverMenu(
                items: [], selection: .constant(0), onActivate: { _ in },
                search: .init(placeholder: "Search", placement: placement))
            let view = MountedView(menu.environment(PaletteState()), height: 160)
            try checkEditorBounds(in: view, count: 1)
        }

        private func checkEditorBounds(in view: MountedView, count: Int) throws {
            let fields = view.views(ofType: NSTextField.self).filter(\.isEditable)
            try #require(fields.count == count)
            for field in fields {
                try #require(view.window.makeFirstResponder(field))
                view.render()
                let editor = try #require(field.currentEditor() as? NSTextView)
                // AppKit tracks the I-beam over the editor's visible rect.
                let visible = editor.convert(editor.visibleRect, to: field)
                #expect(!visible.isEmpty)
                #expect(field.bounds.contains(visible))
            }
        }

        @Test(arguments: InterfaceSize.allCases)
        func theQueryStaysLevelWhenFocusMovesToAnArgumentAndBack(_ size: InterfaceSize) throws {
            let header = try Header(size)
            let editor = try header.focusSearch()
            // Resigning focus would synchronously run the system's text checks on the test glyph.
            editor.enabledTextCheckingTypes = 0
            let prompt = try header.inkBounds().midY
            editor.insertText("H", replacementRange: editor.selectedRange())
            #expect(header.state.query == "H")
            let before = try header.inkBounds().midY

            try #require(header.view.window.makeFirstResponder(header.argument))
            try #require(header.argument.currentEditor() != nil)
            let unfocused = try header.inkBounds().midY
            let returned = try header.focusSearch()
            returned.moveToEndOfDocument(nil)
            let after = try header.inkBounds().midY

            // The fainter prompt can lose one antialiased edge pixel at the opacity cutoff.
            #expect(abs(prompt - before) <= 0.5)
            #expect(unfocused == before)
            #expect(after == before)
        }

        @Test func changingScreensUpdatesThePromptWithoutInterruptingEditing() throws {
            let header = try Header()
            let editor = try header.focusSearch()
            let original = try header.inkBounds()
            header.state.prepare(mode: .snippets)
            let snippets = try header.inkBounds()

            #expect(snippets.width > original.width)
            #expect(header.search.accessibilityLabel() == PaletteMode.snippets.placeholder)
            #expect(header.search.accessibilityIdentifier() == "palette.search.snippets")
            #expect(header.search.currentEditor() === editor)
        }

        @Test func aLongQueryStaysOnOneLineWithinTheAvailableWidth() throws {
            let header = try Header()
            let editor = try header.focusSearch()
            let frame = header.search.convert(header.search.bounds, to: nil)
            let query = String(repeating: "Search ", count: 40)
            editor.insertText(query, replacementRange: editor.selectedRange())
            header.view.render()

            #expect(header.state.query == query)
            #expect(header.search.convert(header.search.bounds, to: nil) == frame)
            #expect(editor.visibleRect.minX > 0)
            #expect(editor.frame.height == frame.height)
        }

        @Test func theActiveEditorReflectsLineBreakCleanupAndClearingSearch() throws {
            let header = try Header()
            let editor = try header.focusSearch()
            editor.insertText("\nfirst\r\nsecond\n", replacementRange: editor.selectedRange())
            try #require(header.state.collapseQueryLineBreaks())
            header.view.render()
            #expect(editor.string == "first second")

            header.state.query = ""
            header.view.render()
            #expect(editor.string.isEmpty)
            #expect(header.search.currentEditor() === editor)
        }
    }
}

private struct HeaderFields: View {
    @FocusState private var focused: String?

    var body: some View {
        HStack {
            PaletteSearchField(prompt: "Search")
            InlineArgumentFields(
                arguments: [
                    InlineArgument(id: "name", title: "Name"),
                    InlineArgument(id: "code", title: "Code", isSecure: true)
                ],
                symbol: nil, tint: nil, value: { _ in .constant("") },
                focused: $focused, openOptions: { _ in }, onSubmit: {})
        }
    }
}

@MainActor
private struct Header {
    let state = PaletteState()
    let view: MountedView
    let search: NSTextField
    let argument: NSTextField

    init(_ size: InterfaceSize = .standard, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let metrics = size.metrics
        view = MountedView(HeaderFixture(state: state, metrics: metrics), height: metrics.size.headerHeight)
        view.window.appearance = NSAppearance(named: .darkAqua)
        let fields = view.views(ofType: NSTextField.self)
        let field = try #require(
            fields.first { $0.accessibilityIdentifier() == "palette.search.launcher" },
            sourceLocation: sourceLocation)
        search = field
        argument = try #require(fields.first { $0 !== field }, sourceLocation: sourceLocation)
    }

    func focusSearch(sourceLocation: SourceLocation = #_sourceLocation) throws -> NSTextView {
        try #require(view.window.makeFirstResponder(search), sourceLocation: sourceLocation)
        view.render()
        return try #require(search.currentEditor() as? NSTextView, sourceLocation: sourceLocation)
    }

    func inkBounds(sourceLocation: SourceLocation = #_sourceLocation) throws -> CGRect {
        view.render()
        let ink = view.inkBounds()
        try #require(!ink.isNull, sourceLocation: sourceLocation)
        return ink
    }
}

private struct HeaderFixture: View {
    let state: PaletteState
    let metrics: InterfaceMetrics

    var body: some View {
        HStack {
            PaletteSearchField(prompt: state.mode == .launcher ? "H" : state.mode.placeholder)
            TextField("", text: .constant(""))
                .textFieldStyle(.plain)
                .font(metrics.typography.rowTrailing)
                .frame(width: 80)
        }
        .environment(state)
        .environment(\.metrics, metrics)
        .frame(width: 300, height: metrics.size.headerHeight)
    }
}
