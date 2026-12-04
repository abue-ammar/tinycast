import Foundation
import os

/// What each command last showed outside the palette, and when its timer last ran it.
@MainActor
final class ExtensionSnapshotStore {
    /// Keyed by `ExtensionCommandID.path`, so the file reads as plain JSON objects.
    private nonisolated struct Snapshots: Codable, Sendable {
        var menuBars: [String: ExtensionUI.MenuBar] = [:]
        var subtitles: [String: String] = [:]
        var refreshes: [String: Date] = [:]
    }

    private nonisolated static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.abueammar.tinycast", category: "Extensions")

    private var snapshots: Snapshots
    private var memoryMenuBars: [String: ExtensionUI.MenuBar] = [:]
    private let fileURL: URL
    private let readOnly: Bool
    private let writer = DispatchQueue(label: "com.abueammar.tinycast.extension-snapshots")

    init(
        fileURL: URL = AppPaths.caches()
            .appending(path: "extension-snapshots.json", directoryHint: .notDirectory),
        readOnly: Bool = false
    ) {
        self.fileURL = fileURL
        self.readOnly = readOnly
        snapshots =
            (try? Data(contentsOf: fileURL))
            .flatMap { try? JSONDecoder().decode(Snapshots.self, from: $0) } ?? Snapshots()
        let count = snapshots.menuBars.count
        snapshots.menuBars = snapshots.menuBars.filter {
            $0.value.persistence == .disk && !$0.value.isLoading
        }
        if snapshots.menuBars.count != count { save() }
    }

    func menuBar(for id: ExtensionCommandID) -> ExtensionUI.MenuBar? {
        memoryMenuBars[id.path] ?? snapshots.menuBars[id.path]
    }

    func subtitle(for id: ExtensionCommandID) -> String? {
        snapshots.subtitles[id.path]
    }

    func lastRefresh(of id: ExtensionCommandID) -> Date? {
        snapshots.refreshes[id.path]
    }

    @discardableResult
    func setMenuBar(_ menuBar: ExtensionUI.MenuBar, for id: ExtensionCommandID) -> ExtensionUI.MenuBar {
        let persists = menuBar.persistence == .disk
        if menuBar.isLoading, !menuBar.isHidden, let previous = self.menuBar(for: id),
            (previous.persistence == .disk) == persists
        {
            return previous
        }
        memoryMenuBars[id.path] = !menuBar.isLoading && !persists ? menuBar : nil
        setDiskMenuBar(!menuBar.isLoading && persists ? menuBar : nil, for: id.path)
        return menuBar
    }

    func discardMemoryMenuBar(for id: ExtensionCommandID) {
        memoryMenuBars[id.path] = nil
    }

    func invalidateMenuBar(for id: ExtensionCommandID) {
        discardMemoryMenuBar(for: id)
        setDiskMenuBar(nil, for: id.path)
    }

    func invalidateMenuBars(for extensionID: String) {
        if removeMenuBars(withPrefix: extensionID + "/") { save() }
    }

    private func setDiskMenuBar(_ menuBar: ExtensionUI.MenuBar?, for path: String) {
        guard snapshots.menuBars[path] != menuBar else { return }
        snapshots.menuBars[path] = menuBar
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
        _ = removeMenuBars(withPrefix: prefix)
        snapshots.subtitles = snapshots.subtitles.filter { !$0.key.hasPrefix(prefix) }
        snapshots.refreshes = snapshots.refreshes.filter { !$0.key.hasPrefix(prefix) }
        save()
    }

    private func removeMenuBars(withPrefix prefix: String) -> Bool {
        let count = snapshots.menuBars.count
        snapshots.menuBars = snapshots.menuBars.filter { !$0.key.hasPrefix(prefix) }
        memoryMenuBars = memoryMenuBars.filter { !$0.key.hasPrefix(prefix) }
        return snapshots.menuBars.count != count
    }

    private func save() {
        guard !readOnly else { return }
        writer.async { [fileURL, snapshots] in
            do {
                try JSONEncoder().encode(snapshots).write(to: fileURL, options: .atomic)
            } catch {
                Self.logger.error("Extension snapshots weren't saved: \(error, privacy: .public)")
            }
        }
    }
}
