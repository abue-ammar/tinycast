import AppKit

/// Saves an edited text entry, copies it, and keeps the palette on its row.
@MainActor
final class ClipboardEditRunner {
    typealias EditText = @MainActor (String) async -> String?
    typealias ShowMessage = @MainActor (String, DialogTone) -> Void

    private let store: ClipboardStore
    private let palette: PaletteState
    private let pasteboard: NSPasteboard
    private let editText: EditText
    private let showMessage: ShowMessage

    init(
        store: ClipboardStore,
        palette: PaletteState,
        pasteboard: NSPasteboard = .general,
        editText: @escaping EditText,
        showMessage: @escaping ShowMessage
    ) {
        self.store = store
        self.palette = palette
        self.pasteboard = pasteboard
        self.editText = editText
        self.showMessage = showMessage
    }

    func edit(_ item: ClipboardItem) async {
        guard item.kind == .text else { return }
        guard let text = await editText(item.text ?? ""), !text.isEmpty else { return }
        do {
            guard let edited = try store.updateText(text, of: item) else {
                Paster.copyPlainText(text, to: pasteboard)
                return
            }
            Paster.copy(edited, store: store, to: pasteboard)
            guard palette.mode == .clipboard else { return }
            if !palette.clipboardFilter.matches(edited) { palette.clipboardFilter = .all }
            if store.rowIndex(of: edited, in: palette.query, filter: palette.clipboardFilter) == nil {
                palette.query = ""
            }
            palette.selectClip(edited, in: store)
            palette.preserveSelection()
            palette.followToken = UUID()
        } catch .tooLong {
            let limit = ClipboardStore.maxTextLength.formatted()
            showMessage(String(localized: "Too long to save. Keep it under \(limit) characters."), .danger)
        } catch {
            showMessage(String(localized: "Couldn’t save the clipboard entry"), .danger)
        }
    }
}

extension PaletteState {
    /// Select `item`'s row as currently filtered; a moved row isn't always index 0.
    func selectClip(_ item: ClipboardItem, in store: ClipboardStore) {
        selection = store.rowIndex(of: item, in: query, filter: clipboardFilter) ?? 0
    }
}
