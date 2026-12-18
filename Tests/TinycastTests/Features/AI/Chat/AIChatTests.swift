import Foundation
import Observation
import SQLite3
import Synchronization
import Testing

@testable import Tinycast

extension AISuite {
    @MainActor
    @Suite("Chat", .timeLimit(.minutes(1)))
    struct AIChatTests {
        private static let now = Date(timeIntervalSince1970: 100)
        private static let picture = AIImage(data: Data([1, 2, 3]), mimeType: "image/png")

        // MARK: Summaries and requests

        @Test func aSummaryCollapsesTheFirstQuestionAndPreviewsTheLatestMessage() {
            let session = Self.chatEndingInAFailedReply()
            #expect(session.title == "Explain the launcher action layout")
            #expect(session.preview == "Provider failed")
        }

        @Test func aFailedReplyNeverPoisonsTheNextRequestButACompleteOneStaysContext() {
            let request = Self.chatEndingInAFailedReply().requestMessages()
            #expect(request.count == 2)
            #expect(request.last?.role == .assistant)
        }

        @Test func aSmallChatIsSentWholeAndOnlyTheNewestTurnKeepsItsImages() {
            var session = ChatSession(createdAt: Self.now)
            session.append(ChatMessage(role: .user, text: "First", sentAt: Self.now, images: [Self.picture]))
            session.append(ChatMessage(role: .assistant, text: "Reply", sentAt: Self.now))
            session.append(ChatMessage(role: .user, text: "Second", sentAt: Self.now, images: [Self.picture]))
            let request = session.requestMessages()
            #expect(request.count == 3)
            #expect(request.first?.images.isEmpty == true)
            #expect(request.last?.images == [Self.picture])
        }

        @Test func aReplyNeverSurvivesWithoutTheQuestionThatPromptedIt() {
            var session = ChatSession(createdAt: Self.now)
            session.append(
                ChatMessage(role: .user, text: String(repeating: "a", count: 100_001), sentAt: Self.now))
            session.append(ChatMessage(role: .assistant, text: "Reply", sentAt: Self.now))
            session.append(ChatMessage(role: .user, text: "Second", sentAt: Self.now))
            #expect(session.requestMessages().map(\.text) == ["Second"])
        }

        @Test func theNewestUserMessageIsNeverTrimmed() {
            let big = String(repeating: "a", count: 100_001)
            var session = ChatSession(createdAt: Self.now)
            session.append(ChatMessage(role: .user, text: big, sentAt: Self.now))
            #expect(session.requestMessages().first?.text == big)
        }

        @Test func theNewestTurnsOwnPicturesAreBoundedWhateverStagedThem() {
            var session = ChatSession(createdAt: Self.now)
            session.append(
                ChatMessage(
                    role: .user, text: "Look", sentAt: Self.now,
                    images: Array(repeating: Self.picture, count: AIAttachmentBudget.maxCount + 3)))
            #expect(session.requestMessages().last?.images.count == AIAttachmentBudget.maxCount)
        }

        @Test(arguments: [(10, ["aaaaa", "bbbbb", "cc"]), (9, ["cc"])])
        func theContextBudgetKeepsOnlyWholeTurns(_ budget: Int, _ kept: [String]) {
            let messages = [
                AIMessage(role: .user, text: "aaaaa"), AIMessage(role: .assistant, text: "bbbbb"),
                AIMessage(role: .user, text: "cc")
            ]
            #expect(ChatSession.boundedContext(messages, textBudget: budget).map(\.text) == kept)
        }

        @Test func aTranscriptNamesEachSpeakerAndEachAttachment() {
            let session = Self.answeredAttachment()
            #expect(
                session.markdownTranscript(title: "Notes")
                    == "# Notes\n\n**You** _(attached: a.txt)_\n\nSummarise this\n\n**AI**\n\nIt says x.")
        }

        @Test func theContextGaugeCountsEveryTurnThatWouldGoOutAsHistory() {
            #expect(
                Self.answeredAttachment().historyBytes == "Summarise this".utf8.count
                    + "It says x.".utf8.count)
        }

        @Test(arguments: [10, 50, 100, 1_000])
        func theGaugesCountAgreesWithTheRequest(_ budget: Int) {
            let session = ChatSession(messages: [
                ChatMessage(role: .user, text: String(repeating: "a", count: 40)),
                ChatMessage(role: .assistant, text: String(repeating: "b", count: 40)),
                ChatMessage(role: .user, text: "Now?")
            ])
            #expect(
                session.sentMessageCount(textBudget: budget)
                    == session.requestMessages(textBudget: budget).count)
        }

        @Test func onlyATrailingReplyIsDropped() {
            var session = ChatSession()
            let droppedFromEmpty = session.dropTrailingReply()
            #expect(!droppedFromEmpty, "an empty chat has no reply to drop")
            session.append(ChatMessage(role: .user, text: "Summarise this"))
            let droppedQuestion = session.dropTrailingReply()
            #expect(!droppedQuestion, "a question with no reply keeps the question")
            session.append(ChatMessage(role: .assistant, text: "It says x."))
            let droppedReply = session.dropTrailingReply()
            #expect(droppedReply)
            #expect(session.messages.map(\.role) == [.user])
        }

        @Test func aStandaloneGenerationHasNoChatContext() {
            #expect(AIRequest(messages: []).conversationID == nil)
        }

        private static func chatEndingInAFailedReply() -> ChatSession {
            var session = ChatSession(createdAt: now)
            session.append(
                ChatMessage(role: .user, text: "  Explain   the\nlauncher action layout  ", sentAt: now))
            session.append(ChatMessage(role: .assistant, text: "It uses one primary action.", sentAt: now))
            session.append(
                ChatMessage(role: .assistant, text: "Provider failed", state: .failed, sentAt: now))
            return session
        }

        private static func answeredAttachment() -> ChatSession {
            var session = ChatSession()
            session.append(
                ChatMessage(
                    role: .user, text: "Summarise this",
                    documents: [AIDocument(data: Data("x".utf8), mimeType: "text/plain", name: "a.txt")]))
            session.append(ChatMessage(role: .assistant, text: "It says x."))
            return session
        }
    }
}

