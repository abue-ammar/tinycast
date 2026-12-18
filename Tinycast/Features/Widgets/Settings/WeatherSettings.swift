import SwiftUI

struct WeatherSettings: View {
    @Environment(AppSettings.self) private var settings
    @State private var changing = false

    var body: some View {
        Section("Weather") {
            if let place = settings.weatherPlace, !changing {
                HStack {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint)
                    Text(place.city).fontWeight(.medium)
                    Spacer()
                    Button("Change City") { changing = true }
                    Button {
                        settings.weatherPlace = nil
                    } label: {
                        Label("Remove", systemImage: "minus.circle").labelStyle(.iconOnly)
                    }
                }
            } else {
                WeatherCityPicker(changing: $changing)
            }
        }
    }
}

private struct WeatherCityPicker: View {
    @Environment(AppSettings.self) private var settings
    @Binding var changing: Bool
    @State private var search = WeatherCitySearch()
    @FocusState private var focused: Bool

    var body: some View {
        HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search cities", text: $search.query, prompt: Text("Search cities"))
                .labelsHidden()
                .textFieldStyle(.plain)
                .multilineTextAlignment(.leading)
                .focused($focused)
                .onSubmit { search.submit() }
                .onKeyPress(.upArrow) { search.move(by: -1) ? .handled : .ignored }
                .onKeyPress(.downArrow) { search.move(by: 1) ? .handled : .ignored }
                .onExitCommand { cancel() }
            if search.busy { ProgressView().controlSize(.small) }
            if !search.query.isEmpty {
                Button {
                    search.query = ""
                    focused = true
                } label: {
                    Label("Clear", systemImage: "xmark.circle.fill").labelStyle(.iconOnly)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
            if changing { Button("Cancel", action: cancel) }
        }
        .frame(minHeight: 24)
        .task {
            guard changing else { return }
            // The form installs the field after the Change City button leaves the row.
            await Task.yield()
            if !Task.isCancelled { focused = true }
        }
        .onDisappear { search.query = "" }
        .task(id: search.choice) {
            guard let place = await search.resolve(), !Task.isCancelled else { return }
            settings.weatherPlace = place
            changing = false
        }
        if search.failed {
            Text("Couldn’t find a city. Try a city and country.")
                .foregroundStyle(.secondary)
        }
        if !search.matches.isEmpty {
            VStack(spacing: Theme.Spacing.xxs) {
                ForEach(search.matches.enumerated(), id: \.offset) { index, match in
                    let selected = index == search.highlight
                    Button {
                        search.choose(index)
                    } label: {
                        HStack {
                            Image(systemName: "mappin.and.ellipse").foregroundStyle(.secondary)
                            Text(match.title).fontWeight(.medium)
                            Text(match.subtitle).foregroundStyle(.secondary)
                            Spacer()
                            if selected {
                                Image(systemName: "return").foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                            }
                        }
                        .lineLimit(1)
                        .padding(Theme.Spacing.sm)
                        .contentShape(Rectangle())
                        .background(
                            selected ? Color.accentColor.opacity(0.12) : .clear,
                            in: RoundedRectangle(cornerRadius: Theme.Radius.menu))
                    }
                    .buttonStyle(.plain)
                    .onHover { if $0 { search.highlight = index } }
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }

    private func cancel() {
        search.query = ""
        changing = false
    }
}
