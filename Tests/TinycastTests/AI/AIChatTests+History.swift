import Foundation
import Testing

@testable import Tinycast

extension AIChatTests {
    private static let png = AIImage(data: Data([0x89, 0x50, 0x4E, 0x47]), mimeType: "image/png")

    // MARK: Round trips

    @Test func savingCreatesOneSearchableSummary() throws {
        let scratch = try ChatScratch()
        let session = Self.interruptedChat()
        scratch.store.save(session)
        #expect(scratch.store.conversations.count == 1)
        #expect(scratch.store.search("hello").first?.id == session.id)
    }

    @Test func aTranscriptAndItsImagesSurviveReopeningAndTravelWithTheRequest() throws {
        let scratch = try ChatScratch()
        let session = Self.interruptedChat()
        scratch.store.save(session)
        let reopened = scratch.reopened()
        reopened.load()
        let loaded = try #require(reopened.session(id: session.id))
        #expect(loaded.messages.count == 2)
        #expect(loaded.messages.first?.images == [Self.png])
        #expect(session.requestMessages().first?.images == [Self.png])
    }

    /// An interrupted partial answer is kept and closed by a note, as a cancel's is.
    @Test func anInterruptedReplyIsRepairedOnReopeningWithItsSearchesFinished() throws {
        let scratch = try ChatScratch()
        let session = Self.interruptedChat()
        scratch.store.save(session)
        let reply = try #require(scratch.reopened().session(id: session.id)?.messages.last)
        #expect(reply.state == .failed)
        #expect(reply.text == "Partial\n\nResponse interrupted.")
        #expect(
            reply.searches == [ChatSearch(query: "india news", isComplete: true, textOffset: 3, sequence: 0)])
    }

    @Test func deletingAChatRemovesItsSummaryAndCascadesToItsMessages() throws {
        let scratch = try ChatScratch()
        let session = Self.interruptedChat()
        scratch.store.save(session)
        let reopened = scratch.reopened()
        reopened.load()
        reopened.remove(id: session.id)
        #expect(reopened.conversations.isEmpty)
        #expect(reopened.session(id: session.id) == nil)
    }

    @Test func savingARepairedChatPersistsTheRepairAndKeepsItsSearches() throws {
        let scratch = try ChatScratch()
        let created = Date(timeIntervalSince1970: 3_000)
        var session = ChatSession(createdAt: created)
        session.append(ChatMessage(role: .user, text: "Ask", sentAt: created))
        session.append(
            ChatMessage(
                role: .assistant, text: "Cut", state: .streaming, sentAt: created + 1,
                searches: [ChatSearch(query: "news", isComplete: false, textOffset: 1, sequence: 0)]))
        scratch.store.save(session)

        let reopened = scratch.reopened()
        let repaired = try #require(reopened.session(id: session.id))
        #expect(repaired.messages.last?.state == .failed)
        reopened.save(repaired)

        let verified = try #require(scratch.reopened().session(id: session.id)?.messages.last)
        #expect(verified.state == .failed)
        #expect(
            verified.searches == [ChatSearch(query: "news", isComplete: true, textOffset: 1, sequence: 0)])
    }

    // MARK: Tail saves

    @Test func repeatedSavesRewriteOnlyTheMutableTail() throws {
        let scratch = try ChatScratch()
        let session = try Self.savedTwiceAfterTampering(scratch)
        let loaded = try #require(scratch.reopened().session(id: session.id))
        #expect(loaded.messages.count == 4, "repeated saves never duplicate messages")
        #expect(loaded.messages.first?.text == "tampered", "settled rows are never rewritten")
        #expect(
            loaded.messages.first?.images.first?.mimeType == "tampered/x", "an image blob is written once")
        #expect(loaded.messages.last?.text == "Reply two")
        #expect(
            loaded.messages.last?.searches == [
                ChatSearch(query: "docs", isComplete: true, textOffset: 0, sequence: 0)
            ],
            "tail searches reinsert without tripping their primary key")
    }

    @Test func aStoreHoldingMoreRowsThanMemoryIsRewrittenWhole() throws {
        let scratch = try ChatScratch()
        let session = try Self.savedTwiceAfterTampering(scratch)
        try scratch.execute(
            """
            INSERT INTO messages(id, conversation_id, position, role, text, state, sent_at)
            VALUES('ghost', '\(session.id.uuidString)', 9, 'assistant', 'ghost', 'complete', 0);
            """)
        scratch.store.save(session)
        let reconciled = try #require(scratch.reopened().session(id: session.id))
        #expect(reconciled.messages.count == 4)
        #expect(reconciled.messages.first?.text == "First")
    }

    // MARK: Arrival order

    @Test func aSearchBetweenTwoCallsPartsThemLiveAndAfterReopening() async throws {
        let scratch = try ChatScratch()
        let chat = try await Self.replyWithASearchBetweenTwoCalls(scratch)
        let expected = ["tools a", "search news", "tools b", "text Done."]
        #expect(Self.shape(chat.session.messages.last?.segments) == expected, "live, before any text arrived")
        let reloaded = scratch.reopened().session(id: chat.session.id)
        #expect(Self.shape(reloaded?.messages.last?.segments) == expected)
        #expect(
            try scratch.count("SELECT position FROM message_searches") == 1,
            "a search's position is its place among the reply's searches and calls")
    }

    @Test func aChatStoredWithEachTablesOwnPositionsLoadsWithTiesGoingToTheSearch() async throws {
        let scratch = try ChatScratch()
        let chat = try await Self.replyWithASearchBetweenTwoCalls(scratch)
        try scratch.execute(
            """
            UPDATE message_searches SET position = 0;
            UPDATE message_tools SET position = 1 WHERE call_id = 'b';
            """)
        let older = scratch.reopened().session(id: chat.session.id)
        #expect(Self.shape(older?.messages.last?.segments) == ["search news", "tools a,b", "text Done."])
    }

    // MARK: Tool uses

    @Test func toolUsesPersistInOrderAndARunningCallSettlesAsFailed() throws {
        let scratch = try ChatScratch()
        var session = ChatSession()
        session.append(ChatMessage(role: .user, text: "go"))
        session.append(
            ChatMessage(
                role: .assistant, text: "working", state: .complete,
                toolUses: [
                    ChatToolUse(
                        callID: "c1", origin: "Files", title: "read", state: .completed, textOffset: 3,
                        sequence: 0),
                    ChatToolUse(
                        callID: "c2", origin: "Files", title: "write", state: .running, textOffset: 7,
                        sequence: 1)
                ]))
        session.append(ChatMessage(role: .user, text: "list my PRs", toolScope: "github"))
        session.append(ChatMessage(role: .assistant, text: "Two open."))
        scratch.store.save(session)

        let reloaded = try #require(scratch.reopened().session(id: session.id))
        #expect(reloaded.messages[2].toolScope == "github", "so Regenerate addresses the same server")
        #expect(reloaded.messages[0].toolScope == nil)
        let uses = reloaded.messages[1].toolUses
        #expect(uses.map(\.title) == ["read", "write"])
        #expect(uses.last?.state == .failed, "a call left running belonged to a process that is gone")
    }

    // MARK: Retention

    @Test func retentionPrunesOnlyTheChatPastTheCutoff() throws {
        let scratch = try ChatScratch()
        let (stale, fresh) = Self.staleAndFresh(in: scratch)
        #expect(scratch.store.conversations.count == 2)
        let cutoff = try #require(AIRetention.month.cutoff(from: Self.retentionNow))
        #expect(scratch.store.prune(before: cutoff) == 1)
        #expect(scratch.store.conversations.map(\.id) == [fresh])
        #expect(scratch.store.session(id: stale) == nil)
        #expect(scratch.store.session(id: fresh)?.messages.count == 2)
        #expect(scratch.store.prune(before: cutoff) == 0, "a second prune finds nothing left")
    }

    /// The cascade has to reach the child tables, or blobs outlive the chat that carried them.
    @Test func pruningCascadesToMessagesAndImages() throws {
        let scratch = try ChatScratch()
        _ = Self.staleAndFresh(in: scratch)
        let cutoff = try #require(AIRetention.month.cutoff(from: Self.retentionNow))
        _ = scratch.store.prune(before: cutoff)
        #expect(try scratch.count("SELECT COUNT(*) FROM messages") == 2)
        #expect(try scratch.count("SELECT COUNT(*) FROM message_images") == 0)
    }

    @Test func foreverNamesNoCutoff() {
        #expect(AIRetention.forever.cutoff(from: Self.retentionNow) == nil)
    }

    // MARK: Renames and pins

    /// A rename or a pin is the reader's; neither a later save nor a retention sweep may undo it.
    @Test func aRenameIsTrimmedSearchableAndSurvivesALaterSave() throws {
        let scratch = try ChatScratch()
        let fresh = scratch.saved("a fresh question", at: Self.renameNow)
        scratch.store.rename(id: fresh, to: "  Trip planning  ")
        #expect(scratch.store.conversation(id: fresh)?.displayTitle == "Trip planning")
        #expect(scratch.store.search("trip").first?.id == fresh)

        var continued = try #require(scratch.store.session(id: fresh))
        continued.append(ChatMessage(role: .user, text: "and hotels?", sentAt: Self.renameNow))
        scratch.store.save(continued)
        #expect(scratch.store.conversation(id: fresh)?.displayTitle == "Trip planning")
    }

    @Test func renamesAndPinsSurviveReopening() throws {
        let scratch = try ChatScratch()
        let fresh = scratch.saved("a fresh question", at: Self.renameNow)
        let pinned = scratch.saved("a keeper", at: Self.renameNow - 90 * 86_400)
        scratch.store.rename(id: fresh, to: "Trip planning")
        scratch.store.setPinned(true, id: pinned)
        let reopened = scratch.reopened()
        reopened.load()
        #expect(reopened.conversation(id: fresh)?.customTitle == "Trip planning")
        #expect(reopened.conversation(id: pinned)?.isPinned == true)
    }

    @Test func aBlankRenameHandsTheTitleBackToTheFirstQuestion() throws {
        let scratch = try ChatScratch()
        let fresh = scratch.saved("a fresh question", at: Self.renameNow)
        scratch.store.rename(id: fresh, to: "Trip planning")
        scratch.store.rename(id: fresh, to: "   ")
        #expect(scratch.store.conversation(id: fresh)?.displayTitle == "a fresh question")
    }

    @Test func aPinnedChatOutlivesRetention() throws {
        let scratch = try ChatScratch()
        let old = scratch.saved("an old question", at: Self.renameNow - 90 * 86_400)
        let pinned = scratch.saved("a keeper", at: Self.renameNow - 90 * 86_400)
        scratch.saved("a fresh question", at: Self.renameNow)
        scratch.store.setPinned(true, id: pinned)
        let cutoff = try #require(AIRetention.month.cutoff(from: Self.renameNow))
        #expect(scratch.store.prune(before: cutoff) == 1)
        #expect(scratch.store.conversation(id: old) == nil)
        #expect(scratch.store.session(id: pinned) != nil)
    }

    @Test func deleteAllKeepsThePinnedChatAndCascadesAwayDeletedRenames() throws {
        let scratch = try ChatScratch()
        let fresh = scratch.saved("a fresh question", at: Self.renameNow)
        let pinned = scratch.saved("a keeper", at: Self.renameNow)
        scratch.store.rename(id: fresh, to: "Trip planning")
        scratch.store.setPinned(true, id: pinned)
        scratch.store.clearAll()
        #expect(scratch.store.conversations.map(\.id) == [pinned])
        #expect(try scratch.count("SELECT COUNT(*) FROM conversation_details") == 1)
    }

    // MARK: Titles

    @Test(
        arguments: [
            ("Title: \"Weekend Hiking Trip Plan.\"\nmore", "Weekend Hiking Trip Plan"),
            ("## Trip plan", "Trip plan"),
            ("  \n ", nil)
        ] as [(String, String?)])
    func aGeneratedTitleLosesItsLabelQuotesFullStopAndSecondLine(_ answer: String, _ title: String?) {
        #expect(ChatTitle.sanitize(answer) == title)
    }

    @Test func aTitleIsAskedForFromTheFirstQuestionAndAnswer() {
        var session = ChatSession()
        #expect(ChatTitle.description(of: session) == nil, "an empty chat has nothing to name")
        session.append(ChatMessage(role: .user, text: "Is 1001 prime?"))
        #expect(
            ChatTitle.description(of: session) == "User: Is 1001 prime?", "while the answer is still coming")
        session.append(ChatMessage(role: .assistant, text: "No: 7 × 11 × 13."))
        #expect(ChatTitle.description(of: session) == "User: Is 1001 prime?\nAssistant: No: 7 × 11 × 13.")
    }

    @Test func aGeneratedTitleSurvivesALaterSaveAndReopeningButARenameWins() throws {
        let scratch = try ChatScratch()
        let id = scratch.saved("Is 1001 prime?", at: Self.renameNow)
        scratch.store.setGeneratedTitle("Prime factors of 1001", id: id)
        #expect(scratch.store.conversation(id: id)?.displayTitle == "Prime factors of 1001")
        scratch.store.save(try #require(scratch.store.session(id: id)))
        let reopened = scratch.reopened()
        reopened.load()
        #expect(reopened.conversation(id: id)?.generatedTitle == "Prime factors of 1001")
        reopened.rename(id: id, to: "Maths")
        #expect(reopened.conversation(id: id)?.displayTitle == "Maths")
    }

    // MARK: Fixtures

    private static let retentionNow = Date(timeIntervalSince1970: 1_000_000)
    private static let renameNow = Date(timeIntervalSince1970: 2_000_000)

    /// A reply cut off mid-stream, a search into it, as a crash would leave it on disk.
    private static func interruptedChat() -> ChatSession {
        let created = Date(timeIntervalSince1970: 1_000)
        var session = ChatSession(createdAt: created)
        session.append(ChatMessage(role: .user, text: "Hello", sentAt: created, images: [png]))
        session.append(
            ChatMessage(
                role: .assistant, text: "Partial", state: .streaming, sentAt: created + 1,
                searches: [ChatSearch(query: "india news", isComplete: false, textOffset: 3, sequence: 0)]))
        return session
    }

    /// Two turns whose first rows were marked on disk before the second turn's saves.
    private static func savedTwiceAfterTampering(_ scratch: ChatScratch) throws -> ChatSession {
        let created = Date(timeIntervalSince1970: 2_000)
        var session = ChatSession(createdAt: created)
        session.append(ChatMessage(role: .user, text: "First", sentAt: created, images: [png]))
        session.append(ChatMessage(role: .assistant, text: "Reply one", sentAt: created + 1))
        scratch.store.save(session)
        try scratch.execute("UPDATE messages SET text = 'tampered' WHERE position = 0;")
        try scratch.execute("UPDATE message_images SET mime_type = 'tampered/x';")

        session.append(ChatMessage(role: .user, text: "Second", sentAt: created + 2))
        session.append(ChatMessage(role: .assistant, text: "", state: .streaming, sentAt: created + 3))
        scratch.store.save(session)
        var reply = try #require(session.messages.last)
        reply.text = "Reply two"
        reply.state = .complete
        reply.searches = [ChatSearch(query: "docs", isComplete: true, textOffset: 0, sequence: 0)]
        session.replaceLast(with: reply)
        scratch.store.save(session)
        scratch.store.save(session)
        return session
    }

    private static func replyWithASearchBetweenTwoCalls(_ scratch: ChatScratch) async throws -> AIChatState {
        let chat = AIChatState(history: scratch.store)
        let provider = ScriptedProvider(rounds: [
            [
                .toolCall(id: "a", origin: "Files", title: "read"), .toolResult(id: "a", isError: false),
                .searching("news"), .searched("news"),
                .toolCall(id: "b", origin: "Files", title: "list"), .toolResult(id: "b", isError: false),
                .text("Done."), .finished
            ]
        ])
        try #require(chat.send("go", using: provider))
        await settled(chat)
        return chat
    }

    private static func staleAndFresh(in scratch: ChatScratch) -> (stale: UUID, fresh: UUID) {
        let picture = AIImage(data: Data(repeating: 7, count: 64), mimeType: "image/png")
        let stale = scratch.saved("question", at: retentionNow - 40 * 86_400, images: [picture])
        let fresh = scratch.saved("question", at: retentionNow - 2 * 86_400)
        return (stale, fresh)
    }

    private static func shape(_ segments: [ChatSegment]?) -> [String] {
        (segments ?? []).map { segment in
            switch segment {
            case .text(let text): "text \(text)"
            case .search(let search): "search \(search.query ?? "")"
            case .tools(let uses): "tools \(uses.map(\.callID).joined(separator: ","))"
            case .reasoning(let block): "reasoning \(block.text)"
            }
        }
    }
}
