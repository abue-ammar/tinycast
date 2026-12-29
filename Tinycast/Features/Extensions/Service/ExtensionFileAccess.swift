import AppKit
import UniformTypeIdentifiers

@MainActor
final class ExtensionFileAccess {
    typealias Pick = @MainActor (ExtensionWire.FileKind, String?, _ multiple: Bool) async throws -> [URL]
    typealias Handlers = @Sendable (URL) -> (urls: [URL], preferred: URL?)
    typealias ChooseApplication = @MainActor (URL, [String], Int?) async -> Int?

    private let installed: InstalledExtensionStore
    private let pick: Pick
    private let readFinder: @MainActor (Int) async throws -> [URL?]
    private let confirmEdit: @MainActor (ExtensionFileEdit, URL?) async -> Bool
    private let confirmTrash: @MainActor (URL) async -> Bool
    private let handlers: Handlers
    private let chooseApplication: ChooseApplication
    private let hostBundleID: String?
    private let application: (String) -> URL?
    private let openInApplication: @MainActor (URL, URL) async throws -> Void
    private var selecting = false
    // A slash keeps expired targets from ever resolving to a named selection.
    private nonisolated static let temporaryPrefix = "temporary/"
    private var temporarySelections: [String: [String: ExtensionFileBookmark]] = [:]

    init(
        installed: InstalledExtensionStore, pick: @escaping Pick = ExtensionFileAccess.presentPicker,
        readFinder: @escaping @MainActor (Int) async throws -> [URL?] = {
            try await AppLauncher.finderSelection(limit: $0)
        },
        confirmTrash: @escaping @MainActor (URL) async -> Bool,
        confirmEdit: @escaping @MainActor (ExtensionFileEdit, URL?) async -> Bool = { _, _ in false },
        handlers: @escaping Handlers = { file in
            let workspace = NSWorkspace.shared
            return (workspace.urlsForApplications(toOpen: file), workspace.urlForApplication(toOpen: file))
        },
        chooseApplication: @escaping ChooseApplication = { _, _, _ in nil },
        hostBundleID: String? = Bundle.main.bundleIdentifier,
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
        self.confirmEdit = confirmEdit
        self.handlers = handlers
        self.chooseApplication = chooseApplication
        self.hostBundleID = hostBundleID
        self.application = application
        self.openInApplication = openInApplication
    }

    func choose(
        _ kind: ExtensionWire.FileKind, named name: String, for extensionID: String
    ) async throws -> URL? {
        try await withSelection {
            try Self.checkName(name)
            guard let choice = try await pick(kind, nil, false).first else { return nil }
            return try await save(choice, kind: kind, named: name, for: extensionID)
        }
    }

