import Observation

@MainActor
@Observable
final class VolumeHUDState {
    var audio: SystemActionFeedback.Audio = .output(level: 0, muted: false)
}
