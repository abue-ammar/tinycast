import SwiftUI

struct FlightSettings: View {
    @Environment(AppSettings.self) private var settings
    @FocusState private var focused: Bool
    @State private var draft: String?
    @State private var invalid = false

    var body: some View {
        Section {
            SettingsRow(
                title: "Flight Number",
                subtitle: String(localized: "Tracks the nearest flight with this number."),
                subtitleLineLimit: 2, anchor: .widgetsFlightTracker
            ) {
                TextField(
                    "Flight Number",
                    text: Binding(
                        get: { draft ?? settings.widgetFlight?.rawValue ?? "" },
                        set: {
                            draft = $0
                            invalid = false
                        }),
                    prompt: Text(verbatim: "BA282")
                )
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .frame(width: 112)
                .focused($focused)
                .onSubmit(save)
                .onExitCommand {
                    draft = nil
                    invalid = false
                    focused = false
                }
                if settings.widgetFlight != nil || draft?.isEmpty == false {
                    Button {
                        draft = ""
                        save()
                    } label: {
                        Label("Clear", systemImage: "xmark.circle.fill").labelStyle(.iconOnly)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }
            }
        } header: {
            SettingsSectionHeader(.widgetsFlightTracker)
        } footer: {
            if invalid {
                Text("Enter a flight number, such as BA282.").foregroundStyle(Theme.Colors.destructive)
            } else {
                Text("Tinycast sends the flight number to tinycast.dev when the widget is visible.")
            }
        }
        .task(id: draft) {
            guard let input = draft else { return }
            do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
            guard !Task.isCancelled, input == draft else { return }
            save()
        }
        .onChange(of: focused) { if !focused { save() } }
        .onDisappear(perform: save)
    }

    private func save() {
        guard let draft else { return }
        let number = FlightNumber(rawValue: draft)
        guard number != nil || draft.allSatisfy(\.isWhitespace) else {
            invalid = true
            return
        }
        if settings.widgetFlight != number { settings.widgetFlight = number }
        self.draft = nil
        invalid = false
    }
}
