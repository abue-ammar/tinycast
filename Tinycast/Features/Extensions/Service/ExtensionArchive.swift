import Foundation
import zlib

/// Reads the publisher's ZIP32 layout from ditto --keepParent.
nonisolated struct ExtensionArchive {
    let data: Data

    func unpack(id: String, into directory: URL) throws {
        let invalid = CocoaError(.fileReadCorruptFile)
        let end = data.count - 22
        guard data.startIndex == 0, end >= 0, word(end) == 0x06054b50, word(end + 4) == 0,
            short(end + 20) == 0, short(end + 8) == short(end + 10)
        else { throw invalid }
        let count = short(end + 10)
        let central = word(end + 16)
        guard (1...4096).contains(count), central + word(end + 12) == end else { throw invalid }

        var cursor = central
        var local = 0
        var remaining = 128 * 1024 * 1024
        for _ in 0..<count {
            try Task.checkCancellation()
            guard cursor + 46 <= end, word(cursor) == 0x02014b50, word(cursor + 42) == local,
                local + 30 <= central, word(local) == 0x04034b50
            else { throw invalid }
            let flags = short(cursor + 8)
            let method = short(cursor + 10)
            let checksum = word(cursor + 16)
            let compressed = word(cursor + 20)
            let size = word(cursor + 24)
            let length = short(cursor + 28)
            let mode = short(cursor + 40) & 0o170000
            let name = cursor + 46
            let start = local + 30 + length + short(local + 28)
            let finish = start + compressed
            guard flags & ~0x0808 == 0, method == 0 || method == 8, size <= remaining,
                name + length <= end, length <= 1024, finish <= central,
                short(local + 6) == flags, short(local + 8) == method, short(local + 26) == length,
                data[name..<(name + length)] == data[(local + 30)..<(local + 30 + length)],
                let path = String(data: data[name..<(name + length)], encoding: .utf8)
            else { throw invalid }
            cursor = name + length + short(cursor + 30) + short(cursor + 32)
            remaining -= size
            // Streaming entries put their sizes and CRC in a descriptor after the payload.
            let streamed = flags & 8 != 0
            let fields = streamed ? finish + 4 : local + 14
            guard !streamed || (finish + 16 <= central && word(finish) == 0x08074b50),
                word(fields) == checksum, word(fields + 4) == compressed, word(fields + 8) == size
            else { throw invalid }
            local = streamed ? finish + 16 : finish

            let folder = path.hasSuffix("/")
            let relative = folder ? String(path.dropLast()) : path
            let parts = relative.split(separator: "/", omittingEmptySubsequences: false)
            guard parts.first == "\(id).tcext", !relative.contains("\\"),
                parts.allSatisfy({ ExtensionFileBookmark.isFilename(String($0)) })
            else { throw invalid }
            let url = directory.appending(
                path: relative, directoryHint: folder ? .isDirectory : .notDirectory)
            if folder {
                guard mode == 0o040000, size == 0, compressed == 0, mkdir(url.path, 0o700) == 0 else {
                    throw invalid
                }
                continue
            }
            guard mode == 0o100000 else { throw invalid }
            let payload = data.subdata(in: start..<finish)
            let bytes = method == 0 ? payload : try Zlib.inflateRaw(payload, maxOutput: size)
            let crc = bytes.withUnsafeBytes {
                crc32(0, $0.bindMemory(to: UInt8.self).baseAddress, UInt32(bytes.count))
            }
            guard bytes.count == size, crc == checksum else { throw invalid }
            try bytes.write(to: url, options: .withoutOverwriting)
            if relative == "\(id).tcext/Contents/MacOS/\(id)", chmod(url.path, 0o700) != 0 {
                throw CocoaError(.fileWriteNoPermission)
            }
        }
        guard cursor == end, local == central else { throw invalid }
    }

    // Callers check the enclosing header's bounds before reading its fields.
    private func short(_ offset: Int) -> Int {
        data.withUnsafeBytes {
            Int(UInt16(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt16.self)))
        }
    }

    private func word(_ offset: Int) -> Int {
        data.withUnsafeBytes {
            Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self)))
        }
    }
}
