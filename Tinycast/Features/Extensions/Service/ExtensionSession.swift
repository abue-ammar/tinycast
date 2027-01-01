import Foundation
import Observation
import ProcessIO
import os

/// One extension process, from spawn to exit: its link, its latest render and the calls it makes.
@MainActor
@Observable
final class ExtensionSession {
    /// `spawning` until the slot is free and the checks pass; `stopping` still answers requests.
    enum State: Sendable, Equatable {
        case spawning, running, stopping, gone
    }

    typealias Perform = @MainActor (ExtensionWire.HostCall) -> ExtensionHostCallRunner.Outcome
    private typealias Link = ProcessLink<ExtensionWire.ToExtension, ExtensionWire.ToMainApp>

    nonisolated struct StandardErrorTail: Sendable {
        let limit: Int
        private var bytes = Data()

        init(limit: Int) {
            self.limit = limit
        }

        mutating func append(_ chunk: Data) {
            if chunk.count >= limit {
                bytes = Data(chunk.suffix(limit))
                return
            }
            bytes.removeFirst(max(0, bytes.count + chunk.count - limit))
            bytes.append(chunk)
        }

        var text: String {
            String(decoding: bytes.drop(while: { $0 & 0xC0 == 0x80 }), as: UTF8.self)
        }
    }

    private struct PendingInteraction {
        let requestID: Int
        let token = UUID()
        var dismiss: ExtensionHostCallRunner.Dismiss?
    }

    private struct PendingReply {
        let keepsVisible: Bool
        let cancellation: ExtensionHostCallRunner.Reply
        let task: Task<Void, Never>
    }

    private struct PresentedToast {
        let id: UUID
        let presentationID = UUID()
        let content: ExtensionWire.Toast
        var dismiss: ExtensionHostCallRunner.Dismiss?
    }

    private struct ImageLoad {
        let id: UUID
        let key: String
        let screenToken: UUID?
        var waiter: CheckedContinuation<String?, Never>?
        var sent = false
    }

    let extensionID: String
    let start: ExtensionWire.Start
    var processIdentifier: pid_t? { link?.childProcessIdentifier }
    private(set) var state = State.spawning
    private(set) var ui: ExtensionUI?
    private(set) var revision = 0
    private(set) var screen: ExtensionWire.Screen?
    /// Set while a surface shows it; the idle delay and time limit count only while none does.
    @ObservationIgnored var isShown = false {
        didSet {
            lastActivity = .now
            guard isShown != oldValue else { return }
            startLimitTimer()
        }
    }
    /// A render replaced the last one, or the session ended and renders no more.
    @ObservationIgnored var onUIChange: ((_ previous: ExtensionUI?) -> Void)?
    @ObservationIgnored var onPage: ((ExtensionWire.PageReply, _ payloadBytes: Int) -> Void)?
    @ObservationIgnored var onPreview: ((ExtensionWire.PreviewReply) -> Void)?
    @ObservationIgnored var onFormSubmission: ((ExtensionWire.FormSubmission) -> Void)?
    @ObservationIgnored var navigate: ((_ screen: String, _ replacing: Bool) -> Bool)?
    @ObservationIgnored var popScreen: (() -> Bool)?
    @ObservationIgnored var clearQuery: ((_ action: UUID) -> Bool)?
    @ObservationIgnored var returnToLauncher: ((_ action: UUID, _ clearQuery: Bool) -> Bool)?
    @ObservationIgnored var onWidget: ((ExtensionUI.Widget?) -> Void)?
    @ObservationIgnored var onFinish: ((_ hud: String?) -> Void)?
    @ObservationIgnored var onActionFailure: (() -> Void)?
    /// Once, whichever way the session ends.
    @ObservationIgnored var onGone: (() -> Void)?

