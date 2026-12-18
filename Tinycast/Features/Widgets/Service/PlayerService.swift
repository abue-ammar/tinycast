import AppKit
import ImageIO

enum PlayerService {
    struct Player: Sendable, Hashable {
        let bundleID: String
        let name: String

        static let music = Self(bundleID: "com.apple.Music", name: "Music")
        static let spotify = Self(bundleID: "com.spotify.client", name: "Spotify")
    }

    struct Target: Hashable, Sendable {
        let player: Player
        let pid: pid_t

        static func running(_ player: Player) -> Self? {
            guard
                let app = NSRunningApplication.runningApplications(withBundleIdentifier: player.bundleID)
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
        var source = Source.automation
        var commands: Set<Command> = [.previous, .toggle, .next]
        var rate = 1.0
        var artworkID: String?
        var previewProgress: Double?

        enum Source: Hashable, Sendable {
            case system(String?)
            case automation
            case preview
        }

        struct Recording: Hashable, Sendable {
            let target: Target
            let title: String
            let artist: String
            let source: Source
        }

        var recording: Recording {
            Recording(target: target, title: title, artist: artist, source: source)
        }

        func matches(_ other: Self) -> Bool {
            recording == other.recording && playing == other.playing
        }

        func elapsed(at now: Date) -> Double {
            let delta = playing ? now.timeIntervalSince(observed) * rate : 0
            return min(duration, max(0, position + delta))
        }
    }

    enum State: Sendable, Equatable {
        case loading
        case idle
        case connect(Target)
        case denied(Target)
        case unavailable(Target)
        case track(Track)

        var track: Track? {
            if case .track(let track) = self { return track }
            return nil
        }

        var target: Target? {
            switch self {
            case .loading, .idle: nil
            case .connect(let target), .denied(let target), .unavailable(let target): target
            case .track(let track): track.target
            }
        }
    }

    struct Snapshot: Sendable {
        private(set) var state = State.loading
        private(set) var artwork: CGImage?
        private var artworkID: String?

        mutating func suspend(keepingArtwork: Bool) {
            if !keepingArtwork || artwork == nil { self = Self() }
        }

        func updating(
            to state: State, loadArtwork: (Track) async -> CGImage? = PlayerService.artwork
        ) async -> Self {
            guard let track = state.track else { return Self(state: state) }
            let sameItem = self.state.track?.recording == track.recording
            var next = sameItem ? self : Self()
            next.state = state
            if sameItem, artworkID == track.artworkID || (artwork != nil && track.artworkID == nil) {
                return next
            }
            // Keep the previous cover until this recording's replacement is available.
            if let image = await loadArtwork(track) {
                next.artwork = image
                next.artworkID = track.artworkID
            } else if next.artwork == nil {
                // Remember a miss only after a second poll with the same artwork identifier.
                let retried = sameItem && self.state.track?.artworkID == track.artworkID
                next.artworkID = retried ? track.artworkID : nil
            }
            return next
        }
    }

    enum Command: String, Sendable {
        case toggle = "PlPs"
        case previous = "Prev"
        case next = "Next"
    }

    @concurrent
    static func read() async -> State {
        if let track = await SystemMediaSession.current() { return .track(track) }
        var fallback = State.idle
        for player in [Player.music, .spotify] {
            guard !Task.isCancelled, let target = Target.running(player) else { continue }
            var state = snapshot(target)
            if player == .music, state.track == nil, let preview = MusicPreview.read(target) {
                state = .track(preview)
            }
            if state.track?.playing == true { return state }
            if fallback == .idle || state.track != nil { fallback = state }
        }
        return fallback
    }

    // A media key can return before the player publishes the new playback state.
    static func refresh(after previous: Track?, read: () async -> State = read) async -> State {
        var value = await read()
        guard let previous else { return value }
        for delay in [80, 180, 350] {
            if let current = value.track, !current.matches(previous) { break }
            try? await Task.sleep(for: .milliseconds(delay))
            guard !Task.isCancelled else { break }
            value = await read()
        }
        return value
    }

