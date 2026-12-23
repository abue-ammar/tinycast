import CalculatorEngine
import SwiftUI

extension AppCore {
    /// Reads both observables, so a changed setting or region re-renders every calculator surface.
    var calcNumberFormat: CalcNumberFormat { regionNumberFormat.format(for: settings.calcNumberStyle) }
}

@MainActor
enum CalcMemo {
    private struct Key: Equatable {
        let query: String
        let fiatDate: Date?
        let cryptoDate: Date?
        let region: String?
        let format: CalcNumberFormat
    }

    private static var memo = Memo<Key, CalcResult?>()

    static func evaluate(
        _ query: String, rates: CurrencyRates, format: CalcNumberFormat,
        now: @autoclosure () -> Date = Date(), calendar: @autoclosure () -> Calendar = .current
    ) -> CalcResult? {
        let key = Key(
            query: query, fiatDate: rates.fiat?.fetchedAt, cryptoDate: rates.crypto?.fetchedAt,
            region: RegionCurrency.code, format: format)
        let result = memo.value(for: key) {
            CalcEngine.evaluate(
                query, now: now(), calendar: calendar(), rates: rates, region: key.region, format: format)
        }
        if result?.usesCalendar == true { memo = Memo() }
        return result
    }
}

struct CalculatorCard: View {
    @Environment(\.metrics) private var metrics
    @Environment(AppCore.self) private var core
    @Environment(CurrencyRateStore.self) private var currencyRates
    let result: CalcResult
    let selected: Bool

    var body: some View {
        let result = core.calcNumberFormat.localized(result)
        let status = result.rateFeeds.isEmpty ? nil : currencyRates.status(for: result.rateFeeds)
        return Group {
            switch result.payload {
            case .value(let display, _):
                HStack(spacing: 0) {
                    LeadCardColumn(
                        text: CalcSyntax.highlighted(result.expression),
                        badge: result.sourceBadge)
                    Image(systemName: "arrow.right")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.tertiary)
                    LeadCardColumn(
                        text: CalcSyntax.highlighted(display), badge: result.targetBadge,
                        weight: .semibold)
                }
                .fixedSize(horizontal: false, vertical: true)
            case .error(let message):
                CalculatorMessage(message: message, result: result, status: status)
            }
        }
        .padding(.horizontal, metrics.spacing.xl)
        .padding(.vertical, metrics.spacing.xxxl)
        .overlay(alignment: .bottomTrailing) {
            if let status, !status.isPending {
                RatesFreshness(feeds: result.rateFeeds, status: status)
            }
        }
        .leadCard(selected: selected)
    }
}

private struct CalculatorMessage: View {
    @Environment(\.metrics) private var metrics
    @Environment(AppCore.self) private var core
    @Environment(PaletteState.self) private var palette
    let message: String
    let result: CalcResult
    let status: CurrencyRateStore.Status?

    var body: some View {
        let request = status?.isPending == true && palette.isVisible && !palette.isComposing ? result : nil
        HStack(spacing: metrics.spacing.md) {
            switch status {
            case .checkingCache:
                EmptyView()
            case .loading:
                ProgressView().controlSize(.small)
                Text("Fetching exchange rates…")
            default:
                Image(systemName: "exclamationmark.triangle")
                    .symbolRenderingMode(.hierarchical)
                Text(message)
            }
        }
        .lineLimit(1)
        .font(.body)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity)
        .task(id: request) {
            guard let request else { return }
            await core.calculatorCoordinator.loadRatesIfNeeded(request.rateFeeds)
        }
    }
}

private struct RatesFreshness: View {
    @Environment(\.metrics) private var metrics
    @Environment(AppCore.self) private var core
    @Environment(CurrencyRateStore.self) private var currencyRates
    @State private var hovered = false
    let feeds: Set<CurrencyFeed>
    let status: CurrencyRateStore.Status