    @ObservationIgnored private let executable: URL
    @ObservationIgnored private let perform: Perform
    @ObservationIgnored private let presentToast: ExtensionHostCallRunner.ToastPresenter?
    @ObservationIgnored private let idleDelay: Duration
    /// How long actions received before `stop` may take before the process is killed.
    @ObservationIgnored private let stopTimeout: Duration
    /// However busy it is, a run with a limit stops once nothing has shown it for that long.
    @ObservationIgnored private let timeLimit: Duration?
    @ObservationIgnored private let standardErrorLimit: Int
    @ObservationIgnored private var standardError: OSAllocatedUnfairLock<StandardErrorTail>?
    @ObservationIgnored private var link: Link?
    @ObservationIgnored private var eventsBeforeLaunch: [ExtensionWire.Event] = []
    @ObservationIgnored private var lastActivity = ContinuousClock.now
    @ObservationIgnored private var idleTimer: Task<Void, Never>?
    @ObservationIgnored private var limitTimer: Task<Void, Never>?
    @ObservationIgnored private var killTimer: Task<Void, Never>?
    @ObservationIgnored private var isInvalidated = false
    @ObservationIgnored private var finishingMenuAction = false
    @ObservationIgnored private var pendingInteraction: PendingInteraction?
    @ObservationIgnored private var pendingReplies: [Int: PendingReply] = [:]
    @ObservationIgnored private var presentedToast: PresentedToast?
    @ObservationIgnored private var toastActionWaits: [Int] = []
    @ObservationIgnored private var pressedToasts: Set<UUID> = []
    @ObservationIgnored private var imageLoads: [ImageLoad] = []

    var hasForegroundReply: Bool { pendingReplies.values.contains(where: \.keepsVisible) }

    private var acceptsActionCalls: Bool {
        state == .running || (state == .stopping && finishingMenuAction)
    }

    #if DEBUG
        var standardErrorOutput: String? { standardError?.withLock(\.self).text }
    #endif

    private nonisolated static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.abueammar.tinycast", category: "Extensions")

    init(
        extensionID: String, executable: URL, start: ExtensionWire.Start,
        idleDelay: Duration = .seconds(30), stopTimeout: Duration = .seconds(30),
        timeLimit: Duration? = nil, standardErrorLimit: Int = 16 << 10,
        presentToast: ExtensionHostCallRunner.ToastPresenter? = nil, perform: @escaping Perform
    ) {
        self.extensionID = extensionID
        self.executable = executable
        self.start = start
        self.idleDelay = idleDelay
        self.stopTimeout = stopTimeout
        self.timeLimit = timeLimit
        self.standardErrorLimit = standardErrorLimit
        self.presentToast = presentToast
        self.perform = perform
    }

    isolated deinit {
        dismissToast()
        pendingInteraction?.dismiss?()
        for pending in pendingReplies.values { pending.task.cancel() }
        for load in imageLoads { load.waiter?.resume(returning: nil) }
    }

    /// Spawns the process and sends `start`; a failure ends the session before it throws.
    func launch() throws {
        guard state == .spawning else { return }
        let errors = Pipe()
        let link: Link
        do {
            link = try Link.spawn(
                executable, arguments: [], maximumFrameBytes: ExtensionWire.maximumFrameBytes,
                standardError: errors
            ) { [weak self] in
                if self?.link?.isOpen == false { self?.end() }
            }
        } catch {
            end()
            throw error
        }
        standardError = Self.keepTail(
            of: errors.fileHandleForReading, limit: standardErrorLimit, extensionID: extensionID)
        self.link = link
        link.onReceive = { [weak self] in self?.receive($0, payloadBytes: $1) }
        link.onClose = { [weak self] _ in
            guard let self else { return }
            // Drain the last frames and wait for exit. Either can arrive first.
            guard self.link?.isChildRunning == true else { return end() }
            if finishingMenuAction { releaseResultToast() }
            stop(.closed)
        }
        link.start()
        state = .running
        link.send(.start(start))
        for event in eventsBeforeLaunch { link.send(.event(event)) }
        eventsBeforeLaunch = []
        lastActivity = .now
        startIdleTimer()
        startLimitTimer()
    }

