import Foundation
import Testing

@testable import Tinycast

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ExtensionSessionTests {
    private let scratch: ScratchDirectory

    init() throws {
        scratch = try ScratchDirectory("extension-session")
    }

    // MARK: Against a stub

    @Test func aFailedSpawnEndsTheSessionOnce() {
        let session = session(running: URL(filePath: "/nonexistent/extension"), command: "greet")
        var goneCount = 0
        session.onGone = { goneCount += 1 }
        #expect(throws: (any Error).self) { try session.launch() }
        #expect(session.state == .gone)
        #expect(goneCount == 1)
    }

    @Test func aRenderOlderThanTheLastOneIsDropped() async throws {
        let (calls, call) = AsyncStream.makeStream(of: ExtensionWire.HostCall.self)
        let session = try await stub("stale") { call.yield($0) }
        try session.launch()
        var iterator = calls.makeAsyncIterator()
        let request = await iterator.next()
        #expect(request == .readClipboard)
        #expect(session.revision == 2)
        #expect(session.ui == .detail(ExtensionUI.Detail(markdown: "two")))
    }

    @Test func aRequestAfterStopIsAnsweredAndTheProcessExitsOnItsOwn() async throws {
        var calls: [ExtensionWire.HostCall] = []
        // Outlasts the suite's time limit, so a kill can't pass for the process's own exit.
        let session = try await stub("late", stopTimeout: .seconds(600)) { calls.append($0) }
        try session.launch()
        await renders(1, in: session)
        session.stop(.closed)
        await ends(session)
        #expect(session.state == .gone)
        #expect(calls == [.copy(text: "after stop")])
    }

    @Test func aProcessThatIgnoresStopIsKilled() async throws {
        let session = try await stub("stubborn", stopTimeout: .milliseconds(300))
        try session.launch()
        await renders(1, in: session)
        session.stop(.closed)
        await ends(session)
        #expect(session.state == .gone)
    }

    @Test func aShownSessionNeverIdles() async throws {
        let session = try await stub("idle", idleDelay: .milliseconds(200))
        session.isShown = true
        try session.launch()
        await renders(1, in: session)
        try await Task.sleep(for: .milliseconds(600))
        #expect(session.state == .running)
    }

    @Test func aSessionNoLongerShownStopsAfterTheIdleDelay() async throws {
        let session = try await stub("idle", idleDelay: .milliseconds(200))
        session.isShown = true
        try session.launch()
        await renders(1, in: session)
        session.isShown = false
        await ends(session)
        #expect(session.state == .gone)
    }

    // MARK: Against the packed hello

    @Test(.enabled(if: HelloBundle.isAvailable, HelloBundle.requirement))
    func aViewCommandRendersAgainAfterAnEventAndEndsOnStop() async throws {
        let session = session(running: try HelloBundle.executable(), command: "greet")
        try session.launch()
        await renders(1, in: session)
        #expect(try text(of: session.ui).contains("Waves: 0"))
        session.send(.action("wave"))
        await renders(2, in: session)
        #expect(try text(of: session.ui).contains("Waves: 1"))
        session.stop(.closed)
        await ends(session)
        #expect(session.state == .gone)
    }

    @Test(.enabled(if: HelloBundle.isAvailable, HelloBundle.requirement))
    func aNoViewCommandFinishesOnceAndExits() async throws {
        var calls: [ExtensionWire.HostCall] = []
        var huds: [String?] = []
        let session = session(running: try HelloBundle.executable(), command: "copy-greeting") {
            calls.append($0)
        }
        session.onFinish = { huds.append($0) }
        try session.launch()
        await ends(session)
        #expect(session.state == .gone)
        #expect(calls == [.copy(text: "Hello from Tinycast!")])
        #expect(huds == ["Copied"])
    }

    // MARK: Helpers

    private func session(
        running executable: URL, command: String, idleDelay: Duration = .seconds(30),
        stopTimeout: Duration = .seconds(5), record: @escaping (ExtensionWire.HostCall) -> Void = { _ in }
    ) -> ExtensionSession {
        let start = ExtensionWire.Start(
            api: .current, command: command, reason: .user, preferences: [:], dataFolder: scratch.url,
            locale: "en-US", appearance: .dark)
        return ExtensionSession(
            extensionID: "hello", executable: executable, start: start, idleDelay: idleDelay,
            stopTimeout: stopTimeout,
            perform: { call in
                record(call)
                return .success(nil)
            })
    }

    /// A session runs its executable with no arguments, so a launcher names the stub to `node`.
    private func stub(
        _ mode: String, idleDelay: Duration = .seconds(30), stopTimeout: Duration = .seconds(5),
        record: @escaping (ExtensionWire.HostCall) -> Void = { _ in }
    ) async throws -> ExtensionSession {
        let stub = try await NodeScript(
            "Extensions/extension-session-stub.js", in: scratch, named: "extension-session-stub")
        let launcher = scratch.url.appending(path: "extension")
        try Data("#!/bin/sh\nexec '\(stub.node.path)' '\(stub.executable.path)'\n".utf8).write(to: launcher)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: launcher.path)
        return session(
            running: launcher, command: mode, idleDelay: idleDelay, stopTimeout: stopTimeout, record: record)
    }

    private func renders(_ revision: Int, in session: ExtensionSession) async {
        for await current in Observations({ session.revision }) where current >= revision { break }
    }

    private func ends(_ session: ExtensionSession) async {
        for await state in Observations({ session.state }) where state == .gone { break }
    }

    private func text(of ui: ExtensionUI?) throws -> String {
        String(decoding: try JSONEncoder().encode(try #require(ui)), as: UTF8.self)
    }
}
