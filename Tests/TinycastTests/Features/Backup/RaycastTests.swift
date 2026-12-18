import CryptoKit
import Foundation
import Testing

@testable import Tinycast

extension BackupSuite {
    @Suite("Raycast")
    struct RaycastTests {
        // MARK: - Recognition

        @Test(arguments: [
            (Data("RAYCFG3\n".utf8), true),
            (Data(), false),
            (Data(repeating: 0xa5, count: 512), false),
            (Data("RAYCFG3".utf8), false)
        ])
        func anExportIsRecognisedFromItsSignatureAlone(_ leadingBytes: Data, _ isExport: Bool) {
            #expect(RaycastDecoder.isExport(leadingBytes) == isExport)
        }

        @Test func mappedShortcutsKeepTheirOwnerAndOnlySelectedCategories() throws {
            let commands = [
                command("window-management", "leftHalf", code: 123),
                command("window-management", "topRightQuarter", code: 124),
                command("notes", "showNotes", code: 45),
                command("file-search", "searchFiles", code: 3),
                command("snippets", "searchSnippets", code: 1),
                command("emoji-picker", "searchEmoji", code: 49),
                command("clipboard-history", "history", code: 9)
            ]
            let result = try mapped(commands, hyper: "left_option")
            let shortcuts = result.selecting(.shortcuts)
            let hotkeys = try #require(shortcuts.backup.hotkeys)
            #expect(hotkeys.windowCommands?["left-half"]?.shortcut?.carbonKeyCode == 123)
            #expect(hotkeys.windowCommands?["top-right-quarter"]?.shortcut?.carbonKeyCode == 124)
            let ids: [CommandID] = [
                .showNotes, .searchFiles, .searchSnippets, .searchEmoji, .clipboardHistory
            ]
            #expect(Set(hotkeys.commands?.keys.map { $0 } ?? []) == Set(ids.map(\.rawValue)))
            #expect(shortcuts.backup.settings?.hyperKey == HyperKeyPhysicalKey.leftOption.rawValue)
            #expect(shortcuts.backup.settings?.hyperKeyIncludesShift == true)
            #expect(shortcuts.skipped == .init())
            #expect(shortcuts.snippets.isEmpty)
            let snippets = result.selecting(.snippets)
            #expect(snippets.backup.settings == nil)
            #expect(snippets.backup.hotkeys == nil)
            #expect(snippets.snippets.count == 1)
        }

        @Test func unsupportedHotkeysNeverTurnIntoSimplerGlobalChords() throws {
            let invalid: [[String: Any]] = [
                command("notes", "showNotes", modifiers: ["Meta", "Unknown"]),
                command("notes", "showNotes", modifiers: ["Shift"]),
                command("notes", "showNotes", modifiers: []),
                command("notes", "showNotes", code: 128),
                command("notes", "showNotes", code: true),
                command("notes", "showNotes", kind: "DoubleTap"),
                command("notes", "showNotes", locality: "Local"),
                command("notes", "showNotes", keyType: "LayoutDependent"),
                command("window-management", "unknown"),
                command("notes", "leftHalf"),
                command("third-party", "showNotes")
            ]
            let result = try mapped(invalid + [["id": "no-shortcut"]], hyper: "f8")
            #expect(result.backup.hotkeys == nil)
            #expect(result.backup.settings?.hyperKey == nil)
            #expect(result.backup.settings?.hyperKeyIncludesShift == nil)
            #expect(result.skipped.unsupportedWindows == 1)
            #expect(result.skipped.unsupported == invalid.count - 1)
            #expect(result.skipped.unsupportedHyperKey)
            #expect(result.selecting(.snippets).skipped == .init())
        }

        @Test func duplicateTargetsKeepTheFirstShortcutAndMissingAppsAreReported() throws {
            var app = command("applications", "app")
            app["id"] = "c:r:applications::*::application::=::/nonexistent/\(UUID().uuidString).app"
            let result = try mapped(
                [
                    command("notes", "showNotes", code: 45), command("notes", "showNotes", code: 4), app
                ], hyper: "none")
            #expect(
                result.backup.hotkeys?.commands?[CommandID.showNotes.rawValue]?.shortcut?.carbonKeyCode == 45)
            #expect(result.skipped.duplicates == 1)
            #expect(result.skipped.unavailableApps == 1)
            #expect(!result.skipped.unsupportedHyperKey)
            #expect(result.backup.settings?.hyperKeyIncludesShift == nil)
        }

