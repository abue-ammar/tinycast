import AppKit

@MainActor
final class DictationCueRunner {
    enum Cue { case start, stop }

    /// What a cue plays; `NSSound` in the app.
    @MainActor protocol Sound {
        @discardableResult func play() -> Bool
        @discardableResult func stop() -> Bool
    }

    private static let resources = URL(
        filePath: "/System/Library/PrivateFrameworks/AssistantServices.framework/Resources",
        directoryHint: .isDirectory)

    private let startSound: (any Sound)?
    private let stopSound: (any Sound)?

    init(load: (URL) -> (any Sound)? = { NSSound(contentsOf: $0, byReference: true) }) {
        startSound = load(Self.resources.appending(path: "dt-begin.caf"))
        stopSound = load(Self.resources.appending(path: "dt-confirm.caf"))
    }

    func play(_ cue: Cue) {
        startSound?.stop()
        stopSound?.stop()
        (cue == .start ? startSound : stopSound)?.play()
    }
}

extension NSSound: DictationCueRunner.Sound {}
