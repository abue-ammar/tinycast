import AppKit
import SwiftUI
import Testing

@testable import Tinycast

extension ExtensionsSuite.UI {
    @Suite("AppKit")
    struct ExtensionUIAppKitTests {
        @MainActor
        @Test(arguments: [
            Theme.Size.settingsDetailMinimum, Theme.Size.settingsWindow.width - Theme.Size.settingsSidebar
        ])
        func commandColumnsStayAlignedAndInsideThePane(width: CGFloat) throws {
            let scratch = try ScratchDefaults("extension-row")
            let manifest = ExtensionManifest(
                id: "hello", name: "Hello", version: "1.0.0", description: "Test",
                author: .init(name: "Author", github: "author"), categories: [],
                icon: .init(symbol: "clock", tint: .blue), permissions: [], preferences: [],
                commands: [
                    .init(name: "start", title: "Start timer", mode: .view),
                    .init(name: "clock", title: "Clock with a very long command title", mode: .menuBar)
                ])
            let url = URL(filePath: "/nonexistent/hello.tcext")
            let bundle = ExtensionBundle(
                url: url, location: url, manifest: manifest, origin: .store, iconStamp: 0)
            let item = ExtensionLibrary.Item(bundle: bundle, record: ExtensionRecord())
            let visibility = VisibilityStore(defaults: scratch.defaults)
            let entry = AppEntry(bundle, command: manifest.commands[1])
            visibility.setItemVisible(false, for: entry)
            let aliases = AliasStore(defaults: scratch.defaults)
            // Give both editors a clear button so their text areas have the same insets.
            aliases.setAlias("start", for: AppEntry(bundle, command: manifest.commands[0]).preferenceKey)
            aliases.setAlias("time", for: entry.preferenceKey)
            let content = Form {
                ExtensionCommandsSection(item: item)
            }
            .formStyle(.grouped)
            .environment(SettingsNavigationState(tab: .extensions))
            .environment(visibility)
            .environment(aliases)
            .environment(HotKeyManager(defaults: scratch.defaults, center: FakeHotKeyCenter()))
            .frame(width: width, height: Theme.Size.settingsWindow.height)

            try Self.withWindow(content) { host in
                let fields = Self.controls(ofType: NSTextView.self, in: host).filter { !$0.isFieldEditor }
                #expect(fields.count == 2)
                let editable = try #require(fields.first(where: { $0.isEditable }))
                let hidden = try #require(fields.first(where: { !$0.isEditable }))
                let first = editable.convert(editable.bounds, to: host)
                let second = hidden.convert(hidden.bounds, to: host)
                #expect(abs(first.minX - second.minX) < 1)
                #expect(first.width == second.width)
                #expect(host.bounds.contains(first) && host.bounds.contains(second))
            }
        }

        @MainActor
        @Test(arguments: InterfaceSize.allCases)
        func extensionFormWrapsSpanningFieldsAtEveryInterfaceSize(_ size: InterfaceSize) throws {
            let metrics = size.metrics
            let fields = [
                Self.textField("First"),
                Self.textField("Second"),
                Self.textField("Third"),
                Self.textField("Wide", span: 2),
                Self.textField("Next"),
                .init(id: "divider", title: "Options", kind: .separator, columnSpan: 1),
                Self.textField("Below divider")
            ]
            let frames = Self.formInputs(fields, columns: 3, width: metrics.size.panelWidth, metrics: metrics)
            let first = try #require(frames["First"])
            let second = try #require(frames["Second"])
            let third = try #require(frames["Third"])
            let wide = try #require(frames["Wide"])
            let next = try #require(frames["Next"])
            let below = try #require(frames["Below divider"])
            let gap = metrics.spacing.xxl

            #expect(abs(first.minY - third.minY) < 1)
            #expect(abs(first.maxX + gap - second.minX) < 1)
            #expect(abs(second.maxX + gap - third.minX) < 1)
            #expect(abs(wide.minX - first.minX) < 1)
            #expect(abs(wide.maxX - second.maxX) < 1)
            #expect(abs(wide.minY - next.minY) < 1)
            #expect(abs(next.minX - third.minX) < 1)
            #expect(abs(below.minX - first.minX) < 1)
            #expect(abs(below.minY - wide.minY) > first.height)
        }

        @MainActor
        @Test(arguments: Self.columnCases)
        func extensionFormFitsRequestedColumns(_ columns: Int?, _ width: CGFloat, _ expected: Int) throws {
            let titles = ["One", "Two", "Three", "Four"]
            let fields = titles.map { Self.textField($0) }
            let frames = Self.formInputs(fields, columns: columns, width: width, metrics: .standard)
            let first = try #require(frames["One"])
            let row = frames.values.filter { abs($0.minY - first.minY) < 1 }
            #expect(row.count == expected)
            #expect(row.allSatisfy { abs($0.width - first.width) < 1 })
        }

        @MainActor
        @Test func theSecureEditorStaysWithinItsFieldInTheScrollingForm() throws {
            let field = ExtensionUI.Form.Field(id: "code", title: "Code", kind: .secureText())
            try Self.withForm([field], columns: 1, width: 450, metrics: .standard) { host in
                let window = try #require(host.window)
                let input = try #require(Self.controls(ofType: NSSecureTextField.self, in: host).first)
                try #require(window.makeFirstResponder(input))
                host.layoutSubtreeIfNeeded()
                let editor = try #require(input.currentEditor() as? NSTextView)
                let visible = editor.convert(editor.visibleRect, to: input)
                #expect(!visible.isEmpty)
                #expect(input.bounds.contains(visible))
            }
        }

