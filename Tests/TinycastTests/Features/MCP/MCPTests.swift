import Foundation
import Testing

@testable import Tinycast

extension MCPSuite {
    @MainActor
    @Suite("Protocol")
    struct MCPTests {
        // MARK: Framing

        /// A server that never sees `"jsonrpc"` answers with an error instead of a result.
        @Test func aRequestNamesTheProtocolAndOmitsAbsentParams() throws {
            let data = try MCPProtocol.request(id: 7, method: "tools/list")
            let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
            #expect(object["jsonrpc"] as? String == "2.0")
            #expect(object["id"] as? Int == 7)
            #expect(object["params"] == nil)
            #expect(data.last != 0x0A, "an HTTP body is not newline-terminated")
        }

        @Test func aStdioMessageEndsInTheNewlineThatFramesIt() throws {
            let framed = try MCPProtocol.request(
                id: 1, method: "initialize", params: ["a": 1], newlineTerminated: true)
            #expect(framed.last == 0x0A)
        }

        @Test func aNotificationCarriesNoID() throws {
            let data = try MCPProtocol.notification(method: "notifications/initialized")
            let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
            #expect(object["id"] == nil)
        }

        // MARK: Parsing

        nonisolated private static let parsedMessages: [(String, MCPProtocol.Message)] = [
            (
                #"{"jsonrpc":"2.0","id":3,"result":{"ok":true}}"#,
                .response(id: 3, result: .object(["ok": .bool(true)]))
            ),
            (
                #"{"jsonrpc":"2.0","id":3,"error":{"code":-1,"message":"nope"}}"#,
                .failure(id: 3, message: "nope")
            ),
            (
                #"{"jsonrpc":"2.0","method":"notifications/tools/list_changed"}"#,
                .notification(method: "notifications/tools/list_changed", params: .object([:]))
            ),
            (
                #"{"jsonrpc":"2.0","id":"a1","method":"sampling/createMessage"}"#,
                .request(id: .string("a1"), method: "sampling/createMessage")
            ),
            ("not json", .invalid)
        ]

        /// A server request keeps its string id so the decline can address it.
        @Test(arguments: parsedMessages)
        func parsingTellsRepliesRequestsAndNotificationsApart(_ wire: String, _ expected: MCPProtocol.Message)
        {
            #expect(MCPProtocol.parse(Data(wire.utf8)) == expected)
        }

        // MARK: Handles

        @Test(arguments: [("GitHub Issues", "github-issues"), ("  ", "server")])
        func aNameBecomesAHandle(_ name: String, _ slug: String) {
            #expect(MCPSlug.normalize(name) == slug)
        }

        @Test func punctuationNeverReachesAHandle() {
            #expect(
                MCPSlug.normalize("Files!! & Folders").allSatisfy {
                    $0.isLowercase || $0.isNumber || $0 == "-"
                })
        }

        @Test func aHandleStaysTypeable() {
            #expect(MCPSlug.normalize(String(repeating: "a", count: 60)).count <= MCPSlug.maxLength)
        }

        @Test(
            arguments: [(["github"], "github-2"), (["github", "github-2"], "github-3")]
                as [(Set<String>, String)]
        )
        func aTakenHandleIsSuffixedRatherThanRefused(_ existing: Set<String>, _ slug: String) {
            #expect(MCPSlug.make(from: "github", existing: existing) == slug)
        }

        // MARK: Tool names

        @Test func aToolNameIsTheHandleTheSeparatorAndTheTool() throws {
            let wire = MCPToolName.compose(slug: "github", tool: "search_issues")
            #expect(wire == "github__search_issues")
            let parsed = try #require(MCPToolName.parse(wire))
            #expect(parsed.slug == "github")
            #expect(parsed.tool == "search_issues")
        }

        @Test func aNameWithoutTheSeparatorIsNotOurs() {
            #expect(MCPToolName.parse("plain_name") == nil)
        }

        @Test func aToolNameUsesOnlyCharactersBothProvidersAccept() {
            let awkward = MCPToolName.compose(slug: "github", tool: "search issues/now")
            #expect(
                awkward.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") })
        }

        /// The handle is the half that survives a trim, because it is what routes the call.
        @Test func aLongToolNameIsTrimmedToTheTighterCapButKeepsItsHandle() {
            let long = MCPToolName.compose(slug: "github", tool: String(repeating: "x", count: 200))
            #expect(long.count <= MCPToolName.maxLength)
            #expect(MCPToolName.parse(long)?.slug == "github")
        }

        // MARK: Tool lists

