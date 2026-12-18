import AppKit
import Carbon.HIToolbox
// `@preconcurrency` downgrades AX diagnostics: the attribute keys are constant C globals.
@preconcurrency import ApplicationServices

/// Always against a named process: the system-wide focus answers with ours.
enum AccessibilityText {
    /// Generous for a responsive app, short enough that a wedged one can't stall the main actor.
    private static let timeout: Float = 1

    enum Selection: Equatable {
        case text(String)
        case denied
        case secure
        case noFocusedElement
        case empty

        var text: String? {
            guard case .text(let text) = self else { return nil }
            return text
        }

        var allowsCopy: Bool {
            switch self {
            case .noFocusedElement, .empty: true
            case .text, .denied, .secure: false
            }
        }
    }

    enum Refusal: Error {
        case denied, secure
    }

    /// An unsupported attribute may have another representation. A refusal stops every tier.
    static func succeeded(_ status: AXError) throws(Refusal) -> Bool {
        guard status != .apiDisabled else { throw .denied }
        return status == .success
    }

    static func focusedElement(
        in app: NSRunningApplication, prompt: Bool = false
    ) throws(Refusal) -> AXUIElement? {
        guard !IsSecureEventInputEnabled() else { throw .secure }
        guard Permissions.canControl(app, prompt: prompt) else { throw .denied }
        let application = AXUIElementCreateApplication(app.processIdentifier)
        // Per element and never inherited, so the focused element needs its own against a hang.
        AXUIElementSetMessagingTimeout(application, timeout)
        // Chromium builds its tree only once asked.
        _ = try succeeded(
            AXUIElementSetAttributeValue(
                application, "AXManualAccessibility" as CFString, kCFBooleanTrue))
        guard let focusedValue = try attribute(kAXFocusedUIElementAttribute, in: application),
            CFGetTypeID(focusedValue) == AXUIElementGetTypeID()
        else { return nil }

        // swiftlint:disable:next force_cast - CFGetTypeID confirms AXUIElement.
        let element = focusedValue as! AXUIElement
        AXUIElementSetMessagingTimeout(element, timeout)
        var owner: pid_t = 0
        if try succeeded(AXUIElementGetPid(element, &owner)), owner != app.processIdentifier {
            guard let helper = NSRunningApplication(processIdentifier: owner),
                Permissions.canControl(helper)
            else { throw .denied }
        }
        if try attribute(kAXSubroleAttribute, in: element) as? String == kAXSecureTextFieldSubrole {
            throw .secure
        }
        return element
    }

    static func attribute(_ name: String, in element: AXUIElement) throws(Refusal) -> CFTypeRef? {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(element, name as CFString, &value)
        return try succeeded(status) ? value : nil
    }

    static func read(in app: NSRunningApplication, prompt: Bool = false) -> Selection {
        do {
            guard let element = try focusedElement(in: app, prompt: prompt) else { return .noFocusedElement }
            if let text = try attribute(kAXSelectedTextAttribute, in: element) as? String, !text.isEmpty {
                return .text(text)
            }
            guard let web = try webSelection(in: element), !web.isEmpty else { return .empty }
            return .text(web)
        } catch {
            return error == .denied ? .denied : .secure
        }
    }

    /// A narrower question, for callers that can act on the text but not on why there is none.
    static func selection(in app: NSRunningApplication) -> String? {
        read(in: app).text
    }

    /// Browsers have no `AXSelectedText`: web selection exists only as an opaque marker range.
    private static func webSelection(in element: AXUIElement) throws(Refusal) -> String? {
        guard let range = try attribute(kAXSelectedTextMarkerRangeAttribute, in: element),
            CFGetTypeID(range) == AXTextMarkerRangeGetTypeID()
        else { return nil }

        var value: CFTypeRef?
        let status = AXUIElementCopyParameterizedAttributeValue(
            element, kAXStringForTextMarkerRangeParameterizedAttribute as CFString, range, &value)
        return try succeeded(status) ? value as? String : nil
    }
}
