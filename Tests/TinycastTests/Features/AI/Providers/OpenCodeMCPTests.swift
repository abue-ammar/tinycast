import Foundation
import Testing

@testable import Tinycast

extension AISuite {
    @MainActor
    @Suite("OpenCode MCP", .timeLimit(.minutes(1)))
    struct OpenCodeMCPTests {
        static let wireName = OpenCodeMCPLaunch.toolName(at: 0)

        // MARK: Configuration

        @Test func theServerListensOnLoopbackWithoutOAuthOrCodeMode() async throws {
            let bridge = try await RunningBridge()
            let server = try #require(
                bridge.configuration["mcp"]?.objectValue?["servers"]?.objectValue?.values.first)
            #expect(bridge.endpoint.url.host() == "127.0.0.1")
            #expect(server.objectValue?["oauth"] == .bool(false))
            #expect(server.objectValue?["codemode"] == .bool(false))
        }

        @Test func theAgentDeniesEverythingButTheBridgedTool() async throws {
            let bridge = try await RunningBridge()
            let permissions = try #require(
                bridge.configuration["agents"]?.objectValue?["tinycast"]?.objectValue?["permissions"]?
                    .arrayValue)
            let allowed = bridge.endpoint.server + "_" + Self.wireName
            try #require(permissions.count == 2)
            #expect(permissions[0].objectValue?["action"] == .string("*"))
            #expect(permissions[0].objectValue?["effect"] == .string("deny"))
            #expect(permissions[1].objectValue?["action"] == .string(allowed))
            #expect(permissions[1].objectValue?["effect"] == .string("allow"))
            #expect(allowed.count <= 64)
        }

        // MARK: Authentication

        @Test func aWrongBearerIsForbidden() async throws {
            let bridge = try await RunningBridge()
            let reply = try await bridge.client.post(
                "tools/list", to: bridge.endpoint, authorization: "Bearer wrong")
            #expect(reply.status == 403)
        }

        @Test func aBrowserOriginIsForbidden() async throws {
            let bridge = try await RunningBridge()
            let reply = try await bridge.client.post(
                "tools/list", to: bridge.endpoint, origin: "https://example.com")
            #expect(reply.status == 403)
        }

        /// More rejections than the listener's 16 connections: each one must give its slot back.
        @Test func rejectedRequestsNeverLockOutTheTurn() async throws {
            let bridge = try await RunningBridge()
            for _ in 0..<20 {
                let rejected = try await bridge.client.post(
                    "tools/list", to: bridge.endpoint, authorization: "Bearer wrong")
                #expect(rejected.status == 403)
                let ping = try await bridge.client.post("ping", to: bridge.endpoint)
                #expect(ping.status == 200)
            }
        }

        // MARK: Protocol

        @Test func initializeAnswersWithTheRequestedProtocolVersion() async throws {
            let bridge = try await RunningBridge()
            let reply = try await bridge.client.post(
                "initialize", params: ["protocolVersion": .string("2025-06-18")], to: bridge.endpoint)
            #expect(reply.result?["protocolVersion"] == .string("2025-06-18"))
        }

        @Test func aNotificationIsAcceptedWithoutABody() async throws {
            let bridge = try await RunningBridge()
            let reply = try await bridge.client.post(
                "notifications/initialized", to: bridge.endpoint, notification: true)
            #expect(reply.status == 202)
        }

        @Test func theCatalogListsOnlyTheSessionsTool() async throws {
            let bridge = try await RunningBridge()
            let reply = try await bridge.client.post("tools/list", to: bridge.endpoint)
            #expect(reply.result?["tools"]?.arrayValue?.count == 1)
        }

        // MARK: Calls

        @Test func anUnknownToolIsAnErrorThatCallsNothing() async throws {
            let bridge = try await RunningBridge()
            let reply = try await bridge.client.post(
                "tools/call", params: ["name": .string("shell"), "arguments": .object([:])],
                to: bridge.endpoint)
            #expect(reply.result?["isError"] == .bool(true))
            #expect(bridge.log.calls.isEmpty)
            #expect(bridge.log.events.isEmpty)
        }

        @Test func aCallReachesItsToolWithItsArguments() async throws {
            let bridge = try await RunningBridge()
            let reply = try await bridge.client.post(
                "tools/call",
                params: ["name": .string(Self.wireName), "arguments": .object(["text": .string("hello")])],
                to: bridge.endpoint)
            #expect(reply.result?["isError"] == .bool(false))
            let call = try #require(bridge.log.calls.first)
            #expect(bridge.log.calls.count == 1)
            #expect(call.name == RunningBridge.tool.name)
            #expect(JSONValue(data: Data(call.arguments.utf8))?.objectValue?["text"] == .string("hello"))
            #expect(
                bridge.log.events == [
                    .toolCall(id: call.id, origin: "Test", title: "Echo"),
                    .toolResult(id: call.id, isError: false)
                ])
        }

        @Test func aCallPastTheCapFailsTheTurnOnce() async throws {
            let bridge = try await RunningBridge(maxCalls: 2)
            for _ in 0..<2 {
                let reply = try await bridge.client.post(
                    "tools/call", params: ["name": .string(Self.wireName)], to: bridge.endpoint)
                #expect(reply.result?["isError"] == .bool(false))
            }
            await #expect(throws: URLError.self) {
                try await bridge.client.post(
                    "tools/call", params: ["name": .string(Self.wireName)], to: bridge.endpoint)
            }
            #expect(bridge.log.calls.count == 2)
            #expect(bridge.log.failures.count == 1)
        }

        @Test func concurrentCallsRunOneAtATime() async throws {
            let release = AsyncStream<Void>.makeStream()
            let bridge = try await RunningBridge(maxCalls: nil, result: .oversized) {
                for await _ in release.stream {}
            }
            let endpoint = bridge.endpoint
            let client = bridge.client
            async let first = client.post(
                "tools/call", params: ["name": .string(Self.wireName)], to: endpoint)
            async let second = client.post(
                "tools/call", params: ["name": .string(Self.wireName)], to: endpoint)
            for await waiting in Observations({ bridge.bridge.waitingCalls }) where waiting == 1 { break }
            release.continuation.finish()
            let replies = try await [first, second]
            #expect(replies.allSatisfy { $0.result?["isError"] == .bool(true) })
            #expect(bridge.log.peak == 1)
        }

        @Test func anOversizedResultIsTruncated() async throws {
            let bridge = try await RunningBridge(maxCalls: nil, result: .oversized)
            let reply = try await bridge.client.post(
                "tools/call", params: ["name": .string(Self.wireName)], to: bridge.endpoint)
            let text = try #require(
                reply.result?["content"]?.arrayValue?.first?.objectValue?["text"]?.stringValue)
            #expect(reply.result?["isError"] == .bool(true))
            #expect(text.utf8.count < 33_000)
            #expect(text.hasSuffix("…truncated."))
        }

        @Test func theTurnsResultBudgetEndsItOnce() async throws {
            let bridge = try await RunningBridge(maxCalls: nil, result: .oversized)
            for _ in 0..<4 {
                let reply = try await bridge.client.post(
                    "tools/call", params: ["name": .string(Self.wireName)], to: bridge.endpoint)
                #expect(reply.status == 200)
            }
            await #expect(throws: URLError.self) {
                try await bridge.client.post(
                    "tools/call", params: ["name": .string(Self.wireName)], to: bridge.endpoint)
            }
            #expect(bridge.log.calls.count == 4)
            #expect(bridge.log.failures.count == 1)
        }

        @Test func stoppingCancelsTheRunningToolWithoutFailingTheTurn() async throws {
            let (signals, signal) = AsyncStream.makeStream(of: ToolLog.Signal.self)
            let bridge = try await RunningBridge(maxCalls: nil, result: .held(signal))
            let endpoint = bridge.endpoint
            let client = bridge.client
            let pending = Task {
                try? await client.post("tools/call", params: ["name": .string(Self.wireName)], to: endpoint)
            }
            var received = signals.makeAsyncIterator()
            #expect(await received.next() == .started)
            bridge.bridge.stop()
            #expect(await received.next() == .cancelled)
            _ = await pending.value
            #expect(bridge.log.events.count == 1)
            #expect(bridge.log.failures.isEmpty)
        }

        // MARK: An installed turn

        @Test func anInstalledTurnOffersTheBridgedToolToTheCLI() async throws {
            let turn = try await InstalledTurn()
            let log = ToolLog()
            let events = try await turn.run(
                tools: AIToolSession(tools: [RunningBridge.tool], maxCalls: 1) { call in
                    await log.record(call)
                    let text =
                        JSONValue(data: Data(call.arguments.utf8))?.objectValue?["text"]?.stringValue ?? ""
                    return AIToolResult(callID: call.id, content: text, isError: false)
                })
            let report = try turn.report()
            #expect(events.count == 4)
            #expect(events.contains(.text("Complete")))
            #expect(events.last == .finished)
            #expect(log.calls.count == 1)
            #expect(report.arguments.contains("--standalone"))
            #expect(report.agent == "tinycast")
            #expect(report.rules.first == ["action": "*", "resource": "*", "effect": "deny"])
            #expect(report.prompt.contains("The only tools you may use are the MCP tools"))
            #expect(report.tools?.count == 1)
            #expect(report.result?.isError == false)
            #expect(report.result?.content.first?.text == "through CLI")
        }

        @Test func aTurnWithoutToolsOffersNone() async throws {
            let turn = try await InstalledTurn()
            let events = try await turn.run(tools: nil)
            let report = try turn.report()
            #expect(events.count == 2)
            #expect(events.contains(.text("Complete")))
            #expect(events.last == .finished)
            #expect(report.arguments.contains("--standalone"))
            #expect(report.agent == "tinycast")
            #expect(report.rules == [["action": "*", "resource": "*", "effect": "deny"]])
            #expect(report.prompt.contains("Do not invoke tools"))
            #expect(report.tools == nil)
        }
    }
}

