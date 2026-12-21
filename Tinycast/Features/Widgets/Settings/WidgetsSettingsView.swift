import SwiftUI

struct WidgetsSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(ExtensionCoordinator.self) private var extensions
    @Environment(SettingsNavigationState.self) private var navigation
    @State private var undo: Edit?

    private struct Edit {
        let before: WidgetLayout
        let after: WidgetLayout
    }

    private var layout: WidgetLayout {
        #if DEBUG
            settings.widgetLayout
        #else
            settings.widgetLayout.availableWidgets { _ in false }
        #endif
    }

    private var gallery: [LauncherWidget] {
        LauncherWidget.builtIns + extensions.widgetIDs.map(LauncherWidget.extensionCommand)
    }

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                HStack {
                    Text("Launcher").fontWeight(.medium)
                    Spacer()
                    if let undo, undo.after == layout {
                        Button("Undo") {
                            settings.widgetLayout = undo.before
                            self.undo = nil
                        }
                    }
                    if !layout.slots.isEmpty {
                        Toggle(
                            "Show Widgets",
                            isOn: Binding(
                                get: { !layout.hidden }, set: { value in edit { $0.hidden = !value } })
                        )
                        .toggleStyle(.switch)
                    }
                }
                compactModeRow
                if !layout.slots.isEmpty {
                    WidgetStrip(slots: layout.slots) { slot in
                        WidgetSample(
                            kind: slot.kind, compact: layout.slots.count > 2 && slot.span < 6, span: slot.span
                        )
                    }
                    .opacity(layout.hidden ? 0.55 : 1)
                    ForEach(layout.slots) { slot in
                        placement(slot)
                    }
                }
            } footer: {
                VStack(alignment: .leading) {
                    Text("Choose up to four widgets.")
                    Text("With search empty, press ↑ for widgets or ↓ for results.")
                }
            }
            if layout.index(of: .flightTracker) != nil || settings.widgetFlight != nil {
                FlightSettings()
            }
            if layout.index(of: .weather) != nil || settings.weatherPlace != nil {
                WeatherSettings()
            }
            if layout.index(of: .worldClocks) != nil {
                ClockSettings()
            }
            if layout.index(of: .notes) != nil || layout.index(of: .chatSessions) != nil {
                Section {
                    Toggle("Hide note and chat titles", isOn: $settings.widgetLayout.hideTitles)
                }
            }
            Section("Widget Gallery") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 196), spacing: 12)], spacing: 16) {
                    ForEach(gallery) { kind in
                        galleryCard(kind)
                    }
                }
                .padding(.vertical, 6)
            }
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.widgets)
        #if DEBUG
            .task(id: extensions.listingKey) { extensions.refresh() }
        #endif
        .releasesFocusOnOutsideClick()
        .onChange(of: layout) {
            if undo?.after != layout { undo = nil }
        }
    }

    private var compactModeRow: some View {
        @Bindable var settings = settings
        return VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
            Toggle(isOn: $settings.showWidgetsInCompactMode) {
                Text("Show Widgets in Compact Mode")
                if settings.compactMode {
                    Text("When search is empty, widgets replace the shortcut buttons.")
                }
            }
            .toggleStyle(.switch)
            .settingsEnabled(settings.compactMode)
            if !settings.compactMode {
                Button("Choose Compact in General → Window mode to enable this option.") {
                    navigation.select(
                        .general, revealing: .row(.generalAppearance, String(localized: "Window mode")))
                }
                .buttonStyle(.link)
                .font(.caption)
            }
        }
    }

    private func edit(_ update: (inout WidgetLayout) -> Void) {
        var changed = layout
        update(&changed)
        guard changed != layout else { return }
        undo = Edit(before: layout, after: changed)
        settings.widgetLayout = changed
    }

    @ViewBuilder
    private func placement(_ slot: WidgetLayout.Slot) -> some View {
        if let index = layout.index(of: slot.kind) {
            HStack {
                IconTile(symbol: slot.kind.symbol, tint: slot.kind.tint)
                    .frame(width: 20, height: 20)
                Text(slot.kind.title(in: extensions))
                Spacer()
                if !layout.sizes.isEmpty {
                    Picker(
                        selection: Binding(
                            get: { slot.span }, set: { span in edit { $0.resize(slot.kind, to: span) } })
                    ) {
                        ForEach(layout.sizes, id: \.self) { width in
                            Text(WidgetLayout.widthLabel(width)).tag(width)
                        }
                    } label: {
                        Text("Width")
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                Button {
                    edit { $0.move(slot.kind, to: index - 1) }
                } label: {
                    Label("Move Left", systemImage: "chevron.left")
                }
                .disabled(index == 0)
                Button {
                    edit { $0.move(slot.kind, to: index + 1) }
                } label: {
                    Label("Move Right", systemImage: "chevron.right")
                }
                .disabled(index + 1 == layout.slots.count)
                Button {
                    edit { $0.remove(slot.kind) }
                } label: {
                    Label("Remove Widget", systemImage: "minus.circle")
                }
            }
            .labelStyle(.iconOnly)
            .lineLimit(1)
        }
    }

    private func galleryCard(_ kind: LauncherWidget) -> some View {
        let added = layout.index(of: kind) != nil
        return VStack(alignment: .leading, spacing: 6) {
            WidgetSample(kind: kind)
                .overlay {
                    if added {
                        RoundedRectangle(cornerRadius: Theme.Radius.row).strokeBorder(.tint)
                    }
                }
            HStack {
                if added {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint)
                }
                Text(kind.title(in: extensions)).fontWeight(.medium)
                Spacer(minLength: 2)
                if added {
                    Button("Remove") { edit { $0.remove(kind) } }
                } else if layout.slots.count < WidgetLayout.limit {
                    Button("Add") { edit { $0.add(kind) } }
                } else {
                    Menu("Replace") {
                        ForEach(layout.slots) { slot in
                            Button(slot.kind.title(in: extensions)) {
                                edit { $0.add(kind, replacing: slot.kind) }
                            }
                        }
                    }
                    .fixedSize()
                }
            }
            .controlSize(.small)
            Text(purpose(of: kind))
                .font(.caption).foregroundStyle(.secondary)
                .lineLimit(2, reservesSpace: true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(kind.title(in: extensions))
    }

    private func purpose(of kind: LauncherWidget) -> String {
        switch kind {
        case .extensionCommand(let id): extensions.bundles[id.extensionID]?.manifest.name ?? id.extensionID
        case .weather: String(localized: "Hourly forecast for a city you choose.")
        case .flightTracker: String(localized: "Track a flight’s status, gate and arrival time.")
        case .agenda: String(localized: "See upcoming meetings and open their details.")
        case .worldClocks: String(localized: "Compare cities and copy the local time.")
        case .notes: String(localized: "Open recently edited notes.")
        case .aiUsage: String(localized: "Check plan limits and reset times.")
        case .chatSessions: String(localized: "Resume a conversation or see who’s replying.")
        case .nowPlaying: String(localized: "See and control what’s playing on your Mac.")
        case .network: String(localized: "Track download and upload speeds.")
        case .memory: String(localized: "See how much physical memory is in use.")
        case .cpu: String(localized: "Follow CPU activity across all cores.")
        }
    }
}
