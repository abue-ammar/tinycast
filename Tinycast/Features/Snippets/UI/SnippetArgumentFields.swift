import SwiftUI

struct SnippetArgumentFields: View {
    @Environment(\.metrics) private var metrics
    @Bindable var state: SnippetArgumentsState
    let onSubmit: () -> Void
    @FocusState private var focus: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.spacing.xl) {
            ForEach(state.arguments.indices, id: \.self) { index in
                field(at: index)
            }
        }
        .onChange(of: state.focusedIndex) { _, index in focus = index }
        .onChange(of: focus) { _, index in
            if let index { state.focusedIndex = index }
        }
    }

    private func field(at index: Int) -> some View {
        let argument = state.arguments[index]
        return VStack(alignment: .leading, spacing: metrics.spacing.sm) {
            if state.showsNames {
                Text(argument.name)
                    .font(metrics.typography.rowTrailing)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            if argument.options.isEmpty {
                TextField("", text: $state.texts[index], prompt: Text(argument.name))
                    .dialogTextField()
                    .focused($focus, equals: index)
            } else {
                DialogOptionList(
                    options: argument.options, choice: state.choices[index], isFocused: focus == index,
                    onPick: { choice in
                        state.choices[index] = choice
                        focus = index
                    }, onSubmit: onSubmit
                )
                .focusable()
                // The chosen row's fill marks focus, so AppKit's blue ring would be a second one.
                .focusEffectDisabled()
                .onKeyPress(.upArrow, phases: [.down, .repeat]) { _ in
                    state.moveChoice(at: index, by: -1)
                    return .handled
                }
                .onKeyPress(.downArrow, phases: [.down, .repeat]) { _ in
                    state.moveChoice(at: index, by: 1)
                    return .handled
                }
                .focused($focus, equals: index)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Snippet argument \(argument.name)")
    }
}
