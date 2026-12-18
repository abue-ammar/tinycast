import Foundation

/// A rate snapshot in units per 1 `base`. `CurrencyRateStore` fetches; the engine never does.
public struct CurrencyRates: Codable, Equatable, Sendable {
    let base: String
    let rates: [String: Double]
    /// When this was downloaded: drives staleness, and doubles as the memo key in `CalcMemo`.
    public let fetchedAt: Date

    func rate(for code: String) -> Double? {
        if code == CalcCurrency.satoshi.code {
            return rate(for: "BTC").map { $0 * CalcCurrency.satoshisPerBitcoin }
        }
        if let rate = rates[code], rate > 0, rate.isFinite { return rate }
        return code == base ? 1 : nil
    }

    /// Cross-rate through the base currency.
    func convert(_ amount: Double, from: String, to: String) -> Double? {
        guard let source = rate(for: from), let target = rate(for: to) else { return nil }
        let output = amount / source * target
        return output.isFinite ? output : nil
    }
}
