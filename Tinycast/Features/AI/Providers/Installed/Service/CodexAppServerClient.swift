import Foundation
import Synchronization

@MainActor
final class CodexAppServerClient {
    enum ClientError: LocalizedError {
        case executableMissing
        case launchFailed(String)
        case processExited(String)
        case requestFailed(String)
        case timedOut

        var errorDescription: String? {
            switch self {
            case .executableMissing:
                return String(localized: "Install the Codex CLI to use your Codex account.")
            case .launchFailed(let detail): return String(localized: "Codex could not start: \(detail)")
            case .processExited(let detail), .requestFailed(let detail): return detail
            case .timedOut: return String(localized: "Codex did not respond in time.")
            }
        }
    }

    private struct PendingRequest {
        let continuation: CheckedContinuation<[String: JSONValue], Error>
        let timeout: Task<Void, Never>
        var write: CodexInputWriter.Write?
    }

    var onNotification: ((String, [String: JSONValue]) -> Void)?
    var onExit: ((String) -> Void)?
    /// Answers a tool call's ask; nil, or a false answer, declines it.
    var onElicitation: ((CodexElicitation) async -> Bool)?
    /// A launch is about to replace a running process, whose threads go with it.
    var onRelaunch: (() -> Void)?
    /// The reader's command path and variables, asked at each launch so an edit takes the next one.
    var launchSettings: () -> InstalledAILaunch = { InstalledAILaunch() }

    private let codexHome: URL?
    let workspace: URL
    /// The command the last launch ran, kept after it stops so Settings can still name it.
    private(set) var executable: URL?
    private var process: Process?
    private var processID: UUID?
    private var input: CodexInputWriter?
    private var outputBuffer = Data()
    private var stderrBuffer = Data()
    private var nextID = 1
    private var pending: [Int: PendingRequest] = [:]
    /// What the process was launched with; it is fixed at exec, so a different list relaunches.
    private(set) var toolServers: [AIToolServer] = []
    private var elicitations: [(threadID: String?, task: Task<Void, Never>)] = []
    private var pendingLaunch: (id: UUID, servers: [AIToolServer], task: Task<Void, Error>)?
    /// Bumped by `stop`, so a launch still reading the list does not start a process after it.
    private var generation = 0

    init(codexHome: URL? = nil, workspace: URL) {
        self.codexHome = codexHome
        self.workspace = workspace
    }

    /// Process-scoped, never written to the reader's config; `plugins=false` drops plugin servers.
    nonisolated private static let configurationFlags = [
        "-c", "check_for_update_on_startup=false",
        "-c", "features.apps=false",
        "-c", "features.plugins=false",
        "-c", "features.remote_plugin=false",
        "-c", "features.plugin_sharing=false",
        "-c", "features.shell_tool=false",
        "-c", "features.unified_exec=false",
        "-c", "features.browser_use=false",
        "-c", "features.in_app_browser=false",
        "-c", "features.computer_use=false",
        "-c", "features.image_generation=false",
        "-c", "features.multi_agent=false",
        "-c", "features.hooks=false",
        "-c", "features.workspace_dependencies=false",
        "-c", "memories.use_memories=false"
    ]

    /// The reader's own servers, read under the app-server's flags; `nil` when that fails.
    nonisolated static func foreignServerNames(
        executable: URL, workspace: URL, codexHome: URL?,
        inherited: [String: String] = ProcessInfo.processInfo.environment
    ) async -> [String]? {
        var environment = ExecutableLocator.environment(running: executable, inherited: inherited)
        if let codexHome { environment["CODEX_HOME"] = codexHome.path }
        let result = await CommandProbe.run(
            executable: executable, arguments: configurationFlags + ["mcp", "list", "--json"],
            workspace: workspace, environment: environment)
        guard result.status == 0 else { return nil }
        return CodexMCPLaunch.foreignNames(listing: result.output)
    }

    var isRunning: Bool { process?.isRunning == true }

    /// One launch at a time, handshake included; every caller for the same list awaits it.
    func start(toolServers: [AIToolServer] = []) async throws {
        let generation = self.generation
        while let pending = pendingLaunch {
            if pending.servers == toolServers { return try await pending.task.value }
            _ = await pending.task.result
            try checkStillWanted(since: generation)
        }
        if isRunning, self.toolServers == toolServers { return }
        let id = UUID()
        let task = Task {
            defer { if pendingLaunch?.id == id { pendingLaunch = nil } }
            try await launch(toolServers, since: generation)
        }
        pendingLaunch = (id, toolServers, task)
        try await task.value
    }

