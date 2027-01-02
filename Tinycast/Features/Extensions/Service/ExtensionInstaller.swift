import Foundation
import Observation
import os

@MainActor
@Observable
final class ExtensionInstaller {
    private enum Policy { case automatic, updateAll, explicit }

    private struct Request {
        let entry: ExtensionIndexFile.Entry
        let previous: ExtensionBundle?
        var policy: Policy
        var stillRequested: (() -> Bool)?
        var task: Task<Void, Never>?
    }

    private(set) var states: [String: ExtensionInstallation] = [:]
    @ObservationIgnored private var requests: [String: Request] = [:]
    @ObservationIgnored private var queue: [String] = []
    @ObservationIgnored private var transferring = false
    @ObservationIgnored private var reports: [UUID: Task<Void, Never>] = [:]

    private let folder: URL
    private let installed: InstalledExtensionStore
    private let index: () -> ExtensionIndex?
    private let bundles: () -> [String: ExtensionBundle]
    private let automatic: () -> Bool
    private let activeSession: (String) -> ExtensionSession?
    private let publish: (ExtensionBundle) -> Void
    typealias Transfer =
        @Sendable (
            URLRequest, Int, (@MainActor @Sendable (Double) -> Void)?
        ) async throws -> (Data, HTTPURLResponse)
    private let fetch: Transfer
    private let verify: ExtensionPackage.Verify

    init(
        folder: URL = ExtensionBundle.storeFolder, installed: InstalledExtensionStore,
        index: @escaping () -> ExtensionIndex?, bundles: @escaping () -> [String: ExtensionBundle],
        automatic: @escaping () -> Bool, activeSession: @escaping (String) -> ExtensionSession?,
        publish: @escaping (ExtensionBundle) -> Void,
        fetch: @escaping Transfer = ExtensionCatalogHTTP.transfer,
        verify: @escaping ExtensionPackage.Verify = ExtensionSignatureService().verify
    ) {
        self.folder = folder
        self.installed = installed
        self.index = index
        self.bundles = bundles
        self.automatic = automatic
        self.activeSession = activeSession
        self.publish = publish
        self.fetch = fetch
        self.verify = verify
    }

    isolated deinit {
        for request in requests.values { request.task?.cancel() }
        for report in reports.values { report.cancel() }
    }

    func install(id: String, version: String, sha256: String) -> Bool {
        guard let entry = index()?.entry(for: id), entry.version == version, entry.archive.sha256 == sha256
        else { return false }
        return enqueue(entry, policy: .explicit)
    }

    /// A deletion on another Mac can supersede an arriving install during its download.
    func restore(_ entry: ExtensionIndexFile.Entry, while requested: @escaping () -> Bool) {
        guard bundles()[entry.id] == nil, requests[entry.id] == nil else { return }
        _ = enqueue(entry, policy: .explicit, stillRequested: requested)
    }

    func updateAll(automatically: Bool) {
        guard let index = index(), !automatically || automatic() else { return }
        for bundle in bundles().values where bundle.origin == .store {
            guard let entry = index.entry(for: bundle.id) else { continue }
            _ = enqueue(entry, policy: automatically ? .automatic : .updateAll)
        }
    }

    func setPinned(_ pinned: Bool, for id: String) throws {
        guard bundles()[id]?.origin == .store, states[id] != .removing else {
            throw CocoaError(.fileNoSuchFile)
        }
        var record = installed.record(for: id)
        guard record.isPinned != pinned else { return }
        record.isPinned = pinned
        try installed.save(record, for: id)
        pinChanged(for: id)
    }

    func pinChanged(for id: String) {
        revalidate()
        if !installed.record(for: id).isPinned, let entry = index()?.entry(for: id) {
            _ = enqueue(entry, policy: .automatic)
        }
    }

    func revalidate() {
        for (id, request) in requests where !allowed(request) { cancel(id) }
    }

    func cancel(_ id: String) {
        guard let request = requests.removeValue(forKey: id) else { return }
        request.task?.cancel()
        queue.removeAll { $0 == id }
        states[id] = .cancelled
    }

    func stop() {
        for id in requests.keys { cancel(id) }
        for report in reports.values { report.cancel() }
        reports.removeAll()
    }

    func beginRemoval(_ id: String) {
        cancel(id)
        states[id] = .removing
    }

    func endRemoval(_ id: String) {
        states[id] = nil
    }

