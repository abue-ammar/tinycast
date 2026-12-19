import CryptoKit
import Foundation
import Testing

@testable import Tinycast

extension ExtensionsSuite {
    @MainActor
    @Suite("Authorization", .timeLimit(.minutes(1)))
    struct ExtensionAuthorizationTests {
        @Test func deviceSignInPollsAtTheRequestedRateAndSharesOnlyTheApprovedGrant() async throws {
            let fixture = try AuthorizationFixture()
            defer { fixture.cleanUp() }
            let configured = fixture.configuration(device: true)
            let prompt = DevicePrompt()
            let approved = fixture.token(expiresAt: .distantFuture)
            var changes: [String] = []
            let manager = fixture.manager(prompt: prompt, onChange: { changes.append($0) }) { request in
                #expect(request.httpMethod == "POST")
                #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
                let fields = AuthorizationFixture.fields(in: request)
                if request.url == configured.authorizationEndpoint {
                    #expect(fields == ["client_id": configured.clientID, "scope": "read"])
                    return try prompt.challenge()
                }
                #expect(request.url == configured.tokenEndpoint)
                let matches =
                    fields == [
                        "client_id": configured.clientID, "device_code": prompt.deviceCode,
                        "grant_type": "urn:ietf:params:oauth:grant-type:device_code"
                    ]
                #expect(matches)
                #expect(prompt.cancel != nil)
                switch prompt.waits.count {
                case 1: return (Data(#"{"error":"authorization_pending"}"#.utf8), 400)
                case 2: return (Data(#"{"error":"slow_down"}"#.utf8), 200)
                case 3: return (Data(#"{"error":"slow_down","interval":17}"#.utf8), 400)
                case 4: throw MCPOAuth.Failure.timedOut
                case 5: return (Data(#"{"error":"authorization_pending"}"#.utf8), 200)
                default: return try fixture.response(approved)
                }
            }

            #expect(try await manager.authorize(configured, for: fixture.id))
            #expect(prompt.waits == [5, 5, 10, 17, 34, 34])
            #expect(prompt.dismissals == 1)
            #expect(changes == [fixture.id])
            let next = fixture.manager { _ in
                Issue.record("Reading an approved grant should not contact the issuer")
                return (Data(), 500)
            }
            let matches = try await next.accessToken(for: configured, of: fixture.id) == approved.accessToken
            #expect(matches)
            let otherGrant = try await next.accessToken(for: fixture.configuration(), of: fixture.id) == nil
            let otherAccount =
                try await next.accessToken(
                    for: fixture.configuration(account: "second", device: true), of: fixture.id) == nil
            #expect(otherGrant && otherAccount)
            try next.signOut(of: configured, for: fixture.id)
            let removed = try await next.accessToken(for: configured, of: fixture.id) == nil
            #expect(removed)
        }

        @Test(arguments: ["access_denied", "expired_token", "authorization_pending", "late", "unknown"])
        func aDeviceGrantStopsOnRefusalExpiryOrUnexpectedErrors(_ outcome: String) async throws {
            let fixture = try AuthorizationFixture()
            defer { fixture.cleanUp() }
            let configured = fixture.configuration(device: true)
            let prompt = DevicePrompt()
            let manager = fixture.manager(prompt: prompt) { request in
                if request.url == configured.authorizationEndpoint {
                    return try prompt.challenge(interval: 2, lifetime: 3)
                }
                if outcome == "late" {
                    prompt.elapsed += 2
                    return try fixture.response(fixture.token(expiresAt: .distantFuture))
                }
                return (try JSONEncoder().encode(["error": outcome]), 400)
            }
            if outcome == "access_denied" {
                #expect(try await !manager.authorize(configured, for: fixture.id))
            } else {
                let failure: MCPOAuth.Failure = outcome == "unknown" ? .network : .timedOut
                await #expect(throws: failure) { try await manager.authorize(configured, for: fixture.id) }
            }
            #expect(prompt.waits == (outcome == "authorization_pending" ? [2, 1] : [2]))
            #expect(prompt.dismissals == 1)
            let missing = try fixture.installed.authorization(for: fixture.account(configured)) == nil
            #expect(missing)
        }

        @Test(arguments: ["dialog", "worker", "sign-out", "uninstall"])
        func cancellationDiscardsEvenALateDeviceApproval(_ reason: String) async throws {
            let fixture = try AuthorizationFixture()
            defer { fixture.cleanUp() }
            let configured = fixture.configuration(device: true)
            let prompt = DevicePrompt()
            let waiting = AsyncStream<CheckedContinuation<Void, Never>>.makeStream()
            let manager = fixture.manager(prompt: prompt) { request in
                if request.url == configured.authorizationEndpoint { return try prompt.challenge() }
                await withCheckedContinuation { waiting.continuation.yield($0) }
                return try fixture.response(fixture.token(expiresAt: .distantFuture))
            }
            let signIn = Task { try await manager.authorize(configured, for: fixture.id) }
            var waits = waiting.stream.makeAsyncIterator()
            let finish = try #require(await waits.next())
            do {
                defer { finish.resume() }
                switch reason {
                case "dialog":
                    let cancel = try #require(prompt.cancel)
                    cancel()
                case "worker": signIn.cancel()
                case "sign-out": try manager.signOut(of: configured, for: fixture.id)
                default:
                    manager.cancel(for: fixture.id)
                    try fixture.installed.remove(fixture.id)
                }
            }
            #expect(try await !signIn.value)
            #expect(prompt.dismissals == 1)
            let missing = try fixture.installed.authorization(for: fixture.account(configured)) == nil
            #expect(missing)
        }

        @Test func invalidDeviceChallengesNeverReachTheUser() throws {
            let prompt = DevicePrompt()
            for challenge in try [
                prompt.challenge(interval: 0), prompt.challenge(lifetime: -1),
                prompt.challenge(url: "http://localhost/verify"),
                prompt.challenge(url: "https://name@oauth.example/verify"),
                prompt.challenge(code: prompt.deviceCode), prompt.challenge(code: "one\ntwo")
            ] {
                #expect(throws: MCPOAuth.Failure.invalidMetadata) {
                    try ExtensionDeviceAuthorization(challenge.0)
                }
            }
        }

        @Test(arguments: [false, true])
        func expiredConcurrentRequestsShareARotation(_ device: Bool) async throws {
            let fixture = try AuthorizationFixture()
            defer { fixture.cleanUp() }
            let configured = fixture.configuration(device: device)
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
                return try fixture.response(renewed)
            }

            // Both callers join the refresh before its main-actor task can run.
            let first = Task.immediate { try await manager.accessToken(for: configured, of: fixture.id) }
            let second = Task.immediate { try await manager.accessToken(for: configured, of: fixture.id) }
            #expect(try await first.value == renewed.accessToken)
            #expect(try await second.value == renewed.accessToken)
            #expect(requests == 1)
            let rotated =
                try fixture.installed.authorization(for: fixture.account(configured))?.token == renewed
            #expect(rotated)
        }

        @Test(arguments: [false, true])
        func revokedRefreshClearsTheGrant(_ device: Bool) async throws {
            let fixture = try AuthorizationFixture()
            defer { fixture.cleanUp() }
            let configured = fixture.configuration(device: device)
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

        @Test(arguments: [false, true])
        func signOutDuringRefreshCannotRecreateTheGrant(_ device: Bool) async throws {
            let fixture = try AuthorizationFixture()
            defer { fixture.cleanUp() }
            let configured = fixture.configuration(device: device)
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
            let secondRemoved =
                try fixture.installed.authorization(for: fixture.account(anotherAccount)) == nil
            let otherPreserved =
                try await manager.accessToken(for: configured, of: "other-extension") == other.accessToken
            #expect(firstRemoved && secondRemoved && otherPreserved)
        }
    }
}

@MainActor
private final class DevicePrompt {
    let deviceCode = UUID().uuidString
    var elapsed: TimeInterval = 0
    var waits: [TimeInterval] = []
    var dismissals = 0
    var cancel: (@MainActor () -> Void)?

    func challenge(
        interval: Int? = nil, lifetime: Int = 180, url: String = "https://oauth.example/verify",
        code: String = "TEST-ONLY"
    ) throws -> (Data, Int) {
        var fields: [String: Any] = [
            "device_code": deviceCode, "user_code": code, "verification_uri": url, "expires_in": lifetime
        ]
        fields["interval"] = interval
        return (try JSONSerialization.data(withJSONObject: fields), 200)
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
        account: String = "primary", clientID: String = "desktop-client", device: Bool = false
    ) -> ExtensionWire.Authorization {
        .init(
            provider: "fixture", account: account, clientID: clientID,
            authorizationEndpoint: URL(string: "https://oauth.example/authorize")!,
            tokenEndpoint: URL(string: "https://oauth.example/token")!, scope: "read",
            usesDeviceCode: device ? true : nil)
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
        prompt: DevicePrompt? = nil,
        onChange: @escaping (String) -> Void = { _ in },
        transport: @escaping ExtensionAuthorizationManager.Transport
    ) -> ExtensionAuthorizationManager {
        .init(
            installed: installed, openBrowser: openBrowser, transport: transport,
            presentDeviceCode: { code, url, cancel in
                guard let prompt else {
                    Issue.record("Unexpected device prompt")
                    return nil
                }
                #expect(code == "TEST-ONLY")
                #expect(url.absoluteString == "https://oauth.example/verify")
                #expect(prompt.cancel == nil)
                prompt.cancel = cancel
                return {
                    prompt.cancel = nil
                    prompt.dismissals += 1
                }
            },
            sleep: { interval in
                guard let prompt else { throw CancellationError() }
                prompt.waits.append(interval)
                prompt.elapsed += interval
            }, now: { now.addingTimeInterval(prompt?.elapsed ?? 0) },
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

extension MCPSuite.CallbackListenerTests {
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

    @Test(arguments: [false, true])
    func switchingAccountsSupersedesAnEarlierRefresh(_ device: Bool) async throws {
        let fixture = try AuthorizationFixture()
        defer { fixture.cleanUp() }
        let browser = AuthorizationBrowser()
        let prompt = device ? DevicePrompt() : nil
        let previous = fixture.configuration(device: device)
        let selected = fixture.configuration(account: "second", device: device)
        let original = try fixture.seed(previous)
        let replacement = fixture.token(expiresAt: .distantFuture)
        let waiting = AsyncStream<CheckedContinuation<Void, Never>>.makeStream()
        let manager = fixture.manager(openBrowser: browser.open, prompt: prompt) { request in
            if AuthorizationFixture.fields(in: request)["grant_type"] == "refresh_token" {
                await withCheckedContinuation { waiting.continuation.yield($0) }
            } else if let prompt {
                if request.url == selected.authorizationEndpoint { return try prompt.challenge() }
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
