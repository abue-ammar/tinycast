import Foundation

public struct CurrencyRates: Equatable, Sendable {
    public let fiat: CurrencyFeed.Snapshot?
    public let crypto: CurrencyFeed.Snapshot?

    subscript(feed: CurrencyFeed) -> CurrencyFeed.Snapshot? {
        switch feed {
        case .fiat: fiat
        case .crypto: crypto
        }
    }

    public init(fiat: CurrencyFeed.Snapshot? = nil, crypto: CurrencyFeed.Snapshot? = nil) {
        self.fiat = fiat
        self.crypto = crypto
    }
}
