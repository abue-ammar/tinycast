import CoreGraphics
import OSLog

@MainActor
final class ClipboardTextIndexer {
    private let store: ClipboardStore
    private let canRun: () -> Bool
    private let extract: @Sendable (ClipboardItem) async throws -> String
    private let wait: @MainActor (Duration) async throws -> Void
    private let retryDelay: TimeInterval
    private var task: Task<Void, Never>?
    private var isEnabled = false
    private var waitingForRetry = false
    /// Recognition only starts in a lull, and a busy Mac is rechecked no sooner than the same lull.
    private static let idleWindow: TimeInterval = 2
    private static let delay = Duration.milliseconds(250)
    private static let logger = Logger(subsystem: "com.tinycast", category: "ClipboardText")

    init(
        store: ClipboardStore, retryDelay: TimeInterval = 30,
        canRun: @escaping () -> Bool,
        extract: @escaping @Sendable (ClipboardItem) async throws -> String = ClipboardTextWorker.extract,
        wait: @escaping @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.store = store
        self.retryDelay = retryDelay
        self.canRun = canRun
        self.extract = extract
        self.wait = wait
    }

    isolated deinit {
        task?.cancel()
    }

    static var isSystemIdle: Bool {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .null) >= idleWindow
    }

    func start() {
        isEnabled = true
        schedule()
    }

    func stop() {
        isEnabled = false
        task?.cancel()
    }

    func waitUntilStopped() async {
        await task?.value
    }

    func schedule() {
        guard isEnabled else { return }
        if waitingForRetry {
            task?.cancel()
            return
        }
        guard task == nil else { return }
        let wait = wait
        task = Task(priority: .background) { [weak self] in
            defer {
                self?.task = nil
                self?.waitingForRetry = false
                if Task.isCancelled, self?.isEnabled == true { self?.schedule() }
            }
            while !Task.isCancelled {
                do { try await wait(Self.delay) } catch { return }
                guard let self, self.isEnabled else { return }
                guard let item = self.store.nextExtractionItem() else {
                    guard let retry = self.store.nextExtractionRetry else { return }
                    self.waitingForRetry = true
                    do { try await wait(.seconds(max(0, retry.timeIntervalSinceNow))) } catch {
                        return
                    }
                    self.waitingForRetry = false
                    continue
                }
                guard self.canRun() else {
                    do { try await wait(.seconds(Self.idleWindow)) } catch { return }
                    continue
                }
                let generation = self.store.extractionGeneration
                let extract = self.extract
                let worker = Task.detached(priority: .background) { try await extract(item) }
                do {
                    let text = try await withTaskCancellationHandler {
                        try await worker.value
                    } onCancel: {
                        worker.cancel()
                    }
                    try Task.checkCancellation()
                    self.store.setExtractedText(text, for: item, generation: generation)
                } catch is CancellationError {
                    return
                } catch {
                    guard !Task.isCancelled else { return }
                    Self.logger.error(
                        "Clipboard text extraction failed: \(String(describing: error), privacy: .private)")
                    self.store.recordExtractionFailure(
                        for: item, generation: generation,
                        retryAt: Date().addingTimeInterval(self.retryDelay))
                }
            }
        }
    }
}
