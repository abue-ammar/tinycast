import SwiftUI

@MainActor
enum ExtensionArgumentsAccessory {
    static func make(
        command: ExtensionManifest.Command, entryID: String, vm: PaletteState, metrics: InterfaceMetrics,
        focus: FocusState<String?>.Binding, onOpenOptions: @escaping (String) -> Void,
        onSubmit: @escaping () -> Void
    ) -> PaletteHeaderAccessory? {
        guard let declared = command.arguments, !declared.isEmpty else { return nil }
        let arguments = declared.map {
            InlineArgument(
                id: $0.name, title: $0.title, options: $0.options ?? [],
                isOptional: !$0.isRequired || $0.defaultValue != nil, isSecure: $0.kind == .secure,
                prompt: $0.defaultValue, help: $0.help)
        }
        let value = { (id: String) -> Binding<String> in
            guard let argument = declared.first(where: { $0.name == id }) else { return .constant("") }
            return binding(for: argument, entryID: entryID, vm: vm)
        }
        let missing = { command.missingArgument(in: vm.extensionDraft(for: entryID)?.values ?? [:])?.name }
        return PaletteHeaderAccessory(
            width: InlineArgumentFields.totalWidth(for: arguments, hasIcon: false, metrics: metrics),
            fieldNames: arguments.map(\.id),
            firstIncompleteField: missing(),
            optionsMenu: { id in
                guard let argument = arguments.first(where: { $0.id == id }),
                    let declaration = declared.first(where: { $0.name == id })
                else { return nil }
                return argument.optionsMenu(
                    value: value(id), allowsClear: !declaration.isRequired && declaration.defaultValue == nil)
            },
            view: AnyView(
                InlineArgumentFields(
                    arguments: arguments, symbol: nil, tint: SettingsTab.extensions.tint,
                    value: value, focused: focus, openOptions: onOpenOptions,
                    onSubmit: {
                        guard let field = missing() else { return onSubmit() }
                        focus.wrappedValue = field
                    }
                )
                .id(entryID))
        )
    }

    private static func binding(
        for argument: ExtensionManifest.Command.Argument, entryID: String, vm: PaletteState
    ) -> Binding<String> {
        let generation = vm.queryGeneration
        return Binding(
            get: {
                let values = vm.extensionDraft(for: entryID)?.values ?? [:]
                if argument.kind == .choice { return argument.value(in: values) ?? "" }
                return values[argument.name] ?? ""
            },
            set: { value in
                guard vm.isVisible, vm.mode == .launcher, vm.queryGeneration == generation else { return }
                var draft = vm.extensionDraft(for: entryID) ?? .init(entryID: entryID, launchContext: nil)
                draft.values[argument.name] = value
                vm.extensionArgumentDraft = draft
            })
    }
}
