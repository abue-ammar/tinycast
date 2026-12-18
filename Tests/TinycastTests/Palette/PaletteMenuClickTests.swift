import AppKit
import Carbon.HIToolbox
import SwiftUI
import Testing

@testable import Tinycast

extension PaletteSuite {
    @MainActor
    @Suite("Menu Click")
    struct PaletteMenuClickTests {
        // MARK: Dismissal presses

        @Test func anOrdinaryClickReachesItsControl() throws {
            let palette = try PaletteFixture()
            try palette.send(.leftMouseDown)
            try palette.send(.leftMouseUp)
            #expect(palette.view.activations == 1)
        }

        @Test func aPressWithAMenuOpenDismissesAtOnce() throws {
            let palette = try PaletteFixture()
            palette.openMenu()
            try palette.send(.leftMouseDown)
            #expect(palette.dismissals == 1)
            #expect(!palette.state.menuOpen)
        }

        @Test func theWholeDismissalPressStaysOutOfTheContent() throws {
            let palette = try PaletteFixture()
            palette.openMenu()
            try palette.send(.leftMouseDown)
            try palette.send(.leftMouseDragged)
            try palette.send(.leftMouseUp)
            #expect(palette.view.received.isEmpty)
            #expect(palette.view.activations == 0)
        }

        @Test func theDoubleClickAfterADismissalArrivesIntact() throws {
            let palette = try PaletteFixture()
            palette.openMenu()
            try palette.send(.leftMouseDown)
            try palette.send(.leftMouseUp)
            try palette.send(.leftMouseDown, clicks: 2)
            try palette.send(.leftMouseUp, clicks: 2)
            #expect(palette.view.received == [.leftMouseDown, .leftMouseUp])
            #expect(palette.view.activations == 1)
        }

        @Test func aRightClickDismissesOnceAndOpensNoRowMenu() throws {
            let palette = try PaletteFixture()
            palette.openMenu()
            try palette.send(.rightMouseDown)
            try palette.send(.rightMouseDragged)
            try palette.send(.rightMouseUp)
            #expect(palette.dismissals == 1)
            #expect(palette.view.received.isEmpty)
        }

        @Test func anOrdinaryRightClickStillArrivesAfterADismissal() throws {
            let palette = try PaletteFixture()
            palette.openMenu()
            try palette.send(.rightMouseDown)
            try palette.send(.rightMouseUp)
            try palette.send(.rightMouseDown)
            try palette.send(.rightMouseUp)
            #expect(palette.view.received == [.rightMouseDown, .rightMouseUp])
        }

        /// The dismissing press may be released outside the window, so its up never arrives.
        @Test func aMissedReleaseCannotEatTheNextPress() throws {
            let palette = try PaletteFixture()
            palette.openMenu()
            try palette.send(.leftMouseDown)
            try palette.send(.leftMouseDown, clicks: 2)
            try palette.send(.leftMouseUp, clicks: 2)
            #expect(palette.view.received == [.leftMouseDown, .leftMouseUp])
            #expect(palette.view.activations == 1)
        }

        // MARK: Scrolling

        @Test func scrollingKeepsTheMenuOfAnOrdinaryScreen() throws {
            let palette = try PaletteFixture()
            palette.openMenu()
            palette.panel.sendEvent(try PaletteFixture.scroll())
            #expect(palette.state.menuOpen)
            #expect(palette.dismissals == 0)
        }

        @Test func scrollingANativeFormDismissesItsMenuBeforeTheAnchorMoves() throws {
            let palette = try PaletteFixture()
            palette.openMenu()
            palette.state.mode = .quicklinkEditor
            palette.panel.sendEvent(try PaletteFixture.scroll())
            #expect(!palette.state.menuOpen)
            #expect(palette.dismissals == 1)
        }

        // MARK: Cursor

