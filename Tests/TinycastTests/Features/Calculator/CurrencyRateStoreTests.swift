import CalculatorEngine
import Foundation
import Testing

@testable import Tinycast

@Suite("Exchange rates")
@MainActor
struct CurrencyRateStoreTests {
    private static let fiat = Data(#"{"success":true,"source":"USD","quotes":{"USDEUR":0.9}}"#.utf8)
    private static let crypto = Data(#"{"success":true,"target":"USD","rates":{"BTC":20000}}"#.utf8)

    @MainActor
    private final class Fixture {
        let directory: ScratchDirectory
        var fileURL: URL { directory.url.appending(path: "currency-rates.json") }
        var date = Date(timeIntervalSince1970: 1_800_000_000)
        var calls: [CurrencyFeed] = []
        var responses: [CurrencyFeed: Data] = [.fiat: fiat, .crypto: crypto]
        var network: ControlledWaits?

        init() throws {
            directory = try ScratchDirectory()
        }

        func makeStore(
            wait: @escaping @MainActor (Duration) async throws -> Void = { _ in }
        ) -> CurrencyRateStore {
            CurrencyRateStore(fileURL: fileURL, now: { self.date }, wait: wait) { feed in
                self.calls.append(feed)
                try? await self.network?.suspend(for: .zero)
                return self.responses[feed]
            }
        }
    }

    private let fixture: Fixture

    init() throws {
        fixture = try Fixture()
    }

    @Test func ordinaryCalculationsNeverStartARequest() async throws {
        let store = fixture.makeStore()
        for query in ["2+2", "$10 + $5", "10 pounds to kg", "1 btc to sats"] {
            let result = try #require(CalcMemo.evaluate(query, rates: store.rates, format: .english))
            #expect(result.isActionable)
            await store.refresh(result.rateFeeds)
        }
        #expect(fixture.calls.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: fixture.fileURL.path))
    }

    @Test func aFreshTableSurvivesRelaunchAndOnlyAnExpiredTableRefreshes() async {
        let store = fixture.makeStore()
        let original = fixture.date
        await store.refresh([.fiat])
        #expect(fixture.calls == [.fiat])
        #expect(store.status(for: [.fiat]) == .updated(original))
        fixture.date.addTimeInterval(3600)
        let reopened = fixture.makeStore()
        await reopened.refresh([.fiat])
        #expect(fixture.calls == [.fiat])
        #expect(reopened.rates == store.rates)
        await reopened.refresh([.crypto, .fiat])
        #expect(fixture.calls == [.fiat, .crypto])
        #expect(reopened.status(for: [.fiat, .crypto]) == .updated(original))
        fixture.date = original.addingTimeInterval(24 * 3600)
        #expect(reopened.rates.fiat == nil)
        #expect(reopened.rates.crypto != nil)
        await reopened.refresh([.crypto, .fiat])
        #expect(fixture.calls == [.fiat, .crypto, .fiat])
    }

    @Test func anUnavailableFeedStaysQuietAcrossRestartsUntilTheNextEligibleQuery() async {
        fixture.responses[.fiat] = nil
        let store = fixture.makeStore()
        await store.refresh([.fiat])
        #expect(store.status(for: [.fiat]) == .unavailable)
        fixture.date.addTimeInterval(30 * 60 - 1)
        let reopened = fixture.makeStore()
        await reopened.refresh([.fiat])
        #expect(reopened.status(for: [.fiat]) == .unavailable)
        #expect(fixture.calls == [.fiat])
        fixture.date.addTimeInterval(1)
        #expect(reopened.status(for: [.fiat]) == .loading)
        #expect(fixture.calls == [.fiat])
        fixture.responses[.fiat] = Self.fiat
        await reopened.refresh([.fiat])
        #expect(fixture.calls == [.fiat, .fiat])
        #expect(reopened.status(for: [.fiat]) == .updated(fixture.date))
    }

    @Test func aFailedCoinFetchCannotDiscardFiatOrStartAnEarlyRetry() async throws {
        fixture.responses[.crypto] = Data("invalid".utf8)
        let store = fixture.makeStore()
        await store.refresh([.fiat, .crypto])
        #expect(store.status(for: [.fiat, .crypto]) == .unavailable)
        #expect(store.status(for: [.fiat]) == .updated(fixture.date))
        let reopened = fixture.makeStore()
        await reopened.refresh([.fiat, .crypto])
        #expect(reopened.rates == store.rates)
        #expect(fixture.calls.count == 2)
        fixture.responses[.crypto] = Self.crypto
        await reopened.refresh([.crypto], force: true)
        #expect(fixture.calls.count == 3)
        #expect(fixture.calls.last == .crypto)
        let result = try #require(CalcMemo.evaluate("1 BTC to EUR", rates: reopened.rates, format: .english))
        #expect(result.payload == .value(display: "18,000.00 EUR", copyText: "18000.00 EUR"))
    }

    @Test(.timeLimit(.minutes(1)))
    func expiredRatesCannotBeCopiedUntilTheRequestFails() async throws {
        let store = fixture.makeStore()
        let original = fixture.date
        let query = "10 usd to eur"
        await store.refresh([.fiat])
        let answer = try #require(CalcMemo.evaluate(query, rates: store.rates, format: .english))
        #expect(answer.isActionable)
        fixture.date.addTimeInterval(24 * 3600)
        fixture.responses[.fiat] = nil
        let network = ControlledWaits()
        fixture.network = network
        let pending = try #require(CalcMemo.evaluate(query, rates: store.rates, format: .english))
        #expect(!pending.isActionable)
        let refresh = Task { await store.refresh(pending.rateFeeds) }
        let request = try await network.next()
        #expect(store.status(for: [.fiat]) == .loading)
        #expect(CalcMemo.evaluate(query, rates: store.rates, format: .english)?.isActionable == false)
        request.release()
        await refresh.value
        #expect(store.status(for: [.fiat]) == .saved(original))
        #expect(CalcMemo.evaluate(query, rates: store.rates, format: .english) == answer)
        let reopened = fixture.makeStore()
        await reopened.refresh([.fiat])
        #expect(reopened.status(for: [.fiat]) == .saved(original))
        #expect(fixture.calls.count == 2)
    }

    @Test(.timeLimit(.minutes(1)))
    func leavingDuringTheDebounceCancelsTheRequest() async throws {
        let delay = ControlledWaits()
        let store = fixture.makeStore(wait: delay.suspend)
        let refresh = Task { await store.refresh([.fiat]) }
        let wait = try await delay.next()
        #expect(wait.duration == .milliseconds(200))
        refresh.cancel()
        await refresh.value
        #expect(fixture.calls.isEmpty)
        #expect(!store.isRefreshing([.fiat]))
    }

    @Test(.timeLimit(.minutes(1)))
    func overlappingAutomaticAndManualRequestsShareTheSameFetch() async throws {
        let network = ControlledWaits()
        fixture.network = network
        let store = fixture.makeStore()
        let first = Task { await store.refresh([.fiat]) }
        let fiat = try await network.next()
        let second = Task { await store.refresh([.fiat, .crypto], force: true) }
        let crypto = try await network.next()
        #expect(fixture.calls == [.fiat, .crypto])
        first.cancel()
        fiat.release()
        await first.value
        #expect(store.status(for: [.fiat]) == .updated(fixture.date))
        #expect(store.isRefreshing([.crypto]))
        crypto.release()
        await second.value
        #expect(!store.isRefreshing([.fiat, .crypto]))
        let reopened = fixture.makeStore()
        await reopened.refresh([.fiat, .crypto])
        #expect(reopened.rates == store.rates)
        #expect(fixture.calls == [.fiat, .crypto])
    }

    @Test func manualRefreshReplacesAFreshQuoteAndReevaluatesTheSameQuery() async throws {
        let store = fixture.makeStore()
        let query = "12 usd to eur"
        await store.refresh([.fiat])
        let before = try #require(CalcMemo.evaluate(query, rates: store.rates, format: .english))
        #expect(before.payload == .value(display: "10.80 EUR", copyText: "10.80 EUR"))
        fixture.date.addTimeInterval(1)
        fixture.responses[.fiat] = Data(#"{"success":true,"source":"USD","quotes":{"USDEUR":0.8}}"#.utf8)
        await store.refresh([.fiat], force: true)
        #expect(fixture.calls == [.fiat, .fiat])
        let after = try #require(CalcMemo.evaluate(query, rates: store.rates, format: .english))
        #expect(after.payload == .value(display: "9.60 EUR", copyText: "9.60 EUR"))
    }

    @Test func existingDownloadsKeepWorkingOffline() async throws {
        let now = fixture.date.timeIntervalSinceReferenceDate
        let data = Data(#"{"base":"USD","rates":{"EUR":0.9,"BTC":0.00005},"fetchedAt":\#(now)}"#.utf8)
        try data.write(to: fixture.fileURL)
        let store = fixture.makeStore()
        await store.refresh([.fiat, .crypto])
        #expect(fixture.calls.isEmpty)
        let result = try #require(CalcMemo.evaluate("1 BTC to EUR", rates: store.rates, format: .english))
        #expect(result.payload == .value(display: "18,000.00 EUR", copyText: "18000.00 EUR"))
    }
}