    /// Carries the revision of the render the user saw; one sent before launch follows `start`.
    func send(
        _ input: ExtensionWire.Input, actionToken: UUID? = nil, retainedPageGeneration: UUID? = nil
    ) {
        let event = ExtensionWire.Event(
            revision: revision, input: input, screenToken: screen?.token, actionToken: actionToken,
            retainedPageGeneration: retainedPageGeneration)
        switch state {
        case .spawning:
            eventsBeforeLaunch.append(event)
        case .running:
            lastActivity = .now
            link?.send(.event(event))
        case .stopping, .gone:
            return
        }
    }

    func present(_ id: String?) {
        pressedToasts.removeAll()
        dismissToast()
        cancelImageLoads(keepingSent: true)
        let screen = ExtensionWire.Screen(id: id, token: UUID())
        self.screen = screen
        ui = nil
        link?.send(.screen(screen))
    }

    func stop(_ reason: ExtensionWire.Stop.Reason, finishingMenuAction: Bool = false) {
        switch state {
        case .spawning:
            return end()
        case .running:
            state = .stopping
            idleTimer?.cancel()
            limitTimer?.cancel()
            link?.send(.stop(ExtensionWire.Stop(reason: reason)))
            cancelImageLoads()
        case .stopping:
            guard self.finishingMenuAction, !finishingMenuAction else { return }
        case .gone:
            return
        }
        self.finishingMenuAction = finishingMenuAction
        if !finishingMenuAction {
            dismissToast()
            cancelInteraction()
            cancelAsyncReplies()
        }
        updateStopTimer()
    }

    private func updateStopTimer() {
        if pendingInteraction != nil || hasForegroundReply {
            killTimer?.cancel()
            killTimer = nil
            return
        }
        guard killTimer == nil else { return }
        killTimer = Task { [weak self, stopTimeout] in
            try? await Task.sleep(for: stopTimeout)
            guard !Task.isCancelled, let self, state == .stopping else { return }
            Self.logger.error("\(self.extensionID, privacy: .public) outlived its stop and was killed")
            link?.terminate()
        }
    }

    func invalidate(_ reason: ExtensionWire.Stop.Reason = .anotherCommand) {
        isInvalidated = true
        standardError = nil
        stop(reason)
    }

    func waitForExit() async {
        for await state in Observations({ self.state }) where state == .gone { break }
    }

    private func receive(_ message: ExtensionWire.ToMainApp, payloadBytes: Int) {
        lastActivity = .now
        switch message {
        case .request(let request):
            reply(to: request)
        case .page(let page):
            guard state == .running, page.screenToken == screen?.token else { return }
            onPage?(page, payloadBytes)
        case .preview(let preview):
            guard state == .running, preview.screenToken == screen?.token else { return }
            onPreview?(preview)
        case .image(let reply):
            receiveImage(reply)
        case .formSubmission(let reply):
            guard state == .running, reply.screenToken == screen?.token else { return }
            onFormSubmission?(reply)
        case .actionFailure(let screenToken):
            guard !isInvalidated, screenToken == screen?.token, acceptsActionCalls else { return }
            onActionFailure?()
        case .render(let render):
            guard start.reason != .widget, !isInvalidated, state != .gone, render.revision > revision,
                render.screenToken == screen?.token
            else { return }
            let previous = ui
            revision = render.revision
            ui = render.ui
            onUIChange?(previous)
        case .finish(let finish):
            guard state == .running else { return }
            releaseResultToast()
            if start.reason == .widget {
                finishWidget(finish.widget)
            } else {
                onFinish?(finish.hud)
            }
            stop(.closed)
        }
    }

