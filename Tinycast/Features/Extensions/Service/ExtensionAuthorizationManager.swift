import AppKit

@MainActor
final class ExtensionAuthorizationManager {
    typealias Transport = @MainActor (URLRequest) async throws -> (data: Data, status: Int)

    typealias DeviceCodePresenter =
        @MainActor (String, URL, @escaping @MainActor () -> Void) -> (@MainActor () -> Void)?
    typealias Sleep = @MainActor (TimeInterval) async throws -> Void

    private struct SignIn {
        let account: ExtensionAccountID
        let task: Task<MCPOAuth.Token, Error>
    }

    private struct Refresh {
        let id: UUID
        let task: Task<Void, Error>
    }

    private struct TokenError: Decodable {
        let error: String
        let interval: Int?
    }

    private let installed: InstalledExtensionStore
    private let openBrowser: (URL) -> Bool
    private let transport: Transport
    private let presentDeviceCode: DeviceCodePresenter
    private let sleep: Sleep
    private let now: () -> Date
    private let onAccountChanged: (String) -> Void
    private var signIn: SignIn?
    private var refreshes: [ExtensionAccountID: Refresh] = [:]

    init(
        installed: InstalledExtensionStore,
        openBrowser: @escaping (URL) -> Bool = { NSWorkspace.shared.open($0) },
        transport: @escaping Transport = { request in
            let (data, response) = try await MCPOAuthHTTP.send(request, limit: 64 * 1024)
            return (data, response.statusCode)
        },
        presentDeviceCode: @escaping DeviceCodePresenter,
        sleep: @escaping Sleep = { try await Task.sleep(for: .seconds($0)) },
        now: @escaping () -> Date = Date.init, onAccountChanged: @escaping (String) -> Void
    ) {
        self.installed = installed
        self.openBrowser = openBrowser
        self.transport = transport
        self.presentDeviceCode = presentDeviceCode
        self.sleep = sleep
        self.now = now
        self.onAccountChanged = onAccountChanged
    }

    isolated deinit { cancel() }

    func authorize(_ configuration: ExtensionWire.Authorization, for extensionID: String) async throws -> Bool
    {
        try Task.checkCancellation()
        guard signIn == nil else { throw MCPOAuth.Failure.signInInProgress }
        let request = try ExtensionAuthorizationRequest(configuration)
        let account = ExtensionAccountID(extensionID: extensionID, authorization: configuration)
        cancelRefreshes { $0.sharesProvider(with: account) }
        let task = Task { [weak self, openBrowser, transport, presentDeviceCode, sleep, now] in
            try Task.checkCancellation()
            guard configuration.usesDeviceCode == true else {
                return try await Self.browserToken(
                    request, openBrowser: openBrowser, transport: transport, now: now)
            }
            let (data, status) = try await transport(request.startDeviceAuthorization())
            try Task.checkCancellation()
            guard (200...299).contains(status) else { throw MCPOAuth.Failure.network }
            let challenge = try ExtensionDeviceAuthorization(data)
            guard let pending = self?.signIn?.task else { throw CancellationError() }
            guard
                let dismiss = presentDeviceCode(
                    challenge.userCode, challenge.verificationURL, pending.cancel)
            else { throw MCPOAuth.Failure.signInInProgress }
            defer { dismiss() }
            return try await Self.poll(
                request.poll(deviceCode: challenge.deviceCode), challenge: challenge,
                transport: transport, sleep: sleep, now: now)
        }
        signIn = SignIn(account: account, task: task)
        defer { signIn = nil }
        let token: MCPOAuth.Token
        do {
            token = try await withTaskCancellationHandler {
                try await task.value
            } onCancel: {
                task.cancel()
            }
        } catch MCPOAuth.Failure.denied {
            return false
        } catch is CancellationError {
            return false
        }
        guard !Task.isCancelled, !task.isCancelled else { return false }
        try installed.saveAuthorization(
            .init(id: UUID(), configuration: configuration, token: token), for: account)
        onAccountChanged(extensionID)
        return true
    }

    func accessToken(
        for configuration: ExtensionWire.Authorization, of extensionID: String
    ) async throws -> String? {
        try Task.checkCancellation()
        let request = try ExtensionAuthorizationRequest(configuration)
        let account = ExtensionAccountID(extensionID: extensionID, authorization: configuration)
        guard signIn?.account.sharesProvider(with: account) != true,
            let saved = try installed.authorization(for: account), saved.configuration == configuration
        else { return nil }
        let now = now()
        guard saved.token.needsRefresh(now: now) else { return saved.token.accessToken }
        guard let secret = saved.token.refreshToken, !secret.isEmpty else {
            return saved.token.needsRefresh(now: now, within: 0) ? nil : saved.token.accessToken
        }
        let refresh =
            refreshes[account] ?? startRefresh(request.refresh(secret), saved: saved, account: account)
        try await refresh.task.value
        try Task.checkCancellation()
        guard !refresh.task.isCancelled, signIn?.account.sharesProvider(with: account) != true,
            let current = try installed.authorization(for: account), current.id == saved.id
        else { return nil }
        return current.token.accessToken
    }