// MARK: - Fixtures

extension AISuite.AIChatTests {
    @MainActor
    final class ChatScratch {
        private let directory: ScratchDirectory
        let store: ChatHistoryStore
        private var reopenedStores: [ChatHistoryStore] = []

        init() throws {
            directory = try ScratchDirectory("ai-chat")
            store = ChatHistoryStore(directory: directory.url)
        }

        isolated deinit {
            for reopened in reopenedStores { reopened.close() }
            store.close()
        }

        var database: URL { directory.url.appending(path: "ai-chats.sqlite3") }

        func reopened() -> ChatHistoryStore {
            let reopened = ChatHistoryStore(directory: directory.url)
            reopenedStores.append(reopened)
            return reopened
        }

        @discardableResult
        func saved(_ text: String, at moment: Date, images: [AIImage] = []) -> UUID {
            var session = ChatSession(createdAt: moment)
            session.append(ChatMessage(role: .user, text: text, sentAt: moment, images: images))
            session.append(ChatMessage(role: .assistant, text: "answer", sentAt: moment))
            store.save(session)
            return session.id
        }

        func scalar(_ sql: String) throws -> Int {
            try withConnection { connection in
                var statement: OpaquePointer?
                try #require(sqlite3_prepare_v2(connection, sql, -1, &statement, nil) == SQLITE_OK)
                defer { sqlite3_finalize(statement) }
                try #require(sqlite3_step(statement) == SQLITE_ROW)
                return Int(sqlite3_column_int64(statement, 0))
            }
        }

        func execute(_ sql: String) throws {
            try withConnection { connection in
                try #require(sqlite3_exec(connection, sql, nil, nil, nil) == SQLITE_OK)
            }
        }

        private func withConnection<T>(_ body: (OpaquePointer?) throws -> T) throws -> T {
            var connection: OpaquePointer?
            defer { sqlite3_close(connection) }
            try #require(sqlite3_open(database.path, &connection) == SQLITE_OK)
            return try body(connection)
        }
    }

    /// Replies stream on a task of their own; a test goes on once the chat has stopped streaming.
    static func settled(_ chat: AIChatState) async {
        for await streaming in Observations({ chat.isStreaming }) where !streaming { break }
    }

    static func image(_ stamp: UInt8) -> ChatAttachment {
        ChatAttachment(
            payload: .image(AIImage(data: Data([0x89, stamp]), mimeType: "image/png")),
            name: "shot-\(stamp).png", preview: nil)
    }
}

extension AISuite.AIChatTests {
    final class ScriptedProvider: AIProvider {
        private let state: Mutex<(rounds: [[AIStreamEvent]], seen: [AIRequest])>

        init(rounds: [[AIStreamEvent]]) {
            state = Mutex((rounds, []))
        }

        var requests: [AIRequest] { state.withLock { $0.seen } }

        func stream(_ request: AIRequest) -> AIProviderStream {
            let events = state.withLock { state in
                state.seen.append(request)
                return state.rounds.isEmpty ? [.finished] : state.rounds.removeFirst()
            }
            return AIProviderStream { continuation in
                for event in events { continuation.yield(event) }
                continuation.finish()
            }
        }
    }

    final class StalledProvider: AIProvider {
        private let state = Mutex<(open: [AIProviderStream.Continuation], released: Bool)>(([], false))

        func stream(_ request: AIRequest) -> AIProviderStream {
            AIProviderStream { continuation in
                let released = state.withLock { state in
                    if !state.released { state.open.append(continuation) }
                    return state.released
                }
                if released { Self.finish(continuation) }
            }
        }

        func finishAll() {
            let open = state.withLock { state in
                state.released = true
                defer { state.open = [] }
                return state.open
            }
            open.forEach(Self.finish)
        }

        private static func finish(_ continuation: AIProviderStream.Continuation) {
            continuation.yield(.text("done"))
            continuation.yield(.finished)
            continuation.finish()
        }
    }
}