@MainActor
private final class ToolLog {
    enum Signal: Sendable { case started, cancelled }

    private(set) var calls: [AIToolCall] = []
    var events: [AIStreamEvent] = []
    var failures: [String] = []
    private(set) var peak = 0
    private var running = 0

    func record(_ call: AIToolCall) {
        calls.append(call)
    }

    func begin(_ call: AIToolCall) {
        calls.append(call)
        running += 1
        peak = max(peak, running)
    }

    func end() {
        running -= 1
    }
}

@MainActor
private final class RunningBridge {
    enum Result: Sendable {
        case echo
        case oversized
        case held(AsyncStream<ToolLog.Signal>.Continuation)
    }

    static let tool = AITool(
        name: "mcp_test_echo", description: "Echo", parameters: .object(["type": .string("object")]),
        origin: "Test", title: "Echo")

    let bridge: OpenCodeMCPBridge
    let log = ToolLog()
    let configuration: [String: JSONValue]
    let endpoint: BridgeEndpoint
    let client = MCPClient()

    init(
        maxCalls: Int? = 2, result: Result = .echo, work: @escaping @Sendable () async -> Void = {}
    ) async throws {
        let log = log
        let session = AIToolSession(tools: [Self.tool], maxCalls: maxCalls) { call in
            await log.begin(call)
            await work()
            await log.end()
            switch result {
            case .echo:
                return AIToolResult(callID: call.id, content: call.arguments, isError: false)
            case .oversized:
                return .failure(call.id, String(repeating: "x", count: 100_000))
            case .held(let signal):
                let (held, keeper) = AsyncStream.makeStream(of: Void.self)
                signal.yield(.started)
                for await _ in held {}
                keeper.finish()
                signal.yield(.cancelled)
                return .failure(call.id, "Cancelled")
            }
        }
        bridge = OpenCodeMCPBridge(session: session) {
            log.events.append($0)
        } failure: {
            log.failures.append($0)
        }
        let text = try await bridge.start()
        configuration = try #require(JSONValue(data: Data(text.utf8))?.objectValue)
        endpoint = try BridgeEndpoint(configuration)
    }

