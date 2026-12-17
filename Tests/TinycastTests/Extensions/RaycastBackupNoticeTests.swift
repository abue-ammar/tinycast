import SwiftUI
import Testing

@testable import Tinycast

@MainActor
struct RaycastBackupNoticeTests {
    @Test func disabledExtensionsShowNeitherPillNorDialog() async throws {
        let channel = try ScratchDefaults()
        let settings = AppSettings(defaults: channel.defaults, domain: channel.name)
        let pill = NSHostingView(
            rootView: RaycastBackupNotice.Pill {}
                .environment(settings)
                .defaultAppStorage(channel.defaults))
        pill.layoutSubtreeIfNeeded()
        #expect(pill.fittingSize.width == 0)
        settings.extensionsEnabled = true
        pill.layoutSubtreeIfNeeded()
        #expect(pill.fittingSize.width > 0)
        settings.extensionsEnabled = false
        pill.layoutSubtreeIfNeeded()
        #expect(pill.fittingSize.width == 0)
        await RaycastBackupNotice.show(
            enabled: settings.extensionsEnabled, defaults: channel.defaults,
            present: { request in
                Issue.record("Disabled extensions presented a notice")
                return request.cancelIndex
            }, openGuide: { Issue.record("Disabled extensions opened Settings") })
    }

    @Test(arguments: [true, false])
    func returnAndDismissalKeepThePill(pressReturn: Bool) async throws {
        let channel = try ScratchDefaults()
        var guides = 0
        for _ in 0..<2 {
            await RaycastBackupNotice.show(
                enabled: true, defaults: channel.defaults,
                present: { pressReturn ? $0.defaultIndex : $0.cancelIndex },
                openGuide: { guides += 1 })
            #expect(pillIsVisible(in: channel))
        }
        #expect(guides == (pressReturn ? 2 : 0))
    }

    @Test func gotItHidesThePillForThisChannelButAllowsRereading() async throws {
        let channel = try ScratchDefaults()
        let other = try ScratchDefaults()
        #expect(pillIsVisible(in: channel))
        await RaycastBackupNotice.show(
            enabled: true, defaults: channel.defaults,
            present: { request in
                request.actions.firstIndex { $0.title == String(localized: "Got it") }
                    ?? request.cancelIndex
            }, openGuide: { Issue.record("Got it opened Settings") })
        #expect(!pillIsVisible(in: channel))
        #expect(pillIsVisible(in: other))

        var openedGuide = false
        await RaycastBackupNotice.show(
            enabled: true, defaults: channel.defaults, present: { $0.defaultIndex },
            openGuide: { openedGuide = true })
        #expect(openedGuide)
        #expect(!pillIsVisible(in: channel))
    }

    private func pillIsVisible(in channel: ScratchDefaults) -> Bool {
        let settings = AppSettings(defaults: channel.defaults, domain: channel.name)
        settings.extensionsEnabled = true
        let pill = RaycastBackupNotice.Pill {}
            .environment(settings)
            .defaultAppStorage(channel.defaults)
        return NSHostingView(rootView: pill).fittingSize.width > 0
    }
}
