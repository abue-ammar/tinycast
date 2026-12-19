import Foundation
import Testing

@testable import Tinycast

extension DictationSuite {
    @MainActor
    @Suite("Cue")
    struct DictationCueTests {
        @MainActor
        final class Speaker {
            let missing: Set<String>
            private(set) var loaded: [String] = []
            private(set) var events: [String] = []

            init(missing: Set<String>) {
                self.missing = missing
            }

            func load(_ url: URL) -> (any DictationCueRunner.Sound)? {
                loaded.append(url.path)
                let name = url.lastPathComponent
                return missing.contains(name) ? nil : Sound(name: name, speaker: self)
            }

            func record(_ event: String) { events.append(event) }
        }

        struct Sound: DictationCueRunner.Sound {
            let name: String
            let speaker: Speaker

            func play() -> Bool {
                speaker.record("play \(name)")
                return true
            }

            func stop() -> Bool {
                speaker.record("stop \(name)")
                return true
            }
        }

        nonisolated private static let begin = "dt-begin.caf"
        nonisolated private static let confirm = "dt-confirm.caf"
        nonisolated private static let missingSets: [Set<String>] = [[], [begin], [confirm], [begin, confirm]]
        private static let resources =
            "/System/Library/PrivateFrameworks/AssistantServices.framework/Resources/"

        @Test(arguments: missingSets)
        func theRunnerLoadsMacOSDictationSoundsInOrder(_ missing: Set<String>) {
            let speaker = Speaker(missing: missing)
            _ = DictationCueRunner(load: speaker.load)
            #expect(speaker.loaded == [Self.resources + Self.begin, Self.resources + Self.confirm])
        }

        @Test(arguments: missingSets, [DictationCueRunner.Cue.start, .stop])
        func aCueStopsEveryLoadedSoundThenPlaysItsOwn(_ missing: Set<String>, _ cue: DictationCueRunner.Cue) {
            let speaker = Speaker(missing: missing)
            let runner = DictationCueRunner(load: speaker.load)
            runner.play(cue)
            let own = cue == .start ? Self.begin : Self.confirm
            let stops = [Self.begin, Self.confirm].filter { !missing.contains($0) }.map { "stop \($0)" }
            let plays = missing.contains(own) ? [] : ["play \(own)"]
            #expect(speaker.events == stops + plays)
        }
    }
}
