import Foundation

struct SnippetRepository: Sendable {
    /// Holds no state beyond the `NSLock` every access already goes through.
    private final class DirectoryLock: @unchecked Sendable {
        private let lock = NSLock()

        func withLock<Value>(
            _ operation: () throws(RepositoryError) -> Value
        ) throws(RepositoryError) -> Value {
            lock.lock()
            defer { lock.unlock() }
            return try operation()
        }
    }

    /// `locks` is only ever read or written inside `lock.withLock`, which is the whole guarantee.
    private final class DirectoryLockTable: @unchecked Sendable {
        private let lock = NSLock()
        private var locks: [String: DirectoryLock] = [:]

        func directoryLock(for directory: URL) -> DirectoryLock {
            let identity = canonicalIdentity(for: directory)
            return lock.withLock {
                if let existing = locks[identity] { return existing }
                let directoryLock = DirectoryLock()
                locks[identity] = directoryLock
                return directoryLock
            }
        }

        private func canonicalIdentity(for directory: URL) -> String {
            let fileManager = FileManager.default
            var existingAncestor = directory.standardizedFileURL
            var missingComponents: [String] = []

            while !fileManager.fileExists(atPath: existingAncestor.path) {
                let parent = existingAncestor.deletingLastPathComponent()
                guard parent.path != existingAncestor.path else { break }
                missingComponents.append(existingAncestor.lastPathComponent)
                existingAncestor = parent
            }

            var resolved = existingAncestor.resolvingSymlinksInPath().standardizedFileURL
            for component in missingComponents.reversed() {
                resolved.appendPathComponent(component, isDirectory: true)
            }
            return resolved.standardizedFileURL.path
        }
    }

    private static let directoryLocks = DirectoryLockTable()

    enum Mutation: Sendable {
        case save
        case delete
    }

    struct MutationHooks: Sendable {
        var beforeRevalidation: @Sendable (Mutation, URL) -> Void = { _, _ in }
    }

    struct Snapshot: Sendable, Equatable {
        let records: [StoredSnippet]
        let issues: [Issue]

        /// Every file still on disk: one that fails to parse is mid-edit, not deleted.
        var fileIDs: Set<StoredSnippet.ID> { Set(records.map(\.id) + issues.map(\.id)) }
    }

    struct Issue: Identifiable, Sendable, Equatable {
        let fileURL: URL
        let message: String

        var id: String { fileURL.standardizedFileURL.path }
    }

    enum RepositoryError: Error, LocalizedError, Sendable, Equatable {
        case conflict(
            fileURL: URL,
            expected: SnippetSourceRevision,
            actual: SnippetSourceRevision?
        )
        case fileNotFound(URL)
        case invalidFileLocation(URL)
        case io(fileURL: URL, message: String)

        var errorDescription: String? {
            switch self {
            case .conflict(let fileURL, _, _):
                return String(
                    localized: """
                        The snippet changed on disk. Reload it before saving or deleting. \
                        (\(fileURL.lastPathComponent))
                        """)
            case .fileNotFound(let fileURL):
                return String(localized: "The snippet file no longer exists. (\(fileURL.lastPathComponent))")
            case .invalidFileLocation(let fileURL):
                return String(
                    localized: "The snippet file is outside this Tinycast channel. (\(fileURL.path))")
            case .io(let fileURL, let message):
                return String(localized: "Could not access \(fileURL.path): \(message)")
            }
        }
    }

    let bundleIdentifier: String
    let channelDirectory: URL
    let snippetsDirectory: URL

    private let directoryLock: DirectoryLock
    private let mutationHooks: MutationHooks