        @Test(arguments: [PaletteMode.launcher, .quicklinkEditor])
        func editableTextTakesTheTextCursorOnEveryScreen(_ mode: PaletteMode) throws {
            let palette = try PaletteFixture()
            palette.addTextViews()
            palette.state.mode = mode
            #expect(palette.panel.cursor(at: PaletteFixture.inField) === NSCursor.iBeam)
            #expect(palette.panel.cursor(at: PaletteFixture.inTextArea) === NSCursor.iBeam)
            #expect(palette.panel.cursor(at: PaletteFixture.bareContent) === NSCursor.arrow)
        }

        @Test func nonEditableTextKeepsTheArrow() throws {
            let palette = try PaletteFixture()
            let (field, textArea) = palette.addTextViews()
            field.isEditable = false
            textArea.isEditable = false
            #expect(palette.panel.cursor(at: PaletteFixture.inField) === NSCursor.arrow)
            #expect(palette.panel.cursor(at: PaletteFixture.inTextArea) === NSCursor.arrow)
        }

        @Test func theSearchRectangleSuppliesItsStableCursor() throws {
            let palette = try PaletteFixture()
            palette.state.searchFieldFrame = CGRect(x: 350, y: 40, width: 250, height: 23)
            let point = NSPoint(x: 400, y: palette.view.bounds.height - 50)
            #expect(palette.panel.cursor(at: point) === NSCursor.iBeam)
        }

        @Test func aSwiftUITextFieldTakesTheTextCursorThroughItsNativeRectangle() throws {
            let palette = try PaletteFixture()
            let field = try palette.mountSwiftUITextField()
            let rect = field.convert(field.bounds, to: nil)
            #expect(palette.panel.cursor(at: NSPoint(x: rect.midX, y: rect.midY)) === NSCursor.iBeam)
        }

        @Test func aHiddenFieldNeverClaimsTheCursor() throws {
            let palette = try PaletteFixture()
            let field = try palette.mountSwiftUITextField()
            let rect = field.convert(field.bounds, to: nil)
            field.isHidden = true
            #expect(palette.panel.cursor(at: NSPoint(x: rect.midX, y: rect.midY)) === NSCursor.arrow)
        }

        // MARK: Header field boundary arrows

        @Test func anEmptyFieldForwardsBothBoundaryArrows() throws {
            let header = try HeaderField()
            try header.press(kVK_RightArrow)
            try header.press(kVK_LeftArrow)
            #expect(header.boundaries == [.trailing, .leading])
        }

        @Test func arrowsInsideTheTextStayWithTheCaret() throws {
            let header = try HeaderField(text: "abc", selection: NSRange(location: 1, length: 0))
            try header.press(kVK_RightArrow)
            #expect(header.boundaries.isEmpty)
        }

        @Test func rightAtTheEndOfTheTextReachesTheHeaderHandler() throws {
            let header = try HeaderField(text: "abc", selection: NSRange(location: 3, length: 0))
            try header.press(kVK_RightArrow)
            #expect(header.boundaries == [.trailing])
        }

        @Test func aSelectionCollapsesBeforeBoundaryNavigation() throws {
            let header = try HeaderField(text: "abc", selection: NSRange(location: 0, length: 3))
            try header.press(kVK_RightArrow)
            #expect(header.boundaries.isEmpty)
        }

        @Test func aModifiedArrowKeepsItsTextEditingBehaviour() throws {
            let header = try HeaderField(text: "abc", selection: NSRange(location: 3, length: 0))
            try header.press(kVK_RightArrow, modifiers: .shift)
            #expect(header.boundaries.isEmpty)
        }

        @Test func markedIMETextOwnsTheBoundaryArrows() throws {
            let header = try HeaderField(text: "abc", selection: NSRange(location: 3, length: 0))
            header.editor.setMarkedText(
                "あ", selectedRange: NSRange(location: 1, length: 0),
                replacementRange: NSRange(location: 0, length: 3))
            try header.press(kVK_RightArrow)
            #expect(header.boundaries.isEmpty)
            header.editor.unmarkText()
        }
    }
}

@MainActor
private final class PaletteFixture {
    static let inField = NSPoint(x: 100, y: 116)
    static let inTextArea = NSPoint(x: 100, y: 180)
    static let bareContent = NSPoint(x: 50, y: 50)

    let state = PaletteState()
    let panel = PalettePanel(rootView: Color.clear)
    let view: PressView
    private(set) var dismissals = 0

