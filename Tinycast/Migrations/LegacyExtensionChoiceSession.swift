import AppKit
import SwiftUI

/// Runs instead of `TinycastApp`, so nothing has touched the extensions it asks about yet.
@MainActor
final class LegacyExtensionChoiceSession {
    private let choice: LegacyExtensionChoice
    private let settings = AppSettings()
    private let appName = Bundle.main.appDisplayName
    private lazy var progress = MessageHUDController(
        settings: settings,
        presenter: HUDPresenter(
            anchor: .edgeInset(Theme.Size.hudEdgeOffset), dwell: Theme.Duration.messageHUD,
            screen: { .underCursor }))
    private var panel: DialogPanel?
    private var onChoose: ((Int) -> Void)?
    private var restoreTask: Task<Void, Never>?

    private init(choice: LegacyExtensionChoice) {
        self.choice = choice
    }

    static func run(_ choice: LegacyExtensionChoice) {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let session = LegacyExtensionChoiceSession(choice: choice)
        app.appearance = session.settings.appearance.nsAppearance
        Motion.isEnabled = session.settings.animationsEnabled
        Task { session.ask() }
        withExtendedLifetime(session) { app.run() }
    }

    private var version: String { choice.release.version.description }

    private func ask() {
        let installed = choice.titles.formatted(.list(type: .and))
        let message =
            settings.iCloudSyncEnabled
            ? String(
                localized: """
                    This version of \(appName) can’t run Raycast extensions. On this Mac: \(installed).

                    Keep them, and you go back to version \(version) with automatic updates turned off.

                    Remove them, and they’re deleted with their data from this Mac and iCloud. \
                    Tinycast’s own extensions are coming soon.
                    """)
            : String(
                localized: """
                    This version of \(appName) can’t run Raycast extensions. On this Mac: \(installed).

                    Keep them, and you go back to version \(version) with automatic updates turned off.

                    Remove them, and they’re deleted with their data from this Mac. Tinycast’s own \
                    extensions are coming soon.
                    """)
        present(
            DialogRequest(
                title: String(localized: "Keep your Raycast extensions?"), message: message,
                symbol: "puzzlepiece.extension",
                actions: [
                    DialogAction(title: String(localized: "Keep Extensions")),
                    DialogAction(title: String(localized: "Remove Extensions"), role: .destructive),
                    DialogAction(title: String(localized: "Quit"), role: .cancel)
                ],
                defaultIndex: 0, cancelIndex: 2)
        ) { [weak self] index in
            switch index {
            case 0: self?.restore()
            case 1: self?.remove()
            default: NSApp.terminate(nil)
            }
        }
    }

    private func restore() {
        let release = choice.release
        let installer = UpdateInstaller(
            bundleURL: Bundle.main.bundleURL,
            stagingDirectory: AppPaths.caches().appending(path: "Updates", directoryHint: .isDirectory))
        progress.showProgress(
            message: String(localized: "Going back to \(appName) \(version)…"),
            onCancel: { [weak self] in self?.restoreTask?.cancel() })
        restoreTask = Task { [weak self] in
            do {
                let staged = try await installer.prepare(release) { _ in }
                try installer.install(staged)
                self?.settings.automaticallyCheckForUpdates = false
                self?.relaunch()
            } catch {
                self?.progress.dismiss()
                if Task.isCancelled { self?.ask() } else { self?.reportFailure(error) }
            }
        }
    }

    private func remove() {
        LegacyExtensionChoice.confirmRemoval(in: .standard)
        relaunch()
    }

    private func relaunch() {
        RelaunchRunner.relaunchAfterExit(Bundle.main.bundleURL)
        NSApp.terminate(nil)
    }

    private func reportFailure(_ error: any Error) {
        let reason = [error.localizedDescription, (error as? LocalizedError)?.recoverySuggestion]
            .compactMap(\.self)
            .joined(separator: " ")
        let manual = String(
            localized: "You can also download it yourself and drag it to your Applications folder.")
        present(
            DialogRequest(
                title: String(localized: "Couldn’t go back to version \(version)"),
                message: [reason, manual].joined(separator: "\n\n"), symbol: "arrow.down.circle",
                tone: .danger,
                actions: [
                    DialogAction(title: String(localized: "Try Again")),
                    DialogAction(title: String(localized: "Download \(appName) \(version)")),
                    DialogAction(title: String(localized: "Back"), role: .cancel)
                ],
                defaultIndex: 0, cancelIndex: 2)
        ) { [weak self] index in
            switch index {
            case 0: self?.restore()
            case 1: self?.download()
            default: self?.ask()
            }
        }
    }

    private func download() {
        NSWorkspace.shared.open(choice.diskImage)
        NSApp.terminate(nil)
    }

    private func present(_ request: DialogRequest, onChoose: @escaping (Int) -> Void) {
        let metrics = settings.interfaceSize.metrics
        let width = metrics.size.dialogCompactWidth
        let host = NSHostingView(
            rootView: DialogView(request: request, width: width) { [weak self] in self?.choose($0) }
                .environment(\.metrics, metrics)
                .motionScope())
        // Measure at the fixed width first: the message wraps, so height follows width.
        host.setFrameSize(NSSize(width: width, height: 0))
        host.setFrameSize(NSSize(width: width, height: host.fittingSize.height))
        let panel = DialogPanel(content: host, cornerRadius: metrics.radius.panel)
        // The only window of this launch, so it stays up while another app is active.
        panel.hidesOnDeactivate = false
        panel.onKey = { [weak self] key in
            switch key {
            case .cancel: self?.choose(request.cancelIndex)
            case .confirm: self?.choose(request.defaultIndex)
            case .increment, .decrement, .tab, .backtab: break
            }
        }
        self.panel = panel
        self.onChoose = onChoose
        panel.placeOnCursorScreen()
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
    }

    private func choose(_ index: Int) {
        guard let onChoose else { return }
        self.onChoose = nil
        panel?.onKey = nil
        panel?.orderOut(nil)
        panel = nil
        onChoose(index)
    }
}
