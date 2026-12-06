import AppKit
import SwiftUI

@MainActor
final class MessageHUDController {
    private let presenter: HUDPresenter
    private let settings: AppSettings

    init(settings: AppSettings, presenter: HUDPresenter) {
        self.settings = settings
        self.presenter = presenter
    }

    func show(message: String, tone: DialogTone = .success) {
        presenter.show(
            MessageHUDView(message: message, accessory: .tone(tone)).environment(\.metrics, metrics))
    }

    /// Stays up until the work it reports ends and something replaces it, or `dismiss()` runs.
    func showProgress(message: String, onCancel: (() -> Void)? = nil) {
        presenter.show(
            MessageHUDView(message: message, accessory: .progress, onCancel: onCancel)
                .environment(\.metrics, metrics),
            dwells: false,
            interactive: onCancel != nil)
    }

    func showToast(
        _ toast: ExtensionWire.Toast, id: UUID, announce: Bool,
        onDismiss: @escaping (_ actionSelected: Bool) -> Void
    ) {
        let accessory: MessageHUDView.Accessory =
            switch toast.style {
            case .progress: .progress
            case .success: .tone(.success)
            case .failure: .tone(.danger)
            }
        let action = toast.action.map { title in
            MessageHUDView.Action(title: title) { [weak presenter] in
                presenter?.dismiss(id, actionSelected: true)
            }
        }
        presenter.show(
            MessageHUDView(message: toast.message, accessory: accessory, action: action)
                .environment(\.metrics, metrics),
            dwells: toast.style != .progress, interactive: action != nil,
            presentation: .init(
                id: id, dwell: action == nil ? nil : Theme.Duration.messageHUDAction, onDismiss: onDismiss))
        if announce { AccessibilityNotification.Announcement(toast.message).post() }
    }

    func dismissToast(_ id: UUID) {
        presenter.dismiss(id)
    }

    func dismiss() {
        presenter.dismiss()
    }

    private var metrics: InterfaceMetrics { settings.interfaceSize.metrics }
}
