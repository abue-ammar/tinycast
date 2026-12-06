import AppKit
import SwiftUI
import Testing

@testable import Tinycast

struct ExtensionUIAppKitTests {
    @MainActor
    @Test(arguments: InterfaceSize.allCases)
    func progressOccupiesTheSameHeaderSpaceDuringSearch(_ size: InterfaceSize) {
        let metrics = size.metrics
        let side = metrics.size.headerIconSlot
        for loading in [false, true] {
            let header = NSHostingView(
                rootView: ExtensionHeaderProgress(isLoading: loading).environment(\.metrics, metrics))
            #expect(header.fittingSize == CGSize(width: side, height: side))
        }
    }

    @Test(arguments: [
        ("c", "c"), ("C", "c"), ("return", "\r"), ("space", " "), ("escape", "\u{1B}"), ("up", "\u{F700}")
    ])
    func aKeyBecomesItsMenuKeyEquivalent(_ key: String, _ equivalent: String) {
        #expect(ExtensionUI.Shortcut(key: key, modifiers: []).keyEquivalent == equivalent)
    }

    @Test(arguments: ["f13", "page-up", ""])
    func aKeyAMenuCannotShowHasNone(_ key: String) {
        #expect(ExtensionUI.Shortcut(key: key, modifiers: []).keyEquivalent == nil)
    }

    @Test func modifiersBecomeTheMask() {
        let shortcut = ExtensionUI.Shortcut(key: "c", modifiers: [.command, .shift])
        #expect(shortcut.modifierMask == [.command, .shift])
    }

    @Test func aNamedColorIsTheSystemColor() {
        #expect(ExtensionUI.Color.red.nsColor == .systemRed)
        #expect(ExtensionUI.Color.secondary.nsColor == .secondaryLabelColor)
    }

    @Test func aHexColorIsThatColor() throws {
        let color = try #require(ExtensionUI.Color(red: 255, green: 136, blue: 0).nsColor)
        #expect(color.redComponent == 1)
        #expect(abs(color.greenComponent - 136 / 255) < 0.001)
        #expect(color.blueComponent == 0)
    }

    @Test(arguments: ["chartreuse", "#FF88", "#GG0000"])
    func aColorTinycastCannotReadIsNone(_ rawValue: String) {
        #expect(ExtensionUI.Color(rawValue: rawValue).nsColor == nil)
    }
}
