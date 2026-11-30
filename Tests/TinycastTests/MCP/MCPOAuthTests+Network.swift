import Foundation
import Testing

@testable import Tinycast

extension MCPOAuthTests {
    @MainActor
    @Suite(.timeLimit(.minutes(1)))
    struct OAuthServer {
        @Test func discoveryCarriesTheScopesThe401Requested() async throws {
            let stub = try await OAuthStub()
            #expect(try await MCPOAuthService.discover(stub.base + "/mcp").scope == "read")
        }

        @Test func dynamicRegistrationRegistersANativeClient() async throws {
            let stub = try await OAuthStub()
            let discovered = try await MCPOAuthService.discover(stub.base + "/mcp")
            let registration = try await MCPOAuthService.registration(
                for: discovered, credentials: MCPOAuth.Credentials())
            #expect(registration.clientID == "fixture-client")
            #expect(registration == stub.registration)
        }

        @Test func theCodeExchangeCarriesTheResource() async throws {
            let stub = try await OAuthStub()
            let token = try await MCPOAuthService.token(
                registration: stub.registration, code: "fixture-code", verifier: "fixture-verifier")
            #expect(token.accessToken == "fixture-access")
        }

        @Test func aSuppliedClientIDNeverReachesTheRegistrationEndpoint() async throws {
            let stub = try await OAuthStub()
            let publicClient = MCPOAuth.Credentials.supplied(clientID: "supplied+client", clientSecret: "")
            let registration = try await MCPOAuthService.registration(
                for: stub.discovery(advertising: nil), credentials: publicClient)
            #expect(registration.clientID == "supplied+client")
            #expect(try await stub.count("registrations") == 0)
        }

