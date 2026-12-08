import Foundation

@MainActor
final class ExtensionQuickLookSession {
    struct Target: Equatable {
        let file: ExtensionWire.FileTarget
        let screenToken: UUID?
        let previewID: UUID?
    }

    private let resolveURL: @MainActor (ExtensionWire.FileTarget) async throws -> URL
    private let togglePanel: @MainActor (URL) -> Void
    private let closePanel: @MainActor () -> Void
    private let showFailure: @MainActor () -> Void
    private var activeTarget: Target?
    private var lookup: Task<Void, Never>?

    init(
        resolveURL: @escaping @MainActor (ExtensionWire.FileTarget) async throws -> URL,
        togglePanel: @escaping @MainActor (URL) -> Void, closePanel: @escaping @MainActor () -> Void,
        showFailure: @escaping @MainActor () -> Void
    ) {
        self.resolveURL = resolveURL
        self.togglePanel = togglePanel
        self.closePanel = closePanel
        self.showFailure = showFailure
    }

    isolated deinit { lookup?.cancel() }

    @discardableResult
    func toggle(_ target: Target, isCurrent: @escaping @MainActor () -> Bool) -> Task<Void, Never> {
        lookup?.cancel()
        activeTarget = target
        let task = Task { [weak self, resolveURL] in
            defer {
                if !Task.isCancelled { self?.lookup = nil }
            }
            let url: URL?
            do {
                try Task.checkCancellation()
                url = try await resolveURL(target.file)
            } catch is CancellationError {
                return
            } catch {
                url = nil
            }
            guard !Task.isCancelled, let self, isCurrent() else { return }
            if let url {
                togglePanel(url)
            } else {
                showFailure()
            }
        }
        lookup = task
        return task
    }

    func closeIfTargetChanged(to target: @autoclosure @MainActor () -> Target?) {
        guard let activeTarget, activeTarget != target() else { return }
        close()
    }

    func close() {
        guard activeTarget != nil else { return }
        activeTarget = nil
        lookup?.cancel()
        lookup = nil
        closePanel()
    }
}