    /// A status check has no list of its own: it joins whatever launch is pending or running.
    func startForCheck() async throws {
        let generation = self.generation
        // A failed launch does not answer the check, which then starts plainly on its own.
        while let pending = pendingLaunch {
            _ = await pending.task.result
            try checkStillWanted(since: generation)
        }
        if isRunning { return }
        try await start()
    }

    /// Only this caller owns the launch, so cancellation also ends the probe and handshake.
    func withTemporaryServer<Answer>(
        _ body: (CodexAppServerClient) async throws -> Answer
    ) async throws -> Answer {
        let server = CodexAppServerClient(codexHome: codexHome, workspace: workspace)
        server.launchSettings = launchSettings
        defer { server.stop() }
        try await server.launch([], since: server.generation)
        return try await body(server)
    }

    private func launch(_ toolServers: [AIToolServer], since generation: Int) async throws {
        try Task.checkCancellation()
        let settings = launchSettings()
        let executable: URL
        switch settings.command() {
        case .executable(let url):
            executable = url
        case .missing(let path):
            throw ClientError.launchFailed(InstalledAILaunch.missingCommandMessage(path))
        case .automatic:
            guard let found = await ExecutableLocator.locate("codex") else {
                throw ClientError.executableMissing
            }
            executable = found
        }
        self.executable = executable
        let inherited = settings.inherited(for: .codex)
        try checkStillWanted(since: generation)
        // The list is only readable at launch, so the old process cannot be talked into it.
        if isRunning {
            onRelaunch?()
            stop(error: ClientError.processExited(String(localized: "Codex stopped.")))
        }
        guard let secrets = CodexMCPLaunch.environment(servers: toolServers) else {
            throw ClientError.launchFailed(
                String(localized: "Two MCP servers' secrets would share one variable."))
        }
        do {
            try FileManager.default.createDirectory(
                at: workspace, withIntermediateDirectories: true)
            if let codexHome {
                try FileManager.default.createDirectory(
                    at: codexHome, withIntermediateDirectories: true)
                try FileManager.default.setAttributes(
                    [.posixPermissions: 0o700], ofItemAtPath: codexHome.path)
            }
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o700], ofItemAtPath: workspace.path)
        } catch {
            throw ClientError.launchFailed(
                String(localized: "Its private support folder could not be prepared."))
        }

        // Unread, the reader's servers would start inside the chat; so Codex does not start either.
        let foreign = await Self.foreignServerNames(
            executable: executable, workspace: workspace, codexHome: codexHome,
            inherited: inherited)
        try checkStillWanted(since: generation)
        guard let foreign else {
            throw ClientError.launchFailed(
                String(
                    localized: """
                        Tinycast could not read which MCP servers your Codex configuration runs, so it \
                        could not keep them out of the chat. Run \u{201C}codex mcp list\u{201D} in \
                        Terminal to see why.
                        """))
        }
        if let name = CodexMCPLaunch.unaddressableName(foreign) {
            throw ClientError.launchFailed(
                String(
                    localized: """
                        Your Codex MCP server \u{201C}\(name)\u{201D} cannot be kept out of a Tinycast \
                        chat, because a dot or an equals sign in its name cannot be addressed. Rename it \
                        in your Codex configuration.
                        """))
        }
        if let taken = CodexMCPLaunch.takenName(servers: toolServers, foreignNames: foreign) {
            throw ClientError.launchFailed(
                String(
                    localized: """
                        Your Codex configuration has its own MCP server named \u{201C}\(taken)\u{201D}. \
                        Rename it to use this Tinycast server with Codex.
                        """))
        }
        let process = Process()
        let stdin = Pipe()
        let stdout = Pipe()
        let stderr = Pipe()
        process.executableURL = executable
        process.arguments =
            Self.configurationFlags
            + CodexMCPLaunch.arguments(servers: toolServers, disabling: foreign)
            + ["app-server"]
        process.currentDirectoryURL = workspace
        var environment = ExecutableLocator.environment(
            running: executable, adding: secrets, inherited: inherited)
        // Tests can isolate app-server state; production deliberately inherits the user's Codex home.
        if let codexHome { environment["CODEX_HOME"] = codexHome.path }
        process.environment = environment
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = stderr
        stdout.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            Task { @MainActor in self?.consumeOutput(data) }
        }
        stderr.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            Task { @MainActor in self?.consumeStderr(data) }
        }
        let launchID = UUID()
        process.terminationHandler = { [weak self] process in
            let status = process.terminationStatus
            Task { @MainActor in self?.didExit(launchID, status: status) }
        }
        do {
            try process.run()
        } catch {
            stdout.fileHandleForReading.readabilityHandler = nil
            stderr.fileHandleForReading.readabilityHandler = nil
            throw ClientError.launchFailed(error.localizedDescription)
        }
        self.process = process
        processID = launchID
        // A server that dies mid-write must fail the write, not SIGPIPE Tinycast.
        _ = fcntl(stdin.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        input = CodexInputWriter(stdin.fileHandleForWriting)
        self.toolServers = toolServers

        // A failed handshake would otherwise leave `isRunning` true on an uninitialized server.
        do {
            _ = try await request(
                method: "initialize",
                params: [
                    "clientInfo": [
                        "name": "tinycast",
                        "title": "Tinycast",
                        "version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
                            ?? "0"
                    ],
                    "capabilities": ["experimentalApi": false]
                ])
            try send(CodexAppServerProtocol.notification(method: "initialized"))
        } catch {
            stop(error: ClientError.processExited(String(localized: "Codex stopped.")))
            throw error
        }
    }

    func request(
        method: String, params: [String: Any] = [:], timeout: Duration = .seconds(15)
    ) async throws -> [String: JSONValue] {
        try Task.checkCancellation()
        guard isRunning else {
            throw ClientError.processExited(String(localized: "Codex is not running."))
        }
        let id = nextID
        nextID += 1
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let timeoutTask = Task { [weak self] in
                    try? await Task.sleep(for: timeout)
                    guard !Task.isCancelled else { return }
                    self?.timeoutRequest(id)
                }
                pending[id] = PendingRequest(continuation: continuation, timeout: timeoutTask)
                let failed: @MainActor @Sendable (Error) -> Void = { [weak self] error in
                    self?.finishRequest(id, with: .failure(error))
                }
                do {
                    pending[id]?.write = try send(
                        CodexAppServerProtocol.request(id: id, method: method, params: params),
                        ifFailed: failed)
                } catch {
                    failed(error)
                }
            }
        } onCancel: { [weak self] in
            Task { @MainActor in
                self?.finishRequest(id, with: .failure(CancellationError()))
            }
        }
    }

    /// A question still waiting its turn belongs to a turn that is over, so it is never asked.
    func cancelElicitations(threadID: String) {
        for elicitation in elicitations where elicitation.threadID == threadID {
            elicitation.task.cancel()
        }
        elicitations.removeAll { $0.threadID == threadID }
    }

    func stop() {
        generation += 1
        stop(error: ClientError.processExited(String(localized: "Codex stopped.")))
    }

    /// A `stop` that landed while a launch was reading the list outranks the launch.
    private func checkStillWanted(since generation: Int) throws {
        try Task.checkCancellation()
        guard generation == self.generation else {
            throw ClientError.processExited(String(localized: "Codex stopped."))
        }
    }

    /// Closing stdin is the clean exit — the server leaves on EOF — and SIGTERM is the backstop.
    private func stop(error: ClientError) {
        guard let process else { return }
        process.terminationHandler = nil
        cleanup(error: error)
        Task.detached {
            try? await Task.sleep(for: .seconds(1))
            if process.isRunning { process.terminate() }
        }
    }

    @discardableResult
    private func send(
        _ data: Data, ifFailed failed: (@MainActor @Sendable (Error) -> Void)? = nil
    ) throws -> CodexInputWriter.Write {
        guard let input else {
            throw ClientError.processExited(String(localized: "Codex is not running."))
        }
        return input.write(data) { error in
            guard let failed else { return }
            Task { @MainActor in failed(error) }
        }
    }

    private func consumeOutput(_ data: Data) {
        outputBuffer.append(data)
        while let newline = outputBuffer.firstIndex(of: 0x0A) {
            let line = outputBuffer[..<newline]
            outputBuffer.removeSubrange(...newline)
            guard !line.isEmpty else { continue }
            handle(CodexAppServerProtocol.parse(Data(line)))
        }
        // An unterminated multi-megabyte line means whatever is talking is not the app server.
        guard outputBuffer.count > Self.outputLimit else { return }
        let message = String(
            localized: "Codex sent an unterminated oversized response and was disconnected.")
        onExit?(message)
        stop(error: ClientError.processExited(message))
    }

    private static let outputLimit = 8 * 1_048_576

    private func handle(_ message: CodexAppServerProtocol.Message) {
        switch message {
        case .response(let id, let result):
            finishRequest(id, with: .success(result))
        case .failure(let id, let message):
            finishRequest(id, with: .failure(ClientError.requestFailed(message)))
        case .notification(let method, let params):
            onNotification?(method, params)
        case .request(let id, let method, let params):
            guard method == "mcpServer/elicitation/request",
                let elicitation = CodexElicitation(params: params), let onElicitation
            else {
                declineServerRequest(id: id, method: method)
                return
            }
            let task = Task { [weak self] in
                let action: CodexElicitation.Action =
                    await onElicitation(elicitation) ? .accept : .decline
                // `persist` is never answered: only Settings may change a standing decision.
                _ = try? self?.send(
                    CodexAppServerProtocol.response(id: id, result: ["action": action.rawValue]))
            }
            elicitations.append((elicitation.threadID, task))
        case .invalid:
            break
        }
    }

    private func declineServerRequest(id: CodexAppServerProtocol.RequestID, method: String) {
        let result: [String: Any]
        switch method {
        case "item/commandExecution/requestApproval", "item/fileChange/requestApproval":
            result = ["decision": "cancel"]
        case "item/permissions/requestApproval":
            result = [
                "permissions": [
                    "fileSystem": ["entries": []],
                    "network": ["enabled": false]
                ]
            ]
        case "tool/requestUserInput":
            result = ["answers": [:]]
        case "mcpServer/elicitation/request":
            // A form, or a call on a turn that armed nothing: neither is a question Tinycast asks.
            result = ["action": CodexElicitation.Action.decline.rawValue]
        default:
            _ = try? send(
                CodexAppServerProtocol.errorResponse(
                    id: id, message: "Tinycast does not expose Codex tools."))
            return
        }
        _ = try? send(CodexAppServerProtocol.response(id: id, result: result))
    }

    private func consumeStderr(_ data: Data) {
        stderrBuffer.append(data)
        if stderrBuffer.count > 8_192 { stderrBuffer.removeFirst(stderrBuffer.count - 8_192) }
    }

    private func timeoutRequest(_ id: Int) {
        finishRequest(id, with: .failure(ClientError.timedOut))
    }

    private func finishRequest(_ id: Int, with result: Result<[String: JSONValue], Error>) {
        guard let request = pending.removeValue(forKey: id) else { return }
        request.write?.cancel()
        request.timeout.cancel()
        request.continuation.resume(with: result)
    }

    /// A process this client already replaced or stopped has nothing left to tear down.
    private func didExit(_ exited: UUID, status: Int32) {
        guard exited == processID else { return }
        let detail = String(decoding: stderrBuffer, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let message = detail.isEmpty ? String(localized: "Codex exited with status \(status).") : detail
        onExit?(message)
        cleanup(error: ClientError.processExited(message))
    }

    private func cleanup(error: Error) {
        let requests = pending
        pending.removeAll()
        for request in requests.values {
            request.write?.cancel()
            request.timeout.cancel()
            request.continuation.resume(throwing: error)
        }
        for elicitation in elicitations { elicitation.task.cancel() }
        elicitations = []
        toolServers = []
        process?.terminationHandler = nil
        (process?.standardOutput as? Pipe)?.fileHandleForReading.readabilityHandler = nil
        (process?.standardError as? Pipe)?.fileHandleForReading.readabilityHandler = nil
        input?.close()
        process = nil
        processID = nil
        input = nil
        outputBuffer.removeAll(keepingCapacity: false)
        stderrBuffer.removeAll(keepingCapacity: false)
    }
}

/// A server that stops reading must block this queue, never the main actor and its timeouts.
private final class CodexInputWriter: Sendable {
    final class Write: Sendable {
        private let data: Mutex<Data?>

        init(_ data: Data) {
            self.data = Mutex(data)
        }

        func take() -> Data? {
            data.withLock { value in
                defer { value = nil }
                return value
            }
        }

        func cancel() {
            data.withLock { $0 = nil }
        }
    }

    private let handle: FileHandle
    private let queue = DispatchQueue(label: "com.tinycast.codex-input")

    init(_ handle: FileHandle) {
        self.handle = handle
    }

    func write(_ data: Data, failed: @escaping @Sendable (Error) -> Void) -> Write {
        let write = Write(data)
        queue.async { [handle] in
            guard let data = write.take() else { return }
            do {
                try handle.write(contentsOf: data)
            } catch {
                failed(error)
            }
        }
        return write
    }

    func close() {
        queue.async { [handle] in try? handle.close() }
    }
}
