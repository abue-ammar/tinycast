import Carbon.HIToolbox
import CoreGraphics
import Foundation
import Synchronization
import Testing

@testable import Tinycast

extension PaletteSuite {
    @Suite("Command Escape Tap", .timeLimit(.minutes(1)))
    @MainActor
    struct CommandEscapeTapTests {
        struct Keystroke: CustomTestStringConvertible, Sendable {
            let testDescription: String
            let keyCode: Int
            let flags: CGEventFlags
        }

        private let fixture = TapFixture()
        private let chords = Chords()

        private func makeTap() -> CommandEscapeTap {
            let chords = chords
            return CommandEscapeTap(installer: fixture.installer) { chords.record() }
        }

        private func closeWorker(of tap: CommandEscapeTap, _ installation: TapInstallation) async {
            tap.disable()
            await fixture.waitForExit(of: installation.thread)
        }

        /// Main-actor jobs run in order, so an action queued before this call has run when it returns.
        private static func mainActorTurn() async {
            await Task {}.value
        }

        // MARK: One session

        @Test func enablingInstallsOneWorkerHoweverOftenItIsCalled() async {
            let tap = makeTap()
            tap.enable()
            let installation = await fixture.installation(0)
            tap.enable()
            #expect(fixture.attempts == 1)
            #expect(fixture.requests == [.hidKeyDown], "the tap keeps the required HID signature")
            #expect(!fixture.touchedMainThread, "installation stays off main")
            await closeWorker(of: tap, installation)
        }

        @Test(arguments: [
            Keystroke(testDescription: "ordinary typing", keyCode: kVK_ANSI_A, flags: []),
            Keystroke(
                testDescription: "⌥⌘esc, Force Quit", keyCode: kVK_Escape,
                flags: [.maskCommand, .maskAlternate])
        ])
        func everyOtherKeystrokePassesThrough(_ keystroke: Keystroke) async {
            let tap = makeTap()
            tap.enable()
            let installation = await fixture.installation(0)
            #expect(await installation.deliver(keyCode: keystroke.keyCode, flags: keystroke.flags) == false)
            await Self.mainActorTurn()
            #expect(chords.count == 0)
            await closeWorker(of: tap, installation)
        }

        @Test func theWorkerSwallowsTheChordAndTheActionArrivesOnMain() async {
            let tap = makeTap()
            tap.enable()
            let installation = await fixture.installation(0)
            #expect(await installation.deliver() == true)
            await Self.mainActorTurn()
            #expect(chords.count == 1)
            await closeWorker(of: tap, installation)
        }

        /// Run on main itself, so a callback that waited for main would never return.
        @Test func theCallbackQueuesTheActionInsteadOfWaitingForMain() async {
            let tap = makeTap()
            tap.enable()
            let installation = await fixture.installation(0)
            #expect(installation.claims() == true)
            #expect(chords.count == 0)
            await Self.mainActorTurn()
            #expect(chords.count == 1)
            await closeWorker(of: tap, installation)
        }

        @Test(arguments: [CGEventType.tapDisabledByTimeout, .tapDisabledByUserInput])
        func aTapTheSystemDisabledReenablesItself(_ notification: CGEventType) async {
            let tap = makeTap()
            tap.enable()
            let installation = await fixture.installation(0)
            #expect(await installation.deliver(notification) == false, "the notification passes through")
            #expect(fixture.enables(of: installation) == 1)
            #expect(!fixture.touchedMainThread, "recovery stays off main")
            await closeWorker(of: tap, installation)
        }

        // MARK: Closing

        @Test func aQueuedChordCannotReachAReopenedSession() async {
            let tap = makeTap()
            tap.enable()
            let first = await fixture.installation(0)
            #expect(first.claims() == true)
            tap.disable()
            tap.enable()
            let second = await fixture.installation(1)
            await Self.mainActorTurn()
            #expect(chords.count == 0)

            await fixture.waitForExit(of: first.thread)
            #expect(first.isClosed, "the previous session tears down")
            #expect(await second.deliver() == true, "the new session accepts its own chord")
            await Self.mainActorTurn()
            #expect(chords.count == 1)
            await closeWorker(of: tap, second)
        }

        @Test func lateNotificationsCannotResurrectAClosedSession() async throws {
            let tap = makeTap()
            tap.enable()
            let installation = await fixture.installation(0)
            let enables = fixture.enables(of: installation)
            let gate = Gate()
            async let claimed = installation.onWorker {
                gate.hold()
                _ = installation.claims(.tapDisabledByTimeout)
                _ = installation.claims(.tapDisabledByUserInput)
                return installation.claims()
            }
            await gate.waitUntilHeld()
            tap.disable()
            try gate.release()

            #expect(await claimed == false, "a closing session stops swallowing chords")
            #expect(fixture.enables(of: installation) == enables)
            await fixture.waitForExit(of: installation.thread)
            #expect(installation.isClosed, "the stopped run loop exits")
            await Self.mainActorTurn()
            #expect(chords.count == 0)
        }

