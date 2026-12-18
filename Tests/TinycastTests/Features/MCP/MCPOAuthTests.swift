import CryptoKit
import Foundation
import Testing

@testable import Tinycast

extension MCPSuite {
    @Suite("OAuth")
    struct MCPOAuthTests {
        private static let metadataJSON =
            #"{"issuer":"https://auth.test","authorization_endpoint":"https://auth.test/authorize","#
            + #""token_endpoint":"https://auth.test/token","code_challenge_methods_supported":["S256"]}"#

        private static let registration = MCPOAuth.Registration(
            resource: "https://example.com/mcp", issuer: "https://auth.test", clientID: "test+client",
            clientSecret: nil, tokenEndpoint: "https://auth.test/token", authMethod: "none",
            redirectURI: MCPOAuthListener.redirectURI)

        // MARK: PKCE and endpoints

        @Test func pkceMatchesTheRFC7636Vector() throws {
            let entropy = try #require(Data(base64Encoded: "dBjftJeZ4CVP+mB92K27uhbUJU1p1r/wW1gFWFOEjXk="))
            let pkce = MCPOAuth.pkce(entropy: entropy) { Data(SHA256.hash(data: $0)) }
            #expect(pkce.verifier == "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")
            #expect(pkce.challenge == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
        }

        @Test func aRootResourceIsCanonicalWithoutItsSlash() throws {
            #expect(try MCPOAuth.resource("https://example.com/") == "https://example.com")
        }

        @Test(arguments: [
            "http://example.com/mcp", "file:///secret", "https://user:pass@example.com/mcp",
            "https://example.com/#x"
        ])
        func anUnsafeEndpointIsRefused(_ value: String) {
            #expect(throws: (any Error).self) { try MCPOAuth.endpoint(value) }
        }

        // MARK: Challenges and discovery

        @Test func aBearerChallengeKeepsAQuotedCommaAndItsScopes() {
            let challenge = MCPOAuthChallenge.parse(
                #"Basic realm="other", Bearer resource_metadata="https://example.com/meta?a=1,b=2", scope="read write""#
            )
            #expect(challenge["resource_metadata"] == "https://example.com/meta?a=1,b=2")
            #expect(challenge["scope"] == "read write")
        }

        @Test(arguments: [#"Bearer scope="a", scope="b""#, #"Bearer scope="unterminated"#])
        func aDuplicatedOrUnterminatedChallengeIsRefused(_ header: String) {
            #expect(MCPOAuthChallenge.parse(header).isEmpty)
        }

        /// A terminating slash is dropped before the well-known path goes in.
        @Test(arguments: ["https://example.com/team/mcp", "https://example.com/team/mcp/"])
        func protectedMetadataIsLookedUpAtThePathBeforeTheRoot(_ resource: String) throws {
            let urls = try MCPOAuth.protectedMetadataURLs(resource: resource, challenge: [:])
            #expect(
                urls.map(\.absoluteString) == [
                    "https://example.com/.well-known/oauth-protected-resource/team/mcp",
                    "https://example.com/.well-known/oauth-protected-resource"
                ])
        }

        @Test(arguments: ["https://example.com/tenant", "https://example.com/tenant/"])
        func issuerMetadataIsLookedUpAtEveryWellKnownLocation(_ issuer: String) throws {
            let urls = try MCPOAuth.serverMetadataURLs(issuer: issuer)
            #expect(
                urls.map(\.absoluteString) == [
                    "https://example.com/.well-known/oauth-authorization-server/tenant",
                    "https://example.com/.well-known/openid-configuration/tenant",
                    "https://example.com/tenant/.well-known/openid-configuration"
                ])
        }

        @Test func caseAndTheDefaultPortDoNotChangeAnOrigin() throws {
            let origin = try #require(URL(string: "https://example.com/mcp"))
            let spelled = try #require(URL(string: "HTTPS://Example.com:443/mcp/"))
            #expect(MCPOAuth.sameOrigin(origin, spelled))
        }

        @Test(arguments: [
            "https://example.com:8443/mcp", "https://evil.example.com/mcp", "http://example.com/mcp"
        ])
        func anotherPortHostOrSchemeIsAnotherOrigin(_ other: String) throws {
            let origin = try #require(URL(string: "https://example.com/mcp"))
            #expect(!MCPOAuth.sameOrigin(origin, try #require(URL(string: other))))
        }