        @MainActor
        @Test func calendarSegmentsUseTheFormSurface() throws {
            let fields: [ExtensionUI.Form.Field] = [
                .init(id: "date", title: "Due date", kind: .date(value: "2028-02-29")),
                .init(id: "time", title: "Due time", kind: .time(value: "09:30"))
            ]
            let metrics = InterfaceMetrics.standard
            try Self.withForm(fields, columns: 2, width: metrics.size.panelWidth, metrics: metrics) { host in
                let pickers = Self.controls(ofType: NSDatePicker.self, in: host)
                #expect(pickers.count == 2)
                let date = try #require(pickers.first { $0.datePickerElements == .yearMonthDay })
                let time = try #require(pickers.first { $0.datePickerElements == .hourMinute })
                #expect(date.accessibilityLabel() == "Due date")
                #expect(time.accessibilityLabel() == "Due time")
                for picker in [date, time] {
                    #expect(picker.datePickerStyle == .textField)
                    #expect(!picker.isBezeled)
                    #expect(!picker.isBordered)
                    #expect(!picker.drawsBackground)
                    #expect(picker.timeZone == .gmt)
                    #expect(abs(picker.frame.height - picker.intrinsicContentSize.height) < 1)
                }
            }
        }

        private static let columnCases: [(Int?, CGFloat, Int)] = [
            (nil, 750, 2), (1, 750, 1), (4, 750, 4), (.max, 750, 4), (3, 420, 2), (3, 320, 1)
        ]

        private static func textField(_ name: String, span: Int? = nil) -> ExtensionUI.Form.Field {
            .init(id: name, title: name, kind: .text(value: ""), columnSpan: span)
        }

        @MainActor
        private static func formInputs(
            _ fields: [ExtensionUI.Form.Field], columns: Int?, width: CGFloat, metrics: InterfaceMetrics
        ) -> [String: CGRect] {
            withForm(fields, columns: columns, width: width, metrics: metrics) { host in
                Dictionary(
                    uniqueKeysWithValues: controls(ofType: FormTextInput.InputView.self, in: host)
                        .compactMap { field in
                            field.accessibilityLabel().map { ($0, field.convert(field.bounds, to: host)) }
                        })
            }
        }

        @MainActor
        private static func controls<Control: NSView>(ofType type: Control.Type, in view: NSView) -> [Control]
        {
            if let control = view as? Control { return [control] }
            return view.subviews.flatMap { controls(ofType: type, in: $0) }
        }

        @MainActor
        private static func withForm<Result>(
            _ fields: [ExtensionUI.Form.Field], columns: Int?, width: CGFloat, metrics: InterfaceMetrics,
            inspect: (NSView) throws -> Result
        ) rethrows -> Result {
            let tree = ExtensionUI.Form(fields: fields, actions: [], columns: columns)
            let content = ExtensionFormView(
                form: ExtensionFormSession(tree), columns: tree.columns, canChoose: { _ in true },
                choose: { _, _ in }, openMenuCorner: nil, openInputMenu: { _, _, _ in }
            )
            .environment(PaletteState())
            .environment(\.metrics, metrics)
            .frame(width: width, height: metrics.size.panelHeight)
            return try withWindow(content, inspect: inspect)
        }

        @MainActor
        private static func withWindow<Result>(
            _ content: some View, inspect: (NSView) throws -> Result
        ) rethrows -> Result {
            let host = NSHostingView(rootView: content)
            let window = NSWindow(
                contentRect: NSRect(origin: .zero, size: host.fittingSize),
                styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            defer { window.close() }
            host.layoutSubtreeIfNeeded()
            return try inspect(host)
        }

        @Test(arguments: [
            ("c", "c"), ("C", "c"), ("return", "\r"), ("space", " "), ("escape", "\u{1B}"), ("up", "\u{F700}")
        ])
        func aKeyBecomesItsMenuKeyEquivalent(_ key: String, _ equivalent: String) {
            #expect(ExtensionUI.Shortcut(key: key, modifiers: []).keyEquivalent == equivalent)
        }

        @Test(arguments: ["f13", "page-up", ""])
        func aKeyAMenuCannotShowHasNone(_ key: String) {
            #expect(ExtensionUI.Shortcut(key: key, modifiers: []).keyEquivalent == nil)
        }

        @Test func modifiersBecomeTheMask() {
            let shortcut = ExtensionUI.Shortcut(key: "c", modifiers: [.command, .shift])
            #expect(shortcut.modifierMask == [.command, .shift])
        }

        @Test func aNamedColorIsTheSystemColor() {
            #expect(ExtensionUI.Color.red.nsColor == .systemRed)
            #expect(ExtensionUI.Color.secondary.nsColor == .secondaryLabelColor)
        }

        @Test func aHexColorIsThatColor() throws {
            let color = try #require(ExtensionUI.Color(red: 255, green: 136, blue: 0).nsColor)
            #expect(color.redComponent == 1)
            #expect(abs(color.greenComponent - 136 / 255) < 0.001)
            #expect(color.blueComponent == 0)
        }

        @Test(arguments: ["chartreuse", "#FF88", "#GG0000"])
        func aColorTinycastCannotReadIsNone(_ rawValue: String) {
            #expect(ExtensionUI.Color(rawValue: rawValue).nsColor == nil)
        }
    }
}
