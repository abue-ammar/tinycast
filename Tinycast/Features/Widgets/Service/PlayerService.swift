import AppKit

enum PlayerService {
    enum Player: String, Sendable, CaseIterable {
        case music = "com.apple.Music"
        case spotify = "com.spotify.client"

        var name: String { self == .music ? "Music" : "Spotify" }
    }

    struct Target: Equatable, Sendable {
        let player: Player
        let pid: pid_t

        static func running(_ player: Player) -> Self? {
            guard
                let app = NSRunningApplication.runningApplications(withBundleIdentifier: player.rawValue)
                    .first(where: { !$0.isTerminated && $0.isFinishedLaunching })
            else { return nil }
            return Self(player: player, pid: app.processIdentifier)
        }
    }

    struct Track: Sendable, Equatable {
        let target: Target
        let title: String
        let artist: String
        let playing: Bool
        let position: Double
        let duration: Double
        let observed: Date

        func elapsed(at now: Date) -> Double {
            min(duration, max(0, position + (playing ? now.timeIntervalSince(observed) : 0)))
        }
    }

    enum State: Sendable, Equatable {
        case idle
        case connect(Target)
        case denied(Target)
        case unavailable(Target)
        case track(Track)

        var target: Target? {
            switch self {
            case .idle: nil
            case .connect(let target), .denied(let target), .unavailable(let target): target
            case .track(let track): track.target
            }
        }
    }

    enum Command: String, Sendable {
        case toggle = "PlPs"
        case previous = "Prev"
        case next = "Next"
    }

    @concurrent
    static func read() async -> State {
        var fallback = State.idle
        for player in Player.allCases {
            guard !Task.isCancelled, let target = Target.running(player) else { continue }
            let state = snapshot(target)
            if case .track(let track) = state {
                if track.playing { return state }
                fallback = state
            } else if fallback == .idle {
                fallback = state
            }
        }
        return fallback
    }

    @concurrent
    static func connect(_ target: Target) async {
        guard Target.running(target.player) == target, !Task.isCancelled else { return }
        let app = NSAppleEventDescriptor(processIdentifier: target.pid)
        _ = AEDeterminePermissionToAutomateTarget(app.aeDesc, typeWildCard, typeWildCard, true)
    }

    @concurrent
    static func send(_ command: Command, for track: Track) async throws {
        guard Target.running(track.target.player) == track.target, !Task.isCancelled,
            case .track(let current) = snapshot(track.target),
            current.title == track.title, current.artist == track.artist, current.playing == track.playing
        else { return }
        try Task.checkCancellation()
        let suite = track.target.player == .music ? "hook" : "Spfy"
        _ = try event(track.target, suite: suite, id: command.rawValue)
    }

    private static func snapshot(_ target: Target) -> State {
        let app = NSAppleEventDescriptor(processIdentifier: target.pid)
        switch AEDeterminePermissionToAutomateTarget(app.aeDesc, typeWildCard, typeWildCard, false) {
        case OSStatus(errAEEventWouldRequireUserConsent): return .connect(target)
        case OSStatus(errAEEventNotPermitted): return .denied(target)
        case noErr: break
        default: return .unavailable(target)
        }
        do {
            let state = try property("pPlS", of: target)?.enumCodeValue
            guard state == code("kPSP") || state == code("kPSp") else { return .idle }
            guard let title = try property("pnam", of: target, track: true)?.stringValue else {
                return .unavailable(target)
            }
            let artist = try? property("pArt", of: target, track: true)?.stringValue
            let duration = try? property("pDur", of: target, track: true)?.doubleValue
            let position = try? property("pPos", of: target)?.doubleValue
            return .track(
                Track(
                    target: target, title: title, artist: artist ?? target.player.name,
                    playing: state == code("kPSP"), position: position ?? 0,
                    duration: (duration ?? 0) / (target.player == .spotify ? 1000 : 1), observed: Date()))
        } catch {
            switch (error as NSError).code {
            case Int(errAEEventWouldRequireUserConsent): return .connect(target)
            case Int(errAEEventNotPermitted): return .denied(target)
            default: return .unavailable(target)
            }
        }
    }

    private static func code(_ value: String) -> OSType {
        value.utf8.reduce(0) { $0 << 8 | OSType($1) }
    }

    private static func property(
        _ key: String, of target: Target, track: Bool = false
    ) throws -> NSAppleEventDescriptor? {
        func specifier(_ name: String, container: NSAppleEventDescriptor) throws -> NSAppleEventDescriptor {
            let spec = NSAppleEventDescriptor.record()
            spec.setDescriptor(.init(typeCode: typeProperty), forKeyword: UInt32(keyAEDesiredClass))
            spec.setDescriptor(.init(enumCode: UInt32(formPropertyID)), forKeyword: UInt32(keyAEKeyForm))
            spec.setDescriptor(.init(typeCode: code(name)), forKeyword: UInt32(keyAEKeyData))
            spec.setDescriptor(container, forKeyword: UInt32(keyAEContainer))
            guard let object = spec.coerce(toDescriptorType: typeObjectSpecifier) else {
                throw CocoaError(.coderInvalidValue)
            }
            return object
        }
        let parent = track ? try specifier("pTrk", container: .null()) : .null()
        return try event(target, suite: "core", id: "getd", object: specifier(key, container: parent))
    }

    private static func event(
        _ target: Target, suite: String, id: String, object: NSAppleEventDescriptor? = nil
    ) throws -> NSAppleEventDescriptor? {
        // PID addressing cannot launch a player that exited between discovery and dispatch.
        try Task.checkCancellation()
        let event = NSAppleEventDescriptor(
            eventClass: code(suite), eventID: code(id),
            targetDescriptor: .init(processIdentifier: target.pid),
            returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        if let object { event.setParam(object, forKeyword: keyDirectObject) }
        let reply = try event.sendEvent(
            options: [.waitForReply, .neverInteract, .init(rawValue: UInt(kAEDoNotPromptForUserConsent))],
            timeout: 1)
        if let error = reply.paramDescriptor(forKeyword: keyErrorNumber)?.int32Value, error != 0 {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(error))
        }
        return reply.paramDescriptor(forKeyword: keyDirectObject)
    }
}
