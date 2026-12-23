import Foundation
import SQLite3

// Spelled as the C macro in sqlite3.h, which isn't imported into Swift.
private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

struct ClipboardItem: Identifiable, Hashable, Sendable {
    enum Kind: String, Sendable { case text, image, file }

    let id: UUID
    let kind: Kind
    /// The copied text, or for a `.file` entry the absolute path — which is what FTS indexes.
    let text: String?
    /// Absolute path on disk; only files under `imagesDir` are ours to delete.
    let imagePath: String?
    let createdAt: Date
    /// Bundle ID of the app frontmost when the copy was captured (see `ClipboardManager.poll`).
    let sourceBundleID: String?
    /// When the entry was pinned; pins lead the list and are exempt from pruning.
    let pinnedAt: Date?

    var isPinned: Bool { pinnedAt != nil }

    /// The referenced path, so no call site re-derives a file entry's meaning from `text`.
    var filePath: String? { kind == .file ? text : nil }

    /// What Paste as Plain Text writes: the text, or a file's path in place of the file.
    var plainText: String? { kind == .image ? nil : text }

    /// Whether Copy Text (⇧⌘T) applies: a captured image, or an image file copied in Finder.
    var offersTextExtraction: Bool {
        switch kind {
        case .image: return imagePath != nil
        case .file: return filePath.map { ClipboardFileKind.of(path: $0) == .image } ?? false
        case .text: return false
        }
    }

    var offersQuickLook: Bool {
        guard let path = imagePath ?? filePath else { return false }
        return QuickLookPolicy.supports(URL(filePath: path, directoryHint: .inferFromPath))
    }

    init(text: String, sourceBundleID: String?) {
        self.init(
            id: UUID(), kind: .text, text: text, imagePath: nil, createdAt: Date(),
            sourceBundleID: sourceBundleID)
    }

    init(imagePath: String, createdAt: Date = Date(), sourceBundleID: String?) {
        self.init(
            id: UUID(), kind: .image, text: nil, imagePath: imagePath, createdAt: createdAt,
            sourceBundleID: sourceBundleID)
    }

    /// Referenced where it lies: `imagePath` stays nil, keeping an unowned file from `deleteBlob`.
    init(filePath: String, createdAt: Date = Date(), sourceBundleID: String?) {
        self.init(
            id: UUID(), kind: .file, text: filePath, imagePath: nil, createdAt: createdAt,
            sourceBundleID: sourceBundleID)
    }

    init(
        id: UUID, kind: Kind, text: String?, imagePath: String?, createdAt: Date,
        sourceBundleID: String?, pinnedAt: Date? = nil
    ) {
        self.id = id
        self.kind = kind
        self.text = text
        self.imagePath = imagePath
        self.createdAt = createdAt
        self.sourceBundleID = sourceBundleID
        self.pinnedAt = pinnedAt
    }

    /// Copy with the two fields the store rewrites; the pin is always stated outright.
    func with(createdAt: Date? = nil, pinnedAt: Date?) -> ClipboardItem {
        ClipboardItem(
            id: id, kind: kind, text: text, imagePath: imagePath,
            createdAt: createdAt ?? self.createdAt, sourceBundleID: sourceBundleID,
            pinnedAt: pinnedAt)
    }

    /// Case-insensitive substring match: how the store filters without FTS.
    func matches(_ query: String) -> Bool {
        text?.localizedCaseInsensitiveContains(query) ?? false
    }
}

/// Retention in days; `forever` is -1, so an unset key (0) falls through to the default.
enum ClipboardRetention: Int, CaseIterable, Identifiable, Sendable {
    case day = 1
    case week = 7
    case month = 30
    case threeMonths = 90
    case sixMonths = 180
    case year = 365
    case forever = -1

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .day: return String(localized: "1 Day")
        case .week: return String(localized: "1 Week")
        case .month: return String(localized: "1 Month")
        case .threeMonths: return String(localized: "3 Months")
        case .sixMonths: return String(localized: "6 Months")
        case .year: return String(localized: "1 Year")
        case .forever: return String(localized: "Forever")
        }
    }

    var maxAge: TimeInterval {
        self == .forever ? .greatestFiniteMagnitude : TimeInterval(rawValue) * 86_400
    }
}

/// What ↵ does on a clipboard entry; Paste takes the chord the chosen action leaves free.
enum ClipboardDefaultAction: String, CaseIterable, Identifiable, Sendable {
    case paste
    case copy
    case pastePlainText

    var id: String { rawValue }

    var title: String {
        switch self {
        case .paste: return String(localized: "Paste")
        case .copy: return String(localized: "Copy to Clipboard")
        case .pastePlainText: return String(localized: "Paste as Plain Text")
        }
    }

    /// What `chord` runs on `item` with this as the default; nil when it has no text to paste.
    func action(for chord: ClipboardChord, on item: ClipboardItem) -> Self? {
        let hasPlainText = item.plainText != nil
        // An image has no text, so a plain-text default pastes it as it is.
        let resolved: Self = self == .pastePlainText && !hasPlainText ? .paste : self
        let action: Self =
            switch chord {
            case .return: resolved
            case resolved.ownChord: .paste
            case .command: .copy
            case .controlCommand: .pastePlainText
            }
        return action == .pastePlainText && !hasPlainText ? nil : action
    }

    /// The chord an action answers while Paste is the default.
    private var ownChord: ClipboardChord {
        switch self {
        case .paste: .return
        case .copy: .command
        case .pastePlainText: .controlCommand
        }
    }
}

/// The ↵ chords a default reorders; ⌥↵ always pastes, so it is not one of them.
enum ClipboardChord: CaseIterable, Sendable {
    case `return`
    case command
    case controlCommand

    var label: String {
        switch self {
        case .return: "↵"
        case .command: "⌘↵"
        case .controlCommand: "⌃⌘↵"
        }
    }
}

@MainActor
@Observable
final class ClipboardStore {
    enum UpdateError: Error { case tooLong, writeFailed }

