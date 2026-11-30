import Foundation
import Synchronization
import Testing

@testable import Tinycast

extension AIChatTests {
    private static let turn = AIRequest(messages: [AIMessage(role: .user, text: "go")])
    private static let readCall: [AIStreamEvent] = [
        .toolCallRequested(AIToolCall(id: "c", name: "fs__read", arguments: "{}"))
    ]

    // MARK: Segments

    @Test func segmentsInterleaveByOffsetWhicheverInterruptionCameFirst() {
        let use = Self.use("1", "read", .completed, offset: 2, sequence: 0)
        let search = ChatSearch(query: "q", isComplete: true, textOffset: 4, sequence: 1)
        let message = ChatMessage(role: .assistant, text: "abcdef", searches: [search], toolUses: [use])
        #expect(message.segments == [.text("ab"), .tools([use]), .text("cd"), .search(search), .text("ef")])
    }

    @Test func aSearchSplitsTheReplyWhereItHappened() {
        let search = ChatSearch(query: "india news", isComplete: false, textOffset: 3, sequence: 0)
        let message = ChatMessage(role: .assistant, text: "Partial", state: .streaming, searches: [search])
        #expect(message.segments == [.text("Par"), .search(search), .text("tial")])
    }

    @Test func aSearchAtTheStartOrPastTheEndNeverMakesAnEmptyTextSegment() {
        let first = ChatSearch(query: nil, isComplete: true, textOffset: 0, sequence: 0)
        let late = ChatSearch(query: "late", isComplete: true, textOffset: 99, sequence: 1)
        let message = ChatMessage(role: .assistant, text: "abc", searches: [first, late])
        #expect(message.segments == [.search(first), .text("abc"), .search(late)])
    }

    @Test func aRunningCallSaysSoAndNamesTheServerItIsCalling() {
        #expect(Self.use("1", "read", .running, offset: 0, sequence: 0).label == "Calling Files · read")
    }

    @Test func consecutiveCallsFormOneRunInCallOrderWhateverTheirState() {
        let uses = [
            Self.use("1", "read", .completed, offset: 2, sequence: 0),
            Self.use("2", "list", .failed, offset: 2, sequence: 1),
            Self.use("3", "find", .running, offset: 2, sequence: 2)
        ]
        let message = ChatMessage(role: .assistant, text: "abcd", toolUses: uses)
        #expect(message.segments == [.text("ab"), .tools(uses), .text("cd")])
    }

