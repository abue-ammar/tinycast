import AppleArchive
import Foundation
import System
import Testing

@testable import Tinycast

extension BackupSuite {
    @MainActor
    @Suite("Archive")
    struct BackupArchiveTests {
        private let scratch: ScratchDirectory
        private let date = Date(timeIntervalSince1970: 1_700_000_000)
        private var root: URL { scratch.url }

        init() throws {
            scratch = try ScratchDirectory("backup-archive")
        }

        @Test func anArchivePreservesContentsAndManifestAndExtractsAsTheCurrentUser() throws {
            let bundle = BackupBundle(root: root.appending(path: "seal"))
            try bundle.prepare(BackupCategory.all)
            let png = Data((0..<200_000).map { UInt8($0 % 251) })
            try bundle.write(png, to: bundle.clipboardImagesDirectory.appending(path: "a.png"))
            let noteName = "Café — notes.md"
            try bundle.write(Data("héllo\nwörld".utf8), to: bundle.notesDirectory.appending(path: noteName))
            try bundle.write(Data(), to: bundle.snippetsDirectory.appending(path: "empty.md"))
            let manifest = BackupManifest(
                appVersion: "1.2.3", createdAt: date, counts: ["clipboard": 1, "notes": 1])
            try bundle.writeManifest(manifest)

            let archive = root.appending(path: "out.tinycast")
            let reopened = BackupBundle(root: root.appending(path: "open"))
            try BackupArchive.seal(directory: bundle.root, into: archive)
            try BackupArchive.open(file: archive, into: reopened.root)

            let image = reopened.clipboardImagesDirectory.appending(path: "a.png")
            #expect(try Data(contentsOf: image) == png)
            let note = try #require(reopened.documents(in: reopened.notesDirectory, extension: "md").first)
            #expect(note.contents == "héllo\nwörld")
            #expect(note.name == noteName)
            let snippet = try #require(
                reopened.documents(in: reopened.snippetsDirectory, extension: "md").first)
            #expect(snippet.contents.isEmpty)

            let decoded = try reopened.readManifest()
            #expect(decoded == manifest)
            #expect(decoded.categories == [.clipboard, .notes])
            #expect(decoded.count(.clipboard) == 1)
            #expect(decoded.count(.snippets) == 0)

            let attributes = try FileManager.default.attributesOfItem(atPath: image.path)
            let owner = try #require(attributes[.ownerAccountID] as? NSNumber)
            #expect(owner.uint32Value == getuid())
        }

        @Test(arguments: [
            "", ".", "..", "../outside.md", "notes/inside.md", "notes:inside.md", "notes\\inside.md", "a\0b"
        ])
        func unsafeNamesAreRejected(_ name: String) {
            #expect(!BackupBundle.isSafeName(name))
        }

        @Test func clipboardJSONLinesPreserveNewlinesAndTimestampsWithoutSplittingItems() throws {
            let bundle = BackupBundle(root: root.appending(path: "clips"))
            try bundle.prepare([.clipboard])
            let items = [
                BackupClipboardItem(
                    kind: .text, text: "one\ntwo\nthree", imageName: nil,
                    createdAt: Date(timeIntervalSince1970: 10), sourceBundleID: "com.apple.Safari",
                    pinnedAt: nil),
                BackupClipboardItem(
                    kind: .text, text: "carriage\r\nreturn", imageName: nil,
                    createdAt: Date(timeIntervalSince1970: 20), sourceBundleID: nil,
                    pinnedAt: Date(timeIntervalSince1970: 25)),
                BackupClipboardItem(
                    kind: .image, text: nil, imageName: "b.png",
                    createdAt: Date(timeIntervalSince1970: 30), sourceBundleID: nil, pinnedAt: nil)
            ]
            let writer = try bundle.clipboardWriter()
            for item in items {
                try writer.write(item)
            }

            #expect(Array(bundle.clipboardItems()) == items)
            let bytes = try Data(contentsOf: bundle.clipboardItemsURL)
            #expect(bytes.split(separator: 0x0A, omittingEmptySubsequences: true).count == items.count)
        }

        @Test func exportingAnImageKeepsAbsolutePathsOutOfClipboardJSON() throws {
            let bundle = BackupBundle(root: root.appending(path: "paths"))
            try bundle.prepare([.clipboard])
            let writer = try bundle.clipboardWriter()
            try writer.write(
                BackupClipboardItem(
                    kind: .image, text: nil, imageName: "c.png", createdAt: date, sourceBundleID: nil,
                    pinnedAt: nil))

            let text = try String(contentsOf: bundle.clipboardItemsURL, encoding: .utf8)
            #expect(!text.contains("/Users"))
            #expect(!text.contains("/Library"))
        }

