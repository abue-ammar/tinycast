import AppKit
import UniformTypeIdentifiers

@MainActor
final class ExtensionFileAccess {
    typealias Pick = @MainActor (ExtensionWire.FileKind, String?) async throws -> URL?

    private let installed: InstalledExtensionStore
    private let pick: Pick
    private let readFinder: @MainActor () async throws -> URL?
    private let confirmTrash: @MainActor (URL) async -> Bool
    private let application: (String) -> URL?
    private let openInApplication: @MainActor (URL, URL) async throws -> Void
    private var selecting = false

    init(
        installed: InstalledExtensionStore, pick: @escaping Pick = ExtensionFileAccess.presentPicker,
        readFinder: @escaping @MainActor () async throws -> URL? = {
            try await AppLauncher.finderSelection()
        },
        confirmTrash: @escaping @MainActor (URL) async -> Bool,
        application: @escaping (String) -> URL? = {
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0)
        },
        openInApplication: @escaping @MainActor (URL, URL) async throws -> Void = {
            try await AppLauncher.open($0, in: $1)
        }
    ) {
        self.installed = installed
        self.pick = pick
        self.readFinder = readFinder
        self.confirmTrash = confirmTrash
        self.application = application
        self.openInApplication = openInApplication
    }

    func choose(
        _ kind: ExtensionWire.FileKind, named name: String, for extensionID: String
    ) async throws -> URL? {
        try await withSelection {
            try Self.checkName(name)
            guard let choice = try await pick(kind, nil) else { return nil }
            return try await save(choice, kind: kind, named: name, for: extensionID)
        }
    }

    func chooseFormValue(_ kind: ExtensionUI.Form.Picker) async throws -> (value: String, title: String)? {
        try await withSelection {
            switch kind {
            case .file, .folder:
                guard let url = try await pick(kind == .file ? .file : .folder, nil) else { return nil }
                return (url.absoluteString, url.lastPathComponent)
            case .application:
                return try await Self.pickApplication()
            }
        }
    }

    static func pickApplication() async throws -> (value: String, title: String)? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(filePath: "/Applications", directoryHint: .isDirectory)
        guard let url = try await present(panel) else { return nil }
        guard let id = try await applicationID(at: url) else {
            throw ExtensionWire.HostCallError.applicationUnavailable
        }
        return (id, url.deletingPathExtension().lastPathComponent)
    }

    @concurrent private static func applicationID(at url: URL) async throws -> String? {
        try Task.checkCancellation()
        return Bundle(url: url)?.bundleIdentifier
    }

    func finderSelection(named name: String, for extensionID: String) async throws -> URL? {
        try await withSelection {
            try Self.checkName(name)
            guard let choice = try await readFinder() else { return nil }
            return try await save(choice, kind: nil, named: name, for: extensionID)
        }
    }

    func selected(
        _ target: ExtensionWire.FileTarget, for extensionID: String, command: String? = nil
    ) async throws -> URL? {
        if target.preferenceScope == nil { try Self.checkName(target.selection) }
        guard let file = bookmark(for: target, extensionID: extensionID, command: command) else { return nil }
        let url = try await file.resolve(relativePath: target.relativePath)
        try Task.checkCancellation()
        guard bookmark(for: target, extensionID: extensionID, command: command) == file else {
            throw ExtensionWire.HostCallError.fileUnavailable
        }
        return url
    }

    private func bookmark(
        for target: ExtensionWire.FileTarget, extensionID: String, command: String?
    ) -> ExtensionFileBookmark? {
        guard let scope = target.preferenceScope else {
            return installed.selectedFile(target.selection, for: extensionID)
        }
        guard ExtensionFileBookmark.isFilename(target.selection), scope != .command || command != nil
        else { return nil }
        let key = ExtensionRecord.preferenceKey(target.selection, command: scope == .command ? command : nil)
        return installed.record(for: extensionID)[file: key]?.bookmark
    }

    func previewURL(
        _ target: ExtensionWire.FileTarget, for extensionID: String, command: String? = nil
    ) async throws -> URL {
        guard let url = try await selected(target, for: extensionID, command: command),
            QuickLookPolicy.supports(url, isDirectory: url.hasDirectoryPath)
        else { throw ExtensionWire.HostCallError.fileUnavailable }
        return url
    }

    func perform(
        _ operation: ExtensionWire.FileOperation, on target: ExtensionWire.FileTarget,
        for extensionID: String,
        command: String? = nil
    ) async throws -> Bool {
        guard let url = try await selected(target, for: extensionID, command: command) else {
            throw ExtensionWire.HostCallError.fileUnavailable
        }
        try Task.checkCancellation()
        switch operation {
        case .open:
            guard NSWorkspace.shared.open(url) else {
                throw ExtensionWire.HostCallError.failure(
                    message: "Tinycast couldn't open the selected file.")
            }
        case .reveal:
            AppLauncher.showInFinder(url)
        case .trash:
            let identity = try await ExtensionFileBookmark.Identity.read(url)
            guard await confirmTrash(url) else { return false }
            try Task.checkCancellation()
            guard try await selected(target, for: extensionID, command: command) == url else {
                throw ExtensionWire.HostCallError.fileUnavailable
            }
            try await Self.trash(url, identity: identity)
        }
        return true
    }

    func export(_ stagedName: String, as name: String, from dataFolder: URL) async throws -> URL? {
        try await withSelection {
            try Self.checkName(stagedName)
            try Self.checkName(name)
            guard let folder = try await pick(.folder, name) else { return nil }
            let destination = folder.appending(path: name, directoryHint: .notDirectory)
            try await ExtensionFileExport.copy(stagedName, from: dataFolder, to: destination)
            return destination
        }
    }

    func open(
        _ target: ExtensionWire.ApplicationTarget, in bundleID: String, for extensionID: String,
        command: String? = nil, hidePalette: () -> Void
    ) async throws {
        guard let application = application(bundleID) else {
            throw ExtensionWire.HostCallError.applicationUnavailable
        }
        let url: URL
        switch target {
        case .file(let file):
            guard let selected = try await selected(file, for: extensionID, command: command) else {
                throw ExtensionWire.HostCallError.fileUnavailable
            }
            url = selected
        case .website(let website):
            guard website.scheme?.lowercased() == "https", website.host() != nil,
                website.user() == nil, website.password() == nil
            else {
                throw ExtensionWire.HostCallError.failure(
                    message: "Only HTTPS bookmarks can open in another app.")
            }
            url = website
        case .deepLink(let link):
            guard Self.handlesDeepLink(link, application: application, bundleID: bundleID)
            else {
                throw ExtensionWire.HostCallError.failure(
                    message: "The selected application doesn't handle this deep link.")
            }
            url = link
        }
        try Task.checkCancellation()
        if case .deepLink = target { hidePalette() }
        do {
            try await openInApplication(url, application)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw ExtensionWire.HostCallError.failure(
                message: "The selected application couldn't open the target.")
        }
    }

    private static func handlesDeepLink(_ link: URL, application: URL, bundleID: String) -> Bool {
        let identifier = bundleID.lowercased()
        guard let scheme = link.scheme?.lowercased(),
            !["http", "https", "file", "javascript", "data"].contains(scheme),
            let bundle = Bundle(url: application), bundle.bundleIdentifier?.lowercased() == identifier,
            identifier != Bundle.main.bundleIdentifier?.lowercased(),
            let types = bundle.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]]
        else { return false }
        return types.contains { type in
            (type["CFBundleURLSchemes"] as? [String])?.contains { $0.lowercased() == scheme } == true
        }
    }

    private func withSelection<T>(_ operation: @MainActor () async throws -> T) async throws -> T {
        guard !selecting else {
            throw ExtensionWire.HostCallError.failure(message: "Another file selection is open.")
        }
        try Task.checkCancellation()
        selecting = true
        defer { selecting = false }
        return try await operation()
    }

    private func save(
        _ choice: URL, kind: ExtensionWire.FileKind?, named name: String, for extensionID: String
    ) async throws -> URL {
        try Task.checkCancellation()
        let bookmark = try await ExtensionFileBookmark.create(for: choice, kind: kind)
        let url = try await bookmark.resolve()
        try Task.checkCancellation()
        try installed.saveSelectedFile(bookmark, named: name, for: extensionID)
        return url
    }

    private static func checkName(_ name: String) throws {
        guard ExtensionFileBookmark.isFilename(name), name.utf8.count <= 255 else {
            throw ExtensionWire.HostCallError.failure(message: "Use a single filename without a folder path.")
        }
    }

    @concurrent private static func trash(_ url: URL, identity: ExtensionFileBookmark.Identity) async throws {
        try Task.checkCancellation()
        guard try ExtensionFileBookmark.Identity(url) == identity else {
            throw ExtensionWire.HostCallError.fileUnavailable
        }
        try FileManager.default.trashItem(at: url, resultingItemURL: nil)
    }

    static func presentPicker(_ kind: ExtensionWire.FileKind, _ name: String?) async throws -> URL? {
        let panel = kind == .folder ? FolderPicker.makePanel() : NSOpenPanel()
        if let name { panel.title = name }
        return try await present(panel)
    }

    private static func present(_ panel: NSOpenPanel) async throws -> URL? {
        let response = await withTaskCancellationHandler {
            guard !Task.isCancelled else { return NSApplication.ModalResponse.cancel }
            NSApp.activate()
            return await panel.begin()
        } onCancel: {
            Task { @MainActor in panel.cancel(nil) }
        }
        try Task.checkCancellation()
        return response == .OK ? panel.url : nil
    }
}
