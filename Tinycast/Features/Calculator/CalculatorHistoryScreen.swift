import CalculatorEngine
import SwiftUI

struct CalculatorHistoryScreen: PaletteScreen {
    let history: CalculatorHistoryStore
    let core: AppCore
    let vm: PaletteState
    let openActions: () -> Void
    private let calc: CalcResult?

    init(
        history: CalculatorHistoryStore, currencyRates: CurrencyRateStore, core: AppCore,
        vm: PaletteState, openActions: @escaping () -> Void
    ) {
        self.history = history
        self.core = core
        self.vm = vm
        self.openActions = openActions
        // Selection, the card and its actions need the same instant within one screen.
        calc = CalcMemo.evaluate(vm.query, rates: currencyRates.rates, format: core.calcNumberFormat)
    }

    /// The card is a row like any other, so the flat selection indexes `rows` with no offset.
    enum Row: Equatable, Identifiable {
        case calc(CalcResult)
        case entry(CalcHistoryEntry)

        var id: String {
            switch self {
            case .calc: return "calc-card"
            case .entry(let entry): return entry.id.uuidString
            }
        }
    }

    private var format: CalcNumberFormat { core.calcNumberFormat }
    /// History is stored canonical, so a localized query is searched in the same spelling.
    private var entries: [CalcHistoryEntry] { history.search(format.canonical(vm.query) ?? vm.query) }

    var rows: [Row] {
        let entries = entries.map(Row.entry)
        guard let calc else { return entries }
        return [.calc(calc)] + entries
    }

    var primaryActionTitle: String { String(localized: "Copy Answer") }

    private func row(at selection: Int) -> Row? {
        let rows = rows
        return rows.indices.contains(selection) ? rows[selection] : nil
    }

    private func entry(at selection: Int) -> CalcHistoryEntry? {
        guard case .entry(let entry) = row(at: selection) else { return nil }
        return entry
    }

    private func isCardSelected(_ selection: Int) -> Bool {
        if case .calc = row(at: selection) { return true }
        return false
    }

    /// An error card is selectable but can't be copied, so it drives neither the pill nor ⌘K.
    func hasPrimaryAction(at selection: Int) -> Bool {
        guard case .calc(let result) = row(at: selection) else { return true }
        return result.isActionable
    }

    func actions(at selection: Int) -> PopoverMenuContent? {
        switch row(at: selection) {
        case .calc(let result):
            return result.isActionable ? CalcActionsMenu.content(result: result, core: core) : nil
        case .entry(let entry):
            return CalcHistoryActionsMenu.content(entry: entry, core: core, calcHistory: history)
        case nil:
            return nil
        }
    }

    func activate(at selection: Int) {
        switch row(at: selection) {
        case .calc(let result): core.calculatorCoordinator.copyCalculatorResult(result)
        case .entry(let entry): core.calculatorCoordinator.copyHistoryEntry(entry)
        case nil: break
        }
    }

    /// ⌘↵: the inline card's answer becomes the query; a stored entry copies its expression.
    func secondary(at selection: Int) -> Bool {
        if case .calc(let result) = row(at: selection) {
            return core.calculatorCoordinator.putAnswerInSearchBar(result)
        }
        guard let entry = entry(at: selection) else { return false }
        core.calculatorCoordinator.copyHistoryExpression(entry)
        return true
    }

    func perform(_ shortcut: PaletteShortcut, at selection: Int) -> Bool {
        switch shortcut {
        case .commandDelete, .delete:
            delete(at: selection)
            return true
        case .deleteAll:
            deleteAll()
            return true
        case .copyCalculation:
            guard case .calc(let result) = row(at: selection), result.isActionable else { return false }
            core.calculatorCoordinator.copyCalculationWithExpression(result)
            return true
        default: return false
        }
    }

    /// ⌘⌫ / ⌃X — the screen owns the chord, but the inline card can't be deleted.
    private func delete(at selection: Int) {
        guard let entry = entry(at: selection) else { return }
        history.remove(entry)
    }

    /// ⌃⇧X — mirrors the Actions row, confirmation included; the live inline card isn't history.
    private func deleteAll() {
        Task { await core.calculatorCoordinator.deleteAllHistory() }
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        AnyView(content(selection: selection, scroll: scroll))
    }

    @ViewBuilder
    private func content(selection: Int, scroll: ScrollIntent) -> some View {
        let rows = rows
        if rows.isEmpty {
            EmptyResults(
                text: vm.query.trimmingCharacters(in: .whitespaces).isEmpty
                    ? String(localized: "No calculations yet")
                    : String(localized: "No matching calculations"))
        } else {
            CalculatorHistoryList(
                results: entries,
                selectedID: entry(at: selection)?.id,
                scroll: scroll,
                calc: calc,
                calcSelected: isCardSelected(selection),
                onActivateCalc: {
                    vm.selection = 0
                    activate(at: 0)
                },
                onCalcActions: {
                    guard let calc, case .value = calc.payload else { return }
                    vm.selection = 0
                    openActions()
                },
                onSelect: { entry in
                    if let index = rows.firstIndex(of: .entry(entry)) { vm.selection = index }
                },
                onActivate: { activate(at: vm.selection) },
                onActions: { entry in
                    if let index = rows.firstIndex(of: .entry(entry)) { vm.selection = index }
                    openActions()
                }
            )
        }
    }
}

@MainActor
enum CalcHistoryActionsMenu {
    static func content(
        entry: CalcHistoryEntry, core: AppCore, calcHistory: CalculatorHistoryStore
    )
        -> PopoverMenuContent
    {
        PopoverMenuContent(
            header: core.calcNumberFormat.localizedExpression(entry.expression),
            items: [
                PopoverMenuItem(
                    title: String(localized: "Copy Answer"), systemImage: "doc.on.doc", shortcut: "↵"
                ) {
                    core.calculatorCoordinator.copyHistoryEntry(entry)
                },
                PopoverMenuItem(
                    title: String(localized: "Copy Expression"), systemImage: "doc.on.doc.fill",
                    shortcut: "⌘↵"
                ) {
                    core.calculatorCoordinator.copyHistoryExpression(entry)
                },
                PopoverMenuItem(
                    title: String(localized: "Delete Entry"), systemImage: "trash", startsSection: true,
                    shortcut: "⌃X",
                    isDestructive: true
                ) {
                    calcHistory.remove(entry)
                },
                PopoverMenuItem(
                    title: String(localized: "Delete All Entries"), systemImage: "trash", shortcut: "⌃⇧X",
                    isDestructive: true
                ) {
                    Task { await core.calculatorCoordinator.deleteAllHistory() }
                }
            ]
        )
    }
}
