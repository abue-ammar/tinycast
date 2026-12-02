import Foundation
import Testing

@testable import Tinycast

extension MCPOAuthTests {
    /// Every test binds the fixed callback port, so each closes its listeners before the next.
    @MainActor
    @Suite(.serialized, .timeLimit(.minutes(1)))
    struct CallbackListener {
        @Test func aSecondListenerCannotTakeTheOccupiedPort() async throws {
            let listener = MCPOAuthListener()
            try await listener.start(
                state: "expected", issuer: "https://auth.test", requiresIssuer: true, timeout: .seconds(10))
            let competing = MCPOAuthListener()
            await #expect(throws: (any Error).self) {
                try await competing.start(
                    state: "other", issuer: "https://auth.test", requiresIssuer: true, timeout: .seconds(2))
            }
            await competing.close()
            await listener.close()
        }

        /// A forged redirect must not spend the listener the browser's real one is still coming to.
        @Test func aWrongStateIsRefusedWithoutConsumingTheListener() async throws {
            let listener = MCPOAuthListener()
            try await listener.start(
                state: "expected", issuer: "https://auth.test", requiresIssuer: true, timeout: .seconds(10))

            let refused = try await callback("?state=wrong&code=c")
            #expect(refused.statusCode == 400)
            let accepted = try await callback("?state=expected&code=fixture-code&iss=https%3A%2F%2Fauth.test")
            #expect(accepted.statusCode == 200, "the browser receives the close-tab page")
            #expect(try await listener.code() == "fixture-code")
            await listener.close()
        }

        @Test func aListenerNobodyAnswersTimesOut() async throws {
            let listener = MCPOAuthListener()
            try await listener.start(
                state: "expected", issuer: "https://auth.test", requiresIssuer: false,
                timeout: .milliseconds(80))
            await #expect(throws: MCPOAuth.Failure.timedOut) { try await listener.code() }
            await listener.close()
        }

        @Test func cancellingReleasesTheWaiter() async throws {
            let listener = MCPOAuthListener()
            try await listener.start(state: "expected", issuer: "https://auth.test", requiresIssuer: false)
            listener.cancel()
            await #expect(throws: CancellationError.self) { try await listener.code() }
            await listener.close()
        }

        private func callback(_ query: String) async throws -> HTTPURLResponse {
            let url = try #require(URL(string: MCPOAuthListener.redirectURI + query))
            return try await MCPOAuthHTTP.send(URLRequest(url: url)).1
        }
    }
}
