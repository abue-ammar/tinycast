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

        @Test(arguments: [
            (
                NSEvent.EventType.leftMouseDown, NSEvent.EventType.leftMouseDragged,
                NSEvent.EventType.leftMouseUp
            ),
            (.rightMouseDown, .rightMouseDragged, .rightMouseUp)
        ])
        func onlyTheDismissingPressIsConsumed(
            _ down: NSEvent.EventType, _ drag: NSEvent.EventType, _ up: NSEvent.EventType
        ) throws {
            let palette = try PaletteFixture()
            #expect(try !palette.consumes(down))
            #expect(try !palette.consumes(up))
            palette.openMenu()
            #expect(try palette.consumes(down))
            #expect(!palette.state.menuOpen)
            #expect(try palette.consumes(drag))
            #expect(try palette.consumes(up))
            #expect(palette.dismissals == 1)
            #expect(try !palette.consumes(down))
            #expect(try !palette.consumes(up))
        }

        /// A release outside the panel may never arrive.
        @Test(arguments: [false, true])
        func theNextDoubleClickPassesThroughEvenAfterAMissedRelease(_ released: Bool) throws {
            let palette = try PaletteFixture()
            palette.openMenu()
            #expect(try palette.consumes(.leftMouseDown))
            if released { #expect(try palette.consumes(.leftMouseUp)) }
            #expect(try !palette.consumes(.leftMouseDown, clicks: 2))
            #expect(try !palette.consumes(.leftMouseUp, clicks: 2))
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

        // MARK: Header field boundary arrows

        @Test func anEmptyFieldForwardsBothBoundaryArrows() throws {
            let header = try HeaderField()
            #expect(try !header.forwardsToEditor(kVK_RightArrow))
            #expect(try !header.forwardsToEditor(kVK_LeftArrow))
            #expect(header.boundaries == [.trailing, .leading])
        }

        @Test func arrowsInsideTheTextStayWithTheCaret() throws {
            let header = try HeaderField(text: "abc", selection: NSRange(location: 1, length: 0))
            #expect(try header.forwardsToEditor(kVK_RightArrow))
            #expect(header.boundaries.isEmpty)
        }

        @Test func rightAtTheEndOfTheTextReachesTheHeaderHandler() throws {
            let header = try HeaderField(text: "abc", selection: NSRange(location: 3, length: 0))
            #expect(try !header.forwardsToEditor(kVK_RightArrow))
            #expect(header.boundaries == [.trailing])
        }

        @Test func aSelectionCollapsesBeforeBoundaryNavigation() throws {
            let header = try HeaderField(text: "abc", selection: NSRange(location: 0, length: 3))
            #expect(try header.forwardsToEditor(kVK_RightArrow))
            #expect(header.boundaries.isEmpty)
        }

        @Test func aModifiedArrowKeepsItsTextEditingBehaviour() throws {
            let header = try HeaderField(text: "abc", selection: NSRange(location: 3, length: 0))
            #expect(try header.forwardsToEditor(kVK_RightArrow, modifiers: .shift))
            #expect(header.boundaries.isEmpty)
        }

        @Test func markedIMETextOwnsTheBoundaryArrows() throws {
            let header = try HeaderField(text: "abc", selection: NSRange(location: 3, length: 0))
            header.editor.setMarkedText(
                "あ", selectedRange: NSRange(location: 1, length: 0),
                replacementRange: NSRange(location: 0, length: 3))
            #expect(try header.forwardsToEditor(kVK_RightArrow))
            #expect(header.boundaries.isEmpty)
            header.editor.unmarkText()
        }
    }
}

@MainActor
private final class PaletteFixture {
    static let bareContent = NSPoint(x: 50, y: 50)

    let state = PaletteState()
    let panel = PalettePanel(rootView: Color.clear)
    let view: NSView
    private(set) var dismissals = 0
    private let focusObserver: NotificationToken

    init(sourceLocation: SourceLocation = #_sourceLocation) throws {
        let center = NotificationCenter.default
        let token = center.addObserver(
            forName: NSWindow.didBecomeKeyNotification, object: panel, queue: .main
        ) { _ in
            Issue.record("The test panel took keyboard focus", sourceLocation: sourceLocation)
        }
        focusObserver = NotificationToken(token, center: center)
        panel.becomesKeyOnlyIfNeeded = true
        panel.paletteState = state
        view = NSView(frame: try #require(panel.contentView, sourceLocation: sourceLocation).bounds)
        panel.contentView = view
    }

    isolated deinit {
        #expect(!panel.isVisible)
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

    func consumes(_ type: NSEvent.EventType, clicks: Int = 1) throws -> Bool {
        let event = try #require(
            NSEvent.mouseEvent(
                with: type, location: Self.bareContent, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                context: nil, eventNumber: 1, clickCount: clicks, pressure: 1))
        return panel.consumeMenuDismissal(event)
    }

    static func scroll() throws -> NSEvent {
        let scroll = try #require(
            CGEvent(
                scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -40, wheel2: 0,
                wheel3: 0))
        return try #require(NSEvent(cgEvent: scroll))
    }
}

@MainActor
private final class HeaderField {
    let editor: HeaderEditor
    private(set) var boundaries: [PalettePanel.HeaderFieldBoundary] = []
    private let palette: PaletteFixture

    init(text: String = "", selection: NSRange = NSRange(location: 0, length: 0)) throws {
        palette = try PaletteFixture()
        editor = HeaderEditor(frame: palette.view.bounds)
        editor.isFieldEditor = true
        palette.view.addSubview(editor)
        try #require(palette.panel.makeFirstResponder(editor))
        editor.string = text
        editor.setSelectedRange(selection)
        palette.panel.onHeaderFieldBoundaryArrow = { [weak self] boundary in
            self?.boundaries.append(boundary)
            return true
        }
    }

    func forwardsToEditor(_ code: Int, modifiers: NSEvent.ModifierFlags = []) throws -> Bool {
        let characters = code == kVK_LeftArrow ? "\u{F702}" : "\u{F703}"
        let event = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: modifiers,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: palette.panel.windowNumber,
                context: nil, characters: characters, charactersIgnoringModifiers: characters,
                isARepeat: false, keyCode: UInt16(code)))
        editor.receivedKey = false
        palette.panel.sendEvent(event)
        return editor.receivedKey
    }
}

private final class HeaderEditor: NSTextView {
    var receivedKey = false

    override func keyDown(with event: NSEvent) { receivedKey = true }
}
