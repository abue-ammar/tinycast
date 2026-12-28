import Foundation
import Testing

@testable import Tinycast

extension ExtensionsSuite.Runtime {
    @MainActor
    @Suite("Launcher widget")
    struct ExtensionWidgetTests {
        private let scratch: ScratchDirectory
        private let bundle: ExtensionBundle
        private let interval = ExtensionManifest.Interval(seconds: 60)

        init() throws {
            scratch = try ScratchDirectory("widget")
            let command = ExtensionManifest.Command(
                name: "show", title: "Show", mode: .view, widget: .init(interval: interval))
            let manifest = ExtensionManifest(
                api: .current, id: "sample", name: "Sample", version: "1.0.0", description: "Tasks",
                author: .init(name: "Test", github: "test"), categories: ["test"],
                icon: .init(symbol: "star.fill", tint: .blue), permissions: [], preferences: [],
                commands: [command])
            bundle = ExtensionBundle(
                url: scratch.url, location: scratch.url, manifest: manifest, origin: .store, iconStamp: 0)
        }

        private func queuedRun() -> ExtensionSession {
            let start = ExtensionWire.Start(
                api: .current, command: "show", reason: .widget, preferences: [:], dataFolder: scratch.url,
                locale: "en-US", appearance: .light)
            return ExtensionSession(
                extensionID: bundle.id, executable: bundle.executableURL, start: start,
                perform: { _ in .reply(.failure(.foregroundRequired)) })
        }

        @Test(arguments: [
            #""mode":"no-view","widget":{"interval":"1m"}"#,
            #""mode":"view","widget":{"interval":"1s"}"#,
            #""mode":"view","interval":"1m","widget":{"interval":"1m"}"#,
            #""mode":"view","widget":{"interval":"1m"},"arguments":[{"name":"x","title":"X","required":true}]"#
        ])
        func malformedPackedWidgetsAreRejectedBeforeLaunch(_ fields: String) throws {
            let package = scratch.url.appending(path: "sample.tcext")
            let resources = package.appending(path: "Contents/Resources")
            try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(bundle.manifest)
            var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            let command = Data(#"{"name":"show","title":"Show",\#(fields)}"#.utf8)
            json["commands"] = [try JSONSerialization.jsonObject(with: command)]
            try JSONSerialization.data(withJSONObject: json).write(
                to: resources.appending(path: "extension.json"))
            #expect(throws: CocoaError.self) { try ExtensionBundle.load(at: package, origin: .store) }
        }

        @Test func visibilityReusesFreshRowsAndDismissalCancelsPendingWork() throws {
            var date = Date(timeIntervalSince1970: 100)
            var launches = 0
            let state = ExtensionWidgetSession(bundle: bundle, interval: interval, now: { date }) {
                launches += 1
                return queuedRun()
            }
            state.refresh()
            #expect(launches == 0)
            state.setVisible(true)
            state.refresh()
            #expect(launches == 1)
            let first = try #require(state.run)
            let rows = try ExtensionUI.Widget(rows: [.init(id: "one", title: "First")])
            first.onWidget?(rows)
            #expect(state.snapshot?.updated == date)
            state.setVisible(false)
            date.addTimeInterval(59)
            state.setVisible(true)
            #expect(launches == 1)
            state.setVisible(false)
            date.addTimeInterval(1)
            state.setVisible(true)
            #expect(launches == 2)
            let pending = try #require(state.run)
            let late = try #require(pending.onWidget)
            state.setVisible(false)
            #expect(pending.state == .gone)
            late(try .init(rows: []))
            #expect(state.snapshot?.rows == rows.rows)
            state.invalidate()
            #expect(state.snapshot == nil)
            #expect(launches == 2)
        }

        @Test func failedRefreshRetriesAndAccountChangesRejectOldReplies() throws {
            var allowed = false
            let state = ExtensionWidgetSession(bundle: bundle, interval: interval) {
                allowed ? queuedRun() : nil
            }
            state.setVisible(true)
            #expect(state.failed)
            allowed = true
            state.refresh()
            let first = try #require(state.run)
            let data = try ExtensionUI.Widget(rows: [.init(id: "one", title: "Private")])
            first.onWidget?(data)
            #expect(state.snapshot?.rows == data.rows)
            state.refresh()
            let previous = try #require(state.run)
            let late = try #require(previous.onWidget)
            state.invalidate()
            #expect(state.snapshot == nil)
            #expect(previous.state == .gone)
            let current = try #require(state.run)
            late(data)
            #expect(state.snapshot == nil)
            #expect(state.run === current)
            current.onWidget?(nil)
            #expect(state.failed)
            #expect(state.snapshot == nil)
            state.refresh()
            let retry = try #require(state.run)
            retry.onWidget?(try .init(rows: []))
            #expect(state.snapshot?.rows == [])
            #expect(!state.failed)
            state.setVisible(false)
        }
    }
}