        @Test func aListedToolWithoutANameIsDroppedAndTheRestAreRoutable() throws {
            let listed = JSONValue([
                "tools": [
                    ["name": "read_file", "description": "Reads", "inputSchema": ["type": "object"]],
                    ["description": "no name here"],
                    ["name": "write_file"]
                ]
            ])
            let tools = MCPTool.list(listed, serverID: UUID(), serverSlug: "fs", serverTitle: "Files")
            #expect(tools.count == 2)
            let first = try #require(tools.first)
            #expect(first.wireName == "fs__read_file")
            #expect(tools.last?.inputSchema.objectValue?["type"]?.stringValue == "object")
            #expect(first.aiTool.origin == "Files", "the transcript pair travels with the tool")
            #expect(first.aiTool.title == "read_file")
        }

        // MARK: Output

        @Test func textBlocksJoinInOrder() {
            let output = MCPToolOutput.flatten(
                JSONValue(["content": [["type": "text", "text": "one"], ["type": "text", "text": "two"]]]))
            #expect(output.content == "one\ntwo")
            #expect(!output.isError)
        }

        @Test func aToolsOwnFailureStaysMarked() {
            let output = MCPToolOutput.flatten(
                JSONValue(["isError": true, "content": [["type": "text", "text": "denied"]]]))
            #expect(output.isError)
        }

        @Test func aPictureIsNamedRatherThanInlined() {
            let output = MCPToolOutput.flatten(JSONValue(["content": [["type": "image", "data": "…"]]]))
            #expect(output.content.contains("omitted"))
        }