    var body: some View {
        HStack(spacing: metrics.spacing.xs) {
            switch status {
            case .updated(let date):
                Text("Updated \(date, formatter: Self.formatter)")
            case .saved(let date):
                Text("Using rates from \(date, formatter: Self.formatter)")
                    .foregroundStyle(.secondary)
            case .unavailable, .checkingCache, .loading:
                EmptyView()
            }
            Button("Refresh Exchange Rates", systemImage: "arrow.clockwise") {
                core.calculatorCoordinator.refreshRates(feeds)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.plain)
            .symbolEffect(.rotate, options: .repeat(.continuous), isActive: currencyRates.isRefreshing(feeds))
            .foregroundStyle(hovered ? .secondary : .tertiary)
            .onHover { hovered = $0 }
            .help("Refresh Exchange Rates")
        }
        .font(metrics.typography.compactKeyCap)
        .foregroundStyle(.tertiary)
        .padding(.trailing, metrics.spacing.lg)
        .padding(.bottom, metrics.spacing.md)
    }

    @MainActor private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        formatter.formattingContext = .middleOfSentence
        return formatter
    }()
}

/// Dims the words that join an expression, so the values they join read first.
private enum CalcSyntax {
    static func highlighted(_ text: String) -> AttributedString {
        var attributed = AttributedString()
        let words = text.split(separator: " ", omittingEmptySubsequences: false)
        // Rebuilt word by word, so a connector is only ever matched whole — `min` is not `in`.
        for (index, word) in words.enumerated() {
            if index > 0 { attributed.append(AttributedString(" ")) }
            var piece = AttributedString(String(word))
            if isConnector(word, at: index, of: words) {
                piece.foregroundColor = Theme.Colors.textTertiary
            } else {
                for bracket in piece.characters.indices where "()".contains(piece.characters[bracket]) {
                    piece[bracket..<piece.characters.index(after: bracket)].foregroundColor =
                        Theme.Colors.textTertiary
                }
            }
            attributed.append(piece)
        }
        return attributed
    }

    /// `in` joins two units and follows one; in `10 in in cm` only the second joins.
    private static func isConnector(
        _ word: Substring, at index: Int, of words: [Substring]
    ) -> Bool {
        let lowered = word.lowercased()
        if connectors.contains(lowered) { return true }
        guard lowered == "in", index > 0, index + 1 < words.count else { return false }
        return words[index + 1].lowercased() != "in"
    }

    /// Words only, never a unit: `min` and `in` are also units, so they are matched by position.
    private static let connectors: Set<String> = [
        "to", "of", "off", "on", "as", "from", "ago", "at", "tip", "ratio", "average", "avg",
        "mean", "sum", "total", "round", "nearest", "and", "is", "what", "the", "next", "last",
        "+", "-", "×", "÷", "^", "→", "->", "mod"
    ]
}

/// Actions menu for the card; only answers copy, so an error card is never passed one.
@MainActor
enum CalcActionsMenu {
    static func content(result: CalcResult, core: AppCore) -> PopoverMenuContent {
        var items = [
            PopoverMenuItem(
                title: String(localized: "Copy Answer"), systemImage: "doc.on.doc", shortcut: "↵"
            ) {
                core.calculatorCoordinator.copyCalculatorResult(result)
            }
        ]
        if result.canChain {
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Put Answer in Search Bar"), systemImage: "text.cursor",
                    shortcut: "⌘↵"
                ) {
                    core.calculatorCoordinator.putAnswerInSearchBar(result)
                })
        }
        items.append(
            PopoverMenuItem(
                title: String(localized: "Copy Calculation"), systemImage: "doc.on.doc.fill",
                shortcut: "⇧⌘↵"
            ) {
                core.calculatorCoordinator.copyCalculationWithExpression(result)
            })
        return PopoverMenuContent(
            header: core.calcNumberFormat.localizedExpression(result.expression), items: items)
    }
}
