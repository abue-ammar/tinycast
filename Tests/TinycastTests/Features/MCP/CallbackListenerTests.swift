import Foundation
import Testing

@testable import Tinycast

extension MCPSuite {
    /// Every test binds the fixed callback port, so each closes its listeners before the next.
    @MainActor
    @Suite("OAuth Callback", .serialized, .timeLimit(.minutes(1)))
    struct CallbackListenerTests {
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

        @Test func aCancelledSessionsCallbackCannotCompleteTheNextSignIn() async throws {
            let cancelledState = UUID().uuidString
            let cancelled = MCPOAuthListener()
            try await cancelled.start(
                state: cancelledState, issuer: "https://auth.test", requiresIssuer: false)
            await cancelled.close()

            let nextState = UUID().uuidString
            let next = MCPOAuthListener()
            try await next.start(state: nextState, issuer: "https://auth.test", requiresIssuer: false)
            let code = UUID().uuidString
            #expect(try await callback("?state=\(cancelledState)&code=\(code)").statusCode == 400)
            #expect(try await callback("?state=\(nextState)&code=\(code)").statusCode == 200)
            let received = try await next.code()
            #expect(received == code, "Only the callback for the current sign-in is accepted")
            await next.close()
        }

        private func callback(_ query: String) async throws -> HTTPURLResponse {
            let url = try #require(URL(string: MCPOAuthListener.redirectURI + query))
            return try await MCPOAuthHTTP.send(URLRequest(url: url)).1
        }
    }
}