        @Test(arguments: [-1, 1])
        func readingAManifestRejectsAndNamesOtherFormatVersions(_ offset: Int) throws {
            let bundle = BackupBundle(root: root.appending(path: "format\(offset)"))
            try bundle.prepare([])
            var manifest = BackupManifest(appVersion: "1", createdAt: date, counts: [:])
            let version = BackupManifest.currentFormat + offset
            manifest.format = version
            try bundle.writeManifest(manifest)

            let error = #expect(throws: BackupFormatError.self) {
                _ = try bundle.readManifest()
            }
            let refusal = try #require(error)
            #expect(refusal == .unsupportedFormat(found: version))
            let description = try #require(refusal.errorDescription)
            #expect(description.contains("\(version)"))
        }

        @Test func openingNonArchiveDataThrows() throws {
            let file = root.appending(path: "garbage.tinycast")
            try Data("not an archive".utf8).write(to: file)
            #expect(throws: (any Error).self) {
                try BackupArchive.open(file: file, into: root.appending(path: "garbage-out"))
            }
        }

        @Test func readingAMissingManifestReportsItAsUnreadable() throws {
            let bundle = BackupBundle(root: root.appending(path: "empty"))
            try bundle.prepare([])
            #expect(throws: BackupFormatError.unreadable) {
                _ = try bundle.readManifest()
            }
        }

        @Test func anArchiveEntryCannotWriteOutsideTheDestination() throws {
            let payload = Data("escaped".utf8)
            let path = "../escape.txt"
            let archive = try archiveWithOneEntry(named: "evil.tinycast") { encoder in
                let header = ArchiveHeader()
                header.append(
                    .uint(
                        key: ArchiveHeader.FieldKey("TYP"),
                        value: UInt64(ArchiveHeader.EntryType.regularFile.rawValue)))
                header.append(.string(key: ArchiveHeader.FieldKey("PAT"), value: path))
                header.append(.uint(key: ArchiveHeader.FieldKey("MOD"), value: 0o644))
                header.append(.blob(key: ArchiveHeader.FieldKey("DAT"), size: UInt64(payload.count)))
                try encoder.writeHeader(header)
                try payload.withUnsafeBytes { buffer in
                    try encoder.writeBlob(key: ArchiveHeader.FieldKey("DAT"), from: buffer)
                }
            }

            #expect(BackupArchive.containedEntry(.extractBegin, FilePath(path), nil) == .skip)

            do {
                try BackupArchive.open(
                    file: archive, into: root.appending(path: "evil-out", directoryHint: .isDirectory))
            } catch {
                #expect(error as? BackupArchive.ArchiveError == .cannotRead)
            }
            #expect(!FileManager.default.fileExists(atPath: root.appending(path: "escape.txt").path))
        }

        @Test func anArchiveContainingASymlinkIsRejected() throws {
            let archive = try archiveWithOneEntry(named: "linked.tinycast") { encoder in
                let header = ArchiveHeader()
                header.append(.uint(key: ArchiveHeader.FieldKey("TYP"), value: UInt64(UInt8(ascii: "L"))))
                header.append(.string(key: ArchiveHeader.FieldKey("PAT"), value: "notes"))
                header.append(.string(key: ArchiveHeader.FieldKey("LNK"), value: root.path))
                header.append(.uint(key: ArchiveHeader.FieldKey("MOD"), value: 0o777))
                try encoder.writeHeader(header)
            }

            #expect(throws: BackupArchive.ArchiveError.cannotRead) {
                try BackupArchive.open(file: archive, into: root.appending(path: "linked-out"))
            }
        }

        @Test(arguments: BackupCategory.allCases)
        func everyCategoryHasALabelAndIcon(_ category: BackupCategory) {
            #expect(!category.descriptor.label.isEmpty)
            #expect(!category.descriptor.symbol.isEmpty)
        }

        @Test func allCategoriesAreOfferedInDeclarationOrderWithDistinctSubpaths() {
            let paths = BackupCategory.allCases.map { $0.descriptor.subpath }.filter { !$0.isEmpty }
            #expect(Set(paths).count == paths.count)
            #expect(BackupCategory.all.count == BackupCategory.allCases.count)
            #expect(BackupCategory.ordered(BackupCategory.all) == BackupCategory.allCases)
        }

        @Test func everyBackupFieldBelongsToExactlyOneCategorySlice() throws {
            let full = populatedBackup()
            let hotkeys = try #require(full.hotkeys)
            #expect(unsetOptionalFields(in: full).isEmpty)
            #expect(unsetOptionalFields(in: hotkeys).isEmpty)

            var owners: [String: [BackupCategory]] = [:]
            for category in SettingsBackup.sliceCategories {
                let slice = try #require(full.slice(for: category))
                for key in try encodedFields(in: slice) {
                    owners[key, default: []].append(category)
                }
            }
            #expect(try encodedFields(in: full).subtracting(owners.keys).isEmpty)
            #expect(owners.filter { $0.value.count > 1 }.isEmpty)
        }

        @Test(arguments: SettingsBackup.sliceCategories)
        func readingACategoryIgnoresFieldsFiledUnderTheWrongCategory(_ category: BackupCategory) throws {
            let full = populatedBackup()
            let bundle = BackupBundle(root: root.appending(path: "slices", directoryHint: .isDirectory))
            try FileManager.default.createDirectory(at: bundle.root, withIntermediateDirectories: true)
            try bundle.write(full.encoded(), to: bundle.location(of: category))

            let read = try #require(SettingsBackup.read(category, from: bundle))
            let expected = try #require(full.slice(for: category))
            #expect(try encodedFields(in: read) == encodedFields(in: expected))
            let carriesCommands = read.customCommands != nil || read.hotkeys?.customCommands != nil
            #expect(carriesCommands == (category == .customCommands))
        }

        @Test func discardingStagingRemovesItsTreeAndCanBeRepeated() throws {
            let staging = try BackupStaging(base: root)
            let path = staging.root.path
            #expect(FileManager.default.fileExists(atPath: path))
            staging.discard()
            #expect(!FileManager.default.fileExists(atPath: path))
            staging.discard()
            #expect(!FileManager.default.fileExists(atPath: path))
        }

        private func archiveWithOneEntry(
            named name: String, write: (ArchiveStream) throws -> Void
        ) throws -> URL {
            let file = root.appending(path: name)
            try ArchiveByteStream.withFileStream(
                path: FilePath(file.path), mode: .writeOnly, options: [.create, .truncate],
                permissions: FilePermissions(rawValue: 0o600)
            ) { destination in
                try ArchiveByteStream.withCompressionStream(
                    using: .lzfse, writingTo: destination
                ) { compressor in
                    try ArchiveStream.withEncodeStream(writingTo: compressor, write)
                }
            }
            return file
        }

        private func populatedBackup() -> SettingsBackup {
            var backup = SettingsBackup()
            backup.settings = SettingsBackup.SettingsData()
            backup.hotkeys = SettingsBackup.HotkeyBackup(
                togglePalette: .globe, commands: [:], apps: [:], panes: [:],
                customCommands: [UUID().uuidString: .doubleGlobe], systemActions: [:], windowCommands: [:],
                quicklinks: [:], windowLayouts: [:], windowRooms: [:], customWindowSizes: [:])
            backup.customCommands = [CustomCommand(name: "Crafted", command: "echo crafted")]
            backup.quicklinks = []
            backup.windowLayouts = []
            backup.windowRooms = []
            backup.customWindowSizes = []
            backup.favoriteApps = []
            backup.hiddenLauncherItems = []
            backup.hiddenLauncherKinds = []
            backup.launcherAliases = [:]
            backup.pinnedEmoji = []
            return backup
        }

        private func unsetOptionalFields(in value: Any) -> [String] {
            Mirror(reflecting: value).children.compactMap { child in
                let field = Mirror(reflecting: child.value)
                return field.displayStyle == .optional && field.children.isEmpty ? child.label : nil
            }
        }

        private func encodedFields(in backup: SettingsBackup) throws -> Set<String> {
            let json = try JSONSerialization.jsonObject(with: backup.encoded())
            let object = try #require(json as? [String: Any])
            var fields = Set(object.keys).subtracting(["hotkeys"])
            if let shortcuts = object["hotkeys"] as? [String: Any] {
                fields.formUnion(shortcuts.keys.map { "hotkeys.\($0)" })
            }
            return fields
        }
    }
}
