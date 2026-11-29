import Foundation
import Testing

@testable import Tinycast

/// The frames both helpers and Settings' own process speak: bounded both ways, nil at a clean end.
@MainActor
@Suite(.timeLimit(.minutes(1)))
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

    // MARK: Process links

    /// A link to a peer that echoes every frame and ends at `quit`, as Settings' process ends.
    private func echoingPeer() async throws -> ProcessLink<Message, Message> {
        let peer = try await NodeScript(
            "Platform/process-link-peer.js", in: scratch, named: "process-link-peer")
        return try ProcessLink<Message, Message>.spawn(peer.node, arguments: [peer.executable.path])
    }

    @Test func theLinkDeliversLargeFramesInOrder() async throws {
        let link = try await echoingPeer()
        let (replies, reply) = AsyncStream.makeStream(of: Message.self)
        link.onReceive = { reply.yield($0) }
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
}
