import AppKit
import SwiftUI

/// Tinycast's own dialogs; `NSAlert`'s nested run loop would let hotkeys stack them.
@MainActor
final class DialogController: NSObject, NSWindowDelegate {
    private let settings: AppSettings
    private let onPresentationChanged: (Bool) -> Void
    private let orderPanel: (DialogPanel) -> Void
    private var panel: DialogPanel?
    private var accessory: DialogAccessory?
    private var presentation: (id: UUID, onChoose: (Int) -> Void, openPage: (() -> Void)?)?

    init(
        settings: AppSettings, onPresentationChanged: @escaping (Bool) -> Void,
        orderPanel: @escaping (DialogPanel) -> Void = { panel in
            panel.makeKeyAndOrderFront(nil)
            panel.orderFrontRegardless()
        }
    ) {
        self.settings = settings
        self.onPresentationChanged = onPresentationChanged
        self.orderPanel = orderPanel
    }

    func confirm(
        title: String, message: String?, symbol: String?, tone: DialogTone, confirmTitle: String,
        confirmRole: DialogAction.Role, dismissTitle: String = String(localized: "Cancel")
    ) async -> Bool {
        let request = DialogRequest(
            title: title, message: message, symbol: symbol, tone: tone,
            actions: [
                DialogAction(title: confirmTitle, role: confirmRole),
                DialogAction(title: dismissTitle, role: .cancel)
            ],
            defaultIndex: 0, cancelIndex: 1)
        return await present(request) == 0
    }

    func confirmFileEdit(_ edit: ExtensionFileEdit, destination: URL?) async -> Bool {
        await present(Self.fileEditRequest(edit, destination: destination)) == 0
    }

    static func fileEditRequest(_ edit: ExtensionFileEdit, destination: URL?) -> DialogRequest {
        let action: String
        let symbol: String
        let destructive = edit.operation == .trash || edit.operation == .deletePermanently
        switch edit.operation {
        case .rename:
            action = String(localized: "Rename")
            symbol = "pencil"
        case .move:
            action = String(localized: "Move")
            symbol = "folder"
        case .trash:
            action = String(localized: "Move to Trash")
            symbol = "trash"
        case .deletePermanently:
            action = String(localized: "Delete Permanently")
            symbol = "trash.slash"
        }
        var lines = [edit.folder.path]
        let targets = edit.operation == .deletePermanently ? edit.deletionTargets : []
        if edit.operation == .deletePermanently {
            if targets.contains(where: \.isFolder) {
                lines.insert(
                    String(localized: "Selected folders and all their contents will be permanently deleted."),
                    at: 0)
            }
            lines.insert(String(localized: "This can't be undone."), at: 0)
        } else {
            let names = edit.names.prefix(3).joined(separator: ", ")
            lines.append(names + (edit.names.count > 3 ? " …" : ""))
            if let target = edit.newName ?? destination?.path { lines.append("→ " + target) }
        }
        return DialogRequest(
            title: action + " (\(edit.names.count))", message: lines.joined(separator: "\n"),
            symbol: symbol, tone: destructive ? .danger : .neutral,
            actions: [
                DialogAction(title: action, role: destructive ? .destructive : .standard),
                DialogAction(title: String(localized: "Cancel"), role: .cancel)
            ],
            defaultIndex: destructive ? 1 : 0, cancelIndex: 1, files: targets)
    }

    func presentDestructiveConfirmation(
        title: String, message: String, destructiveLabel: String,
        onChoice: @escaping @MainActor (Bool) -> Void
    ) -> (@MainActor () -> Void)? {
        let request = DialogRequest(
            title: title, message: message, symbol: nil,
            actions: [
                DialogAction(title: destructiveLabel, role: .destructive),
                DialogAction(title: String(localized: "Cancel"), role: .cancel)
            ],
            defaultIndex: 1, cancelIndex: 1)
        guard let id = present(request, onChoose: { onChoice($0 == 0) }) else { return nil }
        return { [weak self, cancelIndex = request.cancelIndex] in self?.finish(cancelIndex, for: id) }
    }

