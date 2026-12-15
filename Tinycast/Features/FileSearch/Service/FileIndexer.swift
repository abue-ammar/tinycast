import CoreServices
import Foundation

/// The crawl runs in `FileIndexHelper`, so its memory leaves when that process exits.
@MainActor
@Observable
final class FileIndexer {
    enum Status: Codable, Equatable, Sendable {
        case off
        case needsAccess
        case building(items: Int)
        case ready(items: Int, builtAt: Date)
        case failed
    }

    private(set) var status: Status = .off
    /// An index is mapped, so searches answer even while a rebuild runs.
    private(set) var hasIndex = false
    @ObservationIgnored let index = FileIndex()
    @ObservationIgnored var onIndexChanged: (() -> Void)?
    @ObservationIgnored var onRecentChanged: (() -> Void)?
    @ObservationIgnored private var policy: FileSearchPolicy?
    @ObservationIgnored private var isEnabled = false
    @ObservationIgnored private var watcher: FileSystemWatcher?
    @ObservationIgnored private(set) var buildTask: Task<Void, Never>?
    @ObservationIgnored private var liveRefresh: Task<Void, Never>?
    @ObservationIgnored private var isRecentStale = false
    private let directory: URL
    private let hasFullDiskAccess: () -> Bool
    @ObservationIgnored private let events = DispatchQueue(
        label: "com.tinycast.file-index.events", qos: .utility)

    private var indexURL: URL { directory.appending(path: FileIndexSnapshot.fileName) }

    init(
        directory: URL = AppPaths.applicationSupport().appending(
            path: "FileIndex", directoryHint: .isDirectory),
        hasFullDiskAccess: @escaping () -> Bool = Permissions.hasFullDiskAccess
    ) {
        self.directory = directory
        self.hasFullDiskAccess = hasFullDiskAccess
    }

    func setEnabled(_ enabled: Bool) {
        guard enabled != isEnabled else { return }
        isEnabled = enabled
        if enabled {
            activate()
        } else {
            resetIndex()
            // An index of every filename is not something to leave behind once it is unused.
            try? FileManager.default.removeItem(at: directory)
            status = .off
        }
    }

    func apply(_ policy: FileSearchPolicy) {
        guard policy != self.policy else { return }
        let previous = self.policy
        self.policy = policy
        guard isEnabled else { return }
        guard let previous, status != .needsAccess, !policy.roots.isEmpty else { return activate() }
        if previous.roots != policy.roots {
            guard hasFullDiskAccess() else { return loseAccess() }
            resetIndex(policy: policy)
        }
        build(after: .seconds(1))
    }

    /// Full Disk Access can be granted or revoked at any time, and nothing announces it.
    func refreshAccess() {
        guard isEnabled else { return }
        let granted = hasFullDiskAccess()
        if granted, status == .needsAccess {
            activate()
        } else if !granted, status != .needsAccess {
            loseAccess()
        }
    }

    func rebuild() {
        guard isEnabled, let policy, !policy.roots.isEmpty else { return }
        if status == .needsAccess { return activate() }
        build(after: .zero)
    }

    private func activate() {
        guard isEnabled, let policy else { return }
        guard hasFullDiskAccess() else {
            loseAccess()
            return
        }
        guard !policy.roots.isEmpty else {
            resetIndex(policy: policy)
            status = .ready(items: 0, builtAt: .now)
            return
        }
        let current = index.snapshot
        if current?.fingerprint == policy.fingerprint { return }
        if status != .needsAccess, let snapshot = FileIndexSnapshot(contentsOf: indexURL),
            snapshot.fingerprint == policy.fingerprint
        {
            load(snapshot)
        } else {
            if current == nil {
                index.replace(with: nil, policy: policy)
                onIndexChanged?()
            }
            build(after: .zero)
        }
    }

    private func loseAccess() {
        resetIndex()
        try? FileManager.default.removeItem(at: indexURL)
        status = .needsAccess
    }

    private func resetIndex(policy: FileSearchPolicy? = nil) {
        buildTask?.cancel()
        buildTask = nil
        liveRefresh?.cancel()
        liveRefresh = nil
        isRecentStale = false
        watcher = nil
        index.replace(with: nil, policy: policy)
        hasIndex = false
        onIndexChanged?()
    }

    private func load(_ snapshot: FileIndexSnapshot) {
        guard let policy else { return }
        index.replace(with: snapshot, policy: policy)
        hasIndex = true
        watch(snapshot)
        status = .ready(items: index.itemCount, builtAt: snapshot.builtAt)
        onIndexChanged?()
    }

    /// Replayed from the snapshot's own event id, so whatever changed since the crawl began lands.
    private func watch(_ snapshot: FileIndexSnapshot) {
        watcher = nil
        let index = index
        let roots = snapshot.roots
        let apply: @Sendable ([FileSystemWatcher.Event]) -> Void = { [weak self] batch in
            let countBefore = index.itemCount
            let recentBefore = index.recentRevision
            let needsRebuild = Self.handle(batch, roots: roots, index: index)
            let recentChanged = index.recentRevision != recentBefore
            // Most batches touch neither the count nor Recent, and need no trip to the main actor.
            guard needsRebuild || recentChanged || index.itemCount != countBefore else { return }
            Task { @MainActor in
                if needsRebuild {
                    self?.requestRebuild()
                } else {
                    self?.scheduleLiveRefresh(recentChanged: recentChanged)
                }
            }
        }
        watcher = FileSystemWatcher(
            paths: roots, since: snapshot.eventID, queue: events, handler: apply)
    }

