import SwiftUI

struct PaletteSearchField: View {
    @Environment(PaletteState.self) private var palette
    @Environment(\.metrics) private var metrics
    let prompt: String

    var body: some View {
        @Bindable var palette = palette
        let font = metrics.typography.searchFieldNSFont
        Input(text: $palette.query, font: font, mode: palette.mode, prompt: prompt)
            .pointerStyle(.horizontalText)
            .frame(maxHeight: .infinity)
            // The active editor keeps its original placeholder when the screen changes.
            .background(alignment: .leading) {
                if palette.query.isEmpty, !palette.isComposing {
                    Text(prompt)
                        .font(Font(font))
                        .foregroundStyle(Theme.Colors.textTertiary)
                        .lineLimit(1)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
    }

    private struct Input: NSViewRepresentable {
        @Binding var text: String
        let font: NSFont
        let mode: PaletteMode
        let prompt: String

        func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

        func makeNSView(context: Context) -> NSTextField {
            let field = NSTextField()
            field.isBordered = false
            field.drawsBackground = false
            field.focusRingType = .none
            // AppKit tracks the I-beam across the editor's entire visible rect.
            field.clipsToBounds = true
            // Keep pasted line breaks intact until PaletteState joins them.
            field.maximumNumberOfLines = 1
            field.cell?.isScrollable = true
            field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            field.delegate = context.coordinator
            return field
        }

        func updateNSView(_ field: NSTextField, context: Context) {
            context.coordinator.text = $text
            if field.font != font { field.font = font }
            field.setAccessibilityLabel(prompt.isEmpty ? mode.placeholder : prompt)
            field.setAccessibilityIdentifier("palette.search.\(mode.rawValue)")
            guard (field.currentEditor() as? NSTextView)?.hasMarkedText() != true else { return }
            if field.stringValue != text { field.stringValue = text }
        }

        func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSTextField, context: Context) -> CGSize? {
            guard let width = proposal.width, width.isFinite else { return nil }
            // The empty field's intrinsic height can be shorter than its editor's line.
            let height = (font.ascender - font.descender + font.leading).rounded()
            return CGSize(width: width, height: height)
        }

        @MainActor
        final class Coordinator: NSObject, NSTextFieldDelegate {
            var text: Binding<String>

            init(text: Binding<String>) { self.text = text }

            func controlTextDidChange(_ notification: Notification) {
                guard let field = notification.object as? NSTextField,
                    (field.currentEditor() as? NSTextView)?.hasMarkedText() != true
                else { return }
                text.wrappedValue = field.stringValue
            }
        }
    }
}
