import Foundation
import Testing

@testable import Tinycast

extension AIChatTests {
    // MARK: Turns

    @Test func regeneratingReplacesTheReplyAndAsksTheSameQuestion() async throws {
        let scratch = try ChatScratch()
        let chat = AIChatState(history: scratch.store)
        let provider = ScriptedProvider(rounds: [[.text("First"), .finished], [.text("Second"), .finished]])
        chat.send("Why?", using: provider)
        await Self.settled(chat)
        #expect(chat.lastAssistantText == "First")
        #expect(chat.regenerate(using: provider))
        await Self.settled(chat)
        #expect(chat.session.messages.map(\.text) == ["Why?", "Second"])
        #expect(provider.requests.last?.messages.map(\.text) == ["Why?"], "not the discarded answer")
        #expect(scratch.store.session(id: chat.session.id)?.messages.map(\.text) == ["Why?", "Second"])
    }

    @Test func followUpsAndToolRoundsIdentifyTheirConversationButANewChatDoesNot() async throws {
        let scratch = try ChatScratch()
        let chat = AIChatState(history: scratch.store)
        let provider = ScriptedProvider(rounds: [[.text("First"), .finished], [.text("Second"), .finished]])
        let firstID = chat.session.id
        chat.send("Research", using: provider)
        await Self.settled(chat)
        chat.send("Elaborate", using: provider)
        await Self.settled(chat)
        #expect(provider.requests.map(\.conversationID) == [firstID, firstID])
        let first = try #require(provider.requests.first)
        #expect(first.continuing(with: first.messages, tools: []).conversationID == firstID)

        chat.startNewChat()
        chat.send("Start again", using: provider)
        await Self.settled(chat)
        #expect(provider.requests.last?.conversationID != firstID)
    }

    /// Naming hangs off this hook, so a state made after it is set must be told too.
    @Test func everySurfaceReportsAWholeReplyButNotAFailedOne() async throws {
        let scratch = try ChatScratch()
        let chats = AIChatSurfacesState(history: scratch.store)
        var finished: [UUID] = []
        chats.onReplyFinished = { finished.append($0.session.id) }
        chats.window.send("Hi", using: ScriptedProvider(rounds: [[.text("Yo"), .finished]]))
        await Self.settled(chats.window)
        chats.newWindowChat()
        chats.window.send("Again", using: ScriptedProvider(rounds: [[.text("Yo"), .finished]]))
        await Self.settled(chats.window)
        chats.quickAI.send("Quick", using: ScriptedProvider(rounds: [[.text("Yo"), .finished]]))
        await Self.settled(chats.quickAI)
        #expect(finished.count == 3)
        chats.quickAI.send("Fails", using: ScriptedProvider(rounds: [[.text("Half")]]))
        await Self.settled(chats.quickAI)
        #expect(finished.count == 3)
    }

    @Test func aReplyKeepsTheUsageItsRouteReportedAcrossReopening() async throws {
        let scratch = try ChatScratch()
        let reported = AIUsage(
            inputTokens: 10, outputTokens: 59, cachedInputTokens: 6_401, reasoningTokens: 51,
            contextWindow: 200_000, costUSD: 0.0009)
        let chat = AIChatState(history: scratch.store)
        chat.send("Hi", using: ScriptedProvider(rounds: [[.text("Yo"), .usage(reported), .finished]]))
        await Self.settled(chat)
        #expect(chat.usage == reported)
        #expect(reported.contextTokens == 6_470, "the context counts cached prompt tokens too")
        let reopened = AIChatState(history: scratch.reopened())
        #expect(reopened.open(id: chat.session.id))
        #expect(reopened.usage == reported)
    }

    // MARK: Reasoning