    init(
        bundleIdentifier: String = Bundle.main.bundleIdentifier ?? "com.abueammar.tinycast",
        applicationSupportRoot: URL = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        )[0],
        snippetsDirectory: URL? = nil,
        mutationHooks: MutationHooks = MutationHooks()
    ) {
        self.bundleIdentifier = bundleIdentifier
        let channelDirectory = applicationSupportRoot.appendingPathComponent(
            bundleIdentifier,
            isDirectory: true)
        self.channelDirectory = channelDirectory
        let snippetsDirectory =
            snippetsDirectory ?? channelDirectory.appendingPathComponent("Snippets", isDirectory: true)
        self.snippetsDirectory = snippetsDirectory
        directoryLock = Self.directoryLocks.directoryLock(for: snippetsDirectory)
        self.mutationHooks = mutationHooks
    }

    func load() throws(RepositoryError) -> Snapshot {
        try directoryLock.withLock { () throws(RepositoryError) -> Snapshot in
            try mappedError(at: snippetsDirectory) {
                try loadUnlocked()
            }
        }
    }

    private func loadUnlocked() throws -> Snapshot {
        try ensureSnippetsDirectory()
        let files = try markdownFiles(in: snippetsDirectory)
        var records: [StoredSnippet] = []
        var issues: [Issue] = []

        for fileURL in files {
            do {
                let content = try String(contentsOf: fileURL, encoding: .utf8)
                let snippet = try SnippetMarkdownSerializer.parse(
                    content: content,
                    fileURL: fileURL)
                records.append(
                    StoredSnippet(
                        fileURL: fileURL,
                        snippet: snippet,
                        sourceRevision: SnippetSourceRevision(content: content)))
            } catch {
                issues.append(Issue(fileURL: fileURL, message: error.localizedDescription))
            }
        }

        records.sort(by: recordOrder)
        issues.sort { $0.fileURL.path < $1.fileURL.path }
        return Snapshot(records: records, issues: issues)
    }

    func create(_ snippet: Snippet) throws(RepositoryError) -> StoredSnippet {
        try directoryLock.withLock { () throws(RepositoryError) -> StoredSnippet in
            try mappedError(at: snippetsDirectory) {
                try ensureSnippetsDirectory()
                return try createUnlocked(snippet)
            }
        }
    }

    private struct ImportKey: Hashable {
        let name: String
        let text: String
        let keyword: String?

        init(_ snippet: Snippet) {
            name = snippet.name
            text = snippet.text
            keyword = snippet.keyword
        }
    }

    func importSnippets(_ snippets: [Snippet]) throws(RepositoryError) -> [StoredSnippet] {
        try directoryLock.withLock { () throws(RepositoryError) -> [StoredSnippet] in
            try mappedError(at: snippetsDirectory) {
                // A disabled store has no snapshot, and another import may already hold this lock.
                var seen = Set(try loadUnlocked().records.map { ImportKey($0.snippet) })
                var created: [StoredSnippet] = []
                do {
                    for snippet in snippets where seen.insert(ImportKey(snippet)).inserted {
                        created.append(try createUnlocked(snippet))
                    }
                    return created
                } catch {
                    for record in created.reversed() {
                        try? FileManager.default.removeItem(at: record.fileURL)
                    }
                    throw error
                }
            }
        }
    }

    func save(
        _ snippet: Snippet,
        fileURL: URL,
        expectedRevision: SnippetSourceRevision
    ) throws(RepositoryError) -> StoredSnippet {
        try directoryLock.withLock { () throws(RepositoryError) -> StoredSnippet in
            try mappedError(at: fileURL) {
                let fileURL = try validatedFileURL(fileURL)
                let content = SnippetMarkdownSerializer.serialize(snippet)
                return try coordinatedMutation(at: fileURL, options: .forReplacing) { coordinatedURL in
                    mutationHooks.beforeRevalidation(.save, coordinatedURL)
                    let mutationURL = try validatedFileURL(coordinatedURL)
                    let actualRevision = try revision(at: mutationURL)
                    guard actualRevision == expectedRevision else {
                        throw RepositoryError.conflict(
                            fileURL: fileURL,
                            expected: expectedRevision,
                            actual: actualRevision)
                    }
                    try Data(content.utf8).write(to: mutationURL, options: .atomic)
                    return StoredSnippet(
                        fileURL: fileURL,
                        snippet: snippet,
                        sourceRevision: SnippetSourceRevision(content: content))
                }
            }
        }
    }

    func delete(
        fileURL: URL,
        expectedRevision: SnippetSourceRevision
    ) throws(RepositoryError) {
        try directoryLock.withLock { () throws(RepositoryError) in
            try mappedError(at: fileURL) {
                let fileURL = try validatedFileURL(fileURL)
                try coordinatedMutation(at: fileURL, options: .forDeleting) { coordinatedURL in
                    mutationHooks.beforeRevalidation(.delete, coordinatedURL)
                    let mutationURL = try validatedFileURL(coordinatedURL)
                    let actualRevision = try revision(at: mutationURL)
                    guard actualRevision == expectedRevision else {
                        throw RepositoryError.conflict(
                            fileURL: fileURL,
                            expected: expectedRevision,
                            actual: actualRevision)
                    }
                    try FileManager.default.removeItem(at: mutationURL)
                }
            }
        }
    }

    // MARK: - Sync

    /// Each snippet file's bytes by file name, which is a snippet's identity across Macs.
    func files() throws(RepositoryError) -> [String: Data] {
        try directoryLock.withLock { () throws(RepositoryError) -> [String: Data] in
            try mappedError(at: snippetsDirectory) {
                var files: [String: Data] = [:]
                for fileURL in try markdownFiles(in: snippetsDirectory) {
                    files[fileURL.lastPathComponent] = try Data(contentsOf: fileURL)
                }
                return files
            }
        }
    }

    func write(fileName: String, contents: Data) throws(RepositoryError) {
        try directoryLock.withLock { () throws(RepositoryError) in
            let fileURL = snippetsDirectory.appendingPathComponent(fileName)
            try mappedError(at: fileURL) {
                try ensureSnippetsDirectory()
                let fileURL = try validatedFileURL(fileURL)
                try coordinatedMutation(at: fileURL, options: .forReplacing) { coordinatedURL in
                    try contents.write(to: try validatedFileURL(coordinatedURL), options: .atomic)
                }
            }
        }
    }

    func apply(writing files: [String: Data], trashing names: Set<String>) throws(RepositoryError) {
        for (name, contents) in files { try write(fileName: name, contents: contents) }
        for name in names { try trash(fileName: name) }
    }

    /// Deleted on another Mac, so it goes to the Trash here rather than vanishing.
    func trash(fileName: String) throws(RepositoryError) {
        try directoryLock.withLock { () throws(RepositoryError) in
            let fileURL = snippetsDirectory.appendingPathComponent(fileName)
            try mappedError(at: fileURL) {
                let fileURL = try validatedFileURL(fileURL)
                guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
                try coordinatedMutation(at: fileURL, options: .forDeleting) { coordinatedURL in
                    try FileManager.default.trashItem(
                        at: try validatedFileURL(coordinatedURL), resultingItemURL: nil)
                }
            }
        }
    }

    /// Moves a file to the next free name beside it, so a different one can take its name.
    func setAside(fileName: String) throws(RepositoryError) {
        try directoryLock.withLock { () throws(RepositoryError) in
            let fileURL = snippetsDirectory.appendingPathComponent(fileName)
            try mappedError(at: fileURL) {
                let fileURL = try validatedFileURL(fileURL)
                let base = fileURL.deletingPathExtension().lastPathComponent
                var suffix = 2
                var destination = snippetsDirectory.appendingPathComponent("\(base)-\(suffix).md")
                while FileManager.default.fileExists(atPath: destination.path) {
                    suffix += 1
                    destination = snippetsDirectory.appendingPathComponent("\(base)-\(suffix).md")
                }
                try coordinatedMutation(at: fileURL, options: .forMoving) { coordinatedURL in
                    try FileManager.default.moveItem(
                        at: try validatedFileURL(coordinatedURL), to: destination)
                }
            }
        }
    }

    /// Only has to guarantee the folder exists; intermediates cover the channel directory too.
    private func ensureSnippetsDirectory() throws {
        try FileManager.default.createDirectory(
            at: snippetsDirectory, withIntermediateDirectories: true)
    }

    private func markdownFiles(in directory: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        )
        .filter { $0.pathExtension.lowercased() == "md" }
        .filter(Self.isLoadableFile)
        .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    // Keeps a directory or device node named `*.md` out; only non-files pay for resolving.
    private static func isLoadableFile(_ url: URL) -> Bool {
        if (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true { return true }
        return
            (try? url.resolvingSymlinksInPath()
            .resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
    }

    private func createUnlocked(_ snippet: Snippet) throws -> StoredSnippet {
        let content = SnippetMarkdownSerializer.serialize(snippet)
        var suffix = 1

        while true {
            let fileURL = uniqueFileURL(
                for: snippet.name,
                suffix: suffix,
                in: snippetsDirectory)
            do {
                try writeNewFileAtomically(Data(content.utf8), to: fileURL)
                return StoredSnippet(
                    fileURL: fileURL,
                    snippet: snippet,
                    sourceRevision: SnippetSourceRevision(content: content))
            } catch {
                if FileManager.default.fileExists(atPath: fileURL.path) {
                    suffix += 1
                    continue
                }
                throw error
            }
        }
    }

    private func writeNewFileAtomically(_ data: Data, to fileURL: URL) throws {
        let temporaryURL = fileURL.deletingLastPathComponent().appendingPathComponent(
            ".\(fileURL.lastPathComponent).\(UUID().uuidString).tmp")
        do {
            try data.write(to: temporaryURL, options: .atomic)
            try FileManager.default.moveItem(at: temporaryURL, to: fileURL)
        } catch {
            try? FileManager.default.removeItem(at: temporaryURL)
            throw error
        }
    }

    private func uniqueFileURL(for name: String, suffix: Int, in directory: URL) -> URL {
        let base = SnippetMarkdownSerializer.slug(for: name)
        let filename = suffix == 1 ? "\(base).md" : "\(base)-\(suffix).md"
        return directory.appendingPathComponent(filename)
    }

    private func validatedFileURL(_ fileURL: URL) throws -> URL {
        let standardized = fileURL.standardizedFileURL
        let parentPath = standardized.deletingLastPathComponent().resolvingSymlinksInPath().path
        let snippetsPath = snippetsDirectory.standardizedFileURL.resolvingSymlinksInPath().path
        guard parentPath == snippetsPath,
            standardized.pathExtension.lowercased() == "md"
        else {
            throw RepositoryError.invalidFileLocation(fileURL)
        }
        return standardized
    }

    private func revision(at fileURL: URL) throws -> SnippetSourceRevision {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            throw RepositoryError.fileNotFound(fileURL)
        }
        let content = try String(contentsOf: fileURL, encoding: .utf8)
        return SnippetSourceRevision(content: content)
    }

    private func recordOrder(_ lhs: StoredSnippet, _ rhs: StoredSnippet) -> Bool {
        let comparison = lhs.snippet.name.localizedCaseInsensitiveCompare(rhs.snippet.name)
        if comparison != .orderedSame { return comparison == .orderedAscending }
        return lhs.id < rhs.id
    }

    private func coordinatedMutation<Value>(
        at fileURL: URL,
        options: NSFileCoordinator.WritingOptions,
        _ mutation: (URL) throws -> Value
    ) throws -> Value {
        let fileCoordinator = NSFileCoordinator(filePresenter: nil)
        var coordinationError: NSError?
        var result: Result<Value, Error>?
        fileCoordinator.coordinate(
            writingItemAt: fileURL,
            options: options,
            error: &coordinationError
        ) { coordinatedURL in
            result = Result { try mutation(coordinatedURL) }
        }
        if let result { return try result.get() }
        if let coordinationError { throw coordinationError }
        throw CocoaError(.fileWriteUnknown)
    }

    private func mappedError<Value>(
        at fileURL: URL,
        _ operation: () throws -> Value
    ) throws(RepositoryError) -> Value {
        do {
            return try operation()
        } catch let error as RepositoryError {
            throw error
        } catch {
            throw .io(fileURL: fileURL, message: error.localizedDescription)
        }
    }

}
