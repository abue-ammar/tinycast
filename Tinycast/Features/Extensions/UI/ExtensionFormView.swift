import SwiftUI

struct ExtensionFormView: View {
    let form: ExtensionFormSession
    let openMenuCorner: MenuPanelCorner?
    let openInputMenu: (PopoverMenuContent, MenuPanelCorner, Int) -> Void

    @Environment(PaletteState.self) private var palette
    @Environment(\.metrics) private var metrics
    @State private var focusedField: String?
    @FocusState private var focusedControl: String?

    private struct FocusRequest: Hashable {
        let field: String?
        let token: UUID
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: metrics.spacing.xxl) {
                    ForEach(form.fields) { row($0).id($0.id) }
                }
                .font(metrics.typography.rowTitle)
                .foregroundStyle(Theme.Colors.textPrimary)
                .padding(.horizontal, metrics.spacing.xxxl * 2)
                .padding(.vertical, metrics.spacing.md)
            }
            .scrollClipDisabled()
            .edgeDissolve()
            .focusEffectDisabled()
            .safeAreaInset(edge: .top, alignment: .leading, spacing: 0) {
                if let message = form.validation?.message {
                    errorText(message)
                        .padding(.horizontal, metrics.spacing.xxxl * 2)
                        .padding(.vertical, metrics.spacing.md)
                }
            }
            .overlay(alignment: .topTrailing) {
                if form.isSubmitting {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel("Submitting…")
                        .padding(metrics.spacing.md)
                }
            }
            .task(id: FocusRequest(field: form.focusedField, token: palette.focusToken)) {
                palette.noteEditingField(true)
                let field = form.focusedField
                focusedControl = isText(field) ? nil : field
                await Task.yield()
                guard !Task.isCancelled else { return }
                if let field { proxy.scrollTo(field) }
                focusedField = field
            }
            .onChange(of: focusedField) { _, field in
                if let field, form.focusedField != field { form.focusedField = field }
                focusedControl = isText(field) ? nil : field
            }
            .onChange(of: focusedControl) { _, field in
                if let field { focusedField = field }
            }
            .onChange(of: form.validation?.id) {
                guard let validation = form.validation,
                    let message = form.fields.lazy.compactMap({ validation.fieldErrors[$0.id] }).first
                        ?? validation.message
                else { return }
                AccessibilityNotification.Announcement(message).post()
            }
            .onDisappear { palette.noteEditingField(false) }
        }
    }

    @ViewBuilder
    private func row(_ field: ExtensionUI.Form.Field) -> some View {
        if case .checkbox = field.kind {
            FormRow { validatedField(field) }
        } else {
            FormRow(verbatim: field.title, alignment: rowAlignment(for: field)) {
                validatedField(field)
            }
        }
    }

    private func rowAlignment(for field: ExtensionUI.Form.Field) -> VerticalAlignment {
        if case .textArea = field.kind { return .top }
        return form.validation?.fieldErrors[field.id] == nil ? .center : .top
    }

    private func validatedField(_ field: ExtensionUI.Form.Field) -> some View {
        let error = form.validation?.fieldErrors[field.id]
        return VStack(alignment: .leading, spacing: metrics.spacing.xs) {
            control(field).accessibilityHint(Text(error ?? ""))
            if let error { errorText(error) }
        }
    }

    private func errorText(_ text: String) -> some View {
        Text(text)
            .font(metrics.typography.sectionHeader)
            .foregroundStyle(Theme.Colors.destructive)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func control(_ field: ExtensionUI.Form.Field) -> some View {
        switch field.kind {
        case .text(_, let placeholder):
            FormTextInput(
                text: text(field.id), focused: focus(field.id), placeholder: placeholder ?? "",
                label: field.title, moveFocus: form.advanceFocus
            )
            .frame(height: metrics.size.dialogButtonHeight)
            .formFieldChrome(focused: focusedField == field.id)
        case .textArea(_, let placeholder):
            textArea(field, placeholder: placeholder)
        case .checkbox:
            Toggle(field.title, isOn: isOn(field.id))
                .toggleStyle(.checkbox)
                .focusable()
                .focused($focusedControl, equals: field.id)
                .onKeyPress(.space) {
                    form.set(.bool(!form.isOn(field.id)), for: field.id)
                    return .handled
                }
        case .dropdown(let options, _):
            ExtensionFormDropdown(
                field: field, options: options, selection: text(field.id),
                focusedControl: $focusedControl, openMenuCorner: openMenuCorner,
                openInputMenu: openInputMenu
            )
            .formFieldChrome(focused: focusedField == field.id)
        case .date:
            datePicker(field, input: .date, components: .date)
        case .time:
            datePicker(field, input: .time, components: .hourAndMinute)
        }
    }

    private func datePicker(
        _ field: ExtensionUI.Form.Field, input: ExtensionFormSession.DateInput,
        components: DatePickerComponents
    ) -> some View {
        let selection = Binding(
            get: { input.date(from: form.text(of: field.id)) ?? Date(timeIntervalSince1970: 0) },
            set: { form.set(.text(input.value(from: $0)), for: field.id) })
        return DatePicker(field.title, selection: selection, displayedComponents: components)
            .labelsHidden()
            .datePickerStyle(.field)
            .focused($focusedControl, equals: field.id)
            .environment(\.calendar, ExtensionFormSession.DateInput.calendar)
            .environment(\.timeZone, .gmt)
    }

    private func textArea(_ field: ExtensionUI.Form.Field, placeholder: String?) -> some View {
        FormTextArea(
            text: text(field.id), selection: .constant(nil), focused: focus(field.id),
            minimumHeight: metrics.size.textAreaUnit * 2, label: field.title,
            moveFocus: form.advanceFocus
        )
        .overlay(alignment: .topLeading) {
            if let placeholder, form.text(of: field.id).isEmpty {
                Text(placeholder)
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .padding(.horizontal, metrics.spacing.xl)
                    .padding(.vertical, metrics.spacing.md)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .formFieldChrome(focused: focusedField == field.id)
    }

    private func isText(_ id: String?) -> Bool {
        switch form.fields.first(where: { $0.id == id })?.kind {
        case .text, .textArea: true
        case .checkbox, .dropdown, .date, .time, nil: false
        }
    }

    private func text(_ id: String) -> Binding<String> {
        Binding(get: { form.text(of: id) }, set: { form.set(.text($0), for: id) })
    }

    private func isOn(_ id: String) -> Binding<Bool> {
        Binding(get: { form.isOn(id) }, set: { form.set(.bool($0), for: id) })
    }

    private func focus(_ id: String) -> Binding<Bool> {
        Binding(
            get: { focusedField == id },
            set: { value in
                if value { focusedField = id } else if focusedField == id { focusedField = nil }
            })
    }
}

private struct ExtensionFormDropdown: View {
    @Environment(\.metrics) private var metrics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let field: ExtensionUI.Form.Field
    let options: [ExtensionUI.Form.Option]
    @Binding var selection: String
    let focusedControl: FocusState<String?>.Binding
    let openMenuCorner: MenuPanelCorner?
    let openInputMenu: (PopoverMenuContent, MenuPanelCorner, Int) -> Void

    @State private var frame: CGRect = .zero

    private var isOpen: Bool { openMenuCorner == .belowControl(frame) }
    private var selectedIndex: Int? { options.firstIndex { $0.value == selection } }

    var body: some View {
        HStack {
            Text(selectedIndex.map { options[$0].title } ?? String(localized: "Choose…"))
                .foregroundStyle(selectedIndex == nil ? Theme.Colors.textTertiary : Theme.Colors.textPrimary)
                .lineLimit(1)
            Spacer()
            Image(systemName: "chevron.down")
                .font(metrics.typography.disclosure)
                .foregroundStyle(Theme.Colors.textSecondary)
                .rotationEffect(.degrees(isOpen ? 180 : 0))
                .animation(reduceMotion ? nil : Theme.MenuMotion.chevronAnimation, value: isOpen)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, metrics.spacing.xl)
        .frame(height: metrics.size.dialogButtonHeight)
        .contentShape(.rect)
        .onTapGesture(perform: open)
        .focusable()
        .focused(focusedControl, equals: field.id)
        .onKeyPress(keys: [.return, .space, .downArrow]) { _ in
            open()
            return .handled
        }
        .onGeometryChange(for: CGRect.self) {
            $0.frame(in: .global)
        } action: {
            frame = $0
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(field.title)
        .accessibilityValue(selectedIndex.map { options[$0].title } ?? "")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open() }
    }

    private func open() {
        guard !options.isEmpty else { return }
        let items = options.map { option in
            PopoverMenuItem(title: option.title, icon: .blank) { selection = option.value }
        }
        openInputMenu(
            PopoverMenuContent(items: items), .belowControl(frame), selectedIndex ?? 0)
    }
}