        private func command(
            _ group: String, _ name: String, code: Any = 1, modifiers: [String] = ["Meta"],
            kind: String = "SingleStep", locality: String = "Global", keyType: String = "LayoutIndependent"
        ) -> [String: Any] {
            let shortcut: [String: Any] = [
                "key": ["type": keyType, "code": code], "modifiers": modifiers.map { ["modifier": $0] }
            ]
            return [
                "extensionId": "e:r:\(group)", "id": "c:r:\(group)::-::\(name)",
                "macosHotkey": ["kind": ["type": kind, "shortcut": shortcut], "locality": locality]
            ]
        }

        private func mapped(_ commands: [[String: Any]], hyper: String) throws -> RaycastImport.Result {
            let general: [String: Any] = ["hyperKeyCode": hyper, "hyperKeyIncludeShift": true]
            let json: [String: Any] = [
                "settings": ["general": general, "commands": commands],
                "snippets": ["snippets": [["title": "Signature", "text": "Sam", "keyword": "!sig"]]]
            ]
            return try RaycastImportReader.map(JSONSerialization.data(withJSONObject: json))
        }

        // MARK: - Decryption

        @Test(arguments: [0, 7])
        func theContainerDecryptsToItsPayloadFromAnySlice(_ leadingBytes: Int) throws {
            let raw = Data(repeating: 0x00, count: leadingBytes) + (try Export().file)
            let payload = try RaycastDecoder.decrypt(
                raw.dropFirst(leadingBytes), passphrase: Export.passphrase)
            #expect(payload == Export.payload)
        }

        @Test func aWrongPassphraseIsReportedAsIncorrect() throws {
            let file = try Export().file
            #expect(throws: RaycastImportError.incorrectPassphrase) {
                try RaycastDecoder.decrypt(file, passphrase: "wrong-passphrase")
            }
        }

        @Test func aFileMissingItsFirstByteIsNotAnExport() throws {
            let file = try Export().file
            #expect(throws: RaycastImportError.notRaycastFile) {
                try RaycastDecoder.decrypt(file.dropFirst(), passphrase: Export.passphrase)
            }
        }

        @Test func anUnknownContainerSchemaIsCorrupt() throws {
            #expect(try Zlib.gunzip(Export.gzippedHeader) == Export.header(schemaVersion: 3))
            let file = try Export(gzippedHeader: Export.gzip(Export.header(schemaVersion: 4))).file
            #expect(throws: RaycastImportError.corrupt) {
                try RaycastDecoder.decrypt(file, passphrase: Export.passphrase)
            }
        }

        @Test(arguments: 0..<8)
        func aCutInsideTheSignatureIsNotAnExport(_ length: Int) throws {
            let file = try Export().file
            #expect(throws: RaycastImportError.notRaycastFile) {
                try RaycastDecoder.decrypt(file.prefix(length), passphrase: "")
            }
        }

        @Test(arguments: 8..<Export.payloadStart)
        func aCutBeforeThePayloadIsCorrupt(_ length: Int) throws {
            let file = try Export().file
            #expect(throws: RaycastImportError.corrupt) {
                try RaycastDecoder.decrypt(file.prefix(length), passphrase: "")
            }
        }

        @Test(arguments: [0, 1, 0x0010_0001, 0xffff_ffff] as [UInt32])
        func anOutOfRangeHeaderLengthIsCorrupt(_ headerLength: UInt32) throws {
            var file = try Export().file
            file.replaceSubrange(8..<12, with: withUnsafeBytes(of: headerLength.littleEndian) { Data($0) })
            #expect(throws: RaycastImportError.corrupt) {
                try RaycastDecoder.decrypt(file, passphrase: "")
            }
        }

        @Test func scryptMatchesTheFirstVectorOfRFC7914() {
            let key = Scrypt.derive(passphrase: [], salt: [], n: 16, r: 1, p: 1, dkLen: 64)
            #expect(
                key.map { String(format: "%02x", $0) }.joined()
                    == "77d6576238657b203b19ca42c18a0497f16b4844e3074ae8dfdffa3fede21442"
                    + "fcd0069ded0948f8326a753a0fc81f17e8d3e0fb2e0d3628cf35e20c38d18906")
        }

        // MARK: - gzip

        @Test(arguments: [0, 32])
        func gunzipReadsASliceFromItsOwnStart(_ leadingBytes: Int) throws {
            let raw = Data(repeating: 0xa5, count: leadingBytes) + Export.gzippedPayload
            #expect(try Zlib.gunzip(raw.dropFirst(leadingBytes)) == Export.payload)
        }

        @Test func gunzipRejectsBytesThatAreNotGzip() {
            #expect(throws: ZlibError.notGzip) {
                try Zlib.gunzip(Data(repeating: 0x00, count: 32))
            }
        }

        /// Built at test time, never committed: 70 MB, past the 64 MB default cap.
        @Test func theImportCapInflatesWhatTheDefaultCapRefuses() throws {
            let length = 70 * 1024 * 1024
            let gzipped = try Export.gzip(Data(repeating: 0x5a, count: length))
            #expect(throws: ZlibError.tooLarge) {
                try Zlib.gunzip(gzipped)
            }
            #expect(try Zlib.gunzip(gzipped, maxOutput: 512 * 1024 * 1024).count == length)
        }
    }
}

