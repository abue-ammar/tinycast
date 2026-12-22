import AppKit
import SwiftUI

@MainActor
final class VolumeHUDController {
    private let settings: AppSettings
    private let presenter = HUDPresenter(
        anchor: .heightFraction(bottomFraction), dwell: Theme.Duration.volumeHUD,
        screen: { .underCursor })
    private let state = VolumeHUDView.State()

    init(settings: AppSettings) {
        self.settings = settings
    }

    func show(_ audio: SystemActionFeedback.Audio) {
        // The view observes `state`, so a repeat animates the bar rather than replaying.
        state.audio = audio
        if presenter.isShowing {
            presenter.extend()
        } else {
            let metrics = settings.interfaceSize.metrics
            presenter.show(
                VolumeHUDView(state: state).environment(\.metrics, metrics),
                size: CGSize(width: metrics.size.hudWidth, height: metrics.size.hudHeight))
        }
    }

    /// Higher than the pill, the box being taller, so their edge distance reads equal.
    private static let bottomFraction: CGFloat = 0.12
}