        @Test func structuredOnlyOutputIsReadAsJSON() {
            #expect(
                MCPToolOutput.flatten(JSONValue(["structuredContent": ["count": 2]])).content.contains(
                    "count"))
        }

        @Test func anEmptyAnswerStillSaysSomething() {
            #expect(!MCPToolOutput.flatten(JSONValue([:])).content.isEmpty)
        }

        // MARK: Trust

        nonisolated private static let trustVerdicts: [(MCPTrust, Bool, MCPTrustPolicy.Verdict)] = [
            (.never, true, .refuse), (.always, false, .allow), (.ask, false, .ask), (.ask, true, .allow)
        ]

        @Test(arguments: trustVerdicts)
        func trustDecidesFromStandingAndChatGrants(
            _ trust: MCPTrust, _ grantedForChat: Bool, _ verdict: MCPTrustPolicy.Verdict
        ) {
            #expect(MCPTrustPolicy.decide(trust: trust, isGrantedForChat: grantedForChat) == verdict)
        }

        // MARK: Addressing

        nonisolated private static let addresses: [(text: String, slug: String?, rest: String)] = [
            ("@github list my issues", "github", "list my issues"),
            ("@GitHub hello", "github", "hello"),
            ("@nosuch hello", nil, "@nosuch hello"),
            ("email me @github", nil, "email me @github"),
            ("@", nil, "@"),
            ("@files", "files", "")
        ]

        @Test(arguments: addresses)
        func addressingTakesOnlyALeadingKnownHandle(_ text: String, _ slug: String?, _ rest: String) {
            let address = MCPComposerAddress.parse(text, slugs: ["github", "files"])
            #expect(address.slug == slug)
            #expect(address.rest == rest)
        }

        // MARK: Settings

        @Test func serversMayShareANameButNeverAHandle() throws {
            let scratch = try ScratchDefaults("mcp")
            let store = MCPSettingsStore(defaults: scratch.defaults)
            store.save(
                MCPServer(name: "GitHub", transport: .http(url: "https://x/mcp", headerName: "Authorization"))
            )
            store.save(
                MCPServer(
                    name: "GitHub", transport: .stdio(command: "npx", arguments: [], environmentKeys: [])))
            #expect(store.servers.count == 2)
            #expect(Set(store.servers.map(\.slug)).count == 2, "or `@slug` would name both")
        }

        @Test func savingAnExistingServerUpdatesItAndSurvivesARelaunch() throws {
            let scratch = try ScratchDefaults("mcp")
            let store = MCPSettingsStore(defaults: scratch.defaults)
            store.save(
                MCPServer(name: "GitHub", transport: .http(url: "https://x/mcp", headerName: "Authorization"))
            )
            store.save(
                MCPServer(
                    name: "Files", transport: .stdio(command: "npx", arguments: [], environmentKeys: [])))
            var edited = try #require(store.servers.first)
            edited.trust = .always
            store.save(edited)
            #expect(store.servers.count == 2)
            #expect(store.server(id: edited.id)?.trust == .always)

            let reloaded = MCPSettingsStore(defaults: scratch.defaults)
            #expect(reloaded.servers.map(\.slug) == store.servers.map(\.slug))
            #expect(reloaded.server(id: edited.id)?.slug == "github")
        }

        @Test func removalTakesExactlyOne() throws {
            let scratch = try ScratchDefaults("mcp")
            let store = MCPSettingsStore(defaults: scratch.defaults)
            let kept = MCPServer(
                name: "GitHub", transport: .http(url: "https://x/mcp", headerName: "Authorization"))
            let removed = MCPServer(
                name: "Files", transport: .stdio(command: "npx", arguments: [], environmentKeys: []))
            store.save(kept)
            store.save(removed)
            store.remove(id: removed.id)
            #expect(store.servers.map(\.id) == [kept.id])
        }

        // MARK: What a CLI is handed

        @Test func anOAuthServerLendsItsTokenAsTheHeaderTinycastWouldSend() {
            var remote = MCPServer(
                name: "Linear", slug: "linear",
                transport: .http(url: "https://mcp.linear.app/mcp", headerName: "Authorization"))
            remote.oauth = true
            #expect(
                remote.toolServer(headerValue: "", environment: [:], bearerToken: "tok-9")?.transport
                    == .url(
                        "https://mcp.linear.app/mcp", headerName: "Authorization", headerValue: "Bearer tok-9"
                    ))
            #expect(
                remote.toolServer(headerValue: "", environment: [:], bearerToken: nil) == nil,
                "an OAuth server nobody is signed into is not offered at all")
        }

        @Test func aLentTokenAlwaysGoesAsAuthorizationWhateverHeaderWasSetBefore() {
            var switched = MCPServer(
                name: "Switched", slug: "switched",
                transport: .http(url: "https://switched.example/mcp", headerName: "X-Api-Key"))
            switched.oauth = true
            #expect(
                switched.toolServer(headerValue: "stale", environment: [:], bearerToken: "tok-1")?.transport
                    == .url(
                        "https://switched.example/mcp", headerName: "Authorization",
                        headerValue: "Bearer tok-1"))
        }

        @Test func aServerThatNeedsNoCredentialIsOfferedWithNoHeaderToSend() {
            let open = MCPServer(
                name: "Open", slug: "open",
                transport: .http(url: "https://open.example/mcp", headerName: "Authorization"))
            #expect(
                open.toolServer(headerValue: "", environment: [:], bearerToken: nil)?.transport
                    == .url("https://open.example/mcp", headerName: "Authorization", headerValue: ""))
        }

        @Test func aHeaderAuthenticatedServerCarriesItsOwnTrimmedNameAndValue() {
            let header = MCPServer(
                name: "Notes", slug: "notes",
                transport: .http(url: "https://notes.example/mcp", headerName: " X-Api-Key "))
            #expect(
                header.toolServer(headerValue: "k1", environment: [:], bearerToken: nil)?.transport
                    == .url("https://notes.example/mcp", headerName: "X-Api-Key", headerValue: "k1"))
        }

        @Test func aLocalServerTakesOnlyTheVariablesItDeclared() throws {
            let local = MCPServer(
                name: "Files", slug: "files",
                transport: .stdio(command: "/bin/node", arguments: ["s.js"], environmentKeys: ["API_KEY"]))
            let server = try #require(
                local.toolServer(
                    headerValue: "", environment: ["API_KEY": "s3cret", "OTHER": "x"], bearerToken: nil))
            #expect(
                server.transport
                    == .command(path: "/bin/node", arguments: ["s.js"], environment: ["API_KEY": "s3cret"]))
        }

        /// A transcript row is written from the handle and title, so both kinds keep them.
        @Test(arguments: [
            MCPTransportKind.http(url: "https://notes.example/mcp", headerName: "X-Api-Key"),
            .stdio(command: "/bin/node", arguments: [], environmentKeys: [])
        ])
        func bothKindsKeepTheHandleAndTitleATranscriptRowShows(_ transport: MCPTransportKind) throws {
            let server = try #require(
                MCPServer(name: "Notes", slug: "notes", transport: transport)
                    .toolServer(headerValue: "", environment: [:], bearerToken: nil))
            #expect(server.handle == "notes")
            #expect(server.title == "Notes")
        }

        @Test func aServerWithNoCommandIsNothingACLICouldStart() {
            let empty = MCPServer(
                name: "Empty", slug: "empty",
                transport: .stdio(command: "", arguments: [], environmentKeys: []))
            #expect(empty.toolServer(headerValue: "", environment: [:], bearerToken: nil) == nil)
        }

        // MARK: Which copy runs

        nonisolated private static let copies: [(MCPTransportKind, cliRoute: Bool, runsHere: Bool)] = [
            (.stdio(command: "/bin/node", arguments: [], environmentKeys: []), false, true),
            (.stdio(command: "/bin/node", arguments: [], environmentKeys: []), true, false),
            (.http(url: "https://mcp.linear.app/mcp", headerName: "Authorization"), true, true)
        ]

        /// Codex and Claude start their own copy of a local server; Tinycast's would be the second.
        @Test(arguments: copies)
        func onlyOneCopyOfALocalServerRuns(_ transport: MCPTransportKind, _ cliRoute: Bool, _ runsHere: Bool)
        {
            let server = MCPServer(name: "Server", slug: "server", transport: transport)
            #expect(server.runsInTinycast(whileCLIRouteSelected: cliRoute) == runsHere)
        }
    }
}
