import SwiftUI

extension DialogTone {
    /// Tints the subject glyph only; buttons take their color from `DialogAction.Role`.
    var tint: Color {
        switch self {
        case .neutral: return .secondary
        case .success: return Theme.Colors.success
        case .danger: return Theme.Colors.destructive
        }
    }

    var tileFill: Color {
        switch self {
        case .neutral: return tint.opacity(0.12)
        case .success, .danger: return tint.opacity(0.18)
        }
    }
}

/// Tinycast's Liquid Glass dialog, compact unless a native control needs more room.
struct DialogView: View {
    @Environment(\.metrics) private var metrics
    let request: DialogRequest
    let width: CGFloat
    let onChoose: (Int) -> Void
    @FocusState private var focusedAction: Int?
    @State private var tookFirstFocus = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: metrics.radius.panel, style: .continuous)
        VStack(alignment: .leading, spacing: metrics.spacing.xxl) {
            VStack(alignment: .leading, spacing: metrics.spacing.xxl) {
                if let symbol = request.symbol {
                    DialogSymbol(name: symbol, tone: request.tone)
                }

                VStack(alignment: .leading, spacing: metrics.spacing.sm) {
                    Text(request.title)
                        .font(metrics.typography.panelTitle)
                    if let message = request.message {
                        Text(message)
                            .font(metrics.typography.rowTitle)
                            .foregroundStyle(Theme.Colors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if !request.files.isEmpty {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(request.files, id: \.name) { file in
                                Label(file.name, systemImage: file.isFolder ? "folder" : "doc")
                                    .font(metrics.typography.rowTitle)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .help(file.name)
                                    .frame(height: metrics.size.dialogButtonHeight)
                            }
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(height: CGFloat(min(5, request.files.count)) * metrics.size.dialogButtonHeight)
                }

                switch request.accessory {
                case .volume(let volume): VolumeSlider(state: volume)
                case .applications(let choice):
                    DialogOptionList(
                        options: choice.names, choice: choice.selection, defaultIndex: choice.defaultIndex,
                        isFocused: true, onPick: { choice.selection = $0 },
                        onSubmit: { onChoose(request.defaultIndex) })
                case .snippetArguments(let arguments):
                    SnippetArgumentFields(
                        state: arguments, onSubmit: { onChoose(request.defaultIndex) })
                case .clipboardText(let state): ClipboardEditField(state: state)
                case nil: EmptyView()
                }
            }
            .padding(.horizontal, metrics.spacing.xs)
            .padding(.top, metrics.spacing.xs)
            .frame(maxWidth: .infinity, alignment: .leading)

            actions
                .onChange(of: focusedAction, initial: true) { _, action in
                    redirectFirstFocus(action)
                }
        }
        .padding(metrics.spacing.dialogInset)
        .frame(width: width, alignment: .leading)
        .background(Theme.Colors.panelScrim, in: shape)
        .background { Color.clear.glassEffect(.regular, in: shape) }
    }

    @ViewBuilder private var actions: some View {
        if request.actions.count == 2 {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: metrics.spacing.md) { actionButtons(singleLine: true) }
                VStack(spacing: metrics.spacing.md) { actionButtons(singleLine: false) }
            }
        } else if request.actions.count > 2 {
            VStack(spacing: metrics.spacing.md) { actionButtons }
        } else {
            HStack(spacing: metrics.spacing.md) { actionButtons }
        }
    }

    /// AppKit gives first focus to the leading key view, but the ring must sit on ↵'s button.
    private func redirectFirstFocus(_ action: Int?) {
        guard request.accessory == nil, action != nil, !tookFirstFocus else { return }
        tookFirstFocus = true
        focusedAction = request.defaultIndex
    }

    private var actionButtons: some View {
        actionButtons(singleLine: false)
    }

    private func actionButtons(singleLine: Bool) -> some View {
        ForEach(visualOrder, id: \.self) { index in
            DialogButton(
                action: request.actions[index],
                isDefault: index == request.defaultIndex,
                shortcut: shortcut(for: index),
                singleLine: singleLine,
                onActivate: { onChoose(index) }
            )
            .focused($focusedAction, equals: index)
        }
    }

    /// Cancel leads a horizontal pair; a vertical choice keeps the caller's semantic order.
    private var visualOrder: [Int] {
        guard request.actions.count < 3 else { return Array(request.actions.indices) }
        return request.actions.indices.sorted { rank(of: $0) < rank(of: $1) }
    }

    private func rank(of index: Int) -> Int {
        request.actions[index].role == .cancel ? 0 : 1
    }

    /// Only the keys the panel handles are advertised, so a tooltip can't drift.
    private func shortcut(for index: Int) -> String {
        if index == request.defaultIndex {
            return request.accessory?.acceptsLineBreaks == true ? "⌘↵" : "↵"
        }
        return index == request.cancelIndex ? "esc" : ""
    }
}

