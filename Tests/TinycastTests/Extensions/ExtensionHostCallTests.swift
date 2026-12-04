import Foundation
import Testing

@testable import Tinycast

@MainActor
struct ExtensionHostCallTests {
    private final class Effects {
        var pasted: [String] = []
        var selectionReads = 0
        var permissionSettingsOpened = 0
    }

    private let effects = Effects()

    private func runner(trusted: Bool, selection: String? = nil) -> ExtensionHostCallRunner {
        ExtensionHostCallRunner(
            closePalette: {},
            openPermissionSettings: { [effects] in effects.permissionSettingsOpened += 1 },
            showMessage: { _ in },
            paste: { [effects] in effects.pasted.append($0) },
            selectedText: { [effects] in
                effects.selectionReads += 1
                return selection
            },
            isAccessibilityTrusted: { trusted })
    }

    @Test(arguments: [ExtensionWire.HostCall.paste(text: "hi"), .selectedText])
    func aCallWhosePermissionIsOffSaysSoAndDoesNothing(_ call: ExtensionWire.HostCall) {
        let result = runner(trusted: false, selection: "text").perform(call, showsUI: true)
        #expect(result == .failure(.permissionOff))
        #expect(effects.pasted.isEmpty)
        #expect(effects.selectionReads == 0)
    }

    @Test func theSameCallWorksOnceThePermissionIsOn() {
        let call = ExtensionWire.HostCall.paste(text: "hi")
        #expect(runner(trusted: false).perform(call, showsUI: true) == .failure(.permissionOff))
        #expect(runner(trusted: true).perform(call, showsUI: true) == .success(nil))
        #expect(effects.pasted == ["hi"])
    }

    @Test(arguments: ["text", nil])
    func selectedTextRepliesWithTheSelection(_ selection: String?) {
        let result = runner(trusted: true, selection: selection).perform(.selectedText, showsUI: true)
        #expect(result == .success(selection))
    }

    @Test func aRunTheUserDidNotStartNeverPastes() {
        let result = runner(trusted: true).perform(.paste(text: "hi"), showsUI: false)
        guard case .failure(.failure) = result else {
            Issue.record("Expected a failure, got \(result)")
            return
        }
        #expect(effects.pasted.isEmpty)
    }

    @Test func permissionSettingsOpenWithoutThePermission() {
        #expect(runner(trusted: false).perform(.openPermissionSettings, showsUI: true) == .success(nil))
        #expect(effects.permissionSettingsOpened == 1)
    }
}
