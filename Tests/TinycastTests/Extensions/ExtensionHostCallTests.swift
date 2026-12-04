import Foundation
import Testing

@testable import Tinycast

@MainActor
struct ExtensionHostCallTests {
    private final class Effects {
        var pasted: [String] = []
        var selectionReads = 0
        var permissionSettingsOpened = 0
        var settingsOpened: [String] = []
        var launches: [(command: ExtensionCommandID, context: String?, inBackground: Bool)] = []
        var subtitles: [ExtensionCommandID: String?] = [:]
        var invalidated: [ExtensionCommandID] = []
    }

    private static let caller = ExtensionCommandID(extensionID: "hello", command: "log-run")
    private let effects = Effects()

    private func runner(
        trusted: Bool, selection: String? = nil, launches: Bool = true
    ) -> ExtensionHostCallRunner {
        ExtensionHostCallRunner(
            closePalette: {},
            openPermissionSettings: { [effects] in effects.permissionSettingsOpened += 1 },
            openSettings: { [effects] in effects.settingsOpened.append($0) },
            launch: { [effects] in
                effects.launches.append(($0, $1, $2))
                return launches
            },
            setSubtitle: { [effects] in effects.subtitles[$0] = $1 },
            invalidateMenuBar: { [effects] in
                effects.invalidated.append($0)
                return $0.command == "clock"
            },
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
        let result = runner(trusted: false, selection: "text").perform(call, from: Self.caller, showsUI: true)
        #expect(result == .failure(.permissionOff))
        #expect(effects.pasted.isEmpty)
        #expect(effects.selectionReads == 0)
    }

    @Test func theSameCallWorksOnceThePermissionIsOn() {
        let call = ExtensionWire.HostCall.paste(text: "hi")
        #expect(
            runner(trusted: false).perform(call, from: Self.caller, showsUI: true) == .failure(.permissionOff)
        )
        #expect(runner(trusted: true).perform(call, from: Self.caller, showsUI: true) == .success(nil))
        #expect(effects.pasted == ["hi"])
    }

    @Test(arguments: ["text", nil])
    func selectedTextRepliesWithTheSelection(_ selection: String?) {
        let result = runner(trusted: true, selection: selection).perform(
            .selectedText, from: Self.caller, showsUI: true)
        #expect(result == .success(selection))
    }

    @Test func aRunTheUserDidNotStartNeverPastes() {
        let result = runner(trusted: true).perform(.paste(text: "hi"), from: Self.caller, showsUI: false)
        guard case .failure(.failure) = result else {
            Issue.record("Expected a failure, got \(result)")
            return
        }
        #expect(effects.pasted.isEmpty)
    }

    @Test func permissionSettingsOpenWithoutThePermission() {
        #expect(
            runner(trusted: false).perform(.openPermissionSettings, from: Self.caller, showsUI: true)
                == .success(nil))
        #expect(effects.permissionSettingsOpened == 1)
    }

    @Test func settingsOpenOnTheCallersPage() {
        #expect(
            runner(trusted: false).perform(.openSettings, from: Self.caller, showsUI: true) == .success(nil))
        #expect(effects.settingsOpened == ["hello"])
    }

    @Test func aLaunchNamesACommandOfTheCallersExtension() {
        let call = ExtensionWire.HostCall.launch(command: "clock", context: "{}", inBackground: true)
        #expect(runner(trusted: false).perform(call, from: Self.caller, showsUI: false) == .success(nil))
        #expect(
            effects.launches.map(\.command) == [ExtensionCommandID(extensionID: "hello", command: "clock")])
        #expect(effects.launches.map(\.context) == ["{}"])
    }

    @Test func aRunTheUserDidNotStartLaunchesOnlyInTheBackground() {
        let call = ExtensionWire.HostCall.launch(command: "greet", context: nil, inBackground: false)
        let result = runner(trusted: false).perform(call, from: Self.caller, showsUI: false)
        guard case .failure(.failure) = result else {
            Issue.record("Expected a failure, got \(result)")
            return
        }
        #expect(effects.launches.isEmpty)
    }

    @Test func aLaunchThatCannotRunFails() {
        let call = ExtensionWire.HostCall.launch(command: "missing", context: nil, inBackground: true)
        let result = runner(trusted: false, launches: false).perform(call, from: Self.caller, showsUI: true)
        guard case .failure(.failure) = result else {
            Issue.record("Expected a failure, got \(result)")
            return
        }
    }

    @Test(arguments: ["Runs: 3", nil])
    func aSubtitleIsTheCallersOwn(_ subtitle: String?) {
        let result = runner(trusted: false).perform(.setSubtitle(subtitle), from: Self.caller, showsUI: false)
        #expect(result == .success(nil))
        #expect(effects.subtitles == [Self.caller: subtitle])
    }

    @Test(arguments: [nil, "clock"] as [String?])
    func invalidationTargetsTheCallersOwnExtension(_ name: String?) {
        let result = runner(trusted: false).perform(
            .invalidateMenuBar(command: name), from: Self.caller, showsUI: false)
        #expect(
            effects.invalidated == [
                .init(extensionID: Self.caller.extensionID, command: name ?? Self.caller.command)
            ])
        if name == "clock" {
            #expect(result == .success(nil))
        } else {
            #expect(result == .failure(.failure(message: "log-run has no menu bar snapshot.")))
        }
    }
}