    /// Newest-first with pins in place, every pin resident. docs/features/clipboard.md
    private(set) var items: [ClipboardItem] = [] {
        didSet {
            if !textSearchMatches.isEmpty {
                let current = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { _, new in new })
                textSearchMatches = textSearchMatches.map { current[$0.id] ?? $0 }
            }
            invalidateSearch(preservingMatches: true)
            onItemsChanged?()
        }
    }
    @ObservationIgnored var onItemsChanged: (() -> Void)?
    @ObservationIgnored var onSearchResultsChanged: ((String, [ClipboardItem], [ClipboardItem]) -> Void)?
    /// Rotated whenever the history is replaced, so a helper's late answer lands on nothing.
    @ObservationIgnored private(set) var extractionGeneration = UUID()
    @ObservationIgnored private(set) var captureGeneration = UUID()
    /// The only thing a view observes for search freshness; `items` cannot speak for OCR.
    private var searchRevision = 0
    @ObservationIgnored private(set) var textSearchEnabled = false
    @ObservationIgnored private var textSearchActive = true
    @ObservationIgnored private(set) var textSearchTask: Task<Void, Never>?
    @ObservationIgnored private var textSearchNeedsRefresh = false
    @ObservationIgnored private var textSearchQuery: String?
    @ObservationIgnored private var textSearchFilter: ClipboardFilter?
    @ObservationIgnored private var textSearchRequest: UUID?
    @ObservationIgnored private var textSearchMatches: [ClipboardItem] = []

    var maxAge: TimeInterval = ClipboardRetention.threeMonths.maxAge
    /// Set when `open` discarded an unreadable file; iCloud Sync clears it after merging again.
    var wasRebuilt = false

    /// One-entry memo so repeated renders reuse the FTS result; cleared when `items` changes.
    @ObservationIgnored private var searchCache:
        (query: String, filter: ClipboardFilter, result: [ClipboardItem])?
    /// Same memo for the empty query, so the pinned split runs once per mutation.
    @ObservationIgnored private var orderedCache: [ClipboardItem]?

    /// Longest text history holds; a longer copy is skipped, since truncation would lose the tail.
    nonisolated static let maxTextLength = 32_000
    nonisolated private static let memoryWindow = 1000
    /// The most unpinned rows any one query answers with, ordinary and OCR-only alike.
    nonisolated private static let searchLimit = 200
    /// Long enough to outlast a sync merge, which holds the write lock on its own connection.
    nonisolated private static let busyTimeout: Int32 = 5_000
    /// Above every row, which is what keeps rowid order the history's recency.
    nonisolated private static let nextRowID = "(SELECT COALESCE(MAX(rowid), 0) + 1 FROM items)"

    nonisolated private static let insertSQL = """
        INSERT INTO items(id, kind, text, image_path, created_at, source_app, pinned_at)
        VALUES(?,?,?,?,?,?,?)
        """
    nonisolated private static let upsertSQL = """
        \(insertSQL)
        ON CONFLICT(id) DO UPDATE SET
          created_at = excluded.created_at, pinned_at = excluded.pinned_at
        """

    private static let schema = """
        CREATE TABLE IF NOT EXISTS items(
          id TEXT NOT NULL UNIQUE,
          kind TEXT NOT NULL,
          text TEXT,
          image_path TEXT,
          created_at REAL NOT NULL,
          source_app TEXT,
          pinned_at REAL
        );
        CREATE INDEX IF NOT EXISTS items_created_at ON items(created_at);
        CREATE INDEX IF NOT EXISTS items_pinned_at ON items(pinned_at) WHERE pinned_at IS NOT NULL;
        CREATE VIRTUAL TABLE IF NOT EXISTS items_fts USING fts5(
          text, content='items', content_rowid='rowid', tokenize='trigram'
        );
        CREATE TRIGGER IF NOT EXISTS items_ai AFTER INSERT ON items BEGIN
          INSERT INTO items_fts(rowid, text) VALUES(new.rowid, new.text);
        END;
        CREATE TRIGGER IF NOT EXISTS items_ad AFTER DELETE ON items BEGIN
          INSERT INTO items_fts(items_fts, rowid, text) VALUES('delete', old.rowid, old.text);
        END;
        CREATE TRIGGER IF NOT EXISTS items_au AFTER UPDATE OF rowid, text ON items BEGIN
          INSERT INTO items_fts(items_fts, rowid, text) VALUES('delete', old.rowid, old.text);
          INSERT INTO items_fts(rowid, text) VALUES(new.rowid, new.text);
        END;
        """

    private static let extractionSchema = """
        CREATE TABLE IF NOT EXISTS item_text(
          item_id TEXT NOT NULL UNIQUE, text TEXT NOT NULL
        );
        CREATE VIRTUAL TABLE IF NOT EXISTS item_text_fts USING fts5(
          text, content='item_text', content_rowid='rowid', tokenize='trigram'
        );
        CREATE TRIGGER IF NOT EXISTS item_text_ai AFTER INSERT ON item_text BEGIN
          INSERT INTO item_text_fts(rowid, text) VALUES(new.rowid, new.text);
        END;
        CREATE TRIGGER IF NOT EXISTS item_text_ad AFTER DELETE ON item_text BEGIN
          INSERT INTO item_text_fts(item_text_fts, rowid, text)
            VALUES('delete', old.rowid, old.text);
        END;
        CREATE TRIGGER IF NOT EXISTS items_extract_ad AFTER DELETE ON items BEGIN
          DELETE FROM item_text WHERE item_id = old.id;
        END;
        CREATE TABLE IF NOT EXISTS item_text_failures(
          item_id TEXT NOT NULL UNIQUE, attempts INTEGER NOT NULL, retry_at REAL NOT NULL
        );
        CREATE TRIGGER IF NOT EXISTS items_extract_failure_ad AFTER DELETE ON items BEGIN
          DELETE FROM item_text_failures WHERE item_id = old.id;
        END;
        CREATE INDEX IF NOT EXISTS items_extract_candidates ON items(kind)
          WHERE kind IN ('image', 'file');
        """

    /// Internal, not private: a backup names both to stream the table and adopt its blobs.
    let imagesDir: URL
    let dbURL: URL
    @ObservationIgnored private var db: OpaquePointer?
    @ObservationIgnored private var insertStmt: OpaquePointer?
    @ObservationIgnored private var loadStmt: OpaquePointer?
    @ObservationIgnored private var windowFloorStmt: OpaquePointer?
    @ObservationIgnored private var searchStmt: OpaquePointer?
    @ObservationIgnored private var deleteByIDStmt: OpaquePointer?
    @ObservationIgnored private var pinStmt: OpaquePointer?
    @ObservationIgnored private var staleImagesStmt: OpaquePointer?
    @ObservationIgnored private var deleteStaleStmt: OpaquePointer?

    /// `directory` defaults to the per-channel store; a suite passes a throwaway one.
    init(directory: URL? = nil, opensDatabase: Bool = true) {
        let base = directory ?? Self.defaultDirectory
        imagesDir = base.appendingPathComponent("images", isDirectory: true)
        dbURL = base.appendingPathComponent("clipboard.sqlite3")
        if opensDatabase { open() }
    }

    /// Idempotent, so the coordinator can re-open the file when the feature is switched back on.
    func open() {
        guard db == nil else { return }
        try? FileManager.default.createDirectory(at: imagesDir, withIntermediateDirectories: true)
        if openDatabase() { return }
        // Captured, not authored: discard a corrupt or outdated database and start over.
        closeDatabase()
        for suffix in ["", "-wal", "-shm"] {
            try? FileManager.default.removeItem(atPath: dbURL.path + suffix)
        }
        wasRebuilt = true
        if !openDatabase() { closeDatabase() }
    }

    var isOpen: Bool { db != nil }

    /// Every accessor is statement-guarded, so a closed store answers as an empty history.
    func close() {
        setTextSearchEnabled(false)
        extractionGeneration = UUID()
        captureGeneration = UUID()
        closeDatabase()
        items = []
    }

    /// Application Support, not Caches: a history the OS may reclaim is not a history.
    private static var defaultDirectory: URL {
        let bundleID = Bundle.main.bundleIdentifier ?? "com.abueammar.tinycast"
        return FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(bundleID, isDirectory: true)
    }

    // Isolated so teardown may touch the main-actor pointers; the release is already on main.
    isolated deinit {
        textSearchTask?.cancel()
        closeDatabase()
    }

    func load() {
        invalidateSearch()
        extractionGeneration = UUID()
        guard let stmt = loadStmt else { return }
        sqlite3_bind_int64(stmt, 1, windowFloor())
        var loaded: [ClipboardItem] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let item = Self.row(stmt) { loaded.append(item) }
        }
        sqlite3_reset(stmt)
        sqlite3_clear_bindings(stmt)
        items = loaded
        ImageDerivative.removeOrphans(in: imagesDir)
        // Age passes while the app isn't running; insert-time pruning alone can't catch that.
        enforceLimits()
    }

    func enforceLimits() {
        prune()
    }

    /// The floor rowid `loadStmt` reads from; 0 means no floor, so load everything.
    private func windowFloor() -> sqlite3_int64 {
        guard let stmt = windowFloorStmt else { return 0 }
        defer {
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)
        }
        sqlite3_bind_int(stmt, 1, Int32(Self.memoryWindow - 1))
        return sqlite3_step(stmt) == SQLITE_ROW ? sqlite3_column_int64(stmt, 0) : 0
    }

    func addText(_ text: String, sourceBundleID: String?) {
        if items.first?.kind == .text, items.first?.text == text { return }
        insert(ClipboardItem(text: text, sourceBundleID: sourceBundleID))
    }

    /// One row per file. Batched, so a multi-file copy prunes once rather than once per file.
    func addFiles(_ paths: [String], sourceBundleID: String?) {
        // Only a single file can be a ⌘C repeat, which is the case `addText` also guards.
        if paths.count == 1, items.first?.kind == .file, items.first?.text == paths[0] { return }
        for path in paths {
            let item = ClipboardItem(filePath: path, sourceBundleID: sourceBundleID)
            if let stmt = insertStmt { Self.bindAndInsert(stmt, item) }
            items.insert(item, at: 0)
            trimWindow()
        }
        prune()
    }

    func addImage(_ data: Data, sourceBundleID: String?, capture: UUID) {
        guard capture == captureGeneration else { return }
        let url = imagesDir.appendingPathComponent(UUID().uuidString + ".png")
        let item = ClipboardItem(imagePath: url.path, sourceBundleID: sourceBundleID)
        // The blob write is multi-MB I/O; only the row insert returns to the main actor.
        Task.detached(priority: .utility) { [weak self] in
            guard (try? data.write(to: url, options: .atomic)) != nil else { return }
            await self?.insertCapture(item, from: capture)
        }
    }

    private func insertCapture(_ item: ClipboardItem, from capture: UUID) {
        guard capture == captureGeneration else {
            deleteBlob(item)
            return
        }
        insert(item)
    }

    /// The ids that didn't land, so iCloud Sync tries them again.
    func applySynced(
        _ arrivals: [ClipboardItem], images: [String: Data], removing removed: Set<UUID>
    ) async -> Set<UUID> {
        guard isOpen else { return Set(arrivals.map(\.id)).union(removed) }
        let failed = await Self.writeSynced(
            arrivals, images: images, removing: removed, inDatabaseAt: dbURL, imagesDir: imagesDir)
        if isOpen { load() }
        return failed
    }

    /// Bulk-insert from an import: original timestamps, external image paths, deduped.
    @discardableResult
    func importEntries(_ entries: [ClipboardItem]) async -> Int? {
        let inserted = await Self.importByDate(entries, inDatabaseAt: dbURL)
        if !Task.isCancelled, isOpen, let inserted, inserted > 0 { load() }
        return inserted
    }

    @concurrent
    private static func importByDate(_ entries: [ClipboardItem], inDatabaseAt url: URL) async -> Int? {
        guard !Task.isCancelled else { return nil }
        // Oldest first so newest ends up with the highest rowid (load orders by rowid DESC).
        return importStoredItems(inDatabaseAt: url, entries.sorted { $0.createdAt < $1.createdAt })
    }

    func promote(_ item: ClipboardItem) {
        // A pinned row holds its place, so re-recencying it would rewrite for no change.
        guard !item.isPinned, items.first?.id != item.id else { return }
        reinsert(item.with(createdAt: Date(), pinnedAt: nil))
    }

    func togglePinned(_ item: ClipboardItem) {
        if item.isPinned { unpin(item) } else { pin(item) }
    }

    func updateText(_ text: String, of item: ClipboardItem) throws(UpdateError) -> ClipboardItem? {
        guard item.kind == .text else { return nil }
        guard text.count <= Self.maxTextLength else { throw .tooLong }
        guard let stmt = prepare("UPDATE items SET text = ?1 WHERE id = ?2") else {
            throw .writeFailed
        }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, text, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 2, item.id.uuidString, -1, SQLITE_TRANSIENT)
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw .writeFailed }
        guard sqlite3_changes(db) > 0 else { return nil }
        let index = items.firstIndex { $0.id == item.id }
        let current = index.map { items[$0] } ?? item
        let edited = ClipboardItem(
            id: current.id, kind: .text, text: text, imagePath: nil, createdAt: current.createdAt,
            sourceBundleID: current.sourceBundleID, pinnedAt: current.pinnedAt)
        if let index {
            items[index] = edited
        } else {
            // An FTS hit past the memory window: only the memo still holds the old text.
            invalidateSearch()
            searchRevision += 1
        }
        return edited
    }

    func remove(_ item: ClipboardItem) {
        textSearchMatches.removeAll { $0.id == item.id }
        if let stmt = deleteByIDStmt {
            sqlite3_bind_text(stmt, 1, item.id.uuidString, -1, SQLITE_TRANSIENT)
            sqlite3_step(stmt)
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)
        }
        items.removeAll { $0.id == item.id }
        deleteBlob(item)
    }

    /// A pin is a deliberate keep, so it outlives the bulk clear; `remove` is the way to drop one.
    func clearAll() {
        invalidateSearch()
        extractionGeneration = UUID()
        captureGeneration = UUID()
        // RETURNING hands back the deleted blobs in the same pass, so no separate SELECT is needed.
        if db != nil,
            let stmt = prepare("DELETE FROM items WHERE pinned_at IS NULL RETURNING image_path")
        {
            var orphaned: [String] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                if let path = Self.columnString(stmt, 0), owns(path) { orphaned.append(path) }
            }
            sqlite3_finalize(stmt)
            if !orphaned.isEmpty {
                Task.detached(priority: .utility) {
                    for path in orphaned { Self.removeBlob(atPath: path) }
                }
            }
        }
        // Every pinned row is resident however old, so the window stays whole without a reload.
        items = items.filter(\.isPinned)
    }

    @discardableResult
    func setTextSearchEnabled(_ enabled: Bool) -> Bool {
        guard enabled != textSearchEnabled else { return true }
        if enabled {
            guard let db, sqlite3_exec(db, Self.extractionSchema, nil, nil, nil) == SQLITE_OK else {
                return false
            }
            sqlite3_exec(db, "DELETE FROM item_text_failures", nil, nil, nil)
            sqlite3_exec(db, "DELETE FROM item_text WHERE text = ''", nil, nil, nil)
        }
        textSearchEnabled = enabled
        extractionGeneration = UUID()
        invalidateSearch()
        searchRevision += 1
        return true
    }

    func nextExtractionItem(now: Date = Date()) -> ClipboardItem? {
        guard textSearchEnabled else { return nil }
        guard
            let stmt = prepare(
                """
                SELECT id, kind, text, image_path, created_at, source_app, pinned_at
                FROM items WHERE kind IN ('image', 'file')
                  AND id NOT IN (SELECT item_id FROM item_text)
                  AND id NOT IN (SELECT item_id FROM item_text_failures
                    WHERE attempts >= 3 OR retry_at > ?1)
                ORDER BY rowid DESC LIMIT 1
                """)
        else { return nil }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_double(stmt, 1, now.timeIntervalSince1970)
        return sqlite3_step(stmt) == SQLITE_ROW ? Self.row(stmt) : nil
    }

    var nextExtractionRetry: Date? {
        guard textSearchEnabled,
            let stmt = prepare(
                "SELECT MIN(retry_at) FROM item_text_failures WHERE attempts < 3")
        else { return nil }
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW, sqlite3_column_type(stmt, 0) != SQLITE_NULL else {
            return nil
        }
        return Date(timeIntervalSince1970: sqlite3_column_double(stmt, 0))
    }

    func recordExtractionFailure(for item: ClipboardItem, generation: UUID, retryAt: Date) {
        guard textSearchEnabled, generation == extractionGeneration,
            let stmt = prepare(
                """
                INSERT INTO item_text_failures(item_id, attempts, retry_at)
                SELECT id, 1, ?2 FROM items WHERE id = ?1
                ON CONFLICT(item_id) DO UPDATE SET attempts = attempts + 1, retry_at = excluded.retry_at
                """)
        else { return }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, item.id.uuidString, -1, SQLITE_TRANSIENT)
        sqlite3_bind_double(stmt, 2, retryAt.timeIntervalSince1970)
        sqlite3_step(stmt)
    }

    /// Selects the row rather than naming it, so an item deleted mid-recognition stays deleted.
    @discardableResult
    func setExtractedText(_ text: String, for item: ClipboardItem, generation: UUID) -> Bool {
        guard textSearchEnabled, generation == extractionGeneration,
            let stmt = prepare(
                """
                INSERT OR IGNORE INTO item_text(item_id, text)
                SELECT id, ?2 FROM items WHERE id = ?1 AND kind IN ('image', 'file')
                """)
        else { return false }
        sqlite3_bind_text(stmt, 1, item.id.uuidString, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 2, text, -1, SQLITE_TRANSIENT)
        let stored = sqlite3_step(stmt) == SQLITE_DONE && sqlite3_changes(db) > 0
        sqlite3_finalize(stmt)
        guard stored else { return false }
        if let stmt = prepare("DELETE FROM item_text_failures WHERE item_id = ?1") {
            sqlite3_bind_text(stmt, 1, item.id.uuidString, -1, SQLITE_TRANSIENT)
            sqlite3_step(stmt)
            sqlite3_finalize(stmt)
        }
        invalidateSearch(preservingMatches: true)
        searchRevision += 1
        return true
    }

    /// Only an owned blob is immutable and ours, so only it may grow downscaled copies.
    func ownsImage(of item: ClipboardItem) -> Bool {
        item.imagePath.map(owns) ?? false
    }

    func item(id: UUID) -> ClipboardItem? {
        guard
            let stmt = prepare(
                """
                SELECT id, kind, text, image_path, created_at, source_app, pinned_at
                FROM items WHERE id = ?
                """)
        else { return nil }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, id.uuidString, -1, SQLITE_TRANSIENT)
        return sqlite3_step(stmt) == SQLITE_ROW ? Self.row(stmt) : nil
    }

    func imageURL(for item: ClipboardItem) -> URL? {
        guard let path = item.imagePath else { return nil }
        return URL(filePath: path, directoryHint: .inferFromPath)
    }

    func fileURL(for item: ClipboardItem) -> URL? {
        guard let path = item.filePath else { return nil }
        return URL(filePath: path, directoryHint: .inferFromPath)
    }

    /// Display order for `query` under `filter`: pinned entries first, each block newest-first.
    func search(_ query: String, filter: ClipboardFilter) -> [ClipboardItem] {
        // Load-bearing: a settled OCR query changes the answer without `items` changing.
        _ = searchRevision
        let q = query.trimmingCharacters(in: .whitespaces)
        updateTextSearch(q, filter: filter)
        // The filter joins the key: `rows` rebuilds per render, so a query-only memo goes stale.
        if let searchCache, searchCache.query == q, searchCache.filter == filter {
            return searchCache.result
        }
        // Filtering after the split leaves a matching pin in the Pinned section, in pin order.
        let result = filter.apply(to: unfiltered(q, filter: filter))
        searchCache = (q, filter, result)
        return result
    }

    /// Row index of `item` as currently listed, so the palette can follow a row that moved.
    func rowIndex(of item: ClipboardItem, in query: String, filter: ClipboardFilter) -> Int? {
        search(query, filter: filter).firstIndex { $0.id == item.id }
    }

    /// The Nth visible pinned entry under `query` and `filter`, where 0 is the first pinned row.
    func pinnedItem(at index: Int, in query: String, filter: ClipboardFilter) -> ClipboardItem? {
        guard index >= 0 else { return nil }
        return search(query, filter: filter).prefix(while: \.isPinned).dropFirst(index).first
    }

    /// Where a reset lands: past the pins to the newest clip, or on the first match once typed.
    func landingIndex(in query: String, filter: ClipboardFilter) -> Int {
        guard query.trimmingCharacters(in: .whitespaces).isEmpty else { return 0 }
        return search(query, filter: filter).firstIndex { !$0.isPinned } ?? 0
    }

    private func unfiltered(_ q: String, filter: ClipboardFilter) -> [ClipboardItem] {
        guard !q.isEmpty else { return orderedItems }
        // Pins are matched in memory: all resident, and the LIMIT would otherwise drop one.
        let ordinary = pinnedItems.filter { $0.matches(q) } + runSearch(q).filter { !$0.isPinned }
        guard !textSearchMatches.isEmpty else { return ordinary }
        let ordinaryIDs = Set(ordinary.map(\.id))
        let additional = textSearchMatches.filter { !ordinaryIDs.contains($0.id) }
        let pins = (ordinary + additional).filter(\.isPinned)
            .sorted { ($0.pinnedAt ?? .distantFuture) < ($1.pinnedAt ?? .distantFuture) }
        let unpinned = ordinary.filter { !$0.isPinned }
        // OCR-only rows fill what is left of the budget the FTS `LIMIT` gives ordinary ones.
        let remaining = max(0, Self.searchLimit - filter.apply(to: unpinned).count)
        // `Array(…)` spelled out: left open, `prefix` resolves as `Sequence` and the chain fails.
        let extra = Array(filter.apply(to: additional.filter { !$0.isPinned }).prefix(remaining))
        return pins + unpinned + extra
    }

    private func runSearch(_ q: String) -> [ClipboardItem] {
        // Trigram FTS needs ≥3 characters; shorter queries filter the in-memory window.
        guard let stmt = searchStmt, q.count >= 3 else { return fallbackSearch(q) }
        let match = "\"" + q.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        sqlite3_bind_text(stmt, 1, match, -1, SQLITE_TRANSIENT)
        var results: [ClipboardItem] = []
        var status = sqlite3_step(stmt)
        while status == SQLITE_ROW {
            if let item = Self.row(stmt) { results.append(item) }
            status = sqlite3_step(stmt)
        }
        sqlite3_reset(stmt)
        sqlite3_clear_bindings(stmt)
        return status == SQLITE_DONE ? results : fallbackSearch(q)
    }

    private func invalidateSearch(preservingMatches: Bool = false) {
        searchCache = nil
        orderedCache = nil
        textSearchTask?.cancel()
        textSearchTask = nil
        textSearchRequest = nil
        textSearchNeedsRefresh = preservingMatches && textSearchQuery != nil
        if !preservingMatches {
            textSearchQuery = nil
            textSearchFilter = nil
            textSearchMatches = []
        }
    }

    func setTextSearchActive(_ active: Bool) {
        guard textSearchActive != active else { return }
        textSearchActive = active
        guard textSearchEnabled else { return }
        invalidateSearch()
        searchRevision += 1
    }

    private func updateTextSearch(_ query: String, filter: ClipboardFilter) {
        guard textSearchEnabled, textSearchActive, !query.isEmpty,
            filter == .all || filter == .image || filter == .file
        else {
            if textSearchQuery != nil { invalidateSearch() }
            return
        }
        guard textSearchQuery != query || textSearchFilter != filter || textSearchNeedsRefresh else { return }
        invalidateSearch(preservingMatches: textSearchQuery == query && textSearchFilter == filter)
        textSearchNeedsRefresh = false
        textSearchQuery = query
        textSearchFilter = filter
        let request = UUID()
        textSearchRequest = request
        let url = dbURL
        let residentIDs = query.count < 3 ? Set(items.map(\.id)) : nil
        textSearchTask = Task(priority: .userInitiated) { [weak self] in
            let worker = Task.detached(priority: .userInitiated) {
                Self.extractedMatches(in: url, query: query, filter: filter, residentIDs: residentIDs)
            }
            let matches = await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }
            guard !Task.isCancelled, let self, self.textSearchRequest == request else { return }
            let previous = self.searchCache
            self.textSearchMatches = matches
            self.textSearchTask = nil
            self.searchCache = nil
            self.searchRevision += 1
            if let previous, previous.query == query {
                let current = self.search(query, filter: previous.filter)
                self.onSearchResultsChanged?(query, previous.result, current)
            }
        }
    }

    nonisolated private static func extractedMatches(
        in url: URL, query: String, filter: ClipboardFilter, residentIDs: Set<UUID>?
    ) -> [ClipboardItem] {
        var db: OpaquePointer?
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else {
            sqlite3_close_v2(db)
            return []
        }
        defer { sqlite3_close_v2(db) }
        sqlite3_exec(db, "PRAGMA cache_size=-2048", nil, nil, nil)
        sqlite3_progress_handler(db, 1000, { _ in Task.isCancelled ? 1 : 0 }, nil)
        let isShort = query.count < 3
        let kind = filter == .image ? "i.kind = 'image'" : filter == .file ? "i.kind = 'file'" : "1"
        let columns = "i.id, i.kind, i.text, i.image_path, i.created_at, i.source_app, i.pinned_at"
        let sql =
            isShort
            ? """
            SELECT \(columns), t.text FROM item_text t JOIN items i ON i.id = t.item_id
            WHERE \(kind) AND (i.pinned_at IS NOT NULL OR i.rowid >= COALESCE(
              (SELECT rowid FROM items WHERE pinned_at IS NULL ORDER BY rowid DESC LIMIT 1 OFFSET \(memoryWindow - 1)), 0))
            ORDER BY i.pinned_at IS NULL, i.pinned_at, i.rowid DESC
            """
            : """
            SELECT * FROM (
              SELECT \(columns), NULL AS recognized, i.rowid AS rid FROM items i
                WHERE i.pinned_at IS NULL AND i.rowid IN (
                SELECT i.rowid FROM item_text_fts f
                  JOIN item_text t ON t.rowid = f.rowid JOIN items i ON i.id = t.item_id
                WHERE item_text_fts MATCH ?1 AND \(kind)
                ORDER BY i.rowid DESC
                LIMIT \(searchLimit) + (SELECT COUNT(*) FROM items WHERE pinned_at IS NOT NULL)
              )
              UNION ALL
              SELECT \(columns), t.text AS recognized, i.rowid AS rid
                FROM items i JOIN item_text t ON t.item_id = i.id
                WHERE i.pinned_at IS NOT NULL AND \(kind)
            ) ORDER BY pinned_at IS NULL, pinned_at, rid DESC
            """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        if !isShort {
            let match = "\"" + query.replacingOccurrences(of: "\"", with: "\"\"") + "\""
            sqlite3_bind_text(stmt, 1, match, -1, SQLITE_TRANSIENT)
        }
        var matches: [ClipboardItem] = []
        var unpinned = 0
        while !Task.isCancelled, sqlite3_step(stmt) == SQLITE_ROW {
            guard let item = row(stmt) else { continue }
            if let residentIDs, !residentIDs.contains(item.id) { continue }
            if isShort || item.isPinned,
                columnString(stmt, 7)?.localizedCaseInsensitiveContains(query) != true
            {
                continue
            }
            matches.append(item)
            if !item.isPinned { unpinned += 1 }
            if unpinned == searchLimit { break }
        }
        return Task.isCancelled ? [] : matches
    }

    // MARK: - Private

    private func fallbackSearch(_ q: String) -> [ClipboardItem] {
        items.filter { $0.matches(q) }
    }

    private var orderedItems: [ClipboardItem] {
        if let orderedCache { return orderedCache }
        let pinned = pinnedItems
        // An unpinned history renders `items` as-is, so it never pays for the split.
        let result = pinned.isEmpty ? items : pinned + items.filter { !$0.isPinned }
        orderedCache = result
        return result
    }

    /// The Pinned section in pin order, so a new pin joins the end rather than the head.
    private var pinnedItems: [ClipboardItem] {
        items.filter(\.isPinned)
            .sorted { ($0.pinnedAt ?? .distantFuture) < ($1.pinnedAt ?? .distantFuture) }
    }

    /// The row keeps its place and gains a stamp, which heads the Pinned section.
    private func pin(_ item: ClipboardItem) {
        let stamp = Date()
        let current = items.first { $0.id == item.id } ?? item
        let pinned = current.with(pinnedAt: stamp)
        if let stmt = pinStmt {
            sqlite3_bind_double(stmt, 1, stamp.timeIntervalSince1970)
            sqlite3_bind_text(stmt, 2, item.id.uuidString, -1, SQLITE_TRANSIENT)
            sqlite3_step(stmt)
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)
        }
        if let index = items.firstIndex(where: { $0.id == item.id }) {
            items[index] = pinned
        } else {
            // Pinned from an FTS hit outside the window, so splice it in by recency.
            let index = items.firstIndex { $0.createdAt < pinned.createdAt } ?? items.count
            items.insert(pinned, at: index)
        }
    }

    /// Unpinning rejoins as the newest entry. See docs/features/clipboard.md#pinned-entries.
    private func unpin(_ item: ClipboardItem) {
        reinsert(item.with(createdAt: Date(), pinnedAt: nil))
    }

    /// Rewrites the row under the same id so it leads; a delete would take its derived text too.
    private func reinsert(_ updated: ClipboardItem) {
        if let stmt = prepare(
            """
            UPDATE items SET rowid = \(Self.nextRowID), created_at = ?1, pinned_at = ?2 WHERE id = ?3
            """)
        {
            sqlite3_bind_double(stmt, 1, updated.createdAt.timeIntervalSince1970)
            if let stamp = updated.pinnedAt {
                sqlite3_bind_double(stmt, 2, stamp.timeIntervalSince1970)
            } else {
                sqlite3_bind_null(stmt, 2)
            }
            sqlite3_bind_text(stmt, 3, updated.id.uuidString, -1, SQLITE_TRANSIENT)
            sqlite3_step(stmt)
            sqlite3_finalize(stmt)
        }
        // Array ops also cover items surfaced by FTS from beyond the in-memory window.
        items.removeAll { $0.id == updated.id }
        items.insert(updated, at: 0)
        trimWindow()
    }

    /// Cap the in-memory window, but never drop a pinned row: those render however old they are.
    private func trimWindow() {
        guard items.count > Self.memoryWindow, let index = items.lastIndex(where: { !$0.isPinned })
        else { return }
        items.remove(at: index)
    }

    private func insert(_ item: ClipboardItem) {
        if let stmt = insertStmt { Self.bindAndInsert(stmt, item) }
        items.insert(item, at: 0)
        trimWindow()
        prune()
    }

    @discardableResult
    nonisolated private static func bindAndInsert(_ stmt: OpaquePointer, _ item: ClipboardItem) -> Bool {
        sqlite3_bind_text(stmt, 1, item.id.uuidString, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 2, item.kind.rawValue, -1, SQLITE_TRANSIENT)
        if let text = item.text {
            sqlite3_bind_text(stmt, 3, text, -1, SQLITE_TRANSIENT)
        } else {
            sqlite3_bind_null(stmt, 3)
        }
        if let path = item.imagePath {
            sqlite3_bind_text(stmt, 4, path, -1, SQLITE_TRANSIENT)
        } else {
            sqlite3_bind_null(stmt, 4)
        }
        sqlite3_bind_double(stmt, 5, item.createdAt.timeIntervalSince1970)
        if let source = item.sourceBundleID {
            sqlite3_bind_text(stmt, 6, source, -1, SQLITE_TRANSIENT)
        } else {
            sqlite3_bind_null(stmt, 6)
        }
        if let pinnedAt = item.pinnedAt {
            sqlite3_bind_double(stmt, 7, pinnedAt.timeIntervalSince1970)
        } else {
            sqlite3_bind_null(stmt, 7)
        }
        let inserted = sqlite3_step(stmt) == SQLITE_DONE
        sqlite3_reset(stmt)
        sqlite3_clear_bindings(stmt)
        return inserted
    }

    private func owns(_ path: String) -> Bool {
        Self.owns(path, in: imagesDir)
    }

    /// Whether a path is inside our images directory; only those are ours to delete.
    nonisolated static func owns(_ path: String, in imagesDir: URL) -> Bool {
        path.hasPrefix(imagesDir.path + "/")
    }

    private func prune() {
        let cutoff = Date().addingTimeInterval(-maxAge)
        textSearchMatches.removeAll { $0.createdAt < cutoff && !$0.isPinned }
        if let imagesStmt = staleImagesStmt, let deleteStmt = deleteStaleStmt {
            sqlite3_bind_double(imagesStmt, 1, cutoff.timeIntervalSince1970)
            var staleOwnedPaths: [String] = []
            while sqlite3_step(imagesStmt) == SQLITE_ROW {
                // Only delete files we own; an external reference just loses its row.
                if let path = Self.columnString(imagesStmt, 0), owns(path) {
                    staleOwnedPaths.append(path)
                }
            }
            sqlite3_reset(imagesStmt)
            sqlite3_clear_bindings(imagesStmt)
            sqlite3_bind_double(deleteStmt, 1, cutoff.timeIntervalSince1970)
            sqlite3_step(deleteStmt)
            if sqlite3_changes(db) > 0 {
                invalidateSearch(preservingMatches: true)
                searchRevision += 1
            }
            sqlite3_reset(deleteStmt)
            sqlite3_clear_bindings(deleteStmt)
            // A retention cut can strand hundreds of files, so delete them off the main actor.
            if !staleOwnedPaths.isEmpty {
                Task.detached(priority: .utility) {
                    for path in staleOwnedPaths { Self.removeBlob(atPath: path) }
                }
            }
        }
        // Against the oldest unpinned row: an exempt pin would make this permanently true.
        if items.last(where: { !$0.isPinned }).map({ $0.createdAt < cutoff }) == true {
            items.removeAll { $0.createdAt < cutoff && !$0.isPinned }
        }
    }

    private func deleteBlob(_ item: ClipboardItem) {
        guard let path = item.imagePath, owns(path) else { return }
        Self.removeBlob(atPath: path)
    }

    nonisolated private static func removeBlob(atPath path: String) {
        let url = URL(fileURLWithPath: path)
        try? FileManager.default.removeItem(at: url)
        ImageDerivative.removeCopies(of: url)
    }

    private func openDatabase() -> Bool {
        guard
            sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil)
                == SQLITE_OK,
            sqlite3_exec(db, "PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL;", nil, nil, nil)
                == SQLITE_OK,
            sqlite3_exec(db, Self.schema, nil, nil, nil) == SQLITE_OK
        else { return false }
        sqlite3_busy_timeout(db, Self.busyTimeout)
        insertStmt = prepare(Self.insertSQL)
        // Two indexed branches, deliberately not one OR. See docs/features/clipboard.md#store.
        loadStmt = prepare(
            """
            SELECT id, kind, text, image_path, created_at, source_app, pinned_at FROM (
              SELECT rowid AS rid, * FROM items WHERE rowid >= ?1
              UNION ALL
              SELECT rowid AS rid, * FROM items WHERE pinned_at IS NOT NULL AND rowid < ?1
            ) ORDER BY rid DESC
            """)
        windowFloorStmt = prepare(
            "SELECT rowid FROM items WHERE pinned_at IS NULL ORDER BY rowid DESC LIMIT 1 OFFSET ?")
        searchStmt = prepare(
            """
            SELECT i.id, i.kind, i.text, i.image_path, i.created_at, i.source_app, i.pinned_at
            FROM (
              SELECT rowid FROM items_fts WHERE items_fts MATCH ?
              ORDER BY rowid DESC LIMIT \(Self.searchLimit)
            ) f JOIN items i ON i.rowid = f.rowid ORDER BY f.rowid DESC
            """)
        deleteByIDStmt = prepare("DELETE FROM items WHERE id = ?")
        // Only ever sets a stamp: unpinning rewrites the whole row so it leads the history again.
        pinStmt = prepare("UPDATE items SET pinned_at = ? WHERE id = ?")
        staleImagesStmt = prepare(
            """
            SELECT image_path FROM items
            WHERE created_at < ? AND pinned_at IS NULL AND image_path IS NOT NULL
            """)
        deleteStaleStmt = prepare("DELETE FROM items WHERE created_at < ? AND pinned_at IS NULL")
        return insertStmt != nil && loadStmt != nil && windowFloorStmt != nil && searchStmt != nil
            && deleteByIDStmt != nil && pinStmt != nil && staleImagesStmt != nil
            && deleteStaleStmt != nil
    }

    private func prepare(_ sql: String) -> OpaquePointer? {
        Self.prepare(sql, in: db)
    }

    nonisolated private static func prepare(_ sql: String, in db: OpaquePointer?) -> OpaquePointer? {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        return stmt
    }

    private func closeDatabase() {
        [
            insertStmt, loadStmt, windowFloorStmt, searchStmt, deleteByIDStmt, pinStmt,
            staleImagesStmt, deleteStaleStmt
        ].forEach { sqlite3_finalize($0) }
        insertStmt = nil
        loadStmt = nil
        windowFloorStmt = nil
        searchStmt = nil
        deleteByIDStmt = nil
        pinStmt = nil
        staleImagesStmt = nil
        deleteStaleStmt = nil
        sqlite3_close_v2(db)
        db = nil
    }

    /// An image row lands only with its blob on disk, and a blob goes only once its delete commits.
    @concurrent
    private static func writeSynced(
        _ arrivals: [ClipboardItem], images: [String: Data], removing removed: Set<UUID>,
        inDatabaseAt url: URL, imagesDir: URL
    ) async -> Set<UUID> {
        var failed: Set<UUID> = []
        var written: [String] = []
        let arrivals = arrivals.filter { item in
            guard let path = item.imagePath, let data = images[path] else { return true }
            guard (try? data.write(to: URL(fileURLWithPath: path), options: .atomic)) != nil else {
                failed.insert(item.id)
                return false
            }
            written.append(path)
            return true
        }
        guard
            let orphaned = commitSynced(
                arrivals, removing: removed, inDatabaseAt: url, imagesDir: imagesDir)
        else {
            for path in written { removeBlob(atPath: path) }
            return failed.union(arrivals.map(\.id)).union(removed)
        }
        for path in orphaned { removeBlob(atPath: path) }
        return failed
    }

    /// The owned blobs the removals freed, or nil once anything failed and the batch rolled back.
    nonisolated private static func commitSynced(
        _ arrivals: [ClipboardItem], removing removed: Set<UUID>, inDatabaseAt url: URL,
        imagesDir: URL
    ) -> [String]? {
        var db: OpaquePointer?
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else {
            sqlite3_close_v2(db)
            return nil
        }
        defer { sqlite3_close_v2(db) }
        sqlite3_busy_timeout(db, busyTimeout)
        guard sqlite3_exec(db, "BEGIN IMMEDIATE", nil, nil, nil) == SQLITE_OK else { return nil }
        guard let orphaned = deleteRows(removed, in: db, imagesDir: imagesDir),
            upsertRows(arrivals, in: db),
            arrivals.map(\.createdAt).min().map({ resequence(db, since: $0) }) ?? true,
            sqlite3_exec(db, "COMMIT", nil, nil, nil) == SQLITE_OK
        else {
            sqlite3_exec(db, "ROLLBACK", nil, nil, nil)
            return nil
        }
        return orphaned
    }

    nonisolated private static func deleteRows(
        _ ids: Set<UUID>, in db: OpaquePointer?, imagesDir: URL
    ) -> [String]? {
        guard let stmt = prepare("DELETE FROM items WHERE id = ? RETURNING image_path", in: db) else {
            return nil
        }
        defer { sqlite3_finalize(stmt) }
        var orphaned: [String] = []
        for id in ids {
            sqlite3_bind_text(stmt, 1, id.uuidString, -1, SQLITE_TRANSIENT)
            var result = sqlite3_step(stmt)
            while result == SQLITE_ROW {
                if let path = columnString(stmt, 0), owns(path, in: imagesDir) { orphaned.append(path) }
                result = sqlite3_step(stmt)
            }
            sqlite3_reset(stmt)
            guard result == SQLITE_DONE else { return nil }
        }
        return orphaned
    }

    nonisolated private static func upsertRows(_ items: [ClipboardItem], in db: OpaquePointer?) -> Bool {
        guard let stmt = prepare(upsertSQL, in: db) else { return false }
        defer { sqlite3_finalize(stmt) }
        return items.allSatisfy { bindAndInsert(stmt, $0) }
    }

    nonisolated private static func resequence(_ db: OpaquePointer?, since date: Date) -> Bool {
        guard
            let select = prepare(
                "SELECT id FROM items WHERE created_at >= ? ORDER BY created_at, rowid", in: db)
        else { return false }
        sqlite3_bind_double(select, 1, date.timeIntervalSince1970)
        var ids: [String] = []
        var result = sqlite3_step(select)
        while result == SQLITE_ROW {
            if let id = columnString(select, 0) { ids.append(id) }
            result = sqlite3_step(select)
        }
        sqlite3_finalize(select)
        guard result == SQLITE_DONE,
            let move = prepare("UPDATE items SET rowid = \(nextRowID) WHERE id = ?", in: db)
        else { return false }
        defer { sqlite3_finalize(move) }
        for id in ids {
            sqlite3_bind_text(move, 1, id, -1, SQLITE_TRANSIENT)
            let moved = sqlite3_step(move) == SQLITE_DONE
            sqlite3_reset(move)
            guard moved else { return false }
        }
        return true
    }

    /// A committed count, including zero for all duplicates. A failed batch returns nil.
    nonisolated static func importStoredItems(
        inDatabaseAt url: URL, adoptingImagesInto imagesDirectory: URL? = nil,
        _ items: some Sequence<ClipboardItem>
    ) -> Int? {
        var db: OpaquePointer?
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK, let db else {
            sqlite3_close_v2(db)
            return nil
        }
        defer { sqlite3_close_v2(db) }
        sqlite3_busy_timeout(db, busyTimeout)
        return importStoredItems(in: db, adoptingImagesInto: imagesDirectory, items)
    }

    nonisolated static func importStoredItems(
        in db: OpaquePointer, adoptingImagesInto imagesDirectory: URL?, _ items: some Sequence<ClipboardItem>
    ) -> Int? {
        var keys: Set<Int> = []
        let complete = forEachStoredItem(in: db) { keys.insert(importKey($0)) }
        guard complete, let stmt = prepare(insertSQL, in: db) else { return nil }
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_exec(db, "BEGIN", nil, nil, nil) == SQLITE_OK else { return nil }
        var adopted: [String] = []
        var committed = false
        defer {
            if !committed {
                sqlite3_exec(db, "ROLLBACK", nil, nil, nil)
                for path in adopted { removeBlob(atPath: path) }
            }
        }
        var inserted = 0
        for staged in items {
            guard !Task.isCancelled else { return nil }
            var item = adoptionTarget(staged, in: imagesDirectory)
            guard keys.insert(importKey(item)).inserted else { continue }
            if let directory = imagesDirectory, let source = staged.imagePath, let path = item.imagePath,
                path != source, !matchesImage(at: path, source: source)
            {
                if FileManager.default.fileExists(atPath: path) {
                    if alreadyRestored(source, createdAt: staged.createdAt, in: db, directory: directory) {
                        continue
                    }
                    item = adoptionTarget(staged, in: directory, name: UUID().uuidString + ".png")
                }
                guard let target = item.imagePath, moveBlob(from: source, to: target) else { return nil }
                adopted.append(target)
            }
            guard bindAndInsert(stmt, item), sqlite3_changes(db) == 1 else { return nil }
            inserted += 1
        }
        guard !Task.isCancelled, sqlite3_exec(db, "COMMIT", nil, nil, nil) == SQLITE_OK else { return nil }
        committed = true
        return inserted
    }

    /// Hashed, never held: a whole history's text must not sit in memory to dedupe an import.
    nonisolated private static func importKey(_ item: ClipboardItem) -> Int {
        var hasher = Hasher()
        hasher.combine(item.kind)
        // Keyed off `text` for everything but an image, or every file entry hashes alike.
        hasher.combine(item.kind == .image ? item.imagePath : item.text)
        return hasher.finalize()
    }

    nonisolated private static func adoptionTarget(
        _ item: ClipboardItem, in directory: URL?, name: String? = nil
    ) -> ClipboardItem {
        guard let directory, item.kind == .image, let path = item.imagePath else { return item }
        let name = name ?? URL(fileURLWithPath: path).lastPathComponent
        return ClipboardItem(
            id: item.id, kind: .image, text: nil,
            imagePath: directory.appendingPathComponent(name).path, createdAt: item.createdAt,
            sourceBundleID: item.sourceBundleID, pinnedAt: item.pinnedAt)
    }

    nonisolated private static func matchesImage(at path: String, source: String) -> Bool {
        let url = URL(filePath: path)
        return (try? url.resourceValues(forKeys: [.fileResourceTypeKey]).fileResourceType) == .regular
            && FileManager.default.contentsEqual(atPath: path, andPath: source)
    }

    nonisolated private static func alreadyRestored(
        _ source: String, createdAt: Date, in db: OpaquePointer, directory: URL
    ) -> Bool {
        let sql = "SELECT image_path FROM items WHERE created_at = ? AND kind = 'image'"
        guard let stmt = prepare(sql, in: db) else { return false }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_double(stmt, 1, createdAt.timeIntervalSince1970)
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let path = columnString(stmt, 0), owns(path, in: directory),
                matchesImage(at: path, source: source)
            {
                return true
            }
        }
        return false
    }

    nonisolated private static func moveBlob(from source: String, to destination: String) -> Bool {
        let from = URL(fileURLWithPath: source)
        let to = URL(fileURLWithPath: destination)
        return (try? FileManager.default.moveItem(at: from, to: to)) != nil
            || (try? FileManager.default.copyItem(at: from, to: to)) != nil
    }

    /// Every row, off-main; false if the read stopped early. `READWRITE`: a WAL reader writes `-shm`.
    @discardableResult
    nonisolated static func forEachStoredItem(
        inDatabaseAt url: URL, _ body: (ClipboardItem) -> Void
    ) -> Bool {
        var db: OpaquePointer?
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else {
            sqlite3_close_v2(db)
            return false
        }
        defer { sqlite3_close_v2(db) }
        return forEachStoredItem(in: db, body)
    }

    nonisolated private static func forEachStoredItem(
        in db: OpaquePointer?, _ body: (ClipboardItem) -> Void
    ) -> Bool {
        var stmt: OpaquePointer?
        let sql = """
            SELECT id, kind, text, image_path, created_at, source_app, pinned_at
            FROM items ORDER BY rowid
            """
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
        defer { sqlite3_finalize(stmt) }
        var result = sqlite3_step(stmt)
        while result == SQLITE_ROW, !Task.isCancelled {
            if let item = row(stmt) { body(item) }
            result = sqlite3_step(stmt)
        }
        return result == SQLITE_DONE
    }

    nonisolated private static func row(_ stmt: OpaquePointer?) -> ClipboardItem? {
        guard let idString = columnString(stmt, 0), let id = UUID(uuidString: idString),
            let kindString = columnString(stmt, 1),
            let kind = ClipboardItem.Kind(rawValue: kindString)
        else { return nil }
        return ClipboardItem(
            id: id, kind: kind, text: columnString(stmt, 2), imagePath: columnString(stmt, 3),
            createdAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 4)),
            sourceBundleID: columnString(stmt, 5), pinnedAt: columnDate(stmt, 6))
    }

    nonisolated private static func columnDate(_ stmt: OpaquePointer?, _ index: Int32) -> Date? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL else { return nil }
        return Date(timeIntervalSince1970: sqlite3_column_double(stmt, index))
    }

    nonisolated private static func columnString(_ stmt: OpaquePointer?, _ index: Int32) -> String? {
        guard let ptr = sqlite3_column_text(stmt, index) else { return nil }
        let count = Int(sqlite3_column_bytes(stmt, index))
        return String(decoding: UnsafeBufferPointer(start: ptr, count: count), as: UTF8.self)
    }
}
