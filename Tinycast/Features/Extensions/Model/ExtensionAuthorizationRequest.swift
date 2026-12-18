import Foundation

struct ExtensionAccountID: Hashable, Sendable {
    let extensionID: String
    let provider: String
    let account: String

    init(extensionID: String, authorization: ExtensionWire.Authorization) {
        self.extensionID = extensionID
        provider = authorization.provider
        account = authorization.account
    }

    var keychainAccount: String { "\(provider.utf8.count):\(provider)\(account)" }

    func sharesProvider(with other: Self) -> Bool {
        extensionID == other.extensionID && provider == other.provider
    }
}

struct ExtensionAuthorizationRequest: Sendable {
    let configuration: ExtensionWire.Authorization
    let issuer: String
    private let authorizationEndpoint: URL
    private let tokenEndpoint: URL

    init(_ configuration: ExtensionWire.Authorization) throws {
        let authorization = try MCPOAuth.endpoint(configuration.authorizationEndpoint.absoluteString)
        let token = try MCPOAuth.endpoint(configuration.tokenEndpoint.absoluteString)
        guard authorization.scheme?.lowercased() == "https", token.scheme?.lowercased() == "https",
            authorization.query == nil,
            [configuration.provider, configuration.account, configuration.clientID].allSatisfy({
                !$0.isEmpty && $0.utf8.count <= 256
                    && !$0.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
            }),
            configuration.scope.map({ $0.utf8.count <= 1024 }) ?? true,
            var origin = URLComponents(url: authorization, resolvingAgainstBaseURL: false)
        else { throw MCPOAuth.Failure.invalidMetadata }
        origin.path = ""
        guard let issuer = origin.string else { throw MCPOAuth.Failure.invalidMetadata }
        self.configuration = configuration
        self.issuer = issuer
        authorizationEndpoint = authorization
        tokenEndpoint = token
    }

    func authorize(challenge: String, state: String) throws -> URL {
        var fields = [
            "response_type": "code", "client_id": configuration.clientID,
            "redirect_uri": ExtensionWire.Authorization.redirectURI, "state": state,
            "code_challenge": challenge, "code_challenge_method": "S256"
        ]
        fields["scope"] = configuration.scope
        var parts = URLComponents(url: authorizationEndpoint, resolvingAgainstBaseURL: false)
        parts?.percentEncodedQuery = String(decoding: MCPOAuth.form(fields), as: UTF8.self)
        guard let url = parts?.url else { throw MCPOAuth.Failure.invalidMetadata }
        return url
    }

    func exchange(code: String, verifier: String) -> URLRequest {
        post([
            "grant_type": "authorization_code", "code": code, "code_verifier": verifier,
            "redirect_uri": ExtensionWire.Authorization.redirectURI
        ])
    }

    func startDeviceAuthorization() -> URLRequest {
        var fields: [String: String] = [:]
        fields["scope"] = configuration.scope
        return post(fields, to: authorizationEndpoint)
    }

    func poll(deviceCode: String) -> URLRequest {
        post(["grant_type": "urn:ietf:params:oauth:grant-type:device_code", "device_code": deviceCode])
    }

    func refresh(_ token: String) -> URLRequest {
        post(["grant_type": "refresh_token", "refresh_token": token])
    }

    private func post(_ fields: [String: String], to endpoint: URL? = nil) -> URLRequest {
        var fields = fields
        fields["client_id"] = configuration.clientID
        var request = URLRequest(url: endpoint ?? tokenEndpoint, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.httpBody = MCPOAuth.form(fields)
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }
}

struct ExtensionDeviceAuthorization {
    private static let maximumLifetime: TimeInterval = 3600

    let deviceCode: String
    let userCode: String
    let verificationURL: URL
    let lifetime: TimeInterval
    let interval: TimeInterval

    init(_ data: Data) throws {
        struct Response: Decodable {
            let device_code: String
            let user_code: String
            let verification_uri: String
            let expires_in: Int
            let interval: Int?
        }
        guard let response = try? JSONDecoder().decode(Response.self, from: data),
            !response.device_code.isEmpty, response.device_code != response.user_code,
            response.device_code.utf8.allSatisfy({ $0 > 32 && $0 < 127 }),
            (1...64).contains(response.user_code.utf8.count),
            response.user_code.utf8.allSatisfy({ $0 > 32 && $0 < 127 }),
            response.verification_uri.utf8.count <= 256,
            let url = try? MCPOAuth.endpoint(response.verification_uri), url.scheme == "https",
            response.expires_in > 0, (response.interval ?? 5) > 0
        else { throw MCPOAuth.Failure.invalidMetadata }
        deviceCode = response.device_code
        userCode = response.user_code
        verificationURL = url
        lifetime = min(TimeInterval(response.expires_in), Self.maximumLifetime)
        interval = TimeInterval(response.interval ?? 5)
    }
}
