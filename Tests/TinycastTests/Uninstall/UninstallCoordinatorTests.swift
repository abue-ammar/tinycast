import Foundation
import Testing

@testable import Tinycast

@MainActor
struct UninstallCoordinatorTests {
    private let installation = URL(filePath: "/Applications/Fixture.app", directoryHint: .isDirectory)
    private let bundleID = "com.tinycast.uninstall-fixture"
    private let session = UninstallSession()

    @Test(arguments: [false, true], [false, true])
    func confirmationAndQuittingGateTrash(confirmed: Bool, quitSucceeded: Bool) async {
        let app = AppEntry(
            id: installation.path, name: "Fixture", url: installation, bundleID: bundleID,
            kind: .application)
        let selected = [
            UninstallCandidate(
                path: installation.path, name: "Fixture", locationLabel: "/Applications",
                evidence: .bundle, isDirectory: true, size: .zero, protection: .removable)
        ]
        var events: [String] = []
        var quitBundleIDs: [String] = []
        var quitInstallations: [URL] = []
        var moved: [UninstallCandidate] = []
        var notices: [String] = []
        var busyAtQuit: [Bool] = []

        let operation = UninstallOperation(
            confirm: { _, _ in
                events.append("confirm")
                return confirmed
            },
            quit: { bundleID, installation in
                events.append("quit")
                quitBundleIDs.append(bundleID)
                quitInstallations.append(installation)
                busyAtQuit.append(session.isTrashing)
                return quitSucceeded
            },
            moveToTrash: { items in
                events.append("trash")
                moved = items
                return UninstallReport(trashed: items, failed: [])
            },
            showNotice: { title, _ in
                events.append("notice")
                notices.append(title)
            })

        let report = await operation.perform(app: app, items: selected, isRunning: false, session: session)

        let shouldMove = confirmed && quitSucceeded
        #expect(events == (confirmed ? ["confirm", "quit", shouldMove ? "trash" : "notice"] : ["confirm"]))
        #expect(quitBundleIDs == (confirmed ? [bundleID] : []))
        #expect(quitInstallations == (confirmed ? [installation] : []))
        #expect(busyAtQuit == (confirmed ? [true] : []))
        #expect(moved == (shouldMove ? selected : []))
        #expect(notices == (confirmed && !quitSucceeded ? ["Nothing Was Moved"] : []))
        #expect((report != nil) == shouldMove)
        #expect(!session.isTrashing)
    }
}
