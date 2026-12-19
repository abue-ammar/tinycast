import Foundation
import Testing

@testable import Tinycast

extension UninstallSuite {
    @MainActor
    @Suite("Coordinator")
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
            var messages: [String] = []
            var busyAtQuit: [Bool] = []

            let operation = UninstallOperation(
                confirm: { _, message in
                    events.append("confirm")
                    #expect(
                        message
                            == "1 item (\(MeasuredSize.zero.formatted)) will be moved to the Trash, where you can put it back."
                    )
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
                },
                showMessage: { message in
                    events.append("message")
                    messages.append(message)
                })

            await operation.perform(app: app, items: selected, isRunning: false, session: session) { report in
                events.append("report")
                #expect(report.trashed == selected)
                #expect(!session.isTrashing)
            }

            let shouldMove = confirmed && quitSucceeded
            let expectedEvents =
                confirmed
                ? ["confirm", "quit"] + (shouldMove ? ["trash", "report", "message"] : ["notice"])
                : ["confirm"]
            #expect(events == expectedEvents)
            #expect(quitBundleIDs == (confirmed ? [bundleID] : []))
            #expect(quitInstallations == (confirmed ? [installation] : []))
            #expect(busyAtQuit == (confirmed ? [true] : []))
            #expect(moved == (shouldMove ? selected : []))
            #expect(notices == (confirmed && !quitSucceeded ? ["Nothing Was Moved"] : []))
            #expect(
                messages == (shouldMove ? ["Moved 1 item to the Trash · \(MeasuredSize.zero.formatted)"] : [])
            )
            #expect(!session.isTrashing)
        }
    }
}
