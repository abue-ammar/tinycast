import Foundation
import ProcessIO
import os

/// Generous: one defaults delta after a backup import carries every library at once.
let roleMaximumFrameBytes = 32 << 20

/// Typed messages both ways between two Tinycast processes, delivered on the main actor in order.
@MainActor
final class ProcessLink<Outgoing: Encodable & Sendable, Incoming: Decodable & Sendable> {
    var onReceive: ((Incoming, _ payloadBytes: Int) -> Void)?
    var onClose: ((Error?) -> Void)?
    private(set) var isOpen = true

    private let reading: FileHandle
    private let maximumFrameBytes: Int
    private let channel: DispatchIO
    /// Held so Foundation reaps the child; nil on the child's own side.
    private let child: Process?
    private let reader = DispatchQueue(label: "com.tinycast.process-link.read")
    private let writer = DispatchQueue(label: "com.tinycast.process-link.write")
    private var receiver: Task<Void, Never>?
    private let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.abueammar.tinycast", category: "ProcessLink")

    private init(reading: FileHandle, writing: FileHandle, child: Process?, maximumFrameBytes: Int) {
        self.reading = reading
        self.child = child
        self.maximumFrameBytes = maximumFrameBytes
        channel = DispatchIO(
            type: .stream, fileDescriptor: writing.fileDescriptor, queue: writer
        ) { @Sendable _ in
            try? writing.close()
        }
    }

    isolated deinit {
        receiver?.cancel()
        channel.close(flags: .stop)
    }

    var childProcessIdentifier: pid_t? { child?.processIdentifier }
    var isChildRunning: Bool { child?.isRunning == true }

    /// The child ends itself when the link closes. Without `standardError` it inherits this one's.
    static func spawn(
        _ executable: URL, arguments: [String], maximumFrameBytes: Int = roleMaximumFrameBytes,
        standardError: Pipe? = nil, onExit: (@MainActor @Sendable () -> Void)? = nil
    ) throws -> ProcessLink {
        let process = Process()
        let input = Pipe()
        let output = Pipe()
        process.executableURL = executable
        process.arguments = arguments
        process.standardInput = input
        process.standardOutput = output
        if let standardError { process.standardError = standardError }
        // Process already closes these in its children; this covers any spawn that bypasses it.
        for pipe in [input, output] + [standardError].compactMap(\.self) {
            try closeOnExec(pipe.fileHandleForReading)
            try closeOnExec(pipe.fileHandleForWriting)
        }
        guard fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1) == 0 else {
            throw POSIXError(.EIO)
        }
        process.terminationHandler = { _ in
            if let onExit { Task { @MainActor in onExit() } }
        }
        try process.run()
        try? input.fileHandleForReading.close()
        try? output.fileHandleForWriting.close()
        try? standardError?.fileHandleForWriting.close()
        return ProcessLink(
            reading: output.fileHandleForReading, writing: input.fileHandleForWriting, child: process,
            maximumFrameBytes: maximumFrameBytes)
    }

    private static func closeOnExec(_ handle: FileHandle) throws {
        guard fcntl(handle.fileDescriptor, F_SETFD, FD_CLOEXEC) == 0 else { throw POSIXError(.EIO) }
    }

    /// The child's half; stdio then goes to /dev/null, so no print or tool can touch a frame.
    static func standardIO(maximumFrameBytes: Int = roleMaximumFrameBytes) -> ProcessLink? {
        var status = stat()
        guard fstat(STDIN_FILENO, &status) == 0, status.st_mode & S_IFMT == S_IFIFO else { return nil }
        let reading = fcntl(STDIN_FILENO, F_DUPFD_CLOEXEC, 0)
        guard reading >= 0 else { return nil }
        let readHandle = FileHandle(fileDescriptor: reading, closeOnDealloc: true)
        let writing = fcntl(STDOUT_FILENO, F_DUPFD_CLOEXEC, 0)
        guard writing >= 0 else { return nil }
        let writeHandle = FileHandle(fileDescriptor: writing, closeOnDealloc: true)
        let null = open("/dev/null", O_RDWR | O_CLOEXEC)
        guard null >= 0 else { return nil }
        defer { close(null) }
        guard fcntl(writing, F_SETNOSIGPIPE, 1) == 0,
            dup2(null, STDIN_FILENO) >= 0, dup2(null, STDOUT_FILENO) >= 0
        else { return nil }
        return ProcessLink(
            reading: readHandle, writing: writeHandle, child: nil, maximumFrameBytes: maximumFrameBytes)
    }

    /// SIGKILL, for a child that outlived its stop; nothing once it has exited.
    func terminate() {
        guard let child, child.isRunning else { return }
        kill(child.processIdentifier, SIGKILL)
    }

    func start() {
        guard isOpen, receiver == nil else { return }
        let reading = reading
        let maximumFrameBytes = maximumFrameBytes
        let (frames, continuation) = AsyncThrowingStream.makeStream(of: (Incoming, Int).self)
        reader.async {
            do {
                while let frame = try autoreleasepool(invoking: {
                    try PipeFraming.readFrame(Incoming.self, from: reading, maximum: maximumFrameBytes)
                }) {
                    if case .terminated = continuation.yield(frame) { return }
                }
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        receiver = Task { [weak self] in
            do {
                for try await (message, bytes) in frames { self?.onReceive?(message, bytes) }
                self?.finish(nil)
            } catch {
                self?.finish(error)
            }
        }
    }

    func send(_ message: Outgoing) {
        guard isOpen else { return }
        let channel = channel
        let writer = writer
        let maximumFrameBytes = maximumFrameBytes
        writer.async { [weak self] in
            do {
                let frame = try PipeFraming.encode(message, maximum: maximumFrameBytes)
                var length = frame.length
                var data = withUnsafeBytes(of: &length) { DispatchData(bytes: $0) }
                data.append(frame.payload.withUnsafeBytes { DispatchData(bytes: $0) })
                channel.write(offset: 0, data: data, queue: writer) { @Sendable [weak self] _, _, code in
                    guard code != 0 else { return }
                    let error = POSIXError(.init(rawValue: code) ?? .EIO)
                    Task { @MainActor [weak self] in self?.finish(error) }
                }
            } catch {
                channel.close(flags: .stop)
                Task { @MainActor [weak self] in self?.finish(error) }
            }
        }
    }

    private func finish(_ error: Error?) {
        guard isOpen else { return }
        isOpen = false
        receiver?.cancel()
        channel.close(flags: .stop)
        if let error { logger.error("Process link closed: \(error.localizedDescription, privacy: .public)") }
        onClose?(error)
    }
}