    init() throws {
        panel.paletteState = state
        view = PressView(frame: try #require(panel.contentView).bounds)
        panel.contentView = view
        panel.setFrameOrigin(CGPoint(x: -10_000, y: -10_000))
        panel.orderFront(nil)
        panel.becomeKey()
        panel.displayIfNeeded()
    }

    isolated deinit {
        panel.close()
    }

    func openMenu() {
        state.menuOpen = true
        panel.onDismissMenu = { [weak self] in
            guard let self else { return }
            dismissals += 1
            state.menuOpen = false
            panel.onDismissMenu = nil
        }
    }

    func send(_ type: NSEvent.EventType, clicks: Int = 1) throws {
        let event = try #require(
            NSEvent.mouseEvent(
                with: type, location: Self.bareContent, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                context: nil, eventNumber: 1, clickCount: clicks, pressure: 1))
        panel.sendEvent(event)
    }

    static func scroll() throws -> NSEvent {
        let scroll = try #require(
            CGEvent(
                scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -40, wheel2: 0,
                wheel3: 0))
        return try #require(NSEvent(cgEvent: scroll))
    }

    @discardableResult
    func addTextViews() -> (NSTextField, NSTextView) {
        let field = NSTextField(frame: NSRect(x: 80, y: 100, width: 250, height: 32))
        let textArea = NSTextView(frame: NSRect(x: 80, y: 160, width: 250, height: 78))
        view.addSubview(field)
        view.addSubview(textArea)
        return (field, textArea)
    }

    func mountSwiftUITextField() throws -> NSTextField {
        let hosting = NSHostingView(
            rootView: ScrollView {
                TextField("Placeholder", text: .constant(""))
                    .textFieldStyle(.plain)
                    .frame(width: 360, height: 32)
                    .padding(20)
            })
        panel.contentView = hosting
        panel.displayIfNeeded()
        hosting.layoutSubtreeIfNeeded()
        return try #require(Self.textField(in: hosting))
    }

    private static func textField(in view: NSView) -> NSTextField? {
        if let field = view as? NSTextField { return field }
        return view.subviews.lazy.compactMap { textField(in: $0) }.first
    }
}

@MainActor
private final class HeaderField {
    let editor: NSTextView
    private(set) var boundaries: [PalettePanel.HeaderFieldBoundary] = []
    private let palette: PaletteFixture

    init(text: String = "", selection: NSRange = NSRange(location: 0, length: 0)) throws {
        palette = try PaletteFixture()
        let (field, _) = palette.addTextViews()
        try #require(palette.panel.makeFirstResponder(field))
        editor = try #require(palette.panel.firstResponder as? NSTextView)
        editor.string = text
        editor.setSelectedRange(selection)
        palette.panel.onHeaderFieldBoundaryArrow = { [weak self] boundary in
            self?.boundaries.append(boundary)
            return true
        }
    }

    func press(_ code: Int, modifiers: NSEvent.ModifierFlags = []) throws {
        let characters = code == kVK_LeftArrow ? "\u{F702}" : "\u{F703}"
        let event = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: modifiers,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: palette.panel.windowNumber,
                context: nil, characters: characters, charactersIgnoringModifiers: characters,
                isARepeat: false, keyCode: UInt16(code)))
        palette.panel.sendEvent(event)
    }
}

/// Counts a press as an activation only when its down and up both arrive, as a button does.
@MainActor
private final class PressView: NSView {
    private(set) var received: [NSEvent.EventType] = []
    private(set) var activations = 0
    private var pressed = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        received.append(event.type)
        pressed = true
    }

    override func mouseUp(with event: NSEvent) {
        received.append(event.type)
        if pressed { activations += 1 }
        pressed = false
    }

    override func mouseDragged(with event: NSEvent) { received.append(event.type) }
    override func rightMouseDown(with event: NSEvent) { received.append(event.type) }
    override func rightMouseUp(with event: NSEvent) { received.append(event.type) }
    override func rightMouseDragged(with event: NSEvent) { received.append(event.type) }
}
