import Testing

@testable import Tinycast

extension PaletteSuite {
    @Suite("Tabs")
    struct PaletteTabTests {
        struct Press: CustomTestStringConvertible, Sendable {
            let testDescription: String
            let mode: PaletteMode
            var aiEnabled = true
            var clipboardEnabled = true
            let expected: PaletteTabAction

            var action: PaletteTabAction {
                PaletteTabAction.resolve(mode: mode, aiEnabled: aiEnabled, clipboardEnabled: clipboardEnabled)
            }
        }

        @Test(arguments: [
            Press(
                testDescription: "the launcher hands the typed text to chat as the question, not a draft",
                mode: .launcher, expected: .ask),
            Press(
                testDescription: "chat hands on to the clipboard without carrying the unsent draft",
                mode: .ai, expected: .freshScreen(.clipboard)),
            Press(
                testDescription: "the clipboard closes the ring, and one search narrows both lists",
                mode: .clipboard, expected: .carryQuery(.launcher))
        ])
        func theRingStepsFromTheLauncherToChatToTheClipboard(_ press: Press) {
            #expect(press.action == press.expected)
        }

        /// Off, chat has no launcher command and no hotkey; the ring must not strand a reader there.
        @Test(arguments: [
            Press(
                testDescription: "chat off: the launcher flips straight to the clipboard",
                mode: .launcher, aiEnabled: false, expected: .carryQuery(.clipboard)),
            Press(
                testDescription: "chat off: the clipboard still returns to the launcher",
                mode: .clipboard, aiEnabled: false, expected: .carryQuery(.launcher)),
            Press(
                testDescription: "both off: the launcher rings back onto itself",
                mode: .launcher, aiEnabled: false, clipboardEnabled: false, expected: .carryQuery(.launcher)),
            Press(
                testDescription: "clipboard off: chat returns to the launcher",
                mode: .ai, clipboardEnabled: false, expected: .carryQuery(.launcher))
        ])
        func aStopThatIsOffIsSkipped(_ press: Press) {
            #expect(press.action == press.expected)
        }

        /// A sub-screen is reached by a command or a hotkey, so Tab leaves rather than ringing on.
        @Test(arguments: [
            PaletteMode.aiHistory, .emoji, .fileSearch, .calculatorHistory, .quicklinks, .snippets,
            .customCommands, .extensionCommand
        ])
        func aSubScreenExitsToTheLauncher(_ mode: PaletteMode) {
            #expect(
                PaletteTabAction.resolve(mode: mode, aiEnabled: true, clipboardEnabled: true)
                    == .carryQuery(.launcher))
        }

        /// One press per stop from the launcher has to land back on it, or the ring is a dead end.
        @Test(arguments: [
            (true, [PaletteMode.ai, .clipboard, .launcher]),
            (false, [PaletteMode.clipboard, .launcher])
        ])
        func pressingThroughTheRingReturnsToTheLauncher(_ aiEnabled: Bool, _ stops: [PaletteMode]) {
            var mode = PaletteMode.launcher
            var visited: [PaletteMode] = []
            for _ in stops {
                mode = Self.destination(
                    of: PaletteTabAction.resolve(mode: mode, aiEnabled: aiEnabled, clipboardEnabled: true))
                visited.append(mode)
            }
            #expect(visited == stops)
        }

        /// Asking opens chat, so the ring still steps onto it.
        private static func destination(of action: PaletteTabAction) -> PaletteMode {
            switch action {
            case .carryQuery(let next), .freshScreen(let next): next
            case .ask: .ai
            }
        }
    }
}