        @Test func closingDuringInstallationCleansUpThePort() async throws {
            let gate = Gate()
            fixture.holdNextInstallation(at: gate)
            let tap = makeTap()
            tap.enable()
            await gate.waitUntilHeld()
            tap.disable()
            try gate.release()

            let installation = await fixture.installation(0)
            await fixture.waitForExit(of: installation.thread)
            #expect(installation.isClosed)
        }

        @Test func aRefusedTapRetriesOnTheNextEnable() async {
            fixture.refuseNextInstallation()
            let tap = makeTap()
            tap.enable()
            await fixture.waitForExit(of: await fixture.attempt(0))
            tap.enable()
            let installation = await fixture.installation(0)
            #expect(fixture.attempts == 2)

            #expect(await installation.deliver() == true, "the retried installation handles the chord")
            await Self.mainActorTurn()
            #expect(chords.count == 1)
            tap.disable()
            await fixture.waitForExit(of: installation.thread)
            #expect(installation.isClosed)
        }

        @Test func theWorkerDoesNotRetainItsOwner() async {
            var owner: CommandEscapeTap? = makeTap()
            weak let released = owner
            owner?.enable()
            let installation = await fixture.installation(0)
            _ = await installation.deliver(keyCode: kVK_ANSI_A, flags: [])
            owner = nil
            #expect(released == nil)
            await fixture.waitForExit(of: installation.thread)
            #expect(installation.isClosed, "the owner's deinit stops the worker")
        }

        /// The first session is held mid-install, so at least one worker creates a port it must close.
        @Test func rapidShowAndHideLeavesNoValidPorts() async throws {
            let gate = Gate()
            fixture.holdNextInstallation(at: gate)
            let tap = makeTap()
            tap.enable()
            await gate.waitUntilHeld()
            tap.disable()
            for _ in 1..<100 {
                tap.enable()
                tap.disable()
            }
            try gate.release()

            let installations = await fixture.finishedInstallations()
            #expect(!installations.isEmpty)
            #expect(installations.allSatisfy { $0.isClosed })
            #expect(fixture.requests.allSatisfy { $0 == .hidKeyDown })
            #expect(!fixture.touchedMainThread, "installation and teardown stay off main")
            await Self.mainActorTurn()
            #expect(chords.count == 0)
        }
    }
}

@MainActor
private final class Chords {
    private(set) var count = 0

    func record() {
        count += 1
    }
}

private final class TapFixture: Sendable {
    struct Request: Equatable, Sendable {
        let location: CGEventTapLocation
        let placement: CGEventTapPlacement
        let options: CGEventTapOptions
        let mask: CGEventMask

        static let hidKeyDown = Request(
            location: .cghidEventTap, placement: .headInsertEventTap, options: .defaultTap,
            mask: 1 << CGEventType.keyDown.rawValue)
    }

    private struct State {
        var attempts: [Thread] = []
        var installations: [TapInstallation] = []
        var requests: [Request] = []
        var enables: [ObjectIdentifier: Int] = [:]
        var refusesNext = false
        var gate: Gate?
        var touchedMainThread = false
        var exited: Set<ObjectIdentifier> = []
        var waiters: [Waiter] = []
    }

    private struct Waiter: Sendable {
        let isMet: @Sendable (State) -> Bool
        let continuation: CheckedContinuation<Void, Never>
    }

    /// Its destructor runs once a worker's thread has returned, defers and all.
    private static let exitKey: pthread_key_t = {
        var key = pthread_key_t()
        pthread_key_create(&key) { Unmanaged<ExitSignal>.fromOpaque($0).takeRetainedValue().fire() }
        return key
    }()

    private let state = Mutex(State())

    var installer: CommandEscapeTap.Installer {
        CommandEscapeTap.Installer(
            create: { [self] location, placement, options, mask, callback, userInfo in
                create(
                    Request(location: location, placement: placement, options: options, mask: mask),
                    callback: callback, userInfo: userInfo)
            },
            enable: { [self] port, enable in note(enable, of: port) })
    }

    var attempts: Int { state.withLock { $0.attempts.count } }
    var installations: [TapInstallation] { state.withLock { $0.installations } }
    var requests: [Request] { state.withLock { $0.requests } }
    var touchedMainThread: Bool { state.withLock { $0.touchedMainThread } }

    func enables(of installation: TapInstallation) -> Int {
        state.withLock { $0.enables[ObjectIdentifier(installation.port)] ?? 0 }
    }

    func refuseNextInstallation() {
        update { $0.refusesNext = true }
    }

    func holdNextInstallation(at gate: Gate) {
        update { $0.gate = gate }
    }

    func attempt(_ index: Int) async -> Thread {
        await wait { $0.attempts.count > index }
        return state.withLock { $0.attempts[index] }
    }

    func installation(_ index: Int) async -> TapInstallation {
        await wait { $0.installations.count > index }
        return state.withLock { $0.installations[index] }
    }

