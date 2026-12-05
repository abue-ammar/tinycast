import CryptoKit
import Foundation
import Testing

@testable import Tinycast

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ExtensionAuthorizationTests {
    @Test func expiredConcurrentRequestsShareARotation() async throws {
        let fixture = try AuthorizationFixture()
        defer { fixture.cleanUp() }
        let configured = fixture.configuration()
        let original = try fixture.seed(configured)
        let renewed = fixture.token(expiresAt: .distantFuture)
        var requests = 0
        let manager = fixture.manager { request in
            requests += 1
            let fields = AuthorizationFixture.fields(in: request)
            let usesCurrentRefresh = fields["refresh_token"] == original.refreshToken
            #expect(usesCurrentRefresh)
            #expect(fields["grant_type"] == "refresh_token")
            #expect(fields["client_secret"] == nil)
            try await Task.sleep(for: .milliseconds(30))
            return try fixture.response(renewed)
        }

        async let first = manager.accessToken(for: configured, of: fixture.id)
        async let second = manager.accessToken(for: configured, of: fixture.id)
        let tokens = try await (first, second)
        let bothRenewed = tokens.0 == renewed.accessToken && tokens.1 == renewed.accessToken
        #expect(bothRenewed)
        #expect(requests == 1)
        let rotated = try fixture.installed.authorization(for: fixture.account(configured))?.token == renewed
        #expect(rotated)
    }

    @Test func revokedRefreshClearsTheGrant() async throws {
        let fixture = try AuthorizationFixture()
        defer { fixture.cleanUp() }
        let configured = fixture.configuration()
        _ = try fixture.seed(configured)
        var invalidated: [String] = []
        let manager = fixture.manager(onChange: { invalidated.append($0) }) { _ in
            (Data(#"{"error":"invalid_grant"}"#.utf8), 400)
        }

        let needsSignIn = try await manager.accessToken(for: configured, of: fixture.id) == nil
        #expect(needsSignIn)
        let removed = try fixture.installed.authorization(for: fixture.account(configured)) == nil
        #expect(removed)
        #expect(invalidated == [fixture.id])
    }

    @Test func signOutDuringRefreshCannotRecreateTheGrant() async throws {
        let fixture = try AuthorizationFixture()
        defer { fixture.cleanUp() }
        let configured = fixture.configuration()
        _ = try fixture.seed(configured)
        let waiting = AsyncStream<CheckedContinuation<Void, Never>>.makeStream()
        let manager = fixture.manager { _ in
            await withCheckedContinuation { waiting.continuation.yield($0) }
            return try fixture.response(fixture.token(expiresAt: .distantFuture))
        }
        let access = Task { try await manager.accessToken(for: configured, of: fixture.id) }
        var waits = waiting.stream.makeAsyncIterator()
        let finishResponse = try #require(await waits.next())
        do {
            defer { finishResponse.resume() }
            try manager.signOut(of: configured, for: fixture.id)
        }

        await #expect(throws: CancellationError.self) { try await access.value }
        let removed = try fixture.installed.authorization(for: fixture.account(configured)) == nil
        #expect(removed)
    }

    @Test func credentialsStayWithTheExtensionAccountAndConfiguration() async throws {
        let fixture = try AuthorizationFixture()
        defer { fixture.cleanUp() }
        let configured = fixture.configuration()
        let anotherAccount = fixture.configuration(account: "second")
        let anotherClient = fixture.configuration(clientID: "second-client")
        let original = try fixture.seed(configured, expiresAt: .distantFuture)
        let other = try fixture.seed(configured, for: "other-extension", expiresAt: .distantFuture)
        let manager = fixture.manager { _ in
            Issue.record("A valid or missing grant must not trigger token exchange")
            return (Data(), 500)
        }

        let isOriginal =
            try await manager.accessToken(for: configured, of: fixture.id) == original.accessToken
        #expect(isOriginal)
        let missingAccount = try await manager.accessToken(for: anotherAccount, of: fixture.id) == nil
        let missingClient = try await manager.accessToken(for: anotherClient, of: fixture.id) == nil
        #expect(missingAccount && missingClient)
        _ = try fixture.seed(anotherAccount)
        try fixture.installed.remove(fixture.id)

        let firstRemoved = try fixture.installed.authorization(for: fixture.account(configured)) == nil
        let secondRemoved = try fixture.installed.authorization(for: fixture.account(anotherAccount)) == nil
        let otherPreserved =
            try await manager.accessToken(for: configured, of: "other-extension") == other.accessToken
        #expect(firstRemoved && secondRemoved && otherPreserved)
    }
}

@MainActor
private struct AuthorizationFixture {
    let id = "authorization-probe"
    let scratch: ScratchDirectory
    let installed: InstalledExtensionStore
    let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    init() throws {
        scratch = try ScratchDirectory("extension-authorization")
        installed = InstalledExtensionStore(
            fileURL: scratch.url.appending(path: "installed.json"),
            keychain: KeychainSecretStore(scope: "test-extension-authorization.\(UUID())"))
    }

    func configuration(
        account: String = "primary", clientID: String = "desktop-client"
    ) -> ExtensionWire.Authorization {
        .init(
            provider: "fixture", account: account, clientID: clientID,
            authorizationEndpoint: URL(string: "https://oauth.example/authorize")!,
            tokenEndpoint: URL(string: "https://oauth.example/token")!, scope: "read")
    }

    func account(
        _ configuration: ExtensionWire.Authorization, for extensionID: String? = nil
    ) -> ExtensionAccountID {
        .init(extensionID: extensionID ?? id, authorization: configuration)
    }

    func seed(
        _ configuration: ExtensionWire.Authorization, for extensionID: String? = nil,
        expiresAt: Date = .distantPast
    ) throws -> MCPOAuth.Token {
        let token = token(expiresAt: expiresAt)
        try installed.saveAuthorization(
            .init(id: UUID(), configuration: configuration, token: token),
            for: account(configuration, for: extensionID))
        return token
    }

    func token(expiresAt: Date) -> MCPOAuth.Token {
        .init(
            accessToken: UUID().uuidString, refreshToken: UUID().uuidString, expiresAt: expiresAt,
            scope: "read")
    }

    func response(_ token: MCPOAuth.Token) throws -> (Data, Int) {
        let fields: [String: Any] = [
            "token_type": "Bearer", "access_token": token.accessToken,
            "refresh_token": token.refreshToken ?? "",
            "expires_in": token.expiresAt?.timeIntervalSince(now) ?? 10_000, "scope": token.scope ?? "read"
        ]
        return (try JSONSerialization.data(withJSONObject: fields), 200)
    }

    func manager(
        openBrowser: @escaping (URL) -> Bool = { _ in false },
        onChange: @escaping (String) -> Void = { _ in },
        transport: @escaping ExtensionAuthorizationManager.Transport
    ) -> ExtensionAuthorizationManager {
        .init(
            installed: installed, openBrowser: openBrowser, transport: transport, now: { now },
            onAccountChanged: onChange)
    }

    func cleanUp() {
        try? installed.remove(id)
        try? installed.remove("other-extension")
    }

    static func fields(in request: URLRequest) -> [String: String] {
        var parts = URLComponents()
        parts.percentEncodedQuery = request.httpBody.map { String(decoding: $0, as: UTF8.self) }
        return Dictionary(
            parts.queryItems?.compactMap { item in item.value.map { (item.name, $0) } } ?? [],
            uniquingKeysWith: { first, _ in first })
    }
}

extension MCPOAuthTests.CallbackListener {
    @Test func expiredAuthorizationCodeLeavesNoGrant() async throws {
        let fixture = try AuthorizationFixture()
        defer { fixture.cleanUp() }
        let browser = AuthorizationBrowser()
        let configured = fixture.configuration()
        let manager = fixture.manager(openBrowser: browser.open) { request in
            #expect(browser.matches(request))
            return (Data(#"{"error":"invalid_grant"}"#.utf8), 400)
        }

        await #expect(throws: MCPOAuth.Failure.signInRequired) {
            try await manager.authorize(configured, for: fixture.id)
        }
        try await browser.callback?.value
        let stored = try fixture.installed.authorization(for: fixture.account(configured)) != nil
        #expect(!stored)
    }

    @Test func switchingAccountsSupersedesAnEarlierRefresh() async throws {
        let fixture = try AuthorizationFixture()
        defer { fixture.cleanUp() }
        let browser = AuthorizationBrowser()
        let previous = fixture.configuration()
        let selected = fixture.configuration(account: "second")
        let original = try fixture.seed(previous)
        let replacement = fixture.token(expiresAt: .distantFuture)
        let waiting = AsyncStream<CheckedContinuation<Void, Never>>.makeStream()
        let manager = fixture.manager(openBrowser: browser.open) { request in
            if AuthorizationFixture.fields(in: request)["grant_type"] == "refresh_token" {
                await withCheckedContinuation { waiting.continuation.yield($0) }
            } else {
                #expect(browser.matches(request))
            }
            return try fixture.response(replacement)
        }
        let access = Task { try await manager.accessToken(for: previous, of: fixture.id) }
        var waits = waiting.stream.makeAsyncIterator()
        let finishResponse = try #require(await waits.next())
        do {
            defer { finishResponse.resume() }
            #expect(try await manager.authorize(selected, for: fixture.id))
        }
        try await browser.callback?.value
        await #expect(throws: CancellationError.self) { try await access.value }
        let originalPreserved =
            try fixture.installed.authorization(for: fixture.account(previous))?.token == original
        let selectedIsNew =
            try await manager.accessToken(for: selected, of: fixture.id) == replacement.accessToken
        #expect(originalPreserved && selectedIsNew)
    }
}

@MainActor
private final class AuthorizationBrowser {
    private let code = UUID().uuidString
    private var challenge: String?
    private(set) var callback: Task<Void, Error>?

    func open(_ url: URL) -> Bool {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        func value(_ name: String) -> String? { items?.first { $0.name == name }?.value }
        guard let state = value("state"), let redirect = value("redirect_uri"),
            redirect == MCPOAuthListener.redirectURI, var target = URLComponents(string: redirect)
        else { return false }
        challenge = value("code_challenge")
        #expect(value("code_challenge_method") == "S256")
        #expect(value("scope") == "read")
        target.queryItems = [.init(name: "state", value: state), .init(name: "code", value: code)]
        guard let callbackURL = target.url else { return false }
        callback = Task {
            let response = try await MCPOAuthHTTP.send(URLRequest(url: callbackURL)).1
            #expect(response.statusCode == 200)
        }
        return true
    }

    func matches(_ request: URLRequest) -> Bool {
        let fields = AuthorizationFixture.fields(in: request)
        guard let verifier = fields["code_verifier"], let challenge else { return false }
        let digest = MCPOAuth.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
        return digest == challenge && fields["code"] == code && fields["client_secret"] == nil
            && fields["client_id"] == "desktop-client" && fields["grant_type"] == "authorization_code"
            && fields["redirect_uri"] == MCPOAuthListener.redirectURI
            && request.url?.absoluteString == "https://oauth.example/token"
    }
}
