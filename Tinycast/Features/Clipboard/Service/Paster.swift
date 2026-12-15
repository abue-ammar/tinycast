import AppKit
import Carbon.HIToolbox

enum Paster {
    /// Stamped on Tinycast's own synthetic keystrokes so the snippet keyword tap can skip them.
    static let tinycastEventTag: Int64 = 0x54494E59

    /// Covers the gap between `activate()` returning and the target app accepting a keystroke.
    private static let activationDelay: TimeInterval = 0.08

    /// Shorter: no activation to wait on, only the pasteboard write reaching the target's process.
    private static let directPostDelay: TimeInterval = 0.05

    enum Delivery {
        case activate(delay: TimeInterval = activationDelay)
        case inPlace
    }

    @MainActor @discardableResult
    static func paste(
        _ item: ClipboardItem, store: ClipboardStore, into target: InjectionTarget?
    ) -> Bool {
        guard copy(item, store: store) else { return false }
        pasteContents(into: target)
        return true
    }

    /// Paste only the item's text, so a file arrives as its path and the receiver's style applies.
    @MainActor @discardableResult
    static func pastePlainText(
        _ item: ClipboardItem, store: ClipboardStore, into target: InjectionTarget?
    ) -> Bool {
        guard let text = item.plainText else { return false }
        pasteString(text, into: target)
        store.promote(item)
        return true
    }

    /// Put the item on the pasteboard without pasting; the marker stops re-capture.
    @MainActor @discardableResult
    static func copy(
        _ item: ClipboardItem, store: ClipboardStore, to pb: NSPasteboard = .general
    ) -> Bool {
        guard write(item, store: store, to: pb) else { return false }
        store.promote(item)
        return true
    }

    /// Put a string on the pasteboard unmarked, so it enters history like any other copy.
    @MainActor @discardableResult
    static func copyPlainText(_ text: String, to pb: NSPasteboard = .general) -> Bool {
        pb.clearContents()
        pb.declareTypes([.string], owner: nil)
        return pb.setString(text, forType: .string)
    }

    @MainActor
    static func pasteString(
        _ text: String, into target: InjectionTarget?, delivery: Delivery = .activate()
    ) {
        copyString(text)
        pasteContents(into: target, delivery: delivery)
    }

    @MainActor
    static func pasteFile(_ url: URL, into target: InjectionTarget?) {
        PasteboardFiles.write(url, to: .general)
        pasteContents(into: target)
    }

    @MainActor
    static func copyString(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.declareTypes([.string, ClipboardManager.internalType], owner: nil)
        pb.setString(text, forType: .string)
        pb.setData(Data(), forType: ClipboardManager.internalType)
    }

    /// A nonactivating editor can own the caret while another app is frontmost.
    @MainActor
    static func pasteContents(
        into target: InjectionTarget?, delivery: Delivery = .activate(),
        on board: NSPasteboard = .general,
        canPost: @escaping @MainActor (NSRunningApplication, Bool) -> Bool = canSendCommand,
        post: @escaping @MainActor (pid_t) -> Bool = postCommandV,
        completion: (@MainActor (Bool, Int) -> Void)? = nil
    ) {
        let count = board.changeCount
        if let editor = target?.ownEditor {
            let ready =
                editor.isEditable && editor.window?.isVisible == true
                && editor.window?.firstResponder === editor
            if ready { editor.paste(nil) }
            completion?(ready, count)
            return
        }
        guard let app = target?.externalApp, canPost(app, true) else {
            completion?(false, count)
            return
        }
        let pid = app.processIdentifier
        let delay: TimeInterval
        switch delivery {
        case .activate(let interval):
            app.activate()
            delay = interval
        case .inPlace:
            delay = directPostDelay
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            guard board.changeCount == count, !app.isTerminated,
                NSRunningApplication(processIdentifier: pid) == app, canPost(app, false)
            else {
                completion?(false, count)
                return
            }
            if case .activate = delivery, NSWorkspace.shared.frontmostApplication != app {
                completion?(false, count)
                return
            }
            let posted = post(pid)
            completion?(posted, count)
        }
    }

    /// Whether anything was written; a vanished item leaves the pasteboard untouched.
    @MainActor @discardableResult
    static func write(
        _ item: ClipboardItem, store: ClipboardStore, to pb: NSPasteboard = .general
    ) -> Bool {
        switch item.kind {
        case .text:
            guard let text = item.text else { return false }
            pb.clearContents()
            pb.declareTypes([.string, ClipboardManager.internalType], owner: nil)
            pb.setString(text, forType: .string)
        case .image:
            guard let url = store.imageURL(for: item),
                let data = try? Data(contentsOf: url, options: .mappedIfSafe)
            else {
                return false
            }
            pb.clearContents()
            pb.declareTypes([.png, .fileURL, ClipboardManager.internalType], owner: nil)
            pb.setData(data, forType: .png)
            // A text-only receiver ignores image data but pastes a file URL as its path.
            pb.setData(url.dataRepresentation, forType: .fileURL)
        case .file:
            guard let url = store.fileURL(for: item),
                FileManager.default.fileExists(atPath: url.path)
            else { return false }
            pb.clearContents()
            pb.declareTypes([.fileURL, .string, ClipboardManager.internalType], owner: nil)
            pb.setData(url.dataRepresentation, forType: .fileURL)
            // Both types: a file-taking app receives the file, a text field receives the path.
            pb.setString(url.path, forType: .string)
        }
        pb.setData(Data(), forType: ClipboardManager.internalType)
        return true
    }

    private static func canSendCommand(to app: NSRunningApplication, prompt: Bool) -> Bool {
        !IsSecureEventInputEnabled() && Permissions.canControl(app, prompt: prompt)
    }

    @MainActor
    static func postCommandV(toPid pid: pid_t) -> Bool {
        postCommand(key: CGKeyCode(kVK_ANSI_V), toPid: pid)
    }

    /// Synthesize ⌘C, for reading a selection an app will not surface over Accessibility.
    @MainActor
    static func postCommandC(toPid pid: pid_t) -> Bool {
        postCommand(key: CGKeyCode(kVK_ANSI_C), toPid: pid)
    }

    @MainActor
    private static func postCommand(key: CGKeyCode, toPid pid: pid_t) -> Bool {
        guard !IsSecureEventInputEnabled() else { return false }
        let source = CGEventSource(stateID: .combinedSessionState)

        guard let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true),
            let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false)
        else { return false }

        down.flags = .maskCommand
        up.flags = .maskCommand
        down.setIntegerValueField(.eventSourceUserData, value: tinycastEventTag)
        up.setIntegerValueField(.eventSourceUserData, value: tinycastEventTag)

        down.postToPid(pid)
        up.postToPid(pid)
        return true
    }
}