    private func allowed(_ request: Request) -> Bool {
        let entry = request.entry
        guard let index = index(), index.canInstall(entry), states[entry.id] != .removing,
            bundles()[entry.id] == request.previous, request.policy != .automatic || automatic(),
            request.stillRequested?() != false
        else { return false }
        guard let previous = request.previous else { return request.policy == .explicit }
        let record = installed.record(for: entry.id)
        guard previous.origin == .store, let api = previous.manifest.api else { return false }
        let current = ExtensionIndex.Installed(
            id: entry.id, version: previous.manifest.version, api: api, isPinned: record.isPinned)
        switch index.status(of: current) {
        case .update: return true
        case .pinned: return request.policy == .explicit
        default: return false
        }
    }

    private func enqueue(
        _ entry: ExtensionIndexFile.Entry, policy: Policy, stillRequested: (() -> Bool)? = nil
    ) -> Bool {
        let id = entry.id
        let request = Request(
            entry: entry, previous: bundles()[id], policy: policy, stillRequested: stillRequested)
        guard allowed(request) else { return false }
        if let existing = requests[id] {
            guard existing.entry == entry, existing.previous == request.previous else { return false }
            if policy == .explicit { requests[id]?.stillRequested = nil }
            if policy == .explicit || existing.policy == .automatic { requests[id]?.policy = policy }
            return true
        }
        requests[id] = request
        states[id] = .queued
        queue.append(id)
        startNext()
        return true
    }

    // Serialize transfers to limit memory use during Update All.
    private func startNext() {
        guard !transferring, let id = queue.first, let request = requests[id] else { return }
        queue.removeFirst()
        transferring = true
        states[id] = .downloading(fraction: 0)
        requests[id]?.task = Task { [weak self, folder, fetch, verify] in
            do {
                let progress: @MainActor @Sendable (Double) -> Void = { [weak self] fraction in
                    if !Task.isCancelled { self?.states[id] = .downloading(fraction: fraction) }
                }
                let package = try await ExtensionPackage.prepare(
                    request.entry, in: folder, fetch: { try await fetch($0, $1, progress) }, verify: verify
                ) { [weak self] in
                    if !Task.isCancelled { self?.states[id] = .verifying }
                }
                self?.finishedTransfer()
                await self?.commit(package, for: id)
                await package.discard()
            } catch {
                self?.finishedTransfer()
                guard !Task.isCancelled, let self else { return }
                requests[id] = nil
                if let failure = error as? ExtensionInstallation.Failure {
                    states[id] = .failed(failure)
                } else if error is URLError {
                    states[id] = .failed(.download)
                } else {
                    states[id] = .failed(.invalidPackage)
                }
            }
        }
    }

    private func finishedTransfer() {
        transferring = false
        startNext()
    }

    private func commit(_ package: ExtensionPackage, for id: String) async {
        guard !Task.isCancelled, let request = requests[id] else { return }
        do {
            repeat {
                while let active = activeSession(id) {
                    states[id] = .waitingForExit
                    await active.waitForExit()
                    guard !Task.isCancelled else { return }
                }
                try await package.checkDestination(replacing: request.previous)
                guard !Task.isCancelled else { return }
            } while activeSession(id) != nil

            guard let current = requests[id], allowed(current) else { return cancel(id) }
            // A new worker could start if we suspend before the swap.
            let bundle = try package.commit(replacing: current.previous != nil)
            requests[id] = nil
            publish(bundle)
            states[id] = .installed(version: bundle.manifest.version)
            if current.previous == nil {
                report(id)
            } else {
                var record = installed.record(for: id)
                record.lastUpdatedAt = .now
                do {
                    try installed.save(record, for: id)
                } catch {
                    // The verified replacement is already live, even if the history write failed.
                    Logger(
                        subsystem: Bundle.main.bundleIdentifier ?? "com.abueammar.tinycast",
                        category: "Extensions"
                    )
                    .error("Could not save extension update history.")
                }
            }
        } catch {
            guard !Task.isCancelled else { return }
            requests[id] = nil
            states[id] = .failed(error as? ExtensionInstallation.Failure ?? .storage)
        }
    }

    // Retrying after a timeout could count the same install twice.
    private func report(_ id: String) {
        guard let url = URL(string: "https://tinycast.dev/api/v1/extensions/\(id)/installs") else { return }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = "POST"
        let token = UUID()
        reports[token] = Task { [weak self, fetch] in
            _ = try? await fetch(request, 0, nil)
            self?.reports[token] = nil
        }
    }
}
