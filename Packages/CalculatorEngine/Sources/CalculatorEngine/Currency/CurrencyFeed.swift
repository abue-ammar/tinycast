import Foundation

public enum CurrencyFeed: String, Codable, CodingKeyRepresentable, Sendable {
    case fiat, crypto

    public static let cryptoCodes = CalcCurrency.crypto.map(\.code)

    static func forCode(_ code: String) -> Self {
        cryptoCodes.contains(code) ? .crypto : .fiat
    }

    public struct Snapshot: Codable, Equatable, Sendable {
        let base: String
        let rates: [String: Double]
        public let fetchedAt: Date

        public var pricesCoins: Bool {
            CurrencyFeed.cryptoCodes.contains { rates[$0] != nil }
        }

        func rate(for code: String) -> Double? {
            if code == base { return 1 }
            guard let rate = rates[code], rate > 0, rate.isFinite else { return nil }
            return rate
        }
    }

    private struct FiatPayload: Decodable {
        let success: Bool
        let source: String
        let quotes: [String: Double]
    }

    private struct CryptoPayload: Decodable {
        let success: Bool
        let target: String
        let rates: [String: Double]
    }

    public func snapshot(from data: Data, now: Date) throws -> Snapshot {
        let base: String
        var rates: [String: Double] = [:]
        switch self {
        case .fiat:
            let payload = try JSONDecoder().decode(FiatPayload.self, from: data)
            guard payload.success else { throw URLError(.cannotParseResponse) }
            base = payload.source
            rates.reserveCapacity(payload.quotes.count)
            for (pair, rate) in payload.quotes where rate > 0 && rate.isFinite {
                guard pair.count == 6, pair.hasPrefix(base) else { continue }
                rates[String(pair.dropFirst(3))] = rate
            }
        case .crypto:
            let payload = try JSONDecoder().decode(CryptoPayload.self, from: data)
            guard payload.success else { throw URLError(.cannotParseResponse) }
            base = payload.target
            // Coin prices are quoted in the opposite direction, in base units per coin.
            for code in Self.cryptoCodes {
                guard let price = payload.rates[code], price > 0, price.isFinite, (1 / price).isFinite
                else { continue }
                rates[code] = 1 / price
            }
        }
        guard base.count == 3, !rates.isEmpty else { throw URLError(.cannotParseResponse) }
        return Snapshot(base: base, rates: rates, fetchedAt: now)
    }
}
