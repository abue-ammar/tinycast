import AppKit

struct SystemMediaSession: Decodable, Sendable {
    let pid: pid_t
    let bundleID: String?
    let title: String
    let artist: String?
    let identifier: String?
    let artworkID: String?
    let artwork: Data?
    let playing: Bool
    let rate: Double?
    let duration: Double?
    let position: Double?
    let commands: Set<Int>

    static func current() async -> PlayerService.Track? {
        guard let session = await read(includingArtwork: false),
            let app = NSRunningApplication(processIdentifier: session.pid), !app.isTerminated,
            let bundleID = app.bundleIdentifier ?? session.bundleID
        else { return nil }
        let player = PlayerService.Player(bundleID: bundleID, name: app.localizedName ?? bundleID)
        return session.track(for: player, at: Date())
    }

    static func artwork(for track: PlayerService.Track) async -> Data? {
        guard case .system = track.source, let session = await read(includingArtwork: true),
            session.artworkID == track.artworkID,
            session.track(for: track.target.player, at: track.observed)?.recording == track.recording
        else { return nil }
        return session.artwork
    }

    private static func read(includingArtwork: Bool) async -> Self? {
        guard !Task.isCancelled,
            let script = Bundle.tinycast.url(forResource: "NowPlaying", withExtension: "js")
        else { return nil }
        var arguments = ["-l", "JavaScript", script.path]
        if includingArtwork { arguments.append("artwork") }
        let result = await CommandProbe.run(
            executable: URL(filePath: "/usr/bin/osascript"), arguments: arguments,
            environment: ProcessInfo.processInfo.environment, timeout: .seconds(1))
        guard !Task.isCancelled, result.status == 0 else { return nil }
        return try? JSONDecoder().decode(Self.self, from: Data(result.output.utf8))
    }

    func track(for player: PlayerService.Player, at date: Date) -> PlayerService.Track? {
        guard pid > 0, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let length = max(0, duration ?? 0)
        return .init(
            target: .init(player: player, pid: pid), title: title,
            artist: artist.flatMap { $0.isEmpty ? nil : $0 } ?? player.name,
            playing: playing, position: min(length, max(0, position ?? 0)),
            duration: length, observed: date, source: .system(identifier), commands: transport,
            rate: rate.flatMap { $0 > 0 ? $0 : nil } ?? 1, artworkID: artworkID)
    }

    // MediaRemote publishes separate play, pause and toggle capabilities.
    private var transport: Set<PlayerService.Command> {
        var result: Set<PlayerService.Command> = []
        if commands.contains(2) || commands.contains(playing ? 1 : 0) { result.insert(.toggle) }
        if commands.contains(4) { result.insert(.next) }
        if commands.contains(5) { result.insert(.previous) }
        return result
    }
}