    @Test func thinkingFoldsIntoBlocksPinnedWhereTheAnswerPausedAndNeverLeaksIntoIt() async throws {
        let scratch = try ChatScratch()
        let (chat, _) = await Self.reasonedChat(scratch)
        let reply = try #require(chat.session.messages.last)
        #expect(
            reply.reasoning.map(\.text) == ["Let me see.", "Checking."], "resumed thinking is a second block")
        #expect(reply.reasoning.map(\.textOffset) == [0, 6])
        #expect(reply.text == "Answer more")
        #expect(reply.reasoning.allSatisfy { $0.duration != nil }, "every block knows how long it thought")
    }

    @Test func theNextTurnResendsTheAnswerNeverTheThinking() async throws {
        let scratch = try ChatScratch()
        let (chat, provider) = await Self.reasonedChat(scratch)
        chat.send("And?", using: provider)
        await Self.settled(chat)
        #expect(provider.requests.last?.messages.map(\.text) == ["Why?", "Answer more", "And?"])
    }

    @Test func reasoningSurvivesReopeningTheChat() async throws {
        let scratch = try ChatScratch()
        let (chat, _) = await Self.reasonedChat(scratch)
        let reloaded = try #require(scratch.reopened().session(id: chat.session.id))
        #expect(reloaded.messages[1].reasoning == chat.session.messages[1].reasoning)
    }

    /// Only the end is trimmed; the start and the middle are kept.
    @Test(arguments: [
        ("Let me see.\n\n", "Let me see."), ("One.\n\nTwo. \n \t\n", "One.\n\nTwo."),
        ("  Indented\nlines", "  Indented\nlines"), (" \n\n", ""), ("", "")
    ])
    func reasoningShowsWithoutItsClosingBlankLines(_ text: String, _ shown: String) {
        #expect(ChatReasoning(text: text, textOffset: 0, duration: 1).displayText == shown)
    }

    // MARK: Models and presets

    @Test func aNewChatHoldsItsModelPickAndItsFirstSaveRecordsIt() async throws {
        let scratch = try ChatScratch()
        let opus = AIModelSelection.claude(model: "opus", effort: "high")
        let chat = AIChatState(history: scratch.store)
        chat.setModel(opus)
        #expect(chat.session.model == opus, "before its first message")
        chat.send("Hi", using: ScriptedProvider(rounds: []), model: opus)
        #expect(scratch.reopened().session(id: chat.session.id)?.model == opus)
        await Self.settled(chat)
    }

    @Test func aChatReopensOnItsLatestModelPick() async throws {
        let scratch = try ChatScratch()
        let chat = AIChatState(history: scratch.store)
        chat.send("Hi", using: ScriptedProvider(rounds: []), model: .claude(model: "opus", effort: "high"))
        await Self.settled(chat)
        let sonnet = AIModelSelection.claude(model: "sonnet", effort: nil)
        chat.setModel(sonnet)
        let reopened = AIChatState(history: scratch.reopened())
        #expect(reopened.open(id: chat.session.id))
        #expect(reopened.session.model == sonnet)
    }

    @Test func anEmptyChatTakesAPresetsModelAndToolsAndFollowsItsEdits() throws {
        let scratch = try ChatScratch()
        let preset = Self.seoPreset()
        let chat = AIChatState(history: scratch.store)
        #expect(chat.usePreset(preset))
        #expect(chat.session.model == preset.model)
        #expect(!chat.toolScope.allows("files"))
        var edited = preset
        edited.instructions = "Review for tone."
        chat.followPreset(id: preset.id, to: edited)
        #expect(chat.session.preset?.instructions == "Review for tone.")
    }

    @Test func aStartedChatKeepsThePresetItWasFirstSentWithAndTheToolsItLastSentWith() async throws {
        let scratch = try ChatScratch()
        let preset = Self.seoPreset()
        var edited = preset
        edited.instructions = "Review for tone."
        let chat = AIChatState(history: scratch.store)
        chat.usePreset(preset)
        chat.followPreset(id: preset.id, to: edited)
        chat.toolScope.toggle("files")
        chat.send("Hi", using: ScriptedProvider(rounds: []), model: preset.model)
        await Self.settled(chat)
        #expect(!chat.usePreset(nil))
        chat.followPreset(id: preset.id, to: nil)
        #expect(chat.session.preset != nil, "deleting the preset leaves a started chat its stamp")

        let reopened = AIChatState(history: scratch.reopened())
        #expect(reopened.open(id: chat.session.id))
        #expect(reopened.session.preset?.instructions == "Review for tone.")
        #expect(reopened.session.preset?.presetID == preset.id)
        #expect(reopened.toolScope.allows("files"))
        reopened.startNewChat()
        #expect(reopened.session.preset == nil, "the next chat starts plain")
        #expect(reopened.toolScope.allows("files"), "with every server on")
    }

    @Test func anEmptyWindowChatWithAPresetIsNotTradedForASavedChat() throws {
        let scratch = try ChatScratch()
        let chats = AIChatSurfacesState(history: scratch.store)
        scratch.saved("last question", at: Date() - 60)
        let empty = chats.window
        let preset = ChatPreset(name: "SEO", instructions: "Review for SEO.")
        empty.usePreset(preset)
        chats.applyWindowOpenPolicy(opensTo: .recent, newAfter: .fiveMinutes)
        #expect(chats.window === empty)
        #expect(empty.session.preset != nil)
        chats.followPreset(id: preset.id, to: nil)
        #expect(empty.session.preset == nil, "deleting the preset leaves the empty chat plain")
    }

    @Test func aNewChatAskedForInAnEmptyOneDropsItsPreset() throws {
        let scratch = try ChatScratch()
        let chats = AIChatSurfacesState(history: scratch.store)
        let empty = chats.window
        empty.usePreset(ChatPreset(name: "SEO", instructions: "Review for SEO."))
        chats.newWindowChat()
        #expect(chats.window === empty)
        #expect(empty.session.preset == nil)
    }

    // MARK: The window's open policy

    @Test func withNothingSavedTheWindowOpensOnItsOwnEmptyChat() throws {
        let scratch = try ChatScratch()
        let chats = AIChatSurfacesState(history: scratch.store)
        let first = chats.window
        chats.applyWindowOpenPolicy(opensTo: .recent, newAfter: .fiveMinutes)
        #expect(chats.window === first)
    }

    @Test func anEmptyChatsUnsentLineIsNotTradedForASavedChatButAnEmptyOneOpensTheRecentChat() throws {
        let scratch = try ChatScratch()
        let chats = AIChatSurfacesState(history: scratch.store)
        let first = chats.window
        let recent = scratch.saved("last question", at: Date() - 60)
        first.draft = "half a line"
        chats.applyWindowOpenPolicy(opensTo: .recent, newAfter: .fiveMinutes)
        #expect(chats.window === first)
        #expect(first.draft == "half a line")
        first.draft = ""
        chats.applyWindowOpenPolicy(opensTo: .recent, newAfter: .fiveMinutes)
        #expect(chats.window.holds(recent))
    }

    /// Whichever way the policy goes, and however long the chat sat idle.
    @Test(arguments: [
        (AIOpensTo.recent, AINewChatAfter.fiveMinutes, true), (.recent, .fiveMinutes, false),
        (.newConversation, .fiveMinutes, true), (.newConversation, .fiveMinutes, false),
        (.recent, .never, true)
    ])
    func aChatWithAnUnsentLineOrAStagedFileIsKept(
        _ opensTo: AIOpensTo, _ newAfter: AINewChatAfter, _ withLine: Bool
    ) throws {
        let scratch = try ChatScratch()
        let (chats, _) = Self.windowOnRecentChat(scratch)
        let shown = chats.window
        if withLine { shown.draft = "a follow-up" } else { shown.attach(Self.image(1)) }
        chats.applyWindowOpenPolicy(opensTo: .recent, newAfter: .fiveMinutes)
        chats.applyWindowOpenPolicy(opensTo: opensTo, newAfter: newAfter, now: Date() + 10 * 60)
        #expect(chats.window === shown)
        #expect(withLine ? shown.draft == "a follow-up" : shown.pendingAttachments.count == 1)
    }

    @Test func neverStartingANewChatKeepsResuming() throws {
        let scratch = try ChatScratch()
        let (chats, recent) = Self.windowOnRecentChat(scratch)
        chats.applyWindowOpenPolicy(opensTo: .recent, newAfter: .never, now: Date() + 10 * 60)
        #expect(chats.window.holds(recent))
    }

    @Test func withNothingUnsentAChatIdlePastTheLimitGivesWayToANewOne() throws {
        let scratch = try ChatScratch()
        let (chats, _) = Self.windowOnRecentChat(scratch)
        let shown = chats.window
        chats.applyWindowOpenPolicy(opensTo: .recent, newAfter: .fiveMinutes, now: Date() + 10 * 60)
        #expect(chats.window !== shown)
        #expect(chats.window.session.messages.isEmpty)
    }

    @Test func aNewConversationAlwaysStartsOneAndAnEmptyChatIsAlreadyNew() throws {
        let scratch = try ChatScratch()
        let (chats, recent) = Self.windowOnRecentChat(scratch)
        chats.applyWindowOpenPolicy(opensTo: .newConversation, newAfter: .never)
        #expect(!chats.window.holds(recent))
        #expect(chats.window.session.messages.isEmpty)
        let blank = chats.window
        blank.draft = "kept"
        chats.applyWindowOpenPolicy(opensTo: .newConversation, newAfter: .fiveMinutes)
        #expect(chats.window === blank)
        #expect(blank.draft == "kept")
    }

    @Test func theWindowLeavesAChatQuickAIHoldsWhereItIs() throws {
        let scratch = try ChatScratch()
        let chats = AIChatSurfacesState(history: scratch.store)
        let blank = chats.window
        let recent = scratch.saved("last question", at: Date() - 60)
        #expect(chats.openInQuickAI(id: recent))
        chats.applyWindowOpenPolicy(opensTo: .recent, newAfter: .never)
        #expect(chats.window === blank)
        #expect(chats.quickAI.holds(recent))
    }

    @Test func aReplyStillArrivingIsNotReplaced() async throws {
        let scratch = try ChatScratch()
        let chats = AIChatSurfacesState(history: scratch.store)
        let stalled = StalledProvider()
        chats.window.send("Still going", using: stalled)
        let answering = chats.window
        chats.applyWindowOpenPolicy(opensTo: .newConversation, newAfter: .fiveMinutes)
        #expect(chats.window === answering)
        stalled.finishAll()
        await Self.settled(answering)
    }

    // MARK: One live surface per chat

    /// Two surfaces editing one transcript would each save over the other.
    @Test func aQuickAIChatContinuesInTheWindowReplyAndAll() async throws {
        let scratch = try ChatScratch()
        let chats = AIChatSurfacesState(history: scratch.store)
        let stalled = StalledProvider()
        chats.quickAI.send("Quick question", using: stalled)
        let quick = chats.quickAI
        #expect(chats.continueQuickAIInWindow())
        #expect(chats.window === quick)
        #expect(chats.quickAI !== quick)
        #expect(chats.quickAI.session.messages.isEmpty)
        #expect(!chats.continueQuickAIInWindow(), "an empty Quick AI has nothing to hand over")
        #expect(!chats.openInQuickAI(id: quick.session.id), "Quick AI will not reopen the window's chat")
        stalled.finishAll()
        await Self.settled(quick)
    }

    @Test func aTypedLineAloneMovesNoChatAndJoinsTheWindowsDraft() throws {
        let scratch = try ChatScratch()
        let chats = AIChatSurfacesState(history: scratch.store)
        chats.window.draft = "Half-written"
        #expect(!chats.continueQuickAIInWindow(draft: "foo"))
        #expect(chats.window.draft == "Half-written\nfoo")
    }

    @Test func leavingAChatMidReplyNeitherCancelsItNorLosesIt() async throws {
        let scratch = try ChatScratch()
        let chats = AIChatSurfacesState(history: scratch.store)
        let stalled = StalledProvider()
        chats.window.send("Quick question", using: stalled)
        let answering = chats.window
        let id = answering.session.id
        chats.newWindowChat()
        #expect(chats.window !== answering)
        #expect(answering.isStreaming)
        #expect(chats.answeringIDs == [id])
        #expect(chats.holder(of: id) === answering)
        #expect(chats.openInWindow(id: id))
        #expect(chats.window === answering, "reopening it returns the same live state")
        stalled.finishAll()
        await Self.settled(answering)
    }

    @Test func aChatNobodyHoldsMovesFromQuickAIToTheWindow() throws {
        let scratch = try ChatScratch()
        let chats = AIChatSurfacesState(history: scratch.store)
        let settled = scratch.saved("older", at: Date(timeIntervalSince1970: 1_000))
        #expect(chats.openInQuickAI(id: settled))
        #expect(chats.openInWindow(id: settled))
        #expect(chats.quickAI.session.messages.isEmpty, "Quick AI lets it go")
    }

    @Test func deleteAllLeavesAPinnedChatOpenAndRemovesTheRest() async throws {
        let scratch = try ChatScratch()
        let chats = AIChatSurfacesState(history: scratch.store)
        let answering = chats.window
        answering.send("Question", using: ScriptedProvider(rounds: [[.text("Yo"), .finished]]))
        await Self.settled(answering)
        let answered = answering.session.id
        let pinned = scratch.saved("older", at: Date(timeIntervalSince1970: 1_000))
        #expect(chats.openInWindow(id: pinned))
        scratch.store.setPinned(true, id: pinned)
        chats.deleteAll()
        #expect(chats.window.holds(pinned))
        #expect(scratch.store.conversation(id: answered) == nil)
    }

    // MARK: Fixtures

    private static func seoPreset() -> ChatPreset {
        var tools = ChatToolScope()
        tools.toggle("files")
        return ChatPreset(
            name: "SEO", instructions: "Review for SEO.", model: .claude(model: "opus", effort: nil),
            toolScope: tools)
    }

    private static func reasonedChat(_ scratch: ChatScratch) async -> (AIChatState, ScriptedProvider) {
        let chat = AIChatState(history: scratch.store)
        let provider = ScriptedProvider(rounds: [
            [
                .thinking, .reasoning("\n\n"), .reasoning("Let me "), .reasoning("see."), .text("Answer"),
                .reasoning("Checking."), .text(" more"), .finished
            ],
            [.text("Again"), .finished]
        ])
        chat.send("Why?", using: provider)
        await settled(chat)
        return (chat, provider)
    }

    /// The window showing a chat saved a minute ago, as Recent Conversation opens it.
    private static func windowOnRecentChat(_ scratch: ChatScratch) -> (AIChatSurfacesState, UUID) {
        let chats = AIChatSurfacesState(history: scratch.store)
        let recent = scratch.saved("last question", at: Date() - 60)
        chats.applyWindowOpenPolicy(opensTo: .recent, newAfter: .fiveMinutes)
        return (chats, recent)
    }
}