    @concurrent
    static func connect(_ target: Target) async {
        guard Target.running(target.player) == target, !Task.isCancelled else { return }
        let app = NSAppleEventDescriptor(processIdentifier: target.pid)
        _ = AEDeterminePermissionToAutomateTarget(app.aeDesc, typeWildCard, typeWildCard, true)
    }

    @concurrent
    static func send(_ command: Command, for track: Track) async throws {
        guard track.commands.contains(command) else { return }
        try Task.checkCancellation()
        switch track.source {
        case .system:
            guard let current = await SystemMediaSession.current(), current.matches(track),
                current.commands.contains(command)
            else { return }
            try Task.checkCancellation()
            let action: SystemAction.ID =
                switch command {
                case .toggle: .playPause
                case .previous: .previousTrack
                case .next: .nextTrack
                }
            _ = try await SystemActionRunner.run(action, previousApp: nil)
        case .preview:
            try MusicPreview.send(command, for: track)
        case .automation:
            guard Target.running(track.target.player) == track.target,
                let current = snapshot(track.target).track, current.matches(track)
            else { return }
            let suite = track.target.player == .music ? "hook" : "Spfy"
            _ = try event(track.target, suite: suite, id: command.rawValue)
        }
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
            guard let title = try property("pnam", of: target, track: true)?.stringValue, !title.isEmpty
            else {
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

    @concurrent
    static func artwork(for track: Track) async -> CGImage? {
        let media = await SystemMediaSession.artwork(for: track)
        guard !Task.isCancelled, let data = media ?? musicArtwork(for: track),
            let source = CGImageSourceCreateWithData(data as CFData, nil)
        else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 112,
            kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func musicArtwork(for track: Track) -> Data? {
        guard track.source != .preview, track.target.player.bundleID == Player.music.bundleID,
            Target.running(.music)?.pid == track.target.pid,
            let object = try? propertySpecifier("pTrk", in: .null()),
            let artwork = try? specifier(
                code("cArt"), form: UInt32(formAbsolutePosition), key: .init(int32: 1), in: object),
            let raw = try? propertySpecifier("pRaw", in: artwork),
            let data = try? event(track.target, suite: "core", id: "getd", object: raw)?.data,
            data.count <= 16 * 1024 * 1024,
            (try? property("pnam", of: track.target, track: true)?.stringValue) == track.title,
            (try? property("pArt", of: track.target, track: true)?.stringValue) == track.artist
        else { return nil }
        return data
    }

    private static func property(
        _ key: String, of target: Target, track: Bool = false
    ) throws -> NSAppleEventDescriptor? {
        let parent = track ? try propertySpecifier("pTrk", in: .null()) : .null()
        return try event(target, suite: "core", id: "getd", object: propertySpecifier(key, in: parent))
    }

    private static func propertySpecifier(
        _ name: String, in container: NSAppleEventDescriptor
    ) throws -> NSAppleEventDescriptor {
        try specifier(
            typeProperty, form: UInt32(formPropertyID), key: .init(typeCode: code(name)), in: container)
    }

    private static func specifier(
        _ type: OSType, form: OSType, key: NSAppleEventDescriptor, in container: NSAppleEventDescriptor
    ) throws -> NSAppleEventDescriptor {
        let spec = NSAppleEventDescriptor.record()
        spec.setDescriptor(.init(typeCode: type), forKeyword: UInt32(keyAEDesiredClass))
        spec.setDescriptor(.init(enumCode: form), forKeyword: UInt32(keyAEKeyForm))
        spec.setDescriptor(key, forKeyword: UInt32(keyAEKeyData))
        spec.setDescriptor(container, forKeyword: UInt32(keyAEContainer))
        guard let object = spec.coerce(toDescriptorType: typeObjectSpecifier) else {
            throw CocoaError(.coderInvalidValue)
        }
        return object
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