    isolated deinit {
        bridge.stop()
    }
}

private struct BridgeEndpoint: Sendable {
    let server: String
    let url: URL
    let authorization: String

    init(_ configuration: [String: JSONValue]) throws {
        let servers = try #require(configuration["mcp"]?.objectValue?["servers"]?.objectValue)
        let (name, value) = try #require(servers.first)
        let server = try #require(value.objectValue)
        self.server = name
        url = try #require(server["url"]?.stringValue.flatMap(URL.init(string:)))
        authorization = try #require(server["headers"]?.objectValue?["Authorization"]?.stringValue)
    }
}

private final class MCPClient: Sendable {
    struct Reply: Sendable {
        let status: Int
        let body: JSONValue?
        var result: [String: JSONValue]? { body?.objectValue?["result"]?.objectValue }
    }

    private let session: URLSession

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        session = URLSession(configuration: configuration)
    }

    deinit {
        session.invalidateAndCancel()
    }

    @discardableResult
    func post(
        _ method: String, params: [String: JSONValue] = [:], to endpoint: BridgeEndpoint,
        authorization: String? = nil, origin: String? = nil, notification: Bool = false
    ) async throws -> Reply {
        var request = URLRequest(url: endpoint.url)
        request.timeoutInterval = 5
        request.httpMethod = "POST"
        request.setValue(authorization ?? endpoint.authorization, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let origin { request.setValue(origin, forHTTPHeaderField: "Origin") }
        var message: [String: JSONValue] = [
            "jsonrpc": .string("2.0"), "method": .string(method), "params": .object(params)
        ]
        if !notification { message["id"] = .number(1) }
        request.httpBody = try JSONSerialization.data(withJSONObject: JSONValue.object(message).jsonObject)
        let (data, response) = try await session.data(for: request)
        return Reply(status: (response as? HTTPURLResponse)?.statusCode ?? 0, body: JSONValue(data: data))
    }
}