        /// No secret, a form-encoded Basic pair, or one body field: never two at once.
        @Test func theTokenEndpointSeesTheSecretTheWayTheRegistrationSays() async throws {
            let stub = try await OAuthStub()
            let pasted = MCPOAuth.Credentials.supplied(clientID: "supplied+client", clientSecret: "s3cr:t/=")
            let publicClient = MCPOAuth.Credentials.supplied(clientID: "supplied+client", clientSecret: "")
            let registrations = [
                try await MCPOAuthService.registration(
                    for: stub.discovery(advertising: nil), credentials: publicClient),
                try await MCPOAuthService.registration(
                    for: stub.discovery(advertising: #"["client_secret_post","client_secret_basic"]"#),
                    credentials: pasted),
                try await MCPOAuthService.registration(
                    for: stub.discovery(advertising: #"["none","client_secret_post"]"#), credentials: pasted)
            ]
            #expect(registrations.map(\.authMethod) == ["none", "client_secret_basic", "client_secret_post"])
            for registration in registrations {
                let token = try await MCPOAuthService.token(
                    registration: registration, code: "fixture-code", verifier: "fixture-verifier")
                #expect(
                    token.accessToken == "fixture-access", "\(registration.authMethod) exchanges the code")
            }
            let recorded = try await stub.get("/client-auth")
            let authentication = try JSONSerialization.jsonObject(with: recorded) as? [String]
            #expect(authentication == ["none", "basic supplied%2Bclient:s3cr%3At%2F%3D", "post s3cr:t/="])
            #expect(try await stub.count("registrations") == 0)
        }

        @Test func concurrentRefreshesShareOneExchangeAndKeepTheRotatedToken() async throws {
            let stub = try await OAuthStub()
            let server = try stub.signedIn("Fixture", refreshToken: "fixture-refresh")
            let manager = MCPOAuthManager(secrets: stub.secrets)
            async let first = manager.accessToken(for: server)
            async let second = manager.accessToken(for: server)
            let refreshed = try await [first, second]
            #expect(refreshed == ["fixture-access", "fixture-access"])
            #expect(stub.secrets.secrets(for: server.id).oauth?.token?.refreshToken == "rotated-refresh")
            #expect(try await stub.count("refreshes") == 1)
        }

        @Test func aSignedInConnectionDiscoversTools() async throws {
            let stub = try await OAuthStub()
            let server = try stub.signedIn("Fixture", refreshToken: "fixture-refresh")
            let manager = MCPOAuthManager(secrets: stub.secrets)
            let connection = MCPServerConnection(
                server: server, secrets: stub.secrets.secrets(for: server.id), oauth: manager)
            defer { connection.stop() }
            await connection.start()
            #expect(connection.status.isReady)
            #expect(connection.tools.count == 1)
        }

        @Test func a401RefreshesAndRetriesTheRequestOnce() async throws {
            let stub = try await OAuthStub()
            var sends = 0
            let url = stub.base + "/mcp"
            let transport = try MCPHTTPTransport(url: url, headerName: "", headerValue: "") { rejected in
                sends += 1
                return rejected == nil ? "expired" : "fixture-access"
            }
            defer { transport.close() }
            try await transport.connect()
            let result = try await transport.request("tools/call", ["name": "greet", "arguments": [:]])
            #expect(MCPToolOutput.flatten(result).content.contains("Hello from OAuth"))
            #expect(sends == 2)
        }

        @Test func aSecond401RequiresSignIn() async throws {
            let stub = try await OAuthStub()
            var attempts = 0
            let transport = try MCPHTTPTransport(
                url: stub.base + "/always-401", headerName: "", headerValue: ""
            ) { _ in
                attempts += 1
                return "expired"
            }
            defer { transport.close() }
            try await transport.connect()
            await #expect(throws: MCPOAuth.Failure.signInRequired) {
                try await transport.request("tools/list", nil)
            }
            #expect(attempts == 2)
        }

        @Test func aSameOriginRedirectIsFollowedWithItsCredentials() async throws {
            let stub = try await OAuthStub()
            let transport = try MCPHTTPTransport(
                url: stub.base + "/mcp-moved", headerName: "", headerValue: ""
            ) { _ in
                "fixture-access"
            }
            defer { transport.close() }
            try await transport.connect()
            let followed = try await transport.request("tools/call", ["name": "greet", "arguments": [:]])
            #expect(MCPToolOutput.flatten(followed).content.contains("Hello from OAuth"))
        }

        /// `localhost` is another origin than `127.0.0.1`, however the two resolve.
        @Test func aCrossOriginRedirectIsRefusedAndItsTargetNeverHearsFromUs() async throws {
            let stub = try await OAuthStub()
            let transport = try MCPHTTPTransport(
                url: stub.base + "/mcp-away", headerName: "", headerValue: ""
            ) { _ in
                "fixture-access"
            }
            defer { transport.close() }
            try await transport.connect()
            await #expect(throws: (any Error).self) { try await transport.request("tools/list", nil) }
            #expect(try await stub.count("redirects") == 0)
        }

        @Test func anAuthenticatedOAuthRequestNeverFollowsARedirect() async throws {
            let stub = try await OAuthStub()
            var redirected = URLRequest(url: try #require(URL(string: stub.base + "/redirect")))
            redirected.setValue("Bearer fixture-access", forHTTPHeaderField: "Authorization")
            let (_, response) = try await MCPOAuthHTTP.send(redirected)
            #expect(response.statusCode == 307)
            #expect(try await stub.count("redirects") == 0)
        }

        /// A refresh the server could not serve is not a rejected grant, so the session survives.
        @Test(arguments: ["fixture-unavailable", "fixture-dropped"])
        func aTransientRefreshFailureKeepsTheSession(_ refresh: String) async throws {
            let stub = try await OAuthStub()
            let server = try stub.signedIn(refresh, refreshToken: refresh)
            let manager = MCPOAuthManager(secrets: stub.secrets)
            await #expect(throws: MCPOAuth.Failure.network) { try await manager.accessToken(for: server) }
            let stored = stub.secrets.secrets(for: server.id).oauth
            #expect(MCPOAuthManager.storedStatus(for: server, credentials: stored) == .signedIn)

            try stub.store(for: server, refreshToken: "fixture-refresh")
            #expect(
                try await manager.accessToken(for: server) == "fixture-access", "the next refresh recovers")
        }

        /// A rotating server may already have spent the old refresh token, so the new one is kept.
        @Test func closingTheEditorLetsARefreshInFlightFinishAndKeepItsRotatedToken() async throws {
            let stub = try await OAuthStub()
            let server = try stub.signedIn("Held", refreshToken: "fixture-held")
            let manager = MCPOAuthManager(secrets: stub.secrets)
            let refresh = Task { try await manager.accessToken(for: server) }
            _ = try await stub.get("/held")
            manager.cancelSignIn(server.id)
            _ = try await stub.get("/release")
            #expect(try await refresh.value == "fixture-access")
            #expect(stub.secrets.secrets(for: server.id).oauth?.token?.refreshToken == "rotated-refresh")
        }

        @Test func signingOutDiscardsARefreshInFlight() async throws {
            let stub = try await OAuthStub()
            let server = try stub.signedIn("Held", refreshToken: "fixture-held")
            let manager = MCPOAuthManager(secrets: stub.secrets)
            let refresh = Task { try await manager.accessToken(for: server) }
            _ = try await stub.get("/held")
            try manager.signOut(server.id)
            _ = try await stub.get("/release")
            await #expect(throws: (any Error).self) { try await refresh.value }
            #expect(stub.secrets.secrets(for: server.id).oauth?.token == nil)
        }

        /// A CLI keeps a lent token for its whole turn, so one about to expire is refreshed first.
        @Test(
            arguments: [
                ("fixture-refresh", "fixture-access"), (nil, "five-minutes"),
                ("fixture-unavailable", "five-minutes")
            ] as [(String?, String)])
        func aLentTokenOutlastsTheTurnWhereItCan(_ refresh: String?, _ lent: String) async throws {
            let stub = try await OAuthStub()
            let server = try stub.signedIn(
                "Lent", accessToken: "five-minutes", refreshToken: refresh, expiresAt: Date() + 300)
            let manager = MCPOAuthManager(secrets: stub.secrets)
            #expect(try await manager.accessToken(for: server) == "five-minutes", "Tinycast's own request")
            #expect(try await manager.lentToken(for: server) == lent)
        }

        @Test func aRetargetedServerCannotBorrowTheToken() async throws {
            let stub = try await OAuthStub()
            var moved = try stub.signedIn("Fixture", refreshToken: "fixture-refresh")
            moved.transport = .http(url: stub.base + "/other", headerName: "")
            let manager = MCPOAuthManager(secrets: stub.secrets)
            await #expect(throws: MCPOAuth.Failure.signInRequired) {
                try await manager.accessToken(for: moved)
            }
        }