    func chooseFormValue(_ kind: ExtensionUI.Form.Picker) async throws -> (value: String, title: String)? {
        try await withSelection {
            switch kind {
            case .file, .folder:
                guard let url = try await pick(kind == .file ? .file : .folder, nil, false).first else {
                    return nil
                }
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
        guard let url = try await present(panel).first else { return nil }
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
            guard let first = try await readFinder(1).first else { return nil }
            guard let choice = first else { throw ExtensionWire.HostCallError.fileUnavailable }
            return try await save(choice, kind: nil, named: name, for: extensionID)
        }
    }

    func selectFiles(
        from source: ExtensionWire.FileSelectionSource, for extensionID: String
    ) async throws -> [ExtensionWire.FileSelection] {
        try await withSelection {
            let limit = ExtensionWire.maximumSelectedFiles
            let kind: ExtensionWire.FileKind? =
                switch source {
                case .finder: nil
                case .filePicker: .file
                case .folderPicker: .folder
                }
            let choices: [URL?]
            if let kind {
                choices = Array(try await pick(kind, nil, true).prefix(limit + 1))
            } else {
                choices = try await readFinder(limit + 1)
            }
            try Task.checkCancellation()
            guard choices.count <= limit else {
                throw ExtensionWire.HostCallError.failure(message: "Select at most \(limit) items at a time.")
            }
            let (results, bookmarks) = try await Self.prepare(choices, kind: kind)
            try Task.checkCancellation()
            if !bookmarks.isEmpty { temporarySelections[extensionID] = bookmarks }
            return results
        }
    }

    func clearTemporarySelections(for extensionID: String) {
        temporarySelections[extensionID] = nil
    }

    @concurrent private static func prepare(
        _ choices: [URL?], kind: ExtensionWire.FileKind?
    ) async throws -> ([ExtensionWire.FileSelection], [String: ExtensionFileBookmark]) {
        var results: [ExtensionWire.FileSelection] = []
        var bookmarks: [String: ExtensionFileBookmark] = [:]
        for choice in choices {
            try Task.checkCancellation()
            do {
                guard let choice else { throw ExtensionWire.HostCallError.fileUnavailable }
                let bookmark = try await ExtensionFileBookmark.create(for: choice, kind: kind)
                let url = try await bookmark.resolve()
                guard access(url.path, R_OK) == 0 else { throw ExtensionFileBookmark.accessError(errno) }
                let key = temporaryPrefix + UUID().uuidString
                bookmarks[key] = bookmark
                results.append(.selected(url: url, target: .init(selection: key)))
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                let denied =
                    error as? ExtensionWire.HostCallError == .fileAccessDenied
                    || (error as? CocoaError)?.code == .fileReadNoPermission
                results.append(
                    .failed(
                        name: choice?.lastPathComponent, error: denied ? .fileAccessDenied : .fileUnavailable)
                )
            }
        }
        return (results, bookmarks)
    }

    func selected(
        _ target: ExtensionWire.FileTarget, for extensionID: String, command: String? = nil
    ) async throws -> URL? {
        guard let file = try bookmark(for: target, extensionID: extensionID, command: command) else {
            return nil
        }
        let url = try await file.resolve(relativePath: target.relativePath)
        try Task.checkCancellation()
        guard try bookmark(for: target, extensionID: extensionID, command: command) == file else {
            throw ExtensionWire.HostCallError.fileUnavailable
        }
        return url
    }

    private func bookmark(
        for target: ExtensionWire.FileTarget, extensionID: String, command: String?
    ) throws -> ExtensionFileBookmark? {
        guard let scope = target.preferenceScope else {
            if target.selection.hasPrefix(Self.temporaryPrefix) {
                return temporarySelections[extensionID]?[target.selection]
            }
            try Self.checkName(target.selection)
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

    func edit(
        _ operation: ExtensionWire.FileEdit, in target: ExtensionWire.FileTarget,
        names: [String], newName: String?, for extensionID: String, command: String? = nil
    ) async throws -> [ExtensionWire.HostCallError?]? {
        try await withSelection {
            guard target.relativePath == nil,
                let folder = try await selected(target, for: extensionID, command: command)
            else { throw ExtensionWire.HostCallError.fileUnavailable }
            let edit = try await ExtensionFileEdit.prepare(
                operation, in: folder, names: names, newName: newName)
            var destination: URL?
            var destinationID: ExtensionFileBookmark.Identity?
            try Task.checkCancellation()
            if operation == .move {
                guard let choice = try await pick(.folder, String(localized: "Choose Folder…"), false).first
                else { return nil }
                destination = choice
                destinationID = try await ExtensionFileBookmark.Identity.read(choice)
            }
            try Task.checkCancellation()
            guard await confirmEdit(edit, destination) else { return nil }
            try Task.checkCancellation()
            guard try await selected(target, for: extensionID, command: command) == folder else {
                throw ExtensionWire.HostCallError.fileUnavailable
            }
            return try await edit.apply(destination: destination, destinationID: destinationID)
        }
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
        case .openWith:
            return try await withSelection {
                let grant = try bookmark(for: target, extensionID: extensionID, command: command)
                let (identity, apps, preferred) = try await Self.applications(for: url, using: handlers)
                try Task.checkCancellation()
                guard let index = await chooseApplication(url, apps.map(\.name), preferred) else {
                    return false
                }
                try Task.checkCancellation()
                guard try await selected(target, for: extensionID, command: command) == url else {
                    throw ExtensionWire.HostCallError.fileUnavailable
                }
                let app = apps[index]
                try await Self.verify(app, for: url, identity: identity, using: handlers)
                try Task.checkCancellation()
                guard try bookmark(for: target, extensionID: extensionID, command: command) == grant else {
                    throw ExtensionWire.HostCallError.fileUnavailable
                }
                try await open(url, in: app.url)
                return true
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

    nonisolated private struct Handler: Equatable, Sendable {
        let url: URL
        let bundleID: String
        let identity: ExtensionFileBookmark.Identity

        let name: String

        init?(_ url: URL) {
            guard let bundleID = Bundle(url: url)?.bundleIdentifier,
                let identity = try? ExtensionFileBookmark.Identity(url), identity.isFolder
            else { return nil }
            self.url = url
            self.bundleID = bundleID
            self.identity = identity
            name = EntryNaming.strippingAppExtension(FileManager.default.displayName(atPath: url.path))
        }
    }

    @concurrent private static func applications(
        for url: URL, using handlers: Handlers
    ) async throws
        -> (ExtensionFileBookmark.Identity, [Handler], Int?)
    {
        let identity = try readableFile(url)
        var (urls, preferred) = handlers(url)
        if let preferred, let index = urls.firstIndex(of: preferred), index != 0 {
            urls.insert(urls.remove(at: index), at: 0)
        }
        var seen = Set<String>()
        let apps = urls.compactMap(Handler.init).filter { seen.insert($0.bundleID).inserted }
        guard !apps.isEmpty else { throw ExtensionWire.HostCallError.applicationUnavailable }
        return (identity, apps, apps.firstIndex { $0.url == preferred })
    }

    @concurrent private static func verify(
        _ app: Handler, for url: URL, identity: ExtensionFileBookmark.Identity, using handlers: Handlers
    ) async throws {
        try Task.checkCancellation()
        let compatible = handlers(url).urls.contains(app.url)
        guard try readableFile(url) == identity else { throw ExtensionWire.HostCallError.fileUnavailable }
        guard compatible, Handler(app.url) == app else {
            throw ExtensionWire.HostCallError.applicationUnavailable
        }
    }

    nonisolated private static func readableFile(_ url: URL) throws -> ExtensionFileBookmark.Identity {
        let identity = try ExtensionFileBookmark.Identity(url)
        guard !identity.isFolder else { throw ExtensionWire.HostCallError.fileUnavailable }
        guard access(url.path, R_OK) == 0 else { throw ExtensionFileBookmark.accessError(errno) }
        return identity
    }

    func export(_ stagedName: String, as name: String, from dataFolder: URL) async throws -> URL? {
        try await withSelection {
            try Self.checkName(stagedName)
            try Self.checkName(name)
            guard let folder = try await pick(.folder, name, false).first else { return nil }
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
            guard handlesDeepLink(link, application: application, bundleID: bundleID)
            else {
                throw ExtensionWire.HostCallError.failure(
                    message: "The selected application doesn't handle this deep link.")
            }
            url = link
        }
        try Task.checkCancellation()
        if case .deepLink = target { hidePalette() }
        try await open(url, in: application)
    }

    private func open(_ url: URL, in application: URL) async throws {
        do {
            try await openInApplication(url, application)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as CocoaError where url.isFileURL && error.code == .fileReadNoPermission {
            throw ExtensionWire.HostCallError.fileAccessDenied
        } catch {
            throw ExtensionWire.HostCallError.failure(
                message: "The selected application couldn't open the target.")
        }
    }

    private func handlesDeepLink(_ link: URL, application: URL, bundleID: String) -> Bool {
        let identifier = bundleID.lowercased()
        guard let scheme = link.scheme?.lowercased(),
            !["http", "https", "file", "javascript", "data"].contains(scheme),
            let bundle = Bundle(url: application), bundle.bundleIdentifier?.lowercased() == identifier,
            identifier != hostBundleID?.lowercased(),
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

    static func presentPicker(
        _ kind: ExtensionWire.FileKind, _ name: String?, multiple: Bool = false
    ) async throws -> [URL] {
        let panel = kind == .folder && !multiple ? FolderPicker.makePanel() : NSOpenPanel()
        if multiple {
            panel.allowsMultipleSelection = true
            panel.canChooseDirectories = kind == .folder
            panel.canChooseFiles = kind == .file
        }
        if let name { panel.title = name }
        return try await present(panel)
    }

    private static func present(_ panel: NSOpenPanel) async throws -> [URL] {
        let response = await withTaskCancellationHandler {
            guard !Task.isCancelled else { return NSApplication.ModalResponse.cancel }
            NSApp.activate()
            return await panel.begin()
        } onCancel: {
            Task { @MainActor in panel.cancel(nil) }
        }
        try Task.checkCancellation()
        return response == .OK ? panel.urls : []
    }
}
