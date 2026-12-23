import Foundation

public struct CalcResult: Equatable, Sendable {
    public enum Payload: Equatable, Sendable {
        /// `display` is grouped ("1,234,567"); `copyText` is the same answer, ungrouped.
        case value(display: String, copyText: String)
        /// A friendly error, only for a clear conversion attempt — never a half-typed expression.
        case error(message: String)

        static func number(_ value: Double, suffix: String = "") -> Self {
            let text = CalcFormatter.copyText(value)
            return .value(display: CalcFormatter.grouped(text) + suffix, copyText: text + suffix)
        }

        /// CSS lengths copy unspaced ("24px") so the answer pastes straight into a stylesheet.
        static func measurement(_ value: Double, unit: UnitDef) -> Self {
            let text = CalcFormatter.copyText(value)
            let copySeparator = unit.category == .pixels ? "" : " "
            return .value(
                display: "\(CalcFormatter.grouped(text)) \(unit.symbol)",
                copyText: text + copySeparator + unit.symbol)
        }

        static func money(_ amount: Double, code: String) -> Self {
            let text = CalcFormatter.currency(amount)
            return .value(display: "\(CalcFormatter.grouped(text)) \(code)", copyText: "\(text) \(code)")
        }

        static func quantity(_ value: CalcValue) -> Self {
            switch value.kind {
            case .scalar: .number(value.effective)
            case .unit(let unit): .measurement(value.amount, unit: unit)
            case .currency(let currency): .money(value.amount, code: currency.code)
            }
        }
    }

    /// Normalized echo of what was evaluated, shown on the card's left side ("3×3", "10 km").
    public let expression: String
    /// Optional word-name pills beneath each side; nil for plain arithmetic.
    public let sourceBadge: String?
    public let targetBadge: String?
    public let payload: Payload
    /// False when the copy text, typed back as a query, is not this answer: dates, times, booleans.
    public let canChain: Bool
    public internal(set) var rateFeeds: Set<CurrencyFeed>
    /// Date and time answers, including nested spans, depend on the caller's clock or calendar.
    public internal(set) var usesCalendar: Bool

    init(
        expression: String, sourceBadge: String? = nil, targetBadge: String? = nil, payload: Payload,
        canChain: Bool = true, rateFeeds: Set<CurrencyFeed> = [], usesCalendar: Bool = false
    ) {
        self.expression = expression
        self.sourceBadge = sourceBadge
        self.targetBadge = targetBadge
        self.payload = payload
        self.canChain = canChain
        self.rateFeeds = rateFeeds
        self.usesCalendar = usesCalendar
    }

    /// A phrase's card: the query echoed with its spacing collapsed, badged by what it answers.
    static func phrase(
        _ query: String, _ payload: Payload, target: String, canChain: Bool = true
    ) -> CalcResult {
        CalcResult(
            expression: query.split(whereSeparator: \.isBlank).joined(separator: " "),
            sourceBadge: String(localized: "Expression", bundle: .module), targetBadge: target,
            payload: payload,
            canChain: canChain)
    }

    /// True only for a copyable value; an error card has no primary action and no actions menu.
    public var isActionable: Bool {
        if case .value = payload { return true }
        return false
    }
}
