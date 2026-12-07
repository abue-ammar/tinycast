import SwiftUI

struct ExtensionFormView: View {
    let form: ExtensionFormSession
    let canChoose: (ExtensionUI.Form.Picker) -> Bool
    let choose: (ExtensionUI.Form.Picker, String) -> Void
    let openMenuCorner: MenuPanelCorner?
    let openInputMenu: (PopoverMenuContent, MenuPanelCorner, Int) -> Void

    @Environment(PaletteState.self) private var palette
    @Environment(\.metrics) private var metrics
    @State private var focusedField: String?
    @FocusState private var focusedControl: String?

    private struct FocusRequest: Hashable {
        let field: String?
        let request: UUID?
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
            .task(
                id: FocusRequest(
                    field: form.focusedField, request: form.focusRequestID, token: palette.focusToken)
            ) {
                palette.noteEditingField(true)
                let field = form.focusedField
                let usesAppKit = usesAppKitEditor(field)
                if usesAppKit { focusedControl = nil }
                await Task.yield()
                guard !Task.isCancelled else { return }
                if let field { proxy.scrollTo(field) }
                focusedField = field
                if !usesAppKit { focusedControl = field }
            }
            .onChange(of: focusedField) { _, field in
                guard let field else { return }
                if form.focusedField != field { form.focusedField = field }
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
        switch field.kind {
        case .separator:
            if !field.title.isEmpty {
                Text(field.title)
                    .font(metrics.typography.sectionHeader)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
            }
            Rectangle()
                .fill(Theme.Colors.separator)
                .frame(height: Theme.Size.hairline)
                .accessibilityHidden(true)
        case .checkbox:
            FormRow { validatedField(field) }
        default:
            FormRow(verbatim: field.title, alignment: rowAlignment(for: field)) {
                validatedField(field)
            }
        }
    }

    private func rowAlignment(for field: ExtensionUI.Form.Field) -> VerticalAlignment {
        if case .textArea = field.kind { return .top }
        if field.description?.isEmpty == false { return .top }
        return form.validation?.fieldErrors[field.id] == nil ? .center : .top
    }

    private func validatedField(_ field: ExtensionUI.Form.Field) -> some View {
        let error = form.validation?.fieldErrors[field.id]
        let description =
            if case .picker(let kind) = field.kind, !canChoose(kind) {
                String(localized: "This extension needs file access.")
            } else {
                field.description
            }
        return VStack(alignment: .leading, spacing: metrics.spacing.xs) {
            control(field).accessibilityHint(Text(error ?? description ?? ""))
            if let error { errorText(error) }
            if let description, !description.isEmpty {
                Text(description)
                    .font(metrics.typography.rowTrailing)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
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
        case .secureText(let placeholder):
            SecureField(text: text(field.id), prompt: placeholder.map { Text(verbatim: $0) }) {
                Text(field.title)
            }
            .textFieldStyle(.plain)
            .padding(.horizontal, metrics.spacing.xl)
            .frame(height: metrics.size.dialogButtonHeight)
            .focused($focusedControl, equals: field.id)
            .formFieldChrome(focused: focusedField == field.id)
            .accessibilityLabel(field.title)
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
            choices(field, options: options, multiple: false)
        case .multiSelect(let options, _):
            choices(field, options: options, multiple: true)
        case .picker(let kind):
            picker(field, kind: kind)
        case .date:
            datePicker(field, input: .date, components: .date)
        case .time:
            datePicker(field, input: .time, components: .hourAndMinute)
        case .separator: EmptyView()
        }
    }

    private func choices(
        _ field: ExtensionUI.Form.Field, options: [ExtensionUI.Form.Option], multiple: Bool
    ) -> some View {
        ExtensionFormChoices(
            field: field, options: options, multiple: multiple, form: form,
            focusedControl: $focusedControl, openMenuCorner: openMenuCorner, openInputMenu: openInputMenu
        )
        .formFieldChrome(focused: focusedField == field.id)
    }

    private func picker(_ field: ExtensionUI.Form.Field, kind: ExtensionUI.Form.Picker) -> some View {
        let title = form.pickerTitles[field.id]
        let open = { choose(kind, field.id) }
        let clear = { form.setPickedValue("", title: nil, for: field.id) }
        return HStack(spacing: metrics.spacing.sm) {
            Button(action: open) {
                HStack {
                    Text(title ?? String(localized: "Choose…"))
                        .foregroundStyle(title == nil ? Theme.Colors.textTertiary : Theme.Colors.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 0)
                    Image(systemName: "ellipsis")
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .accessibilityHidden(true)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .focusable()
            .focused($focusedControl, equals: field.id)
            .onKeyPress(.return) {
                open()
                return .handled
            }
            .onKeyPress(.delete) {
                guard title != nil else { return .ignored }
                clear()
                return .handled
            }
            .accessibilityLabel(field.title)
            .accessibilityValue(title ?? "")
            if let title {
                Button(action: clear) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(title)")
            }
        }
        .padding(.horizontal, metrics.spacing.xl)
        .frame(height: metrics.size.dialogButtonHeight)
        .formFieldChrome(focused: focusedField == field.id)
        .disabled(!canChoose(kind))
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

    private func usesAppKitEditor(_ id: String?) -> Bool {
        switch form.fields.first(where: { $0.id == id })?.kind {
        case .text, .textArea: true
        default: false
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

private struct ExtensionFormChoices: View {
    @Environment(\.metrics) private var metrics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let field: ExtensionUI.Form.Field
    let options: [ExtensionUI.Form.Option]
    let multiple: Bool
    let form: ExtensionFormSession
    let focusedControl: FocusState<String?>.Binding
    let openMenuCorner: MenuPanelCorner?
    let openInputMenu: (PopoverMenuContent, MenuPanelCorner, Int) -> Void

    @State private var frame: CGRect = .zero

    private var isOpen: Bool { openMenuCorner == .belowControl(frame) }
    private var selection: [String] { multiple ? form.choices(in: field.id) : [form.text(of: field.id)] }

    private var summary: String? {
        let selected = Set(selection)
        let titles = options.filter { selected.contains($0.value) }.map(\.title)
        return titles.isEmpty ? nil : ListFormatter.localizedString(byJoining: titles)
    }

    var body: some View {
        let summary = summary
        HStack {
            Text(summary ?? String(localized: "Choose…"))
                .foregroundStyle(summary == nil ? Theme.Colors.textTertiary : Theme.Colors.textPrimary)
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
        .onChange(of: options) {
            if isOpen { showMenu() }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(field.title)
        .accessibilityValue(summary ?? "")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open() }
    }

    private func open() {
        guard !options.isEmpty else { return }
        focusedControl.wrappedValue = field.id
        showMenu()
    }

    private func showMenu() {
        let selected = Set(selection)
        let items = options.map { option in
            PopoverMenuItem(title: option.title, icon: .blank, isCurrent: selected.contains(option.value)) {
                if multiple {
                    var values = Set(selection)
                    if values.remove(option.value) == nil { values.insert(option.value) }
                    form.set(.texts(Array(values)), for: field.id)
                    showMenu()
                } else {
                    form.set(.text(option.value), for: field.id)
                }
            }
        }
        let index = options.firstIndex { selected.contains($0.value) } ?? 0
        openInputMenu(
            PopoverMenuContent(items: items, keepsOpen: multiple), .belowControl(frame), index)
    }
}
