import Foundation
import Testing

@testable import CalculatorEngine

enum CalcFixtures {
    /// Friday 24 July 2026, 12:18 AM UTC: the clock every case is asked at unless it names one.
    static let now = "2026-07-24T00:18:00Z"
    static let septemberNoon = "2026-09-15T12:00:00Z"
    static let homeZones = ["UTC", "Asia/Shanghai", "America/Los_Angeles"]

    /// NPR is absent on purpose: a recognized code must reach "no exchange rate", not no card.
    static let rates = CurrencyRates(
        fiat: .init(
            base: "USD",
            rates: [
                "USD": 1, "EUR": 0.92, "GBP": 0.79, "JPY": 157, "INR": 83.5, "CAD": 1.36,
                "KRW": 1330, "IDR": 18053, "CHF": 0.81, "AED": 3.6725, "SGD": 1.35,
                "XOF": 603.48
            ], fetchedAt: Date(timeIntervalSince1970: 1_785_000_000)),
        crypto: .init(
            base: "USD",
            rates: [
                "XRP": 2, "BTC": 1.0 / 60_000, "ETH": 1.0 / 2_000, "SOL": 1.0 / 100, "DOGE": 10
            ], fetchedAt: Date(timeIntervalSince1970: 1_785_000_000)))

    static func evaluate(
        _ query: String, at now: String = CalcFixtures.now, zone: String = "UTC", locale: String = "en_US",
        rates: CurrencyRates = CurrencyRates(), region: String? = nil, format: CalcNumberFormat = .english
    ) throws -> CalcResult? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: zone))
        calendar.locale = Locale(identifier: locale)
        return CalcEngine.evaluate(
            query, now: try Date(now, strategy: .iso8601), calendar: calendar,
            rates: rates,
            region: region, format: format)
    }
}

struct CalcCase: Sendable, CustomTestStringConvertible {
    enum Answer: Equatable, Sendable {
        case display(String)
        case copy(String)
        case expression(String)
        case badges(source: String?, target: String?)
        case error(String)
        case noResult
    }

    let query: String
    let expected: Answer
    let region: String?
    var rates = CalcFixtures.rates
    var now = CalcFixtures.now
    var zone = "UTC"
    var locale = "en_US"
    var separators: Separators?

    init(_ query: String, _ expected: Answer, region: String? = nil) {
        self.query = query
        self.expected = expected
        self.region = region
    }

    static func display(_ query: String, _ display: String, region: String? = nil) -> CalcCase {
        CalcCase(query, .display(display), region: region)
    }

    static func copy(_ query: String, _ copy: String, region: String? = nil) -> CalcCase {
        CalcCase(query, .copy(copy), region: region)
    }

    static func expression(_ query: String, _ expression: String, region: String? = nil) -> CalcCase {
        CalcCase(query, .expression(expression), region: region)
    }

    static func badges(_ query: String, source: String, target: String, region: String? = nil) -> CalcCase {
        CalcCase(query, .badges(source: source, target: target), region: region)
    }

    static func error(_ query: String, _ message: String) -> CalcCase {
        CalcCase(query, .error(message))
    }

    static func noResult(_ query: String, region: String? = nil) -> CalcCase {
        CalcCase(query, .noResult, region: region)
    }

    var offline: CalcCase {
        var changed = self
        changed.rates = CurrencyRates()
        return changed
    }

    func at(_ now: String) -> CalcCase {
        var changed = self
        changed.now = now
        return changed
    }

    func inZone(_ zone: String) -> CalcCase {
        var changed = self
        changed.zone = zone
        return changed
    }

    func withLocale(_ locale: String) -> CalcCase {
        var changed = self
        changed.locale = locale
        return changed
    }

    func localized(_ separators: Separators) -> CalcCase {
        var changed = self
        changed.separators = separators
        return changed
    }

    func actual() throws -> Answer {
        let format = try separators?.format()
        let evaluated = try CalcFixtures.evaluate(
            query, at: now, zone: zone, locale: locale, rates: rates, region: region,
            format: format ?? .english)
        guard let result = evaluated.map({ format?.localized($0) ?? $0 }) else { return .noResult }
        switch (expected, result.payload) {
        case (.display, .value(let display, _)): return .display(display)
        case (.copy, .value(_, let copy)): return .copy(copy)
        case (.expression, _): return .expression(result.expression)
        case (.badges, _): return .badges(source: result.sourceBadge, target: result.targetBadge)
        case (_, .value(let display, _)): return .display(display)
        case (_, .error(let message)): return .error(message)
        }
    }

    var testDescription: String {
        let context = [
            region.map { "region \($0)" }, rates == CurrencyRates() ? "offline" : nil,
            now == CalcFixtures.now ? nil : now, zone == "UTC" ? nil : zone,
            locale == "en_US" ? nil : locale, separators.map { "\($0)" }
        ].compactMap(\.self)
        let suffix = context.isEmpty ? "" : " (\(context.joined(separator: ", ")))"
        return "\(query) → \(expected)\(suffix)"
    }
}

enum Separators: Sendable {
    case english, italian, french, swiss, ungrouped, indian, indianComma

    func format() throws -> CalcNumberFormat {
        switch self {
        case .english:
            return .english
        case .italian:
            return try #require(CalcNumberFormat(decimalSeparator: ",", groupingSeparator: "."))
        case .french:
            return try #require(CalcNumberFormat(decimalSeparator: ",", groupingSeparator: "\u{202F}"))
        case .swiss:
            return try #require(CalcNumberFormat(decimalSeparator: ".", groupingSeparator: "\u{2019}"))
        case .ungrouped:
            return try #require(CalcNumberFormat(decimalSeparator: ",", groupingSeparator: nil))
        case .indian:
            return try #require(
                CalcNumberFormat(
                    decimalSeparator: ".", groupingSeparator: ",", primaryGrouping: 3,
                    secondaryGrouping: 2))
        case .indianComma:
            return try #require(
                CalcNumberFormat(
                    decimalSeparator: ",", groupingSeparator: ".", primaryGrouping: 3,
                    secondaryGrouping: 2))
        }
    }
}