    func presentDeviceCode(
        _ code: String, at url: URL, open: @escaping (URL) -> Void = { NSWorkspace.shared.open($0) },
        onCancel: @escaping @MainActor () -> Void
    ) -> (@MainActor () -> Void)? {
        let request = DialogRequest(
            title: code, message: String(localized: "Enter this code at \(url.absoluteString) to sign in."),
            symbol: nil,
            actions: [
                DialogAction(title: String(localized: "Open in Browser")),
                DialogAction(title: String(localized: "Cancel"), role: .cancel)
            ], defaultIndex: 0, cancelIndex: 1)
        guard let id = present(request, openPage: { open(url) }, onChoose: { _ in onCancel() }) else {
            return nil
        }
        return { [weak self] in self?.finish(nil, for: id) }
    }

    /// More than two ways forward; `options` is in dispatch order and the last one is the cancel.
    func choose(
        title: String, message: String?, symbol: String?, tone: DialogTone,
        options: [DialogAction], defaultIndex: Int
    ) async -> Int {
        let request = DialogRequest(
            title: title, message: message, symbol: symbol, tone: tone, actions: options,
            defaultIndex: defaultIndex, cancelIndex: options.count - 1)
        return await present(request)
    }

    func notice(title: String, message: String, symbol: String, tone: DialogTone) async {
        let request = DialogRequest(
            title: title, message: message, symbol: symbol, tone: tone,
            actions: [DialogAction(title: String(localized: "OK"), role: .cancel)], defaultIndex: 0,
            cancelIndex: 0)
        _ = await present(request)
    }

    /// Something already went wrong, unlike `confirm`; true if recovery was taken.
    func reportFailure(
        title: String, message: String, symbol: String, recovery: String?
    ) async
        -> Bool
    {
        var actions = [DialogAction(title: String(localized: "OK"), role: .cancel)]
        if let recovery { actions.append(DialogAction(title: recovery)) }
        // ↵ lands on the recovery action when there is one to take, not on the OK dismissal.
        let recoveryIndex = recovery == nil ? nil : actions.count - 1
        let request = DialogRequest(
            title: title, message: message, symbol: symbol, tone: .danger,
            actions: actions, defaultIndex: recoveryIndex ?? 0, cancelIndex: 0)
        return await present(request) == recoveryIndex
    }

    func pickVolume(current: Float32) async -> Float32? {
        let volume = VolumeState(level: Double(current))
        let request = DialogRequest(
            title: String(localized: "Set Volume"),
            message: String(localized: "Choose the output volume."), symbol: "speaker.wave.2",
            tone: .neutral,
            actions: [
                DialogAction(title: String(localized: "Set Volume")),
                DialogAction(title: String(localized: "Cancel"), role: .cancel)
            ],
            defaultIndex: 0, cancelIndex: 1, accessory: .volume(volume))
        guard await present(request) == 0 else { return nil }
        return Float32(volume.level)
    }

    func chooseApplication(for file: URL, names: [String], defaultIndex: Int?) async -> Int? {
        let choice = ApplicationChoice(names: names, defaultIndex: defaultIndex)
        let request = DialogRequest(
            title: String(localized: "Open With"), message: file.lastPathComponent, symbol: nil,
            actions: [
                DialogAction(title: String(localized: "Open")),
                DialogAction(title: String(localized: "Cancel"), role: .cancel)
            ],
            defaultIndex: 0, cancelIndex: 1, accessory: .applications(choice))
        guard await present(request) == 0 else { return nil }
        return choice.selection
    }

    func fillSnippetArguments(
        snippetName: String, arguments: [SnippetTemplateEngine.MissingArgument]
    ) async -> [String: String]? {
        let state = SnippetArgumentsState(arguments: arguments)
        let request = DialogRequest(
            title: snippetName, message: nil, symbol: "curlybraces", tone: .neutral,
            actions: [
                DialogAction(title: String(localized: "Expand")),
                DialogAction(title: String(localized: "Cancel"), role: .cancel)
            ],
            defaultIndex: 0, cancelIndex: 1, accessory: .snippetArguments(state))
        guard await present(request) == 0 else { return nil }
        return state.values
    }

    func editClipboardText(_ text: String) async -> String? {
        let state = ClipboardEditState(text: text)
        let request = DialogRequest(
            title: String(localized: "Edit Entry"), message: String(localized: "⌘↵ saves."), symbol: nil,
            actions: [
                DialogAction(title: String(localized: "Save")),
                DialogAction(title: String(localized: "Cancel"), role: .cancel)
            ],
            defaultIndex: 0, cancelIndex: 1, accessory: .clipboardText(state))
        guard await present(request) == 0 else { return nil }
        return state.text
    }

