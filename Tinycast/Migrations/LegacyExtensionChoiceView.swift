import AppKit
import SwiftUI

/// A wide dialog: the installs and what each choice does sit above the actions.
struct LegacyExtensionChoiceView: View {
    struct Row {
        let title: String
        let image: NSImage?
    }

    struct Note {
        let symbol: String
        let text: String
    }

    @Environment(\.metrics) private var metrics
    let request: DialogRequest
    var rows: [Row] = []
    var notes: [Note] = []
    let onChoose: (Int) -> Void
    @FocusState private var focusedAction: Int?
    @State private var tookFirstFocus = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: metrics.radius.panel, style: .continuous)
        VStack(alignment: .leading, spacing: metrics.spacing.xxl) {
            VStack(alignment: .leading, spacing: metrics.spacing.xl) {
                header
                if !rows.isEmpty { InstallList(rows: rows) }
                if !notes.isEmpty { noteList }
            }
            .padding(.horizontal, metrics.spacing.xs)
            .padding(.top, metrics.spacing.xs)
            actions
                .onChange(of: focusedAction, initial: true) { _, action in
                    redirectFirstFocus(action)
                }
        }
        .padding(metrics.spacing.dialogInset)
        .frame(width: metrics.size.dialogWidth, alignment: .leading)
        .background(Theme.Colors.panelScrim, in: shape)
        .background { Color.clear.glassEffect(.regular, in: shape) }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: metrics.spacing.lg) {
            if let symbol = request.symbol {
                DialogSymbol(name: symbol, tone: request.tone)
            }
            VStack(alignment: .leading, spacing: metrics.spacing.xxs) {
                Text(request.title)
                    .font(metrics.typography.panelTitle)
                if let message = request.message {
                    Text(message)
                        .font(metrics.typography.rowTitle)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var noteList: some View {
        VStack(alignment: .leading, spacing: metrics.spacing.md) {
            ForEach(notes.indices, id: \.self) { index in
                HStack(alignment: .firstTextBaseline, spacing: metrics.spacing.md) {
                    SymbolImage(
                        name: notes[index].symbol, size: metrics.scaled(Theme.Typography.menuSymbolSize),
                        monochrome: true
                    )
                    .frame(width: metrics.size.menuIcon)
                    Text(notes[index].text)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .font(metrics.typography.rowTrailing)
        .foregroundStyle(Theme.Colors.textSecondary)
        .padding(.horizontal, metrics.spacing.lg)
    }

    /// Cancel leads and ↵'s action ends the row, as in macOS alerts; they stack when too wide.
    private var actions: some View {
        let others = request.actions.indices.filter {
            $0 != request.cancelIndex && $0 != request.defaultIndex
        }
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: metrics.spacing.md) {
                button(request.cancelIndex, fillsWidth: false)
                Spacer(minLength: metrics.spacing.md)
                ForEach(others + [request.defaultIndex], id: \.self) { button($0, fillsWidth: false) }
            }
            VStack(spacing: metrics.spacing.md) {
                ForEach([request.defaultIndex] + others + [request.cancelIndex], id: \.self) {
                    button($0, fillsWidth: true)
                }
            }
        }
    }

    private func button(_ index: Int, fillsWidth: Bool) -> some View {
        let action = request.actions[index]
        let role: ModalActionButtonStyle.Role =
            switch action.role {
            case .standard: index == request.defaultIndex ? .primary : .standard
            case .destructive: .destructive
            case .cancel: .cancel
            }
        return Button(action.title) { onChoose(index) }
            .buttonStyle(.modalAction(role, fillsWidth: fillsWidth))
            .fixedSize(horizontal: !fillsWidth, vertical: false)
            .help(shortcut(for: index))
            .focused($focusedAction, equals: index)
    }

    /// AppKit gives first focus to the leading Quit, but the ring must sit on ↵'s button.
    private func redirectFirstFocus(_ action: Int?) {
        guard action != nil, !tookFirstFocus else { return }
        tookFirstFocus = true
        focusedAction = request.defaultIndex
    }

    /// Only the keys the panel handles are advertised, so a help tag can't drift.
    private func shortcut(for index: Int) -> String {
        if index == request.defaultIndex { return "↵" }
        return index == request.cancelIndex ? "esc" : ""
    }
}

private struct InstallList: View {
    @Environment(\.metrics) private var metrics
    let rows: [LegacyExtensionChoiceView.Row]

    var body: some View {
        let rowHeight = metrics.size.dialogButtonHeight
        ScrollView {
            VStack(spacing: 0) {
                ForEach(rows.indices, id: \.self) { index in
                    HStack(spacing: metrics.spacing.md) {
                        icon(rows[index].image)
                            .frame(width: metrics.size.menuIcon, height: metrics.size.menuIcon)
                        Text(rows[index].title)
                            .font(metrics.typography.rowTitle)
                            .foregroundStyle(Theme.Colors.textPrimary)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, metrics.spacing.lg)
                    .frame(height: rowHeight)
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.vertical, metrics.spacing.xs)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(
            height: min(CGFloat(rows.count), Theme.Size.menuVisibleRows) * rowHeight + metrics.spacing.xs * 2
        )
        .background(
            Theme.Colors.cardFill,
            in: RoundedRectangle(cornerRadius: metrics.radius.card, style: .continuous))
    }

    @ViewBuilder
    private func icon(_ image: NSImage?) -> some View {
        if let image {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
        } else {
            SymbolImage(
                name: "puzzlepiece.extension", size: metrics.scaled(Theme.Typography.menuSymbolSize),
                monochrome: true
            )
            .foregroundStyle(Theme.Colors.textSecondary)
        }
    }
}