        @Test func testingAnEditedURLLeavesTheSavedServerSignedIn() async throws {
            let stub = try await OAuthStub()
            let server = try stub.signedIn("Fixture", refreshToken: "fixture-refresh")
            let manager = MCPOAuthManager(secrets: stub.secrets)
            #expect(try await manager.accessToken(for: server) == "fixture-access")
            var moved = server
            moved.transport = .http(url: stub.base + "/other", headerName: "")

            let edited = MCPServerConnection(
                server: moved, secrets: stub.secrets.secrets(for: server.id), oauth: manager)
            defer { edited.stop() }
            await edited.start()
            #expect(edited.status == .signInRequired)
            #expect(try await manager.accessToken(for: server) == "fixture-access")
            #expect(manager.statuses[server.id] == .signedIn)
        }

        @Test func signingOutDeletesBothTokensAndIsPublished() async throws {
            let stub = try await OAuthStub()
            let server = try stub.signedIn("Fixture", refreshToken: "fixture-refresh")
            let manager = MCPOAuthManager(secrets: stub.secrets)
            #expect(try await manager.accessToken(for: server) == "fixture-access")
            try manager.signOut(server.id)
            #expect(manager.statuses[server.id] == .signedOut)
            #expect(stub.secrets.secrets(for: server.id).oauth?.token == nil)
            await #expect(throws: MCPOAuth.Failure.signInRequired) {
                try await manager.accessToken(for: server)
            }
        }
    }
}