private struct DialogSymbol: View {
    @Environment(\.metrics) private var metrics
    let name: String
    let tone: DialogTone

    var body: some View {
        SymbolImage(name: name, size: metrics.size.dialogSymbol, monochrome: true)
            .foregroundStyle(symbolTint)
            .frame(
                width: metrics.size.dialogSymbolContainer,
                height: metrics.size.dialogSymbolContainer
            )
            .background(
                RoundedRectangle(cornerRadius: metrics.radius.dialogSymbol, style: .continuous)
                    .fill(tone.tileFill))
    }

    /// Neutral glyphs need the same legibility as a key-cap symbol; semantic colours stay intact.
    private var symbolTint: Color {
        tone == .neutral ? Theme.Colors.textSecondary : tone.tint
    }
}

private struct DialogButton: View {
    let action: DialogAction
    let isDefault: Bool
    let shortcut: String
    var singleLine = false
    let onActivate: () -> Void

    var body: some View {
        Button(action: onActivate) {
            Text(action.title)
                .fixedSize(horizontal: singleLine, vertical: false)
                .multilineTextAlignment(.center)
        }
        .buttonStyle(.modalAction(role))
        .help(shortcut)
    }

    private var role: ModalActionButtonStyle.Role {
        if isDefault, action.role == .standard { return .primary }
        return switch action.role {
        case .standard: .standard
        case .destructive: .destructive
        case .cancel: .cancel
        }
    }
}

struct DialogOptionList: View {
    @Environment(\.metrics) private var metrics
    let options: [String]
    let choice: Int
    var defaultIndex: Int?
    let isFocused: Bool
    let onPick: (Int) -> Void
    let onSubmit: () -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: metrics.spacing.xxs) {
                    ForEach(options.indices, id: \.self) { option in
                        DialogOptionRow(
                            title: options[option], isChosen: option == choice,
                            isDefault: option == defaultIndex, isFocused: isFocused,
                            onPick: { onPick(option) },
                            onSubmit: onSubmit
                        )
                        .id(option)
                    }
                }
            }
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: height)
            .onChange(of: choice) { proxy.scrollTo(choice) }
        }
    }

    private var height: CGFloat {
        let rows = min(CGFloat(options.count), Theme.Size.menuVisibleRows)
        let pitch = metrics.size.dialogButtonHeight + metrics.spacing.xxs
        return (rows * pitch - metrics.spacing.xxs).rounded()
    }
}

private struct DialogOptionRow: View {
    @Environment(\.metrics) private var metrics
    let title: String
    let isChosen: Bool
    let isDefault: Bool
    let isFocused: Bool
    let onPick: () -> Void
    let onSubmit: () -> Void
    @State private var hovered = false

    private var fill: Color {
        if isChosen, isFocused { return Theme.Colors.selection }
        if hovered { return Theme.Colors.rowHover }
        return .clear
    }

    var body: some View {
        Button(action: onPick) {
            HStack(spacing: metrics.spacing.md) {
                Text(title)
                    .font(metrics.typography.rowTitle)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: metrics.spacing.sm)
                if isDefault {
                    Text("Default")
                        .font(metrics.typography.rowTrailing)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .fixedSize()
                }
                if isChosen {
                    SymbolImage(name: "checkmark", size: metrics.scaled(Theme.Typography.menuSymbolSize))
                        .fontWeight(.semibold)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
            }
            .padding(.horizontal, metrics.spacing.lg)
            .frame(height: metrics.size.dialogButtonHeight)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: metrics.radius.row, style: .continuous).fill(fill))
        }
        .buttonStyle(.plain)
        // Alongside the button, so the first click still picks without waiting out a double.
        .simultaneousGesture(TapGesture(count: 2).onEnded(onSubmit))
        .onHover { hovered = $0 }
        .accessibilityLabel(title)
        .accessibilityValue(isDefault ? String(localized: "Default") : "")
        .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
    }
}