@MainActor
private final class InstalledTurn {
    struct Report: Decodable {
        struct Result: Decodable {
            struct Content: Decodable { let text: String }
            let isError: Bool
            let content: [Content]
        }

        let arguments: [String]
        let rules: [[String: String]]
        let prompt: String
        let tools: [String]?
        let result: Result?

        var agent: String? {
            arguments.firstIndex(of: "--agent").flatMap {
                arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil
            }
        }
    }

    private let scratch: ScratchDirectory
    private let stub: NodeScript
    private let reportURL: URL

    init() async throws {
        scratch = try ScratchDirectory("opencode")
        stub = try await NodeScript("AI/opencode-stub.js", in: scratch, named: "opencode")
        reportURL = scratch.url.appending(path: "report.json")
    }

    func run(tools: AIToolSession?) async throws -> [AIStreamEvent] {
        let provider = InstalledCLIProvider(
            kind: .openCode, executable: stub.executable, model: "test/model", effort: nil,
            workspace: scratch.url,
            launch: InstalledAILaunch(environment: ["TC_OPENCODE_STUB_REPORT": reportURL.path]),
            toolSession: tools)
        var events: [AIStreamEvent] = []
        for try await event in provider.stream(AIRequest(messages: [AIMessage(role: .user, text: "Hello")])) {
            events.append(event)
        }
        return events
    }

    func report() throws -> Report {
        try JSONDecoder().decode(Report.self, from: Data(contentsOf: reportURL))
    }
}
