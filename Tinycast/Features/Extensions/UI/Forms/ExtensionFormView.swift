import AppKit
import SwiftUI

struct ExtensionFormView: View {
    let form: ExtensionFormSession
    let columns: Int?
    let canChoose: (ExtensionUI.Form.Picker) -> Bool
    let choose: (ExtensionUI.Form.Picker, String) -> Void
    let openMenuCorner: MenuPanelCorner?
    let openInputMenu: (PopoverMenuContent, MenuPanelCorner, Int) -> Void

    @Environment(PaletteState.self) private var palette
    @Environment(\.metrics) private var metrics
    @State private var focusedField: String?
    @FocusState private var focusedControl: String?

    private var horizontalInset: CGFloat { metrics.spacing.xxxl }

    private struct FocusRequest: Hashable {
        let field: String?
        let request: UUID?
        let token: UUID
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                ExtensionFormLayout(
                    columns: columns ?? (form.fields.count == 1 ? 1 : 2),
                    minimumColumnWidth: metrics.scaled(Theme.Size.extensionFormMinimumColumnWidth),
                    idealWidth: metrics.size.panelWidth - horizontalInset * 2,
                    columnSpacing: metrics.spacing.xxl, rowSpacing: metrics.spacing.xl
                ) {
                    ForEach(form.fields) { field in
                        item(field)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .layoutValue(
                                key: ExtensionFormLayout.ColumnSpan.self, value: columnSpan(for: field)
                            )
                            .id(field.id)
                    }
                }
                .font(metrics.typography.rowTitle)
                .foregroundStyle(Theme.Colors.textPrimary)
                .padding(.horizontal, horizontalInset)
                .padding(.top, metrics.spacing.xl)
                .padding(.bottom, metrics.spacing.xxl)
            }
            .scrollClipDisabled()
            .edgeDissolve()
            .focusEffectDisabled()
            .safeAreaInset(edge: .top, alignment: .leading, spacing: 0) {
                if let message = form.validation?.message {
                    errorText(message)
                        .padding(.horizontal, horizontalInset)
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
    private func item(_ field: ExtensionUI.Form.Field) -> some View {
        if case .separator = field.kind {
            HStack(spacing: metrics.spacing.xl) {
                if !field.title.isEmpty {
                    Text(field.title)
                        .font(metrics.typography.sectionHeader)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                }
                Rectangle()
                    .fill(Theme.Colors.separator)
                    .frame(height: Theme.Size.hairline)
                    .accessibilityHidden(true)
            }
            .padding(.top, metrics.spacing.sm)
        } else {
            labeledField(field)
        }
    }

    private func columnSpan(for field: ExtensionUI.Form.Field) -> Int {
        switch field.kind {
        case .separator: .max
        case .textArea: field.columnSpan ?? .max
        default: field.columnSpan ?? 1
        }
    }

    private func labeledField(_ field: ExtensionUI.Form.Field) -> some View {
        let error = form.validation?.fieldErrors[field.id]
        let description =
            if case .picker(let kind) = field.kind, !canChoose(kind) {
                String(localized: "This extension needs file access.")
            } else {
                field.description
            }
        return VStack(alignment: .leading, spacing: metrics.spacing.xs) {
            if !field.title.isEmpty {
                Text(field.title)
                    .font(metrics.typography.sectionHeader)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityHidden(true)
            }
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
            SecureField(text: text(field.id), prompt: Text(verbatim: placeholder ?? "")) {
                Text(field.title)
            }
            .labelsHidden()
            .textFieldStyle(.plain)
            .clipped()
            .padding(.horizontal, metrics.spacing.xl)
            .frame(height: metrics.size.dialogButtonHeight)
            .focused($focusedControl, equals: field.id)
            .formFieldChrome(focused: focusedField == field.id)
            .accessibilityLabel(field.title)
        case .checkbox:
            checkbox(field)
        case .dropdown(let options, _):
            choices(field, options: options, multiple: false)
        case .multiSelect(let options, _):
            choices(field, options: options, multiple: true)
        case .picker(let kind):
            picker(field, kind: kind)
        case .date:
            datePicker(field, input: .date, elements: .yearMonthDay)
        case .time:
            datePicker(field, input: .time, elements: .hourMinute)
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
        let presentation: (prompt: String, symbol: String) =
            switch kind {
            case .file: (String(localized: "Choose File…"), "doc")
            case .folder: (String(localized: "Choose Folder…"), "folder")
            case .application: (String(localized: "Choose App…"), "app")
            }
        let open = { choose(kind, field.id) }
        let clear = { form.setPickedValue("", title: nil, for: field.id) }
        return HStack(spacing: metrics.spacing.sm) {
            Button(action: open) {
                HStack {
                    Text(title ?? presentation.prompt)
                        .foregroundStyle(title == nil ? Theme.Colors.textSecondary : Theme.Colors.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 0)
                    SymbolImage(
                        name: presentation.symbol, size: metrics.scaled(Theme.Typography.menuSymbolSize)
                    )
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .accessibilityHidden(true)
                }
                .frame(height: metrics.size.dialogButtonHeight)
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
            .accessibilityValue(title ?? presentation.prompt)
            if let title {
                Button(action: clear) {
                    SymbolImage(
                        name: "xmark.circle.fill", size: metrics.scaled(Theme.Typography.menuSymbolSize)
                    )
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
        elements: NSDatePicker.ElementFlags
    ) -> some View {
        let selection = Binding(
            get: { input.date(from: form.text(of: field.id)) ?? Date(timeIntervalSince1970: 0) },
            set: { form.set(.text(input.value(from: $0)), for: field.id) })
        return ExtensionFormDateInput(
            selection: selection, focused: focus(field.id), label: field.title,
            elements: elements, moveFocus: form.advanceFocus
        )
        .padding(.horizontal, metrics.spacing.xl)
        .frame(height: metrics.size.dialogButtonHeight)
        .formFieldChrome(focused: focusedField == field.id)
    }

    private func checkbox(_ field: ExtensionUI.Form.Field) -> some View {
        Toggle(field.title, isOn: isOn(field.id))
            .labelsHidden()
            .toggleStyle(.checkbox)
            .focusable()
            .focused($focusedControl, equals: field.id)
            .onKeyPress(.space) {
                form.set(.bool(!form.isOn(field.id)), for: field.id)
                return .handled
            }
            .padding(.horizontal, metrics.spacing.sm)
            .frame(height: metrics.size.dialogButtonHeight)
            .overlay {
                if focusedField == field.id {
                    RoundedRectangle(cornerRadius: metrics.radius.formField)
                        .strokeBorder(Theme.Colors.border, lineWidth: metrics.size.formFieldFocusStroke)
                        .allowsHitTesting(false)
                }
            }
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
        case .text, .textArea, .date, .time: true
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

private struct ExtensionFormDateInput: NSViewRepresentable {
    @Binding var selection: Date
    @Binding var focused: Bool
    let label: String
    let elements: NSDatePicker.ElementFlags
    let moveFocus: (Bool) -> Void

    @Environment(\.metrics) private var metrics
    @Environment(\.isEnabled) private var isEnabled

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> InputView {
        let view = InputView()
        view.datePickerStyle = .textField
        view.datePickerElements = elements
        view.calendar = ExtensionFormSession.DateInput.calendar
        view.timeZone = .gmt
        view.isBezeled = false
        view.isBordered = false
        view.drawsBackground = false
        view.focusRingType = .none
        view.isContinuous = true
        view.target = context.coordinator
        view.action = #selector(Coordinator.changed(_:))
        view.onFocus = { [weak coordinator = context.coordinator] in
            guard let coordinator, !coordinator.input.focused else { return }
            coordinator.input.focused = true
        }
        view.moveFocus = { [weak coordinator = context.coordinator] backwards in
            coordinator?.input.moveFocus(backwards)
        }
        return view
    }

    func updateNSView(_ view: InputView, context: Context) {
        context.coordinator.input = self
        let font = metrics.typography.textNSFont(.body)
        if view.font != font { view.font = font }
        let color = NSColor(Theme.Colors.textPrimary)
        if view.textColor != color { view.textColor = color }
        if view.isEnabled != isEnabled { view.isEnabled = isEnabled }
        view.setAccessibilityLabel(label)
        if view.dateValue != selection { view.dateValue = selection }
        view.wantsFocus = focused
        view.updateFocus()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: InputView, context: Context) -> CGSize? {
        let intrinsic = nsView.intrinsicContentSize
        return CGSize(width: proposal.width ?? intrinsic.width, height: intrinsic.height)
    }

    final class InputView: NSDatePicker {
        var wantsFocus = false
        var onFocus: (() -> Void)?
        var moveFocus: ((Bool) -> Void)?

        override func becomeFirstResponder() -> Bool {
            guard super.becomeFirstResponder() else { return false }
            onFocus?()
            return true
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            updateFocus()
        }

        override func keyDown(with event: NSEvent) {
            if event.specialKey == .tab || event.specialKey == .backTab,
                event.modifierFlags.isDisjoint(with: [.command, .control, .option]), let moveFocus
            {
                moveFocus(event.specialKey == .backTab || event.modifierFlags.contains(.shift))
            } else {
                super.keyDown(with: event)
            }
        }

        func updateFocus() {
            if wantsFocus, isEnabled, currentEditor() == nil, window?.firstResponder !== self {
                window?.makeFirstResponder(self)
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject {
        var input: ExtensionFormDateInput

        init(_ input: ExtensionFormDateInput) { self.input = input }

        @objc func changed(_ view: NSDatePicker) { input.selection = view.dateValue }
    }
}

struct ExtensionFormLayout: Layout {
    struct ColumnSpan: LayoutValueKey {
        static let defaultValue = 1
    }

    let columns: Int
    let minimumColumnWidth: CGFloat
    let idealWidth: CGFloat
    let columnSpacing: CGFloat
    let rowSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? idealWidth
        let height = arrange(subviews, width: width) { _, _, _ in }
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        _ = arrange(subviews, width: bounds.width) { subview, offset, width in
            subview.place(
                at: CGPoint(x: bounds.minX + offset.x, y: bounds.minY + offset.y),
                proposal: ProposedViewSize(width: width, height: nil))
        }
    }

    private func arrange(
        _ subviews: Subviews, width: CGFloat, place: (LayoutSubview, CGPoint, CGFloat) -> Void
    ) -> CGFloat {
        let fitting = (width + columnSpacing) / (minimumColumnWidth + columnSpacing)
        let count = min(max(1, columns), Int(min(4, max(1, fitting))))
        let columnWidth = (width - CGFloat(count - 1) * columnSpacing) / CGFloat(count)
        let stride = columnWidth + columnSpacing
        var column = 0
        var top: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let span = min(count, max(1, subview[ColumnSpan.self]))
            if column + span > count {
                top += rowHeight + rowSpacing
                column = 0
                rowHeight = 0
            }
            let cellWidth = CGFloat(span) * stride - columnSpacing
            let size = subview.sizeThatFits(ProposedViewSize(width: cellWidth, height: nil))
            place(subview, CGPoint(x: CGFloat(column) * stride, y: top), cellWidth)
            rowHeight = max(rowHeight, size.height)
            column += span
        }
        return top + rowHeight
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
