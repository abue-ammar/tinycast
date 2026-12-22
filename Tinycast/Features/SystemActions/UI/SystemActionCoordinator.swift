import AppKit

/// The one dispatch funnel for system actions, its gates and their feedback.
@MainActor
final class SystemActionCoordinator {
    private let paletteCoordinator: PaletteCoordinator
    private var isTogglingMicrophone = false
    @ObservationIgnored private lazy var volumeHUD = VolumeHUDController(settings: core.settings)
    /// Dialog and message-HUD presentation only — never for state this type owns.
    private unowned let core: AppCore

    init(paletteCoordinator: PaletteCoordinator, core: AppCore) {
        self.paletteCoordinator = paletteCoordinator
        self.core = core
    }

    /// The one funnel for every activation route, so no gate can be bypassed.
    func runSystemAction(id: SystemAction.ID) {
        run(SystemActionCatalog.action(id: id), volume: nil)
    }

    /// A link's level replaces the picker; the action, its gates and its feedback stay the same.
    func setVolume(_ level: Double) {
        run(SystemActionCatalog.action(id: .setVolume), volume: Float32(level))
    }

    private func run(_ action: SystemAction, volume: Float32?) {
        let target = paletteCoordinator.targetApp
        if paletteCoordinator.isVisible { paletteCoordinator.hidePalette(restoreFocus: false) }
        Task { await perform(action, previousApp: target, volume: volume) }
    }

    private func perform(
        _ action: SystemAction, previousApp: NSRunningApplication?, volume: Float32?
    ) async {
        if action.id == .toggleMicrophoneMute {
            guard !isTogglingMicrophone else { return }
            isTogglingMicrophone = true
        }
        defer {
            if action.id == .toggleMicrophoneMute { isTogglingMicrophone = false }
        }
        switch action.confirmation {
        case .computed:
            await quitAllApps()
            return
        case .followsFinder where !SystemActionRunner.finderWarnsBeforeEmptyingTrash:
            break
        case .required(let title, let message), .followsFinder(let title, let message):
            guard
                await core.confirm(
                    title: title, message: message, symbol: action.sfSymbol,
                    confirmTitle: action.name)
            else { return }
        case .none:
            break
        }
        do {
            var feedback: SystemActionFeedback?
            if action.id == .setVolume {
                guard let selected = try await chosenVolume(volume) else { return }
                try SystemActionRunner.setVolume(selected)
            } else {
                feedback = try await SystemActionRunner.run(action.id, previousApp: previousApp)
            }
            if Self.showsVolumeFeedback.contains(action.id) {
                feedback = .audio(try SystemActionRunner.outputState())
            }
            switch feedback {
            case .audio(let audio): volumeHUD.show(audio)
            case .message(let title, let isNoOp):
                core.showMessage(title, tone: isNoOp ? .neutral : .success)
            case nil: break
            }
        } catch let failure as SystemActionFailure {
            await presentFailure(action: action, failure: failure)
        } catch {
            await presentFailure(
                action: action, failure: SystemActionFailure(error.localizedDescription))
        }
    }

    /// Starts from the current level, so a picker opened by mistake changes nothing.
    private func chosenVolume(_ preset: Float32?) async throws -> Float32? {
        if let preset { return preset }
        return try await core.pickVolume(current: SystemActionRunner.currentVolume())
    }

    /// Level and mute actions; macOS draws its HUD only for real media keys.
    private static let showsVolumeFeedback: Set<SystemAction.ID> = [
        .setVolume, .volumeUp, .volumeDown, .toggleMute,
        .volume0, .volume25, .volume50, .volume75, .volume100
    ]

    /// Sync entry point for the runner's own async completion handlers, which can't await.
    func presentSystemActionFailure(id: SystemAction.ID, failure: SystemActionFailure) {
        Task { await presentFailure(action: SystemActionCatalog.action(id: id), failure: failure) }
    }

    private func presentFailure(action: SystemAction, failure: SystemActionFailure) async {
        guard
            await core.reportFailure(
                title: String(localized: "“\(action.name)” Failed"), message: failure.message,
                symbol: action.sfSymbol,
                recovery: failure.settings == nil ? nil : String(localized: "Open System Settings…")),
            let settings = failure.settings
        else { return }
        let pane: String
        switch settings {
        case .accessibility: return Permissions.openAccessibilitySettings()
        case .automation: pane = "Privacy_Automation"
        case .bluetooth: pane = "Privacy_Bluetooth"
        }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Quit All confirms first, and the resolved list is both counted and terminated.
    private func quitAllApps() async {
        let targets = AppLauncher.quitAllTargets()
        guard !targets.isEmpty,
            await core.confirm(
                title: String(localized: "Quit \(targets.count) applications?"),
                message: String(localized: "Applications with unsaved changes will ask you to save."),
                symbol: SystemActionCatalog.action(id: .quitAllApps).sfSymbol,
                confirmTitle: String(localized: "Quit All"))
        else { return }
        for app in targets { app.terminate() }
    }
}