    func signOut(of configuration: ExtensionWire.Authorization, for extensionID: String) throws {
        let account = ExtensionAccountID(extensionID: extensionID, authorization: configuration)
        if signIn?.account == account { signIn?.task.cancel() }
        refreshes.removeValue(forKey: account)?.task.cancel()
        try installed.removeAuthorization(for: account)
        onAccountChanged(extensionID)
    }

    func cancel(for extensionID: String? = nil) {
        if extensionID == nil || signIn?.account.extensionID == extensionID { signIn?.task.cancel() }
        cancelRefreshes { extensionID == nil || $0.extensionID == extensionID }
    }

    private func cancelRefreshes(where predicate: (ExtensionAccountID) -> Bool) {
        for account in refreshes.keys.filter(predicate) {
            refreshes.removeValue(forKey: account)?.task.cancel()
        }
    }

    private func startRefresh(
        _ request: URLRequest, saved: InstalledExtensionStore.Authorization, account: ExtensionAccountID
    ) -> Refresh {
        let id = UUID()
        let task = Task { [weak self, transport, now] in
            defer {
                if let self, refreshes[account]?.id == id { refreshes[account] = nil }
            }
            let token: MCPOAuth.Token?
            do {
                token = try await Self.token(
                    for: request, previous: saved.token, transport: transport, now: now)
            } catch MCPOAuth.Failure.signInRequired {
                token = nil
            }
            try Task.checkCancellation()
            guard let self, refreshes[account]?.id == id,
                try installed.authorization(for: account)?.id == saved.id
            else { return }
            if let token {
                var renewed = saved
                renewed.token = token
                try installed.saveAuthorization(renewed, for: account)
            } else {
                try installed.removeAuthorization(for: account)
                onAccountChanged(account.extensionID)
            }
        }
        let refresh = Refresh(id: id, task: task)
        refreshes[account] = refresh
        return refresh
    }

    private static func browserToken(
        _ request: ExtensionAuthorizationRequest, openBrowser: (URL) -> Bool,
        transport: Transport, now: () -> Date
    ) async throws -> MCPOAuth.Token {
        let pair = try MCPOAuthService.pkce()
        let state = MCPOAuth.base64URL(try MCPOAuthService.random())
        let url = try request.authorize(challenge: pair.challenge, state: state)
        let listener = MCPOAuthListener()
        let code: String
        do {
            try await listener.start(state: state, issuer: request.issuer, requiresIssuer: false)
            try Task.checkCancellation()
            guard openBrowser(url) else { throw MCPOAuth.Failure.network }
            code = try await listener.code()
        } catch {
            await listener.close()
            throw error
        }
        await listener.close()
        try Task.checkCancellation()
        return try await Self.token(
            for: request.exchange(code: code, verifier: pair.verifier), transport: transport, now: now)
    }

    private static func poll(
        _ request: URLRequest, challenge: ExtensionDeviceAuthorization,
        transport: Transport, sleep: Sleep, now: () -> Date
    ) async throws -> MCPOAuth.Token {
        let deadline = now().addingTimeInterval(challenge.lifetime)
        var interval = challenge.interval
        while true {
            try Task.checkCancellation()
            let remaining = deadline.timeIntervalSince(now())
            guard remaining > 0 else { break }
            try await sleep(min(interval, remaining))
            try Task.checkCancellation()
            let timeout = deadline.timeIntervalSince(now())
            guard timeout > 0 else { break }
            var poll = request
            poll.timeoutInterval = min(request.timeoutInterval, timeout)
            let response: (data: Data, status: Int)
            do {
                response = try await transport(poll)
            } catch MCPOAuth.Failure.timedOut {
                interval *= 2
                continue
            }
            try Task.checkCancellation()
            let received = now()
            guard received < deadline else { break }
            let succeeded = (200...299).contains(response.status)
            guard succeeded || response.status == 400 || response.status == 429 else {
                throw MCPOAuth.Failure.network
            }
            if let problem = try? JSONDecoder().decode(TokenError.self, from: response.data) {
                switch problem.error {
                case "authorization_pending": continue
                case "slow_down":
                    interval = max(interval + 5, TimeInterval(problem.interval ?? 0))
                    continue
                case "access_denied": throw MCPOAuth.Failure.denied
                case "expired_token": throw MCPOAuth.Failure.timedOut
                default: throw MCPOAuth.Failure.network
                }
            }
            guard succeeded else { throw MCPOAuth.Failure.network }
            return try MCPOAuth.parseToken(response.data, previous: nil, now: received)
        }
        throw MCPOAuth.Failure.timedOut
    }

    private static func token(
        for request: URLRequest, previous: MCPOAuth.Token? = nil, transport: Transport, now: () -> Date
    ) async throws -> MCPOAuth.Token {
        let (data, status) = try await transport(request)
        try Task.checkCancellation()
        if (200...299).contains(status) {
            return try MCPOAuth.parseToken(data, previous: previous, now: now())
        }
        if status == 400 || status == 401,
            (try? JSONDecoder().decode(TokenError.self, from: data))?.error == "invalid_grant"
        {
            throw MCPOAuth.Failure.signInRequired
        }
        throw MCPOAuth.Failure.network
    }
}