/// The OAuth stub on a loopback port of its own, with a Keychain scope of its own.
@MainActor
private final class OAuthStub {
    let base: String
    let secrets: MCPSecretStore
    private let process = Process()
    /// The stub exits when this closes, so a test host that dies takes the stub with it.
    private let input = Pipe()
    private var servers: [UUID] = []

    init() async throws {
        let node = try #require(await ExecutableLocator.locate("node"), "the stub needs Node")
        let output = Pipe()
        process.executableURL = node
        process.arguments = [try Fixture.url("MCP/mcp-oauth-stub.js").path]
        process.standardInput = input
        process.standardOutput = output
        try process.run()
        var lines = output.fileHandleForReading.bytes.lines.makeAsyncIterator()
        let ready = try #require(try await lines.next(), "the stub announces its port")
        let port = try #require(ready.split(separator: " ").last.flatMap { Int($0) })
        base = "http://127.0.0.1:\(port)"
        secrets = MCPSecretStore(keychain: KeychainSecretStore(scope: "MCPOAuthTests-\(UUID().uuidString)"))
    }

    isolated deinit {
        process.terminate()
        for id in servers { try? secrets.remove(for: id) }
    }

    /// What dynamic registration answers: the stub's one native client.
    var registration: MCPOAuth.Registration {
        MCPOAuth.Registration(
            resource: base + "/mcp", issuer: base, clientID: "fixture-client", clientSecret: nil,
            tokenEndpoint: base + "/token", authMethod: "none", redirectURI: MCPOAuthListener.redirectURI)
    }

    func discovery(advertising methods: String?) throws -> MCPOAuthService.Discovery {
        let field = methods.map { #","token_endpoint_auth_methods_supported":\#($0)"# } ?? ""
        let json =
            #"{"issuer":"\#(base)","authorization_endpoint":"\#(base)/authorize","#
            + #""token_endpoint":"\#(base)/token","registration_endpoint":"\#(base)/register","#
            + #""code_challenge_methods_supported":["S256"]\#(field)}"#
        return MCPOAuthService.Discovery(
            resource: base + "/mcp", metadata: try MCPOAuth.parseServer(Data(json.utf8), issuer: base),
            scope: nil)
    }

    /// An OAuth server whose stored session has expired, unless `expiresAt` says otherwise.
    func signedIn(
        _ name: String, accessToken: String = "expired", refreshToken: String?, expiresAt: Date = .distantPast
    ) throws -> MCPServer {
        var server = MCPServer(name: name, transport: .http(url: base + "/mcp", headerName: ""))
        server.oauth = true
        servers.append(server.id)
        try store(for: server, accessToken: accessToken, refreshToken: refreshToken, expiresAt: expiresAt)
        return server
    }

    func store(
        for server: MCPServer, accessToken: String = "expired", refreshToken: String?,
        expiresAt: Date = .distantPast
    ) throws {
        var stored = MCPSecretStore.Secrets()
        stored.oauth = MCPOAuth.Credentials(
            registration: registration,
            token: MCPOAuth.Token(
                accessToken: accessToken, refreshToken: refreshToken, expiresAt: expiresAt, scope: "read"))
        try secrets.save(stored, for: server.id)
    }

    func get(_ path: String) async throws -> Data {
        try await MCPOAuthHTTP.json(try #require(URL(string: base + path)))
    }

    func count(_ name: String) async throws -> Int {
        let counts = try JSONSerialization.jsonObject(with: try await get("/counts")) as? [String: Int]
        return try #require(counts?[name])
    }
}
