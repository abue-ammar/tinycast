import Foundation
import os

/// What each command last showed outside the palette, and when its timer last ran it.
@MainActor
final class ExtensionSnapshotStore {
    /// Keyed by `ExtensionCommandID.path`, so the file reads as plain JSON objects.
    private struct Snapshots: Codable {
        var menuBars: [String: ExtensionUI.MenuBar] = [:]
        var subtitles: [String: String] = [:]
        var refreshes: [String: Date] = [:]
    }

    private nonisolated static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.abueammar.tinycast", category: "Extensions")

    private var snapshots: Snapshots
    private let fileURL: URL
    private let writer = DispatchQueue(label: "com.abueammar.tinycast.extension-snapshots")

    init(
        fileURL: URL = AppPaths.caches()
            .appending(path: "extension-snapshots.json", directoryHint: .notDirectory)
    ) {
        self.fileURL = fileURL
        snapshots =
            (try? Data(contentsOf: fileURL))
            .flatMap { try? JSONDecoder().decode(Snapshots.self, from: $0) } ?? Snapshots()
    }

    func menuBar(for id: ExtensionCommandID) -> ExtensionUI.MenuBar? {
        snapshots.menuBars[id.path]
    }

    func subtitle(for id: ExtensionCommandID) -> String? {
        snapshots.subtitles[id.path]
    }

    func lastRefresh(of id: ExtensionCommandID) -> Date? {
        snapshots.refreshes[id.path]
    }

    func setMenuBar(_ menuBar: ExtensionUI.MenuBar, for id: ExtensionCommandID) {
        guard snapshots.menuBars[id.path] != menuBar else { return }
        snapshots.menuBars[id.path] = menuBar
        save()
    }

    func setSubtitle(_ subtitle: String?, for id: ExtensionCommandID) {
        guard snapshots.subtitles[id.path] != subtitle else { return }
        snapshots.subtitles[id.path] = subtitle
        save()
    }

    func setLastRefresh(_ date: Date, of id: ExtensionCommandID) {
        snapshots.refreshes[id.path] = date
        save()
    }

    func remove(extensionID: String) {
        let prefix = extensionID + "/"
        snapshots.menuBars = snapshots.menuBars.filter { !$0.key.hasPrefix(prefix) }
        snapshots.subtitles = snapshots.subtitles.filter { !$0.key.hasPrefix(prefix) }
        snapshots.refreshes = snapshots.refreshes.filter { !$0.key.hasPrefix(prefix) }
        save()
    }

    /// Written in order off the main actor; a lost write only costs a redraw at the next launch.
    private func save() {
        let data: Data
        do {
            data = try JSONEncoder().encode(snapshots)
        } catch {
            return Self.logger.error("Extension snapshots didn't encode: \(error, privacy: .public)")
        }
        writer.async { [fileURL] in
            do {
                try data.write(to: fileURL, options: .atomic)
            } catch {
                Self.logger.error("Extension snapshots weren't saved: \(error, privacy: .public)")
            }
        }
    }
}