    func waitForExit(of thread: Thread) async {
        let id = ObjectIdentifier(thread)
        await wait { $0.exited.contains(id) }
    }

    /// Waits for every worker that reached `create`; a worker still on its way is left out.
    func finishedInstallations() async -> [TapInstallation] {
        await wait { state in state.attempts.allSatisfy { state.exited.contains(ObjectIdentifier($0)) } }
        return state.withLock { state in
            state.installations.filter { state.exited.contains(ObjectIdentifier($0.thread)) }
        }
    }

    private func create(
        _ request: Request, callback: CGEventTapCallBack, userInfo: UnsafeMutableRawPointer?
    ) -> CFMachPort? {
        let thread = Thread.current
        let id = ObjectIdentifier(thread)
        let signal = ExitSignal { [self] in update { _ = $0.exited.insert(id) } }
        pthread_setspecific(Self.exitKey, Unmanaged.passRetained(signal).toOpaque())
        let (refused, gate) = update { state in
            state.attempts.append(thread)
            state.requests.append(request)
            state.touchedMainThread = state.touchedMainThread || Thread.isMainThread
            defer {
                state.refusesNext = false
                state.gate = nil
            }
            return (state.refusesNext, state.gate)
        }
        guard !refused else { return nil }
        var context = CFMachPortContext()
        guard let port = CFMachPortCreate(kCFAllocatorDefault, { _, _, _, _ in }, &context, nil),
            let runLoop = CFRunLoopGetCurrent()
        else { return nil }
        let installation = TapInstallation(
            port: port, runLoop: runLoop, thread: thread, callback: callback, userInfo: userInfo)
        update { $0.installations.append(installation) }
        gate?.hold()
        return port
    }

    private func note(_ enable: Bool, of port: CFMachPort) {
        let id = ObjectIdentifier(port)
        update { state in
            state.touchedMainThread = state.touchedMainThread || Thread.isMainThread
            if enable { state.enables[id, default: 0] += 1 }
        }
    }

    private func wait(until isMet: @escaping @Sendable (State) -> Bool) async {
        await withCheckedContinuation { continuation in
            let met = state.withLock { state in
                guard !isMet(state) else { return true }
                state.waiters.append(Waiter(isMet: isMet, continuation: continuation))
                return false
            }
            if met { continuation.resume() }
        }
    }

    @discardableResult
    private func update<Result: Sendable>(_ change: (inout State) -> Result) -> Result {
        let (result, met) = state.withLock { state in
            let result = change(&state)
            let current = state
            let met = state.waiters.filter { $0.isMet(current) }
            state.waiters.removeAll { $0.isMet(current) }
            return (result, met)
        }
        for waiter in met { waiter.continuation.resume() }
        return result
    }
}

// Core Foundation takes run-loop blocks from any thread; the callback runs where it is called.
private struct TapInstallation: @unchecked Sendable {
    let port: CFMachPort
    let runLoop: CFRunLoop
    let thread: Thread
    let callback: CGEventTapCallBack
    let userInfo: UnsafeMutableRawPointer?

    var isClosed: Bool { !CFMachPortIsValid(port) }

    /// Hands the callback an unposted event; true when the tap swallows it, nil if none was made.
    func claims(
        _ type: CGEventType = .keyDown, keyCode: Int = kVK_Escape, flags: CGEventFlags = .maskCommand
    ) -> Bool? {
        guard let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(keyCode), keyDown: true)
        else { return nil }
        event.flags = flags
        let proxy = OpaquePointer(Unmanaged.passUnretained(port).toOpaque())
        return callback(proxy, type, event, userInfo) == nil
    }

    func deliver(
        _ type: CGEventType = .keyDown, keyCode: Int = kVK_Escape, flags: CGEventFlags = .maskCommand
    ) async -> Bool? {
        await onWorker { claims(type, keyCode: keyCode, flags: flags) }
    }

    func onWorker<Result: Sendable>(_ body: @escaping @Sendable () -> Result) async -> Result {
        await withCheckedContinuation { continuation in
            CFRunLoopPerformBlock(runLoop, CFRunLoopMode.defaultMode.rawValue) {
                continuation.resume(returning: body())
            }
            CFRunLoopWakeUp(runLoop)
        }
    }
}

private final class ExitSignal: Sendable {
    let fire: @Sendable () -> Void

    init(_ fire: @escaping @Sendable () -> Void) {
        self.fire = fire
    }
}

private final class Gate: Sendable {
    private let reader: FileHandle
    private let writer: FileHandle
    private let holds: AsyncStream<Void>
    private let holding: AsyncStream<Void>.Continuation

    init() {
        let pipe = Pipe()
        reader = pipe.fileHandleForReading
        writer = pipe.fileHandleForWriting
        (holds, holding) = AsyncStream.makeStream(of: Void.self)
    }

    func hold() {
        holding.yield()
        _ = try? reader.read(upToCount: 1)
    }

    func waitUntilHeld() async {
        for await _ in holds { return }
    }

    func release() throws {
        try writer.write(contentsOf: Data([0]))
    }
}
