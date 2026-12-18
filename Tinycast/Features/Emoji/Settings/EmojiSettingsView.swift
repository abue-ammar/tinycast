import SwiftUI

struct EmojiSettingsView: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        return Form {
            Section {
                Toggle(isOn: $settings.emojiEnabled) {
                    SettingsFeatureToggleLabel(
                        anchor: .emojiSearch, title: "Enable Emoji Search",
                        subtitle: "Find and insert emoji and symbols.")
                }
            }
            .settingsAnchor(.emojiSearch)

            FeatureCommandsSection(owner: .emoji, anchor: .emojiCommands)
                .settingsEnabled(settings.emojiEnabled)

            Section {
                EmojiColumnCountPicker(selection: $settings.emojiGridColumns)
                SettingsRow(title: "Emoji Skin Tone", anchor: .emojiAppearance) {
                    HStack(spacing: Theme.Spacing.xs) {
                        ForEach(EmojiSkinTone.allCases) { tone in
                            let selected = settings.emojiSkinTone == tone
                            Button {
                                settings.emojiSkinTone = tone
                            } label: {
                                Text(tone.sample)
                                    .font(.system(size: Theme.Size.emojiSkinToneGlyph))
                                    .settingsOptionSegment(isSelected: selected)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(tone.title)
                            .accessibilityAddTraits(selected ? [.isSelected] : [])
                            .help(tone.title)
                        }
                    }
                }
            } header: {
                SettingsSectionHeader(.emojiAppearance)
            }
            .settingsEnabled(settings.emojiEnabled)
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.emoji)
    }
}

/// Five previews make the picker's starting density legible before the user opens it.
private struct EmojiColumnCountPicker: View {
    @Binding var selection: EmojiGridColumns

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
            SettingsRowTitle(.emojiAppearance, "Column Count")

            HStack(spacing: Theme.Spacing.xl) {
                ForEach(EmojiGridColumns.allCases) { columns in
                    option(columns)
                }
            }
        }
        .padding(.vertical, Theme.Spacing.xs)
    }

    private func option(_ columns: EmojiGridColumns) -> some View {
        let isSelected = selection == columns
        return Button {
            selection = columns
        } label: {
            VStack(spacing: Theme.Spacing.sm) {
                EmojiColumnCountPreview(columns: columns.rawValue, isSelected: isSelected)
                Text(columns.rawValue, format: .number)
                    .fontWeight(isSelected ? .semibold : .regular)
                    .foregroundStyle(isSelected ? .primary : .secondary)
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(columns.rawValue) columns")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct EmojiColumnCountPreview: View {
    let columns: Int
    let isSelected: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
        EmojiGridDots(columns: columns)
            .fill(isSelected ? Theme.Colors.textTertiary : Theme.Colors.border)
            .background(
                shape.fill(isSelected ? Theme.Colors.controlSurface : Color.clear)
            )
            .overlay(
                shape.strokeBorder(
                    isSelected ? Theme.Colors.border : Theme.Colors.cardStroke,
                    lineWidth: Theme.Size.hairline)
            )
            .clipShape(shape)
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: Theme.Size.emojiSettingsGridPreview)
    }
}

/// Dots share one lattice, so horizontal and vertical runs meet on the exact same point.
private struct EmojiGridDots: Shape {
    let columns: Int

    private static let pointsPerCell = 4
    /// Match the outline's raster weight; subpixel circles render visibly fainter at the same alpha.
    private static let dotDiameter = Theme.Size.hairline

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let subdivisions = columns * Self.pointsPerCell
        guard subdivisions > 0 else { return path }
        let horizontalStep = rect.width / CGFloat(subdivisions)
        let verticalStep = rect.height / CGFloat(subdivisions)
        let radius = Self.dotDiameter / 2

        for row in 0...subdivisions {
            for column in 0...subdivisions {
                let onVertical =
                    column.isMultiple(of: Self.pointsPerCell)
                    && column > 0 && column < subdivisions
                let onHorizontal =
                    row.isMultiple(of: Self.pointsPerCell)
                    && row > 0 && row < subdivisions
                guard onVertical || onHorizontal else { continue }
                let center = CGPoint(
                    x: rect.minX + CGFloat(column) * horizontalStep,
                    y: rect.minY + CGFloat(row) * verticalStep)
                path.addEllipse(
                    in: CGRect(
                        x: center.x - radius, y: center.y - radius,
                        width: Self.dotDiameter, height: Self.dotDiameter))
            }
        }
        return path
    }
}