    func loadImage(_ key: String, on screenToken: UUID?) async -> String? {
        guard state == .running, isShown, screenToken == screen?.token, !Task.isCancelled else {
            return nil
        }
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { waiter in
                guard !Task.isCancelled else { return waiter.resume(returning: nil) }
                imageLoads.append(ImageLoad(id: id, key: key, screenToken: screenToken, waiter: waiter))
                sendWaitingImages()
            }
        } onCancel: { [weak self] in
            Task { @MainActor in self?.cancelImage(id) }
        }
    }

    private func sendWaitingImages() {
        let limit = 4
        var available = limit - imageLoads.count(where: \.sent)
        for index in imageLoads.indices where !imageLoads[index].sent {
            guard available > 0 else { return }
            imageLoads[index].sent = true
            let load = imageLoads[index]
            send(.loadImage(id: load.id, key: load.key))
            available -= 1
        }
    }

    private func receiveImage(_ reply: ExtensionWire.ImageReply) {
        guard let index = imageLoads.firstIndex(where: { $0.id == reply.id && $0.sent }),
            imageLoads[index].screenToken == reply.screenToken
        else { return }
        let load = imageLoads.remove(at: index)
        load.waiter?.resume(returning: reply.path)
        sendWaitingImages()
    }

    private func cancelImage(_ id: UUID) {
        guard let index = imageLoads.firstIndex(where: { $0.id == id }),
            let waiter = imageLoads[index].waiter
        else { return }
        if imageLoads[index].sent {
            imageLoads[index].waiter = nil
            send(.loadImage(id: id, key: nil))
        } else {
            imageLoads.remove(at: index)
        }
        waiter.resume(returning: nil)
    }

    private func cancelImageLoads(keepingSent: Bool = false) {
        for index in imageLoads.indices {
            imageLoads[index].waiter?.resume(returning: nil)
            imageLoads[index].waiter = nil
        }
        imageLoads.removeAll { !keepingSent || !$0.sent }
    }

    private func reply(to request: ExtensionWire.Request) {
        guard !isInvalidated else {
            return sendReply(.failure(.failure(message: "This run was invalidated.")), to: request.id)
        }
        switch request.call {
        case .launch(_, _, _, _, let origin):
            guard acceptsActionCalls, origin == screen?.token else {
                return sendReply(
                    .failure(.failure(message: "This command is no longer current.")), to: request.id)
            }
        case .navigate(let id, let replacing, let origin):
            guard state == .running, isShown, let navigate else {
                return sendReply(.failure(.foregroundRequired), to: request.id)
            }
            let accepted = origin == screen?.token && navigate(id, replacing)
            return sendReply(.success(.bool(accepted)), to: request.id)
        case .popScreen(let origin):
            guard state == .running, isShown, let popScreen else {
                return sendReply(.failure(.foregroundRequired), to: request.id)
            }
            return sendReply(.success(.bool(origin == screen?.token && popScreen())), to: request.id)
        case .clearQuery(let action):
            guard state == .running, isShown, let clearQuery else {
                return sendReply(.failure(.foregroundRequired), to: request.id)
            }
            return sendReply(.success(.bool(clearQuery(action))), to: request.id)
        case .returnToLauncher(let action, let clearQuery):
            guard start.reason == .user else {
                return sendReply(.failure(.foregroundRequired), to: request.id)
            }
            let accepted = state == .running && isShown && returnToLauncher?(action, clearQuery) == true
            return sendReply(.success(.bool(accepted)), to: request.id)
        case .showToast, .updateToast, .waitForToastAction, .dismissToast:
            return handleToast(request)
        default:
            break
        }
        switch perform(request.call) {
        case .reply(let result): sendReply(result, to: request.id)
        case .interaction(let present): beginInteraction(for: request.id, present: present)
        case .asyncReply(let keepsVisible, let cancellation, let operation):
            let closesPalette =
                switch request.call {
                case .pasteFile, .pasteSelectedFile: true
                default: false
                }
            beginAsyncReply(
                for: request.id, keepsVisible: keepsVisible, cancellation: cancellation,
                closesPalette: closesPalette, operation: operation)
        }
    }

    private func handleToast(_ request: ExtensionWire.Request) {
        guard let presentToast else {
            return sendReply(.failure(.foregroundRequired), to: request.id)
        }
        guard acceptsActionCalls else { return sendReply(.success(.bool(false)), to: request.id) }
        let toast: PresentedToast
        switch request.call {
        case .showToast(let id, let content, let origin) where origin == screen?.token:
            toast = PresentedToast(id: id, content: content)
        case .updateToast(let id, let content) where id == presentedToast?.id:
            toast = PresentedToast(id: id, content: content)
        case .waitForToastAction(let id) where pressedToasts.remove(id) != nil:
            return sendReply(.success(.bool(true)), to: request.id)
        case .waitForToastAction(let id)
        where id == presentedToast?.id && presentedToast?.content.action != nil:
            return toastActionWaits.append(request.id)
        case .dismissToast(let id):
            if id == presentedToast?.id { dismissToast() }
            return sendReply(.success(nil), to: request.id)
        default:
            return sendReply(.success(.bool(false)), to: request.id)
        }

        if toast.id != presentedToast?.id || toast.content.action != presentedToast?.content.action {
            finishToastActionWaits(actionSelected: false)
        }
        let announce = presentedToast?.content != toast.content
        let token = toast.presentationID
        presentedToast = toast
        let dismiss = presentToast(toast.content, announce) { [weak self] selected in
            guard let self, presentedToast?.presentationID == token else { return }
            if selected, toastActionWaits.isEmpty { pressedToasts.insert(toast.id) }
            presentedToast = nil
            lastActivity = .now
            startLimitTimer()
            finishToastActionWaits(actionSelected: selected)
        }
        presentedToast?.dismiss = dismiss
        sendReply(.success(.bool(true)), to: request.id)
        startLimitTimer()
    }

    private func finishToastActionWaits(actionSelected: Bool) {
        let waits = toastActionWaits
        toastActionWaits.removeAll()
        guard state != .gone else { return }
        for id in waits { sendReply(.success(.bool(actionSelected)), to: id) }
    }

    private func dismissToast() {
        presentedToast?.dismiss?()
    }

    private func releaseResultToast() {
        if let toast = presentedToast, toast.content.style != .progress, toast.content.action == nil {
            presentedToast = nil
        }
    }

    private func beginAsyncReply(
        for id: Int, keepsVisible: Bool, cancellation: ExtensionHostCallRunner.Reply,
        closesPalette: Bool,
        operation: @escaping @MainActor () async -> ExtensionHostCallRunner.Reply
    ) {
        guard acceptsActionCalls else { return sendReply(cancellation, to: id) }
        guard pendingReplies[id] == nil else { return }
        let task = Task { [weak self] in
            guard !Task.isCancelled else { return }
            let result = await operation()
            guard !Task.isCancelled, let self else { return }
            pendingReplies[id] = nil
            lastActivity = .now
            if keepsVisible { startLimitTimer() }
            sendReply(result, to: id)
            // Closing the palette stops the worker and cancels its pending replies.
            if closesPalette, case .success = result { _ = perform(.closePalette) }
        }
        pendingReplies[id] = PendingReply(keepsVisible: keepsVisible, cancellation: cancellation, task: task)
        if keepsVisible { startLimitTimer() }
    }

    private func cancelAsyncReplies() {
        let pending = pendingReplies
        pendingReplies.removeAll()
        for (id, reply) in pending {
            reply.task.cancel()
            if state == .stopping { sendReply(reply.cancellation, to: id) }
        }
    }

    private func beginInteraction(for requestID: Int, present: ExtensionHostCallRunner.Interaction) {
        guard acceptsActionCalls else { return sendReply(.success(.bool(false)), to: requestID) }
        guard pendingInteraction?.requestID != requestID else { return }
        guard pendingInteraction == nil else {
            return sendReply(
                .failure(.failure(message: "This run already has a pending interaction.")), to: requestID)
        }
        let pending = PendingInteraction(requestID: requestID)
        pendingInteraction = pending
        startLimitTimer()
        let token = pending.token
        let dismiss = present { [weak self] accepted in
            self?.finishInteraction(token, with: .success(.bool(accepted)))
        }
        guard pendingInteraction?.token == token else {
            dismiss?()
            return
        }
        pendingInteraction?.dismiss = dismiss
        if dismiss == nil {
            finishInteraction(token, with: .failure(.failure(message: "Another dialog is already open.")))
        }
    }

    private func finishInteraction(_ token: UUID, with result: ExtensionHostCallRunner.Reply) {
        guard let pending = pendingInteraction, pending.token == token else { return }
        pendingInteraction = nil
        lastActivity = .now
        startLimitTimer()
        sendReply(result, to: pending.requestID)
    }

    private func cancelInteraction() {
        guard let pending = pendingInteraction else { return }
        pendingInteraction = nil
        pending.dismiss?()
        if state == .stopping { sendReply(.success(.bool(false)), to: pending.requestID) }
    }

    /// A text reply can pass the frame limit, and sent as is it would close the link instead.
    private func sendReply(_ result: ExtensionHostCallRunner.Reply, to requestID: Int) {
        var result = result
        if case .success(.text(let text)) = result,
            (try? PipeFraming.encode(text, maximum: ExtensionWire.maximumFrameBytes - 1024)) == nil
        {
            result = .failure(.failure(message: "The reply is larger than one frame."))
        }
        link?.send(.reply(ExtensionWire.Reply(id: requestID, result: result)))
    }

    private func finishWidget(_ widget: ExtensionUI.Widget?) {
        let receive = onWidget
        onWidget = nil
        receive?(widget)
    }

    private func end() {
        guard state != .gone else { return }
        state = .gone
        standardError = nil
        pressedToasts.removeAll()
        if finishingMenuAction { releaseResultToast() }
        dismissToast()
        cancelInteraction()
        cancelAsyncReplies()
        cancelImageLoads()
        idleTimer?.cancel()
        limitTimer?.cancel()
        killTimer?.cancel()
        onUIChange?(ui)
        finishWidget(nil)
        onGone?()
    }

    /// One task re-reads `lastActivity` when it wakes, so traffic never restarts a timer.
    private func startIdleTimer() {
        idleTimer = Task { [weak self] in
            while let wake = self?.idleDeadline {
                try? await Task.sleep(until: wake, clock: .continuous)
                guard !Task.isCancelled, let self else { return }
                if !hasVisibleSurface, ContinuousClock.now >= lastActivity + idleDelay { return stop(.idle) }
            }
        }
    }

    private var idleDeadline: ContinuousClock.Instant? {
        guard state == .running else { return nil }
        return hasVisibleSurface ? .now + idleDelay : lastActivity + idleDelay
    }

    private var hasVisibleSurface: Bool {
        isShown || pendingInteraction != nil || hasForegroundReply || presentedToast != nil
    }

    private func startLimitTimer() {
        if state == .stopping { return updateStopTimer() }
        limitTimer?.cancel()
        guard let timeLimit, state == .running, !hasVisibleSurface else { return }
        limitTimer = Task { [weak self] in
            try? await Task.sleep(for: timeLimit)
            guard !Task.isCancelled else { return }
            self?.stop(.timeLimit)
        }
    }

    private nonisolated static func keepTail(
        of handle: FileHandle, limit: Int, extensionID: String
    ) -> OSAllocatedUnfairLock<StandardErrorTail> {
        let tail = OSAllocatedUnfairLock(initialState: StandardErrorTail(limit: limit))
        handle.readabilityHandler = { _ in
            let chunk = handle.availableData
            guard chunk.isEmpty else {
                tail.withLock { $0.append(chunk) }
                return
            }
            handle.readabilityHandler = nil
            let text = tail.withLock(\.self).text
            guard !text.isEmpty else { return }
            logger.debug("\(extensionID, privacy: .public) wrote: \(text, privacy: .private)")
        }
        return tail
    }
}