    private func present(_ request: DialogRequest) async -> Int {
        let id = UUID()
        let cancelIndex = request.cancelIndex
        return await withTaskCancellationHandler {
            guard !Task.isCancelled else { return cancelIndex }
            return await withCheckedContinuation { continuation in
                if present(request, id: id, onChoose: { continuation.resume(returning: $0) }) == nil {
                    continuation.resume(returning: cancelIndex)
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.finish(cancelIndex, for: id) }
        }
    }

    private func present(
        _ request: DialogRequest, id: UUID = UUID(), openPage: (() -> Void)? = nil,
        onChoose: @escaping (Int) -> Void
    ) -> UUID? {
        guard presentation == nil else { return nil }
        presentation = (id, onChoose, openPage)
        onPresentationChanged(true)
        let width =
            switch request.accessory {
            case nil, .volume: metrics.size.dialogCompactWidth
            case .snippetArguments(let arguments) where arguments.asksOnlyForChoices:
                metrics.size.dialogCompactWidth
            case .applications, .snippetArguments, .clipboardText: metrics.size.dialogWidth
            }
        let content = hostingView(
            DialogView(
                request: request, width: width,
                onChoose: { [weak self] index in
                    self?.finish(index, for: id)
                }),
            width: width, minHeight: 0)
        let panel = DialogPanel(content: content, cornerRadius: metrics.radius.panel)
        if openPage != nil {
            panel.isMovableByWindowBackground = true
            panel.hidesOnDeactivate = false
        }
        panel.handlesArrowKeys = request.accessory?.claimsArrowKeys ?? false
        panel.acceptsLineBreaks = request.accessory?.acceptsLineBreaks ?? false
        panel.handlesTabKey = request.accessory?.claimsTabKey ?? false
        panel.delegate = self
        panel.onKey = { [weak self] key in
            guard let self else { return }
            switch key {
            case .cancel:
                finish(request.cancelIndex, for: id)
            case .confirm:
                finish(request.defaultIndex, for: id)
            case .increment, .decrement:
                switch request.accessory {
                case .volume(let volume):
                    volume.level = VolumeLevel.stepped(volume.level, up: key == .increment)
                case .applications(let choice):
                    choice.move(by: key == .increment ? -1 : 1)
                default: break
                }
            case .tab, .backtab:
                guard case .snippetArguments(let arguments) = request.accessory else { return }
                arguments.moveFocus(backwards: key == .backtab)
            }
        }
        self.panel = panel
        accessory = request.accessory
        panel.placeOnCursorScreen()
        orderPanel(panel)
        return id
    }

    private func finish(_ index: Int?, for id: UUID) {
        guard let presentation, presentation.id == id else { return }
        if index == 0, let openPage = presentation.openPage {
            openPage()
            return
        }
        self.presentation = nil
        let closing = panel
        panel = nil
        accessory = nil
        closing?.delegate = nil
        closing?.onKey = nil
        onPresentationChanged(false)
        closing?.orderOut(nil)
        if let index { presentation.onChoose(index) }
    }

    private var metrics: InterfaceMetrics { settings.interfaceSize.metrics }

    private func hostingView(_ view: some View, width: CGFloat, minHeight: CGFloat) -> NSView {
        let hosting = NSHostingView(
            rootView: AnyView(view.environment(\.metrics, metrics).motionScope()))
        // Measure at the fixed width first: the message wraps, so height follows width.
        hosting.setFrameSize(NSSize(width: width, height: minHeight))
        let fitted = hosting.fittingSize
        hosting.setFrameSize(NSSize(width: width, height: max(fitted.height, minHeight)))
        return hosting
    }

    // MARK: - NSWindowDelegate

    /// After AppKit's own first-responder pick, which a view's focus request can't outlast.
    func windowDidBecomeKey(_ notification: Notification) {
        guard let panel, notification.object as? NSWindow === panel else { return }
        // A text field must be made first responder by AppKit; SwiftUI's request for one is lost.
        if case .snippetArguments(let arguments) = accessory,
            arguments.arguments.first?.options.isEmpty == false
        {
            arguments.focusFirstArgument()
        } else {
            panel.focusFirstTextField()
        }
    }

    /// The code must stay visible while the user enters it in the browser.
    func windowDidResignKey(_ notification: Notification) {
        guard let panel, notification.object as? NSWindow === panel, presentation?.openPage == nil else {
            return
        }
        panel.onKey?(.cancel)
    }
}
