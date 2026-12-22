import Foundation

struct CurrencyConverter {
    private enum Failure {
        case unavailable
        case unquoted(String, target: Bool)
    }

    private let rates: CurrencyRates
    private var feeds: Set<CurrencyFeed> = []
    private var failure: Failure?

    init(rates: CurrencyRates) {
        self.rates = rates
    }

    mutating func convert(_ amount: Double, from: CurrencyDef, to: CurrencyDef) -> Double? {
        let source = from.pricingCode
        let target = to.pricingCode
        if source == target {
            let output = amount * (to.unitsPerCoin / from.unitsPerCoin)
            return output.isFinite ? output : nil
        }

        var sourceFeed = CurrencyFeed.forCode(source)
        var targetFeed = CurrencyFeed.forCode(target)
        if sourceFeed != targetFeed {
            // The crypto feed quotes USD directly. Honor the actual base once downloaded.
            let base = rates.crypto?.base ?? "USD"
            if source == base { sourceFeed = .crypto }
            if target == base { targetFeed = .crypto }
        }
        feeds.insert(sourceFeed)
        feeds.insert(targetFeed)

        guard let first = rates[sourceFeed], let second = rates[targetFeed], first.base == second.base else {
            failure = .unavailable
            return nil
        }
        guard let sourceRate = first.rate(for: source) else {
            failure = .unquoted(source, target: false)
            return nil
        }
        guard let targetRate = second.rate(for: target) else {
            failure = .unquoted(target, target: true)
            return nil
        }
        let output = amount / (sourceRate * from.unitsPerCoin) * (targetRate * to.unitsPerCoin)
        return output.isFinite ? output : nil
    }

    func result(_ answer: CalcResult?, for query: String) -> CalcResult? {
        let message: String
        switch failure {
        case nil:
            var answer = answer
            answer?.rateFeeds = feeds
            return answer
        case .unavailable:
            message = String(
                localized: "Exchange rates unavailable — check your connection.", bundle: .module)
        case .unquoted(let code, let target):
            // Only an implicit regional target can fall back to the amount as typed.
            if target, let answer { return answer }
            message = String(localized: "No exchange rate for \(code).", bundle: .module)
        }
        return CalcResult(expression: query, payload: .error(message: message), rateFeeds: feeds)
    }
}

private extension CurrencyDef {
    var pricingCode: String { self == CalcCurrency.satoshi ? "BTC" : code }
    var unitsPerCoin: Double { self == CalcCurrency.satoshi ? CalcCurrency.satoshisPerBitcoin : 1 }
}
