import SwiftUI

@MainActor
enum ExtensionArgumentsAccessory {
    static func make(
        command: ExtensionManifest.Command, entryID: String, vm: PaletteState, metrics: InterfaceMetrics,
        focus: FocusState<String?>.Binding, onSubmit: @escaping () -> Void
    ) -> PaletteHeaderAccessory? {
        guard let declared = command.arguments, !declared.isEmpty else { return nil }
        let arguments = declared.map {
            InlineArgument(id: $0.name, title: $0.title, isOptional: !$0.isRequired)
        }
        let missing = { command.missingArgument(in: vm.extensionDraft(for: entryID)?.values ?? [:])?.name }
        return PaletteHeaderAccessory(
            width: InlineArgumentFields.totalWidth(for: arguments, hasIcon: false, metrics: metrics),
            fieldNames: arguments.map(\.id),
            firstIncompleteField: missing(),
            view: AnyView(
                InlineArgumentFields(
                    arguments: arguments, symbol: nil, tint: SettingsTab.extensions.tint,
                    value: { binding(for: $0, entryID: entryID, vm: vm) }, focused: focus,
                    openOptions: { _ in },
                    onSubmit: {
                        guard let field = missing() else { return onSubmit() }
                        focus.wrappedValue = field
                    }
                )
                .id(entryID))
        )
    }

    private static func binding(for field: String, entryID: String, vm: PaletteState) -> Binding<String> {
        let query = vm.query
        return Binding(
            get: { vm.extensionDraft(for: entryID)?.values[field] ?? "" },
            set: { value in
                guard vm.isVisible, vm.mode == .launcher, vm.query == query else { return }
                var draft = vm.extensionDraft(for: entryID) ?? .init(entryID: entryID, launchContext: nil)
                draft.values[field] = value
                vm.extensionArgumentDraft = draft
            })
    }
}