    private nonisolated static func handle(
        _ batch: [FileSystemWatcher.Event], roots: [String], index: FileIndex
    ) -> Bool {
        var folders: [String: Bool] = [:]
        for event in batch where !event.has(kFSEventStreamEventFlagHistoryDone) {
            if event.has(kFSEventStreamEventFlagRootChanged)
                || event.has(kFSEventStreamEventFlagEventIdsWrapped)
            {
                return true
            }
            var path = event.path
            if path.count > 1, path.hasSuffix("/") { path.removeLast() }
            let recursive = event.has(kFSEventStreamEventFlagMustScanSubDirs)
            if recursive, roots.contains(where: { FileSearchScope.contains(path, $0) }) {
                return true
            }
            folders[path] = (folders[path] ?? false) || recursive
        }
        return Signposts.interval("FileIndexer.update") {
            var needsRebuild = false
            for (path, recursive) in folders where index.apply(folder: path, recursive: recursive) {
                needsRebuild = true
            }
            return needsRebuild
        }
    }

    private func requestRebuild() {
        guard buildTask == nil else { return }
        rebuild()
    }

    /// At most once a second, so a burst of disk activity redraws the count and Recent once.
    private func scheduleLiveRefresh(recentChanged: Bool) {
        if recentChanged { isRecentStale = true }
        guard liveRefresh == nil else { return }
        liveRefresh = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard let self, !Task.isCancelled else { return }
            liveRefresh = nil
            if isRecentStale {
                isRecentStale = false
                onRecentChanged?()
            }
            guard case .ready(let items, let builtAt) = status else { return }
            let count = index.itemCount
            if count != items { status = .ready(items: count, builtAt: builtAt) }
        }
    }

    /// A newer request cancels this one, which terminates its helper.
    private func build(after delay: Duration) {
        guard let policy else { return }
        buildTask?.cancel()
        let request = policy.request
        let fingerprint = policy.fingerprint
        let output = indexURL
        buildTask = Task { [weak self, hasFullDiskAccess] in
            if delay > .zero { try? await Task.sleep(for: delay) }
            // A reset before this ran has already set the status.
            guard !Task.isCancelled else { return }
            guard hasFullDiskAccess() else {
                self?.loseAccess()
                return
            }
            self?.status = .building(items: 0)
            let report: @Sendable (Int) -> Void = { [weak self] count in
                Task { @MainActor in self?.progress(count) }
            }
            let result = await FileIndexBuild.run(
                request: request, output: output, progress: report)
            guard let self, !Task.isCancelled else { return }
            buildTask = nil
            guard hasFullDiskAccess() else { return loseAccess() }
            if result == .unavailable {
                resetIndex(policy: policy)
                try? FileManager.default.removeItem(at: output)
                status = .failed
                return
            }
            guard result == .built, let snapshot = FileIndexSnapshot(contentsOf: output),
                snapshot.fingerprint == fingerprint
            else {
                status = .failed
                return
            }
            load(snapshot)
        }
    }

    private func progress(_ count: Int) {
        guard buildTask != nil, case .building = status else { return }
        status = .building(items: count)
    }
}

/// One `FileIndexHelper` run: its progress lines are read off a blocking queue, never the pool.
enum FileIndexBuild {
    enum Outcome: Sendable {
        case built, unavailable, failed
    }

    private static let queue = DispatchQueue(
        label: "com.tinycast.file-index.build", qos: .utility, attributes: .concurrent)

    static func run(
        request: FileSearchPolicy.Request, output: URL,
        progress: @escaping @Sendable (Int) -> Void
    ) async -> Outcome {
        guard !Task.isCancelled, let payload = try? JSONEncoder().encode(request) else {
            return .failed
        }
        try? FileManager.default.createDirectory(
            at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
        let process = Process()
        let pipe = Pipe()
        process.executableURL = Bundle.main.bundleURL
            .appending(path: "Contents/Helpers/FileIndexHelper")
        process.arguments = [output.path, String(decoding: payload, as: UTF8.self)]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.qualityOfService = .userInitiated
        guard let exit = try? process.runObservingExit() else { return .failed }
        // Cancellation can land between the check above and the launch, which nothing else catches.
        if Task.isCancelled { terminate(process) }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                queue.async {
                    readProgress(from: pipe.fileHandleForReading, into: progress)
                    exit.wait()
                    switch process.terminationStatus {
                    case 0: continuation.resume(returning: .built)
                    case EX_NOINPUT: continuation.resume(returning: .unavailable)
                    default: continuation.resume(returning: .failed)
                    }
                }
            }
        } onCancel: {
            terminate(process)
        }
    }

    private static func readProgress(
        from reader: FileHandle, into progress: @Sendable (Int) -> Void
    ) {
        defer { try? reader.close() }
        var line: [UInt8] = []
        while let chunk = try? reader.read(upToCount: 4096), !chunk.isEmpty {
            var latest: Int?
            for byte in chunk {
                guard byte == 0x0A else {
                    line.append(byte)
                    continue
                }
                latest = Int(String(decoding: line, as: UTF8.self)) ?? latest
                line.removeAll(keepingCapacity: true)
            }
            if let latest { progress(latest) }
        }
    }

    /// `terminate()` traps on a process that never launched, so the state has to be asked first.
    private static func terminate(_ process: Process) {
        if process.isRunning { process.terminate() }
    }
}
