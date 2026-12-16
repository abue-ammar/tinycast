import AppKit
import ApplicationServices

// A Store preview can be visible in Music without a system session or a scriptable track.
struct MusicPreview {
    private var title = ""
    private var artist = ""
    private var playing = false
    private var progress: Double?
    private var buttons: [PlayerService.Command: AXUIElement] = [:]

    static func read(_ target: PlayerService.Target) -> PlayerService.Track? {
        MusicPreview(target)?.track(for: target)
    }

    static func send(_ command: PlayerService.Command, for track: PlayerService.Track) throws {
        guard let preview = MusicPreview(track.target), preview.track(for: track.target).matches(track),
            let button = preview.buttons[command]
        else { return }
        try Task.checkCancellation()
        guard AXUIElementPerformAction(button, kAXPressAction as CFString) == .success else {
            throw CocoaError(.featureUnsupported)
        }
    }

    private func track(for target: PlayerService.Target) -> PlayerService.Track {
        .init(
            target: target, title: title, artist: artist.isEmpty ? target.player.name : artist,
            playing: playing, position: 0, duration: 0, observed: Date(), source: .preview,
            commands: Set(buttons.keys), previewProgress: progress)
    }

    private init?(_ target: PlayerService.Target) {
        guard target.player == .music, !Task.isCancelled, PlayerService.Target.running(.music) == target,
            Permissions.canControl(bundleID: target.player.bundleID)
        else { return nil }
        let app = AXUIElementCreateApplication(target.pid)
        AXUIElementSetMessagingTimeout(app, 0.15)
        var remaining = 96
        let deadline = ContinuousClock.now + .milliseconds(200)
        func walk(_ item: AXUIElement, insidePlayer: Bool) {
            guard remaining > 0, !Task.isCancelled, ContinuousClock.now < deadline else { return }
            remaining -= 1
            AXUIElementSetMessagingTimeout(item, 0.15)
            let id = Self.attribute(item, kAXIdentifierAttribute) as? String ?? ""
            let player = id.hasPrefix("Music.miniPlayer.contentView")
            if player { playing = id.contains("isPlaying=true") }
            if insidePlayer { capture(item, id: id) }
            switch Self.attribute(item, kAXRoleAttribute) as? String {
            case kAXWindowRole, kAXSplitGroupRole, kAXGroupRole:
                let children = Self.attribute(item, kAXChildrenAttribute) as? [AXUIElement] ?? []
                for child in children.prefix(remaining) {
                    walk(child, insidePlayer: insidePlayer || player)
                }
            default: break
            }
        }
        let windows = Self.attribute(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
        for window in windows.prefix(3) {
            walk(window, insidePlayer: false)
            if !title.isEmpty { return }
        }
        return nil
    }

    private mutating func capture(_ item: AXUIElement, id: String) {
        if id.hasSuffix("TransportControl"), Self.attribute(item, kAXEnabledAttribute) as? Bool == false {
            return
        }
        switch id {
        case "Music.miniPlayer.title": title = Self.label(item)
        case "Music.miniPlayer.subtitle": artist = Self.label(item)
        case "Music.miniPlayer.playbackSlider":
            if let value = Self.attribute(item, kAXValueAttribute) as? Double, (0...1).contains(value) {
                progress = value
            }
        case "Music.miniPlayer.playbackTransportControl": buttons[.toggle] = item
        case "Music.miniPlayer.leadingTransportControl": buttons[.previous] = item
        case "Music.miniPlayer.trailingTransportControl": buttons[.next] = item
        default: break
        }
    }

    private static func label(_ item: AXUIElement) -> String {
        for key in [kAXDescriptionAttribute, kAXTitleAttribute, kAXValueAttribute] {
            if let value = attribute(item, key) as? String, !value.isEmpty { return value }
        }
        return ""
    }

    private static func attribute(_ item: AXUIElement, _ key: String) -> CFTypeRef? {
        try? AccessibilityText.attribute(key, in: item)
    }
}