        /// A server fault is not a rejected grant, so only 400 and 401 end a session.
        @Test(
            arguments: [
                (400, .signInRequired), (401, .signInRequired), (403, .network), (429, .network),
                (500, .network),
                (503, .network)
            ] as [(Int, MCPOAuth.Failure)])
        func onlyARejectedGrantRequiresSignIn(_ status: Int, _ failure: MCPOAuth.Failure) {
            #expect(MCPOAuth.tokenFailure(status: status) == failure)
        }

        @Test func aTrailingSlashIsTheSameIssuerAndTheServersOwnSpellingIsKept() throws {
            let metadata = try MCPOAuth.parseServer(
                Data(Self.metadataJSON.utf8), issuer: "https://auth.test/")
            #expect(metadata.issuer == "https://auth.test")
        }

        @Test func anotherIssuersMetadataIsRefused() {
            #expect(throws: (any Error).self) {
                try MCPOAuth.parseServer(Data(Self.metadataJSON.utf8), issuer: "https://auth.test/tenant")
            }
        }

        @Test func metadataWithoutS256IsRefused() {
            let plain = Self.metadataJSON.replacingOccurrences(of: "S256", with: "plain")
            #expect(throws: (any Error).self) {
                try MCPOAuth.parseServer(Data(plain.utf8), issuer: "https://auth.test")
            }
        }

        @Test func resourceMetadataMustNameTheRequestedServer() {
            let other = #"{"resource":"https://other.test","authorization_servers":["https://auth.test"]}"#
            #expect(throws: (any Error).self) {
                try MCPOAuth.parseResource(Data(other.utf8), expected: "https://example.com")
            }
        }

        /// A root resource describes its MCP endpoint; a path prefix never crosses a tenant or origin.
        @Test(arguments: [
            ("https://example.com", "https://example.com/mcp", true),
            ("https://example.com/team", "https://example.com/teammate", false),
            ("https://example.com/team", "https://other.com/team", false)
        ])
        func aResourceCoversOnlyEndpointsBeneathIt(
            _ resource: String, _ endpoint: String, _ covers: Bool
        ) throws {
            #expect(try MCPOAuth.resourceCovers(resource, endpoint: endpoint) == covers)
        }

        // MARK: Authorization

        @Test func theAuthorizationURLBindsTheResourceAndRequiresS256() throws {
            let url = try authorizeURL(metadata: Self.metadataJSON, scope: "read write")
            let query = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
            #expect(query.contains(URLQueryItem(name: "resource", value: Self.registration.resource)))
            #expect(query.contains(URLQueryItem(name: "code_challenge_method", value: "S256")))
            #expect(query.contains(URLQueryItem(name: "client_id", value: "test+client")))
        }

        /// An unescaped plus would reach the server as a space.
        @Test func aPlusAndASpaceInTheAuthorizationURLAreEscaped() throws {
            let url = try authorizeURL(metadata: Self.metadataJSON, scope: "read write")
            #expect(url.absoluteString.contains("client_id=test%2Bclient"))
            #expect(url.absoluteString.contains("scope=read%20write"))
        }

        @Test func theEndpointsOwnQueryKeepsItsEncodingAndLosesTheFieldsItMayNotSet() throws {
            let tenant = Self.metadataJSON.replacingOccurrences(
                of: "auth.test/authorize", with: "auth.test/authorize?tenant=a%2Bb&client_id=spoofed")
            let url = try authorizeURL(metadata: tenant, scope: nil)
            #expect(url.absoluteString.contains("?tenant=a%2Bb&client_id=test%2Bclient&"))
        }

        @Test func aFormEscapesEveryReservedCharacter() {
            #expect(String(bytes: MCPOAuth.form(["a+b": "&= +"]), encoding: .utf8) == "a%2Bb=%26%3D%20%2B")
        }

        private static let callback = "/callback?code=hello%2Bworld&state=state&iss=https%3A%2F%2Fauth.test"

        @Test func aValidCallbackYieldsItsDecodedCode() throws {
            let code = try MCPOAuth.callback(
                Self.callback, state: "state", issuer: "https://auth.test", requiresIssuer: true)
            #expect(code == "hello+world")
        }

        @Test(arguments: [
            callback + "&state=state", callback.replacingOccurrences(of: "state=state", with: "state=wrong"),
            callback.replacingOccurrences(of: "auth.test", with: "attacker.test"),
            "/callback?code=c&state=state",
            "/other?code=c&state=state"
        ])
        func anInvalidCallbackIsRefused(_ path: String) {
            #expect(throws: (any Error).self) {
                try MCPOAuth.callback(path, state: "state", issuer: "https://auth.test", requiresIssuer: true)
            }
        }

        // MARK: Tokens

        private static let issuedAt = Date(timeIntervalSince1970: 1_000)

        @Test(arguments: [(3539, false), (3540, true)] as [(TimeInterval, Bool)])
        func aTokenIsRefreshedAMinuteBeforeItExpires(_ elapsed: TimeInterval, _ due: Bool) throws {
            #expect(try hourToken().needsRefresh(now: Self.issuedAt + elapsed) == due)
        }

        @Test(arguments: [(2999, false), (3000, true)] as [(TimeInterval, Bool)])
        func aWiderMarginMovesTheBoundaryWithIt(_ elapsed: TimeInterval, _ due: Bool) throws {
            #expect(try hourToken().needsRefresh(now: Self.issuedAt + elapsed, within: 600) == due)
        }

        @Test func aRotatedRefreshTokenReplacesTheOldOne() throws {
            let rotated = try MCPOAuth.parseToken(
                Data(#"{"access_token":"b","token_type":"bearer","refresh_token":"r2"}"#.utf8),
                previous: hourToken(), now: Self.issuedAt)
            #expect(rotated.refreshToken == "r2")
        }

        @Test func anOmittedRefreshTokenIsKeptAndNoExpiryIsInvented() throws {
            let preserved = try MCPOAuth.parseToken(
                Data(#"{"access_token":"b","token_type":"Bearer"}"#.utf8), previous: hourToken(),
                now: Self.issuedAt)
            #expect(preserved.refreshToken == "r")
            #expect(preserved.expiresAt == nil)
        }

        @Test(arguments: [
            #"{"access_token":"a","token_type":"MAC"}"#, #"{"access_token":"a\r\nx","token_type":"Bearer"}"#,
            #"{"access_token":"a","token_type":"Bearer","expires_in":-1}"#
        ])
        func aTokenOfAnotherTypeWithAHeaderBreakOrANegativeLifetimeIsRefused(_ json: String) {
            #expect(throws: (any Error).self) {
                try MCPOAuth.parseToken(Data(json.utf8), previous: nil, now: Self.issuedAt)
            }
        }

        // MARK: Persistence

        @Test func aServerSavedBeforeOAuthDecodesWithoutIt() throws {
            let encoded = try JSONEncoder().encode(MCPServer(name: "Old"))
            #expect(try JSONDecoder().decode(MCPServer.self, from: encoded).oauth == nil)
        }

        @Test func oauthModePersists() throws {
            var server = MCPServer(name: "Old")
            server.oauth = true
            #expect(
                try JSONDecoder().decode(MCPServer.self, from: JSONEncoder().encode(server)).oauth == true)
        }

        @Test func secretsSavedBeforeOAuthDecode() throws {
            let secrets = try JSONDecoder().decode(
                MCPSecretStore.Secrets.self, from: Data(#"{"headerValue":"old","environment":{}}"#.utf8))
            #expect(secrets.headerValue == "old")
            #expect(secrets.oauth == nil)
        }

        // MARK: Supplied clients

        @Test func aPastedClientIDAndSecretLoseTheWhitespaceAPasteBrings() {
            let pasted = MCPOAuth.Credentials.supplied(
                clientID: " supplied+client\n", clientSecret: "\ts3cr:t/= \n")
            #expect(pasted.clientID == "supplied+client")
            #expect(pasted.clientSecret == "s3cr:t/=")
        }

        @Test func aSuppliedClientWithoutASecretAuthenticatesAsAPublicClient() async throws {
            let publicClient = MCPOAuth.Credentials.supplied(clientID: "supplied+client", clientSecret: "")
            let registration = try await MCPOAuthService.registration(
                for: Self.discovery(advertising: nil), credentials: publicClient)
            #expect(registration.clientID == "supplied+client")
            #expect(registration.clientSecret == nil)
            #expect(registration.authMethod == "none")
        }

        /// A secret goes as Basic when advertised or unstated, and in the body when only post is.
        @Test(
            arguments: [
                (#"["client_secret_post","client_secret_basic"]"#, "client_secret_basic"),
                (#"["none","client_secret_post"]"#, "client_secret_post"), (nil, "client_secret_basic")
            ] as [(String?, String)])
        func aSecretTakesTheTokenEndpointsAuthentication(_ advertised: String?, _ method: String) async throws
        {
            let registration = try await MCPOAuthService.registration(
                for: Self.discovery(advertising: advertised), credentials: Self.pasted)
            #expect(registration.authMethod == method)
            #expect(registration.clientSecret == "s3cr:t/=")
        }

        @Test func aSecretTheTokenEndpointCannotTakeIsRefused() async throws {
            await #expect(throws: MCPOAuth.Failure.invalidMetadata) {
                try await MCPOAuthService.registration(
                    for: Self.discovery(advertising: #"["none"]"#), credentials: Self.pasted)
            }
        }

        @Test func aStoredSuppliedRegistrationIsReusedNotRenegotiated() async throws {
            let stored = Self.storedSupplied(issuer: "https://auth.test")
            let reused = try await MCPOAuthService.registration(
                for: Self.discovery(advertising: Self.both), credentials: stored)
            #expect(reused == stored.registration)
        }

        @Test func aChangedSecretIsNotAnsweredWithTheStoredRegistration() async throws {
            var changed = Self.storedSupplied(issuer: "https://auth.test")
            changed.clientSecret = "rotated"
            let renewed = try await MCPOAuthService.registration(
                for: Self.discovery(advertising: Self.both), credentials: changed)
            #expect(renewed.clientSecret == "rotated")
            #expect(renewed.authMethod == "client_secret_basic")
        }

        @Test func aClientIDFromAnotherIssuerIsRefused() async throws {
            let moved = Self.storedSupplied(issuer: "https://old.test")
            await #expect(throws: MCPOAuth.Failure.issuerChanged) {
                try await MCPOAuthService.registration(
                    for: Self.discovery(advertising: Self.both), credentials: moved)
            }
        }

        private static let pasted = MCPOAuth.Credentials.supplied(
            clientID: "supplied+client", clientSecret: "s3cr:t/=")
        private static let both = #"["client_secret_post","client_secret_basic"]"#

        private static func discovery(advertising methods: String?) throws -> MCPOAuthService.Discovery {
            let field = methods.map { #","token_endpoint_auth_methods_supported":\#($0)"# } ?? ""
            let json = Self.metadataJSON.replacingOccurrences(of: #"["S256"]"#, with: #"["S256"]"# + field)
            return MCPOAuthService.Discovery(
                resource: "https://example.com/mcp",
                metadata: try MCPOAuth.parseServer(Data(json.utf8), issuer: "https://auth.test"), scope: nil)
        }

        private static func storedSupplied(issuer: String) -> MCPOAuth.Credentials {
            var credentials = pasted
            credentials.registration = MCPOAuth.Registration(
                resource: "https://example.com/mcp", issuer: issuer, clientID: pasted.clientID,
                clientSecret: pasted.clientSecret, tokenEndpoint: issuer + "/token",
                authMethod: "client_secret_post",
                redirectURI: MCPOAuthListener.redirectURI)
            return credentials
        }

        private func authorizeURL(metadata json: String, scope: String?) throws -> URL {
            try MCPOAuth.authorizeURL(
                metadata: MCPOAuth.parseServer(Data(json.utf8), issuer: "https://auth.test"),
                registration: Self.registration, challenge: "challenge", state: "state", scope: scope)
        }

        private func hourToken() throws -> MCPOAuth.Token {
            try MCPOAuth.parseToken(
                Data(
                    #"{"access_token":"a","token_type":"Bearer","refresh_token":"r","expires_in":3600}"#.utf8),
                previous: nil, now: Self.issuedAt)
        }
    }
}
