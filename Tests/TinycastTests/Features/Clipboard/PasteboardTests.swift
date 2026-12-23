import AppKit
import Testing

@testable import Tinycast

extension ClipboardSuite {
    /// Every board is `NSPasteboard.withUniqueName()`: on `.general` a running Tinycast records the copy.
    @MainActor
    @Suite("Pasteboard")
    struct PasteboardTests {
        nonisolated static let cap = ClipboardManager.maxCapturedFiles

        private let boards = Boards()
        private let scratch: ScratchDirectory

        init() throws {
            scratch = try ScratchDirectory("pasteboard")
        }

        @Test(arguments: [Paster.Delivery.activate(), .inPlace])
        func anEditorBehindThePaletteReceivesPasteInsteadOfTheFrontmostApp(
            _ delivery: Paster.Delivery
        ) throws {
            let board = boards.text("staged")
            let window = PasteWindow(
                contentRect: NSRect(x: 0, y: 0, width: 300, height: 120),
                styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            let editor = PasteEditor()
            window.contentView = editor
            try #require(window.makeFirstResponder(editor))
            let target = InjectionTarget.behindPalette(ownWindow: window, app: Fixture.hostApplication)
            var results: [Bool] = []
            func paste() {
                Paster.pasteContents(
                    into: target, delivery: delivery, on: board,
                    post: { _ in
                        Issue.record("A paste for our editor must never reach another process")
                        return false
                    },
                    completion: { delivered, count in
                        #expect(count == board.changeCount)
                        results.append(delivered)
                    })
            }

            paste()
            #expect(editor.pastes == 1)
            #expect(results == [true])

            try #require(window.makeFirstResponder(nil))
            paste()
            #expect(editor.pastes == 1)
            #expect(results == [true, false])
        }

        @Test(arguments: [true, false])
        func aDirectPasteReportsWhetherItDispatchedTheKeystroke(_ permitted: Bool) async throws {
            let board = boards.make()
            try #require(Paster.copyPlainText("staged", to: board))
            let count = board.changeCount
            let target = Fixture.hostApplication
            var attempts = 0
            let result: (posted: Bool, count: Int) = await withCheckedContinuation { continuation in
                Paster.pasteContents(
                    into: InjectionTarget.behindPalette(ownWindow: nil, app: target),
                    delivery: .inPlace, on: board, canPost: { _, _ in true },
                    post: { pid in
                        #expect(pid == getpid())
                        attempts += 1
                        return permitted
                    },
                    completion: { continuation.resume(returning: ($0, $1)) })
            }
            #expect(attempts == 1)
            #expect(result.posted == permitted)
            #expect(result.count == count)
            #expect(board.string(forType: .string) == "staged")
        }

        @Test(arguments: [true, false])
        func aDirectPasteNeedsBothTheOriginalCopyAndATarget(_ hasTarget: Bool) async throws {
            let board = boards.make()
            try #require(Paster.copyPlainText("staged", to: board))
            let count = board.changeCount
            let result: (posted: Bool, count: Int) = await withCheckedContinuation { continuation in
                Paster.pasteContents(
                    into: hasTarget ? .external(Fixture.hostApplication) : nil, delivery: .inPlace, on: board,
                    canPost: { _, _ in true },
                    post: { _ in
                        Issue.record("A cancelled paste must never send a keystroke")
                        return true
                    },
                    completion: { continuation.resume(returning: ($0, $1)) })
                if hasTarget { Paster.copyPlainText("new copy", to: board) }
            }
            #expect(!result.posted)
            #expect(result.count == count)
            #expect((board.changeCount != count) == hasTarget)
            #expect(board.string(forType: .string) == (hasTarget ? "new copy" : "staged"))
        }

        @Test func revokingAccessDuringThePasteDelayDoesNotDispatchOrChangeTheCopy() async {
            let board = boards.text("staged")
            let count = board.changeCount
            var allowed = true
            var prompts: [Bool] = []
            let posted = await withCheckedContinuation { continuation in
                Paster.pasteContents(
                    into: .external(Fixture.hostApplication), delivery: .inPlace, on: board,
                    canPost: { _, prompt in
                        prompts.append(prompt)
                        return allowed
                    },
                    post: { _ in
                        Issue.record("Access was revoked before dispatch")
                        return true
                    },
                    completion: { sent, _ in continuation.resume(returning: sent) })
                allowed = false
            }
            #expect(prompts == [true, false])
            #expect(!posted)
            #expect(board.changeCount == count)
            #expect(board.string(forType: .string) == "staged")
        }

        // MARK: Reading files

        /// The reported bug: Finder puts the display name on `.string` beside `public.file-url`.
        @Test func aFinderCopyReadsAsItsPathNeverItsName() throws {
            let file = try scratch.file("Screen Recording.mov")
            let board = boards.make()
            board.declareTypes([.fileURL, .string], owner: nil)
            board.setData(file.dataRepresentation, forType: .fileURL)
            board.setString("Screen Recording.mov", forType: .string)
            #expect(ClipboardManager.fileURLs(on: board, volatileRoots: []) == [file.path])
        }

        @Test func aURLAndADisplayNameOnOneItemReadAsTheFile() throws {
            let file = try scratch.file("Tinycast-Settings-2026-08-20.json")
            let item = NSPasteboardItem()
            item.setData(file.dataRepresentation, forType: .fileURL)
            item.setString(file.lastPathComponent, forType: .string)
            let board = boards.make()
            board.writeObjects([item])
            #expect(PasteboardFiles.urls(on: board) == [file])
        }

        @Test func aFileURLCarriedAsAStringReadsAsTheFile() throws {
            let file = try scratch.file("Tinycast-Settings-2026-08-20.json")
            let item = NSPasteboardItem()
            item.setString(file.absoluteString, forType: .fileURL)
            let board = boards.make()
            board.writeObjects([item])
            #expect(PasteboardFiles.urls(on: board) == [file])
        }

        @Test func aBareFileNameIsTextNotAFile() {
            let board = boards.text("Tinycast-Settings-2026-08-20.json")
            #expect(PasteboardFiles.urls(on: board).isEmpty)
        }

        /// Reversed, so inserting in order leaves the first file copied leading the history.
        @Test func severalFilesReadBackReversed() throws {
            let urls = try ["a.txt", "b.txt", "c.txt"].map { try scratch.file($0) }
            let board = try boards.files(urls)
            #expect(ClipboardManager.fileURLs(on: board, volatileRoots: []) == urls.map(\.path).reversed())
        }

        /// Only a real file URL counts, so a copied link stays a link.
        @Test(arguments: ["https://example.com/report.pdf", "just some prose"])
        func textIsNotAFile(_ text: String) {
            #expect(ClipboardManager.fileURLs(on: boards.text(text)) == nil)
        }

        @Test func anEmptyBoardReadsAsNoFiles() {
            #expect(ClipboardManager.fileURLs(on: boards.make()) == nil)
        }

        /// An app staging a temp file beside better inline content keeps the inline content.
        @Test(arguments: [URL(filePath: "/private/tmp"), FileManager.default.temporaryDirectory])
        func aFileInAShippedVolatileRootIsNotDurable(_ parent: URL) throws {
            let volatile = try ScratchDirectory("pasteboard-volatile", in: parent)
            let board = try boards.files([try volatile.file("staged.png")])
            #expect(ClipboardManager.fileURLs(on: board) == nil)
        }

        @Test func aMissingFileIsNotDurable() throws {
            let board = try boards.files([URL(filePath: "/nowhere/\(UUID().uuidString).txt")])
            #expect(ClipboardManager.fileURLs(on: board) == nil)
        }

        // MARK: A copy staged in the copying app's container

        struct ContainerCopy: Sendable, CustomTestStringConvertible {
            let staged: Bool
            let pixels: Bool
            let source: String?
            let keepsFile: Bool
            let testDescription: String
        }

        @Test(arguments: [
            ContainerCopy(
                staged: true, pixels: true, source: "com.example.chat", keepsFile: false,
                testDescription: "staged in the copier's container beside pixels: falls through"),
            ContainerCopy(
                staged: true, pixels: false, source: "com.example.chat", keepsFile: true,
                testDescription: "staged without pixels: stays a file"),
            ContainerCopy(
                staged: true, pixels: true, source: "com.apple.finder", keepsFile: true,
                testDescription: "copied by another app: stays a file"),
            ContainerCopy(
                staged: true, pixels: true, source: nil, keepsFile: true,
                testDescription: "no known source: stays a file"),
            ContainerCopy(
                staged: false, pixels: true, source: "com.example.chat", keepsFile: true,
                testDescription: "outside the copier's container: stays a file")
        ])
        func aContainerCopyBesidePixelsFallsThroughToThem(_ copy: ContainerCopy) throws {
            let containers = scratch.url.appending(path: "Containers", directoryHint: .isDirectory)
            let file =
                copy.staged
                ? try scratch.file("Containers/com.example.chat/temp/photo.jpg")
                : try scratch.file("photo.jpg")
            let item = NSPasteboardItem()
            item.setData(file.dataRepresentation, forType: .fileURL)
            if copy.pixels { item.setData(Data("tiff".utf8), forType: .tiff) }
            let board = boards.make()
            board.writeObjects([item])
            let roots = ClipboardManager.volatileRoots(
                on: board, copiedFrom: copy.source, containers: Self.unprefixed(containers) + "/", roots: [])
            #expect(
                ClipboardManager.fileURLs(on: board, volatileRoots: roots)
                    == (copy.keepsFile ? [file.path] : nil)
            )
        }

