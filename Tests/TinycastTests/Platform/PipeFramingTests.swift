import Foundation
import ProcessIO
import Testing

@testable import Tinycast

extension PlatformSuite {
    @MainActor
    @Suite("Pipe Framing", .timeLimit(.minutes(1)))
    struct PipeFramingTests {
        struct Message: Codable, Equatable, Sendable {
            let text: String
        }

        private static let long = Message(text: String(repeating: "x", count: 100))
        private static let large = Message(text: String(repeating: "x", count: 512 << 10))

        private let scratch: ScratchDirectory

        init() throws {
            scratch = try ScratchDirectory("pipe-framing")
        }

        // MARK: Frames

        @Test func aFrameRoundTrips() throws {
            let pipe = Pipe()
            try PipeFraming.write(Message(text: "hello"), to: pipe.fileHandleForWriting, maximum: 64)
            #expect(
                try PipeFraming.read(Message.self, from: pipe.fileHandleForReading, maximum: 64)
                    == Message(text: "hello"))
        }

        @Test func aWriteOverItsBoundIsRefused() {
            let pipe = Pipe()
            #expect(throws: CocoaError.self) {
                try PipeFraming.write(Self.long, to: pipe.fileHandleForWriting, maximum: 64)
            }
        }

        @Test func aFrameOverTheReadersBoundIsCorrupt() throws {
            let pipe = Pipe()
            try PipeFraming.write(Self.long, to: pipe.fileHandleForWriting, maximum: 256)
            #expect(throws: CocoaError.self) {
                try PipeFraming.read(Message.self, from: pipe.fileHandleForReading, maximum: 64)
            }
        }

        @Test func aCleanEndOfStreamReadsNil() throws {
            let pipe = Pipe()
            try pipe.fileHandleForWriting.close()
            #expect(try PipeFraming.read(Message.self, from: pipe.fileHandleForReading, maximum: 64) == nil)
        }

        // MARK: Launched executable

        private func executable() throws -> URL {
            let url = scratch.url.appending(path: "Tinycast")
            try Data("first build".utf8).write(to: url)
            return url
        }

        @Test func anUntouchedExecutableKeepsItsIdentity() throws {
            let url = try executable()
            #expect(
                LaunchedExecutable.Identity(path: url.path) == LaunchedExecutable.Identity(path: url.path))
        }

        @Test func anExecutableRewrittenInPlaceIsReplaced() throws {
            let url = try executable()
            try FileManager.default.setAttributes(
                [.modificationDate: Date(timeIntervalSince1970: 0)], ofItemAtPath: url.path)
            let launched = try #require(LaunchedExecutable.Identity(path: url.path))
            let handle = try FileHandle(forWritingTo: url)
            try handle.write(contentsOf: Data("next build".utf8))
            try handle.close()
            let current = try #require(LaunchedExecutable.Identity(path: url.path))
            #expect(current.inode == launched.inode, "the file itself stayed")
            #expect(current != launched)
        }

        @Test func aSwappedExecutableIsReplaced() throws {
            let url = try executable()
            let launched = try #require(LaunchedExecutable.Identity(path: url.path))
            try Data("next build".utf8).write(to: url, options: .atomic)
            let current = try #require(LaunchedExecutable.Identity(path: url.path))
            #expect(current.inode != launched.inode)
            #expect(current != launched)
        }

        @Test func aMissingExecutableHasNoIdentity() {
            #expect(LaunchedExecutable.Identity(path: scratch.url.appending(path: "missing").path) == nil)
        }

        // MARK: Process links

        private func echoingPeer(
            maximumFrameBytes: Int = roleMaximumFrameBytes
        ) async throws -> ProcessLink<Message, Message> {
            let peer = try await NodeScript(
                "Platform/process-link-peer.js", in: scratch, named: "process-link-peer")
            return try ProcessLink<Message, Message>.spawn(
                peer.node, arguments: [peer.executable.path], maximumFrameBytes: maximumFrameBytes)
        }

        private func standardError(ofShell script: String) async throws -> [String] {
            let errors = Pipe()
            let link = try ProcessLink<Message, Message>.spawn(
                URL(filePath: "/bin/sh"), arguments: ["-c", script], standardError: errors)
            defer { withExtendedLifetime(link) {} }
            var lines: [String] = []
            for try await line in errors.fileHandleForReading.bytes.lines { lines.append(line) }
            return lines
        }

        @Test func theLinkDeliversLargeFramesInOrder() async throws {
            let link = try await echoingPeer()
            let (replies, reply) = AsyncStream.makeStream(of: Message.self)
            link.onReceive = { message, bytes in
                #expect(bytes == (try? JSONEncoder().encode(message).count))
                reply.yield(message)
            }
            link.onClose = { _ in reply.finish() }
            link.start()
            let messages = [Self.large, Message(text: "second")]
            for message in messages { link.send(message) }

            var received: [Message] = []
            for await message in replies {
                received.append(message)
                if received.count == messages.count { break }
            }
            #expect(received == messages)
        }

        @Test func theLinkClosesOnceAtTheEndOfStream() async throws {
            let link = try await echoingPeer()
            let (closes, close) = AsyncStream.makeStream(of: (any Error)?.self)
            var closeCount = 0
            link.onClose = {
                closeCount += 1
                close.yield($0)
            }
            link.start()
            link.send(Message(text: "quit"))

            var iterator = closes.makeAsyncIterator()
            let error = try #require(await iterator.next())
            #expect(error == nil)
            #expect(!link.isOpen)
            #expect(closeCount == 1)
        }

        @Test func aStalledPeerDoesNotHideAnOversizedMessageError() async throws {
            let link = try await echoingPeer()
            let (closes, close) = AsyncStream.makeStream(of: (any Error)?.self)
            link.onClose = { close.yield($0) }
            link.start()
            let peer = try #require(link.childProcessIdentifier)
            try #require(kill(peer, SIGSTOP) == 0)
            defer { kill(peer, SIGCONT) }
            link.send(Self.large)
            link.send(Message(text: String(repeating: "x", count: 32 << 20)))

            var iterator = closes.makeAsyncIterator()
            let error = try #require(await iterator.next())
            #expect(error != nil)
            #expect(!link.isOpen)
        }

        @Test func aLinksOwnMaximumBoundsWhatItSends() async throws {
            let link = try await echoingPeer(maximumFrameBytes: 64)
            let (closes, close) = AsyncStream.makeStream(of: (any Error)?.self)
            link.onClose = { close.yield($0) }
            link.start()
            link.send(Self.long)

            var iterator = closes.makeAsyncIterator()
            let error = try #require(await iterator.next())
            #expect(error != nil)
            #expect(!link.isOpen)
        }

        @Test func terminateEndsAChildThatStoppedAnswering() async throws {
            let link = try await echoingPeer()
            let (closes, close) = AsyncStream.makeStream(of: (any Error)?.self)
            link.onClose = { close.yield($0) }
            link.start()
            let peer = try #require(link.childProcessIdentifier)
            try #require(kill(peer, SIGSTOP) == 0)
            link.terminate()

            var iterator = closes.makeAsyncIterator()
            _ = await iterator.next()
            #expect(!link.isOpen)
        }

        @Test func aChildsStandardErrorReachesThePipeItWasGiven() async throws {
            #expect(try await standardError(ofShell: "echo diagnostic >&2") == ["diagnostic"])
        }

        /// Counted by a shell, as Node opens pipes of its own.
        @Test func aSecondChildInheritsNoPipeOfTheFirst() async throws {
            let first = try await echoingPeer()
            defer { withExtendedLifetime(first) {} }
            let countingPipes = """
                fd=3; pipes=0
                while [ $fd -lt 256 ]; do
                    [ -p /dev/fd/$fd ] && pipes=$((pipes + 1))
                    fd=$((fd + 1))
                done
                echo $pipes >&2
                """
            #expect(try await standardError(ofShell: countingPipes) == ["0"])
        }
    }
}