    /// No text has arrived, so every offset is 0 and only the order they came in can place them.
    @Test func searchesStaySeparateAndBreakToolRunsInAReplyWithNoText() {
        let first = Self.use("1", "read", .completed, offset: 0, sequence: 0)
        let last = Self.use("2", "list", .completed, offset: 0, sequence: 3)
        let searches = [
            ChatSearch(query: "one", isComplete: true, textOffset: 0, sequence: 1),
            ChatSearch(query: "two", isComplete: true, textOffset: 0, sequence: 2)
        ]
        let message = ChatMessage(role: .assistant, text: "", searches: searches, toolUses: [first, last])
        #expect(
            message.segments == [.tools([first]), .search(searches[0]), .search(searches[1]), .tools([last])])
    }

    @Test func atOneOffsetACallASearchAndACallKeepTheOrderTheyCameIn() {
        let first = Self.use("1", "read", .completed, offset: 2, sequence: 0)
        let search = ChatSearch(query: "q", isComplete: true, textOffset: 2, sequence: 1)
        let last = Self.use("2", "list", .completed, offset: 2, sequence: 2)
        let message = ChatMessage(role: .assistant, text: "abcd", searches: [search], toolUses: [first, last])
        #expect(
            message.segments == [.text("ab"), .tools([first]), .search(search), .tools([last]), .text("cd")])
    }

    @Test func evenWhitespaceBetweenCallsSeparatesTheirRuns() {
        let first = Self.use("1", "read", .completed, offset: 0, sequence: 0)
        let last = Self.use("2", "list", .completed, offset: 1, sequence: 1)
        let message = ChatMessage(role: .assistant, text: " ", toolUses: [first, last])
        #expect(message.segments == [.tools([first]), .text(" "), .tools([last])])
    }

    @Test func aLoneCallIsARunOfOneAndAReplyWithoutCallsHasNoRun() {
        let use = Self.use("1", "read", .completed, offset: 0, sequence: 0)
        #expect(ChatMessage(role: .assistant, text: "", toolUses: [use]).segments == [.tools([use])])
        #expect(ChatMessage(role: .assistant, text: "").segments.isEmpty)
    }

    // MARK: Tool runs

    @Test func theLatestRunningCallOwnsTheLiveLineWhileFailuresAreCounted() {
        let uses = Self.runningRun()
        #expect(uses.isLive)
        #expect(uses.runningCall == uses[1])
        #expect(uses.failedCount == 1)
    }

    @Test func finishingOneCallCannotSettleAnotherStillRunning() {
        var uses = Self.runningRun()
        uses[1].state = .completed
        #expect(uses.isLive)
        #expect(uses.runningCall == uses[0])
        uses[0].state = .completed
        #expect(!uses.isLive)
        #expect(uses.runningCall == nil)
    }

    @Test(
        arguments: [
            ([.completed, .completed, .failed], 1, "Called 3 tools · 1 failed"),
            ([.failed, .completed, .failed], 2, "Called 3 tools · 2 failed"),
            ([.completed, .completed, .completed], 0, "Called 3 tools")
        ] as [([ChatToolUse.State], Int, String)])
    func aSettledRunsSummaryNamesItsFailures(_ states: [ChatToolUse.State], _ failed: Int, _ label: String) {
        var uses = Self.runningRun()
        for (index, state) in states.enumerated() { uses[index].state = state }
        #expect(uses.failedCount == failed)
        #expect(uses.completedLabel == label)
    }

    // MARK: The loop

    @Test func theLoopRunsWhatWasAskedAndEndsOnceWhenTheModelStopsAsking() async throws {
        let base = ScriptedProvider(rounds: [
            [.toolCallRequested(AIToolCall(id: "c1", name: "fs__read", arguments: "{}"))],
            [.text("done"), .finished]
        ])
        let invoker = RecordingInvoker(result: "file contents")
        let events = try await Self.events(of: Self.loop(base, invoker))
        #expect(base.requests.count == 2, "one re-stream per round of calls")
        #expect(base.requests.first?.tools.map(\.name) == ["fs__read"], "the turn itself never carried them")
        #expect(invoker.calls.map(\.name) == ["fs__read"])
        #expect(
            events.contains(.toolCall(id: "c1", origin: "Files", title: "read")), "in words a row can show")
        #expect(events.contains(.toolResult(id: "c1", isError: false)))
        #expect(!events.contains { if case .toolCallRequested = $0 { true } else { false } })
        #expect(events.last == .finished)
    }

    /// No provider accepts a tool result orphaned from the assistant turn that asked for it.
    @Test func theResultIsFedBackPairedWithTheTurnThatAskedForIt() async throws {
        let base = ScriptedProvider(rounds: [
            [.toolCallRequested(AIToolCall(id: "c1", name: "fs__read", arguments: "{}"))],
            [.text("done"), .finished]
        ])
        _ = try await Self.events(of: Self.loop(base, RecordingInvoker(result: "file contents")))
        let second = try #require(base.requests.dropFirst().first)
        #expect(second.messages.last?.toolResult?.content == "file contents")
        #expect(second.messages.dropLast().last?.toolCalls.first?.id == "c1")
    }

    /// A model that only ever calls has stopped answering, and the turn has to end saying so.
    @Test func theLoopStopsAtItsCapAndSaysSo() async throws {
        let base = ScriptedProvider(rounds: Array(repeating: Self.readCall, count: 40))
        let error = await #expect(throws: (any Error).self) {
            _ = try await Self.events(of: Self.loop(base, RecordingInvoker(result: "again"), maxRounds: 3))
        }
        #expect(base.requests.count == 3)
        #expect(error?.localizedDescription.contains("3 rounds") == true)
    }

    /// Unlimited has no cap to hit, so only the model's own last answer ends the turn.
    @Test func anUnlimitedLoopRunsPastEveryStep() async throws {
        let base = ScriptedProvider(
            rounds: Array(repeating: Self.readCall, count: 120) + [[.text("done"), .finished]])
        let events = try await Self.events(
            of: Self.loop(base, RecordingInvoker(result: "again"), maxRounds: nil))
        #expect(base.requests.count == 121)
        #expect(events.last == .finished)
    }

    /// Every round resends the turn, so Unlimited still ends before its history is unbounded.
    @Test func anUnlimitedLoopStopsWhenItsHistoryIsFull() async throws {
        let arguments = String(repeating: "x", count: AIToolLoopProvider.maxTurnHistoryBytes / 16)
        let round: [AIStreamEvent] = [
            .toolCallRequested(AIToolCall(id: "c", name: "fs__read", arguments: arguments))
        ]
        let base = ScriptedProvider(rounds: Array(repeating: round, count: 40))
        let error = await #expect(throws: (any Error).self) {
            _ = try await Self.events(of: Self.loop(base, RecordingInvoker(result: "again"), maxRounds: nil))
        }
        #expect(base.requests.count == 16, "it stops on the round whose calls and results fill the history")
        #expect(
            error?.localizedDescription
                == String(localized: "Stopped because this turn's tool history is too large."))
    }

    @Test func aHugeResultIsCutToThePerCallCeilingAndSaysSo() async throws {
        let base = ScriptedProvider(rounds: [
            [.toolCallRequested(AIToolCall(id: "c1", name: "fs__read", arguments: "{}"))], [.finished]
        ])
        let invoker = RecordingInvoker(
            result: String(repeating: "x", count: AIToolLoopProvider.maxResultBytes * 2))
        _ = try await Self.events(of: Self.loop(base, invoker))
        let fed = try #require(base.requests.dropFirst().first?.messages.last?.toolResult?.content)
        #expect(fed.utf8.count <= AIToolLoopProvider.maxResultBytes + 32)
        #expect(fed.hasSuffix("truncated."))
    }

    // MARK: Fixtures

    private static func use(
        _ id: String, _ title: String, _ state: ChatToolUse.State, offset: Int, sequence: Int
    ) -> ChatToolUse {
        ChatToolUse(
            callID: id, origin: "Files", title: title, state: state, textOffset: offset, sequence: sequence)
    }

    private static func runningRun() -> [ChatToolUse] {
        [
            use("1", "read", .running, offset: 0, sequence: 0),
            use("2", "list", .running, offset: 0, sequence: 1),
            use("3", "find", .failed, offset: 0, sequence: 2)
        ]
    }

    private static func loop(
        _ base: ScriptedProvider, _ invoker: RecordingInvoker, maxRounds: Int? = 10
    ) -> AIToolLoopProvider {
        AIToolLoopProvider(
            base: base,
            tools: [
                AITool(
                    name: "fs__read", description: "", parameters: .object([:]), origin: "Files",
                    title: "read")
            ],
            maxRounds: maxRounds, invoke: { call in invoker.invoke(call) })
    }

    private static func events(of provider: AIToolLoopProvider) async throws -> [AIStreamEvent] {
        var events: [AIStreamEvent] = []
        for try await event in provider.stream(turn) { events.append(event) }
        return events
    }

    /// Stands in for the MCP coordinator: it records what it was asked and answers the same way.
    final class RecordingInvoker: Sendable {
        private let result: String
        private let received = Mutex<[AIToolCall]>([])

        init(result: String) {
            self.result = result
        }

        var calls: [AIToolCall] { received.withLock { $0 } }

        func invoke(_ call: AIToolCall) -> AIToolResult {
            received.withLock { $0.append(call) }
            return AIToolResult(callID: call.id, content: result, isError: false)
        }
    }
}