/// A `RAYCFG3` container sealed in-process, so no real export is committed.
private struct Export {
    static let passphrase = "12345678"
    static let payload = Data(#"{"raycast_version":"1.104.24"}"#.utf8)

    /// `payload` gzipped with mtime 0, so the bytes are stable.
    static let gzippedPayload = Data([
        0x1f, 0x8b, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00, 0x02, 0xff, 0xab, 0x56,
        0x2a, 0x4a, 0xac, 0x4c, 0x4e, 0x2c, 0x2e, 0x89, 0x2f, 0x4b, 0x2d, 0x2a,
        0xce, 0xcc, 0xcf, 0x53, 0xb2, 0x52, 0x32, 0xd4, 0x33, 0x34, 0x30, 0xd1,
        0x33, 0x32, 0x51, 0xaa, 0x05, 0x00, 0x6f, 0xf1, 0x55, 0x48, 0x1e, 0x00,
        0x00, 0x00
    ])

    /// `header(schemaVersion: 3)` gzipped, written out so `payloadStart` can bound a table.
    static let gzippedHeader = Data([
        0x1f, 0x8b, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xff, 0xab, 0x56,
        0x4a, 0x2c, 0x28, 0x08, 0x4b, 0x2d, 0x2a, 0xce, 0xcc, 0xcf, 0x53, 0xb2,
        0x52, 0x32, 0xd2, 0x33, 0xd0, 0x33, 0xd5, 0x33, 0x50, 0xd2, 0x51, 0x4a,
        0xcd, 0x4b, 0x2e, 0xaa, 0x2c, 0x28, 0x01, 0x0b, 0x57, 0x2b, 0x65, 0x96,
        0x01, 0x25, 0x8d, 0x09, 0x00, 0xa0, 0xae, 0xe2, 0xc4, 0x9c, 0x12, 0x90,
        0x31, 0x04, 0x80, 0x52, 0x2d, 0x50, 0x69, 0x72, 0x46, 0x6a, 0x6e, 0x22,
        0xdc, 0x6a, 0xe3, 0x5a, 0x00, 0xc6, 0xd2, 0xb2, 0x5e, 0x8b, 0x00, 0x00,
        0x00
    ])

    static let payloadStart = 12 + gzippedHeader.count

    /// scrypt of `passphrase` over the header's salt, derived once offline: only the decoder pays.
    static let key = SymmetricKey(data: [
        0x6b, 0xde, 0x99, 0x5d, 0x01, 0x08, 0xcc, 0x30, 0x60, 0x25, 0xfb, 0x76, 0xb7, 0x72, 0xbf, 0x5b,
        0xbf, 0x54, 0xdd, 0x40, 0xcc, 0xc5, 0x82, 0x8e, 0x82, 0x33, 0xb5, 0xdb, 0x6f, 0xbc, 0x72, 0xeb
    ])

    static func header(schemaVersion: Int) -> Data {
        let iv = String(repeating: "33", count: 16)
        let salt = String(repeating: "22", count: 16)
        return Data(
            #"{"appVersion":"2.0.5.0","encryption":{"iv":"\#(iv)","salt":"\#(salt)"},"#
                .appending(#""schemaVersion":\#(schemaVersion)}"#).utf8)
    }

    /// `gunzip` reads the frame and the DEFLATE stream only, so the trailer's CRC is left zero.
    static func gzip(_ data: Data) throws -> Data {
        var out = Data([0x1f, 0x8b, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xff])
        out.append(try (data as NSData).compressed(using: .zlib) as Data)
        out.append(Data(count: 4))
        withUnsafeBytes(of: UInt32(truncatingIfNeeded: data.count).littleEndian) {
            out.append(contentsOf: $0)
        }
        return out
    }

    let file: Data

    init(gzippedHeader: Data = Self.gzippedHeader) throws {
        let nonce = try AES.GCM.Nonce(data: Data(repeating: 0x33, count: 16))
        let sealed = try AES.GCM.seal(Self.gzippedPayload, using: Self.key, nonce: nonce)
        var file = Data("RAYCFG3\n".utf8)
        withUnsafeBytes(of: UInt32(gzippedHeader.count).littleEndian) { file.append(contentsOf: $0) }
        file.append(gzippedHeader)
        file.append(sealed.ciphertext)
        file.append(sealed.tag)
        self.file = file
    }
}