        @Test func pixelsAddOnlyTheCopyingAppsOwnContainerToTheShippedRoots() {
            let board = boards.make()
            board.declareTypes([.png], owner: nil)
            board.setData(Data("png".utf8), forType: .png)
            #expect(
                ClipboardManager.volatileRoots(on: board, copiedFrom: "com.example.chat")
                    == ClipboardManager.volatileRoots + [
                        NSHomeDirectory() + "/Library/Containers/com.example.chat/"
                    ])
        }

        @Test func withoutPixelsTheShippedRootsStand() {
            #expect(
                ClipboardManager.volatileRoots(on: boards.make(), copiedFrom: "com.example.chat")
                    == ClipboardManager.volatileRoots)
        }

        // MARK: The capture cap

        @Test(arguments: [1, cap - 1, cap, cap + 1, 40])
        func theFirstDurableFilesStayReversedUpToTheCap(_ count: Int) throws {
            let urls = try (0..<40).map { try scratch.file("f\($0).txt") }
            let board = try boards.files(Array(urls.prefix(count)))
            #expect(
                ClipboardManager.fileURLs(on: board, volatileRoots: [])
                    == Array(urls.prefix(min(count, Self.cap)).map(\.path).reversed()))
        }

        @Test func missingVolatileAndBrokenTargetsFallThrough() throws {
            let fixture = try RejectedFiles(in: scratch)
            let board = try boards.files(fixture.rejected)
            #expect(ClipboardManager.fileURLs(on: board, volatileRoots: [fixture.volatileRoot]) == nil)
        }

        @Test func rejectedFilesDoNotConsumeTheCapAndLinksAndDuplicatesKeepTheirOrder() throws {
            let fixture = try RejectedFiles(in: scratch)
            let mixed = Array(repeating: fixture.missing, count: 40) + fixture.rejected + fixture.accepted
            let board = try boards.files(mixed)
            #expect(
                ClipboardManager.fileURLs(on: board, volatileRoots: [fixture.volatileRoot])
                    == Array(fixture.accepted.prefix(Self.cap).map(\.standardizedFileURL.path).reversed()))
        }

        // MARK: The bounded reader

        @Test func theAttachmentReaderStaysUncapped() throws {
            let urls = Self.hundredURLs
            #expect(PasteboardFiles.urls(on: try boards.files(urls)) == urls)
        }

        @Test(arguments: [-1, 0, 1, cap - 1, cap, cap + 1, 100, Int.max])
        func aLimitBoundsTheResultAndTheDecoding(_ limit: Int) throws {
            let urls = Self.hundredURLs
            let board = try boards.files(urls)
            var visited: [URL] = []
            let matched = PasteboardFiles.urls(on: board, limit: limit) { url in
                visited.append(url)
                return true
            }
            let expected = Array(urls.prefix(max(0, limit)))
            #expect(matched == expected)
            #expect(visited == expected)
        }

        @Test func rejectedURLsDoNotConsumeTheLimit() throws {
            let urls = Self.hundredURLs
            let board = try boards.files(urls)
            var visited: [URL] = []
            let matched = PasteboardFiles.urls(on: board, limit: Self.cap) { url in
                visited.append(url)
                return visited.count > 40
            }
            #expect(matched == Array(urls[40..<(40 + Self.cap)]))
            #expect(visited == Array(urls.prefix(40 + Self.cap)))
        }

        // MARK: Rich text

        @Test func htmlReadsAsItsTextWithoutItsStyle() {
            let board = boards.make()
            board.declareTypes([.html], owner: nil)
            board.setString(
                "<style>p{}</style><p>brew update</p><div>ls &amp;&amp; pwd</div>", forType: .html)
            #expect(ClipboardManager.plainText(fromRichTextOn: board) == "brew update\nls && pwd\n")
        }

        @Test func rtfReadsAsItsText() {
            let source = NSAttributedString(string: "from rtf")
            let board = boards.make()
            board.declareTypes([.rtf], owner: nil)
            board.setData(
                source.rtf(from: NSRange(location: 0, length: source.length), documentAttributes: [:]),
                forType: .rtf)
            #expect(ClipboardManager.plainText(fromRichTextOn: board) == "from rtf")
        }

        @Test func oversizedHTMLIsSkipped() {
            let board = boards.make()
            board.declareTypes([.html], owner: nil)
            board.setString(String(repeating: "<p>x</p>", count: 40_000), forType: .html)
            #expect(ClipboardManager.plainText(fromRichTextOn: board) == nil)
        }

        @Test func anEmptyBoardHasNoRichText() {
            #expect(ClipboardManager.plainText(fromRichTextOn: boards.make()) == nil)
        }

        // MARK: Writing entries back

        @Test func aFileEntryWritesBackAsTheFileAndItsPath() throws {
            let file = try scratch.file("report.pdf")
            let store = ClipboardStore(directory: scratch.url.appending(path: "store"))
            store.addFiles([file.path], sourceBundleID: nil)
            let board = boards.make()
            #expect(Paster.write(try #require(store.items.first), store: store, to: board))
            let read = board.readObjects(forClasses: [NSURL.self]) as? [URL]
            #expect(read?.first?.path == file.path)
            #expect(board.string(forType: .string) == file.path)
            #expect(board.types?.contains(ClipboardManager.internalType) == true)
        }

        @Test func aVanishedFileWritesNothingAndLeavesTheBoardAlone() throws {
            let store = ClipboardStore(directory: scratch.url.appending(path: "store"))
            store.addFiles(["/nowhere/\(UUID().uuidString).txt"], sourceBundleID: nil)
            let board = boards.text("untouched")
            #expect(!Paster.write(try #require(store.items.first), store: store, to: board))
            #expect(board.string(forType: .string) == "untouched")
        }

        /// A text-only receiver ignores image data, so the stored file goes out beside it.
        @Test func anImageEntryWritesBackAsItsDataAndItsFileButNoText() async throws {
            let image = try scratch.file("shot.png", contents: "png")
            let store = ClipboardStore(directory: scratch.url.appending(path: "store"))
            await store.importEntries([ClipboardItem(imagePath: image.path, sourceBundleID: nil)])
            let board = boards.make()
            #expect(Paster.write(try #require(store.items.first), store: store, to: board))
            #expect(board.data(forType: .png) == Data("png".utf8))
            let read = board.readObjects(forClasses: [NSURL.self]) as? [URL]
            #expect(read?.first?.path == image.path)
            #expect(board.string(forType: .string) == nil)
            #expect(board.types?.contains(ClipboardManager.internalType) == true)
        }

        // MARK: Fixtures

        private final class PasteWindow: NSWindow {
            override var isVisible: Bool { true }
        }

        private final class PasteEditor: NSTextView, InjectableTextView {
            var pastes = 0

            override func paste(_ sender: Any?) { pastes += 1 }
        }

        nonisolated static let hundredURLs = (0..<100).map { URL(filePath: "/fixture/\($0).txt") }

        /// `/private/tmp` and `/tmp` are one folder; the roots are spelled without the prefix.
        nonisolated static func unprefixed(_ directory: URL) -> String {
            let path = directory.resolvingSymlinksInPath().path
            return path.hasPrefix("/private/") ? String(path.dropFirst("/private".count)) : path
        }
    }
}

@MainActor
private final class Boards {
    private var made: [NSPasteboard] = []

    isolated deinit {
        for board in made { board.releaseGlobally() }
    }

    func make() -> NSPasteboard {
        let board = NSPasteboard.withUniqueName()
        made.append(board)
        return board
    }

    func text(_ text: String) -> NSPasteboard {
        let board = make()
        board.declareTypes([.string], owner: nil)
        board.setString(text, forType: .string)
        return board
    }

    func files(_ urls: [URL]) throws -> NSPasteboard {
        let board = make()
        try #require(board.writeObjects(urls as [NSURL]))
        return board
    }
}

private struct RejectedFiles {
    let missing: URL
    let rejected: [URL]
    let accepted: [URL]
    let volatileRoot: String

    init(in scratch: ScratchDirectory) throws {
        let files = try (0..<40).map { try scratch.file("f\($0).txt", contents: "file") }
        let staged = try scratch.file("volatile/staged.txt", contents: "staged")
        missing = scratch.url.appending(path: "missing.txt")
        let durableLink = try scratch.link("durable-link", to: files[0])
        let volatileLink = try scratch.link("volatile-link", to: staged)
        let brokenLink = try scratch.link("broken-link", to: missing)
        rejected = [missing, staged, volatileLink, brokenLink]
        accepted = [durableLink, files[0]] + files
        volatileRoot = ClipboardSuite.PasteboardTests.unprefixed(staged.deletingLastPathComponent()) + "/"
    }
}

extension ScratchDirectory {
    fileprivate func file(_ path: String, contents: String = "x") throws -> URL {
        let file = url.appending(path: path)
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: file)
        return file
    }

    fileprivate func link(_ name: String, to destination: URL) throws -> URL {
        let link = url.appending(path: name)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: destination)
        return link
    }
}
