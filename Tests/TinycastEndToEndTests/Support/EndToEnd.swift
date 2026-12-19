import AppKit
import Testing
import XCUIAutomation

// Every suite shares the Mac’s keyboard and one application bundle.
@Suite(.serialized, .enabled(if: EndToEnd.isSelected, "Run UI tests separately to take desktop focus."))
struct DesktopTests {}

enum Launch: String, Sendable {
    case onboarding, compact, expanded

    static var palettes: [Self] {
        // The editor forwards one Swift Testing case to Xcode at a time.
        if let value = ProcessInfo.processInfo.environment["TINYCAST_UI_LAYOUT"],
            let layout = Self(rawValue: value)
        {
            return [layout]
        }
        return [.compact, .expanded]
    }
}

enum EndToEnd {
    static let bundleID = "com.abueammar.tinycast.dev.e2e"
    static let testCommandEscape = ProcessInfo.processInfo.environment["TINYCAST_TEST_COMMAND_ESCAPE"] == "1"
    static let testClipboard = ProcessInfo.processInfo.environment["TINYCAST_TEST_CLIPBOARD"] == "1"
    static let helloPath = ProcessInfo.processInfo.environment["TINYCAST_TEST_HELLO_BUNDLE"]

    static var isSelected: Bool {
        #if SWIFT_PACKAGE
            // VS Code passes a filter for each target even when the user chooses Run All.
            let arguments = CommandLine.arguments
            let filters = zip(arguments, arguments.dropFirst()).compactMap { option, value in
                option == "--filter" ? value : nil
            }
            return !filters.isEmpty && filters.allSatisfy { $0.hasPrefix("TinycastEndToEnd") }
        #else
            true
        #endif
    }

    @MainActor
    static func run(
        _ launch: Launch, preferences: [String: String] = [:],
        prepare: (URL) throws -> Void = { _ in },
        _ steps: @MainActor (Desktop) async throws -> Void
    ) async throws {
        #if SWIFT_PACKAGE
            // Only Xcode supplies the signed target application and the UI automation session.
            try await runInXcode(launch)
        #else
            let files = FileManager.default
            let home = files.temporaryDirectory.appending(
                path: UUID().uuidString, directoryHint: .isDirectory)
            try files.createDirectory(at: home, withIntermediateDirectories: true)
            defer { try? files.removeItem(at: home) }

            let support = home.appending(path: "Library/Application Support/\(bundleID)")
            try files.createDirectory(at: support, withIntermediateDirectories: true)
            // A fresh cache keeps the exchange rate download out of desktop tests.
            let cache = home.appending(path: "Library/Caches/\(bundleID)")
            try files.createDirectory(at: cache, withIntermediateDirectories: true)
            let rates =
                #"{"base":"USD","rates":{"BTC":0.00001},"fetchedAt":\#(Date().timeIntervalSinceReferenceDate)}"#
            try Data(rates.utf8).write(to: cache.appending(path: "currency-rates.json"))
            if launch != .onboarding { try Data().write(to: support.appending(path: "onboarded")) }
            try prepare(support)

            let app = XCUIApplication()
            try #require(app.state == .notRunning)
            try #require(resetPreferences())
            let previous = NSWorkspace.shared.frontmostApplication
            defer {
                app.terminate()
                #expect(resetPreferences())
                previous?.activate()
            }
            for key in ["CFFIXED_USER_HOME", "HOME", "ZDOTDIR"] {
                app.launchEnvironment[key] = home.path
            }
            app.launchArguments = [
                "-AppleLanguages", "(en)", "-animationsEnabled", "NO", "-automaticallyCheckForUpdates", "NO",
                "-iCloudSyncEnabled", "NO", "-fileSearchEnabled", "NO",
                "-appleShortcutsEnabled", "NO", "-calendarEnabled", "NO",
                "-compactMode", launch == .compact ? "YES" : "NO"
            ]
            if preferences["clipboardEnabled"] == nil { app.launchArguments += ["-clipboardEnabled", "NO"] }
            for (key, value) in preferences { app.launchArguments += ["-\(key)", value] }
            app.launch()
            let desktop = Desktop(app: app, home: home, support: support)
            if launch != .onboarding {
                try desktop.search().requireText("")
                let menu = app.buttons["palette.menu"]
                if launch == .compact {
                    try menu.requireGone()
                } else {
                    try menu.requireVisible()
                }
            }
            try await steps(desktop)
        #endif
    }

    #if SWIFT_PACKAGE
        @concurrent
        private static func runInXcode(_ launch: Launch) async throws {
            let test = try #require(Test.current)
            let id = test.id
            let path = ([id.moduleName] + id.nameComponents).joined(separator: "/")
            let files = FileManager.default
            let bundle = files.temporaryDirectory.appending(path: "\(UUID().uuidString).xcresult")
            defer { try? files.removeItem(at: bundle) }

            try await execute(
                "/usr/bin/xcodebuild",
                [
                    "test", "-project", "Tinycast.xcodeproj", "-scheme", "TinycastEndToEnd",
                    "-destination", "platform=macOS,arch=arm64", "-derivedDataPath", "build/DerivedData",
                    "-parallel-testing-enabled", "NO", "-only-testing:\(path)", "-resultBundlePath",
                    bundle.path,
                    "-quiet"
                ], launch: launch)

            // A filter that matches no tests can still give xcodebuild a successful exit.
            let report = bundle.appendingPathExtension("json")
            defer { try? files.removeItem(at: report) }
            try Data().write(to: report)
            let output = try FileHandle(forWritingTo: report)
            defer { try? output.close() }
            try await execute(
                "/usr/bin/xcrun",
                [
                    "xcresulttool", "get", "test-results", "tests", "--path", bundle.path
                ], output: output)
            let result = try JSONDecoder().decode(Report.self, from: Data(contentsOf: report))
            let cases = result.testNodes.flatMap(\.cases)
            try #require(cases.count == 1, "Expected Xcode to run \(path)")
            let run = cases[0]
            #expect(run.nodeIdentifier == id.nameComponents.joined(separator: "/"))
            #expect(run.result == "Passed")
            if test.isParameterized {
                let arguments = (run.children ?? []).filter { $0.nodeType == "Arguments" }
                #expect(arguments.map(\.name) == [".\(launch.rawValue)"])
            }
        }

        private struct Report: Decodable {
            let testNodes: [Node]

            struct Node: Decodable {
                let nodeType: String
                let name: String
                let nodeIdentifier: String?
                let result: String?
                let children: [Node]?

                var cases: [Self] {
                    nodeType == "Test Case" ? [self] : (children ?? []).flatMap(\.cases)
                }
            }
        }

        private static func execute(
            _ tool: String, _ arguments: [String], launch: Launch? = nil, output: FileHandle = .standardOutput
        ) async throws {
            let process = Process()
            process.executableURL = URL(filePath: tool)
            process.arguments = arguments
            if let launch {
                var environment = ProcessInfo.processInfo.environment
                environment["TEST_RUNNER_TINYCAST_UI_LAYOUT"] = launch.rawValue
                if testCommandEscape { environment["TEST_RUNNER_TINYCAST_TEST_COMMAND_ESCAPE"] = "1" }
                if testClipboard { environment["TEST_RUNNER_TINYCAST_TEST_CLIPBOARD"] = "1" }
                if let helloPath { environment["TEST_RUNNER_TINYCAST_TEST_HELLO_BUNDLE"] = helloPath }
                process.environment = environment
            }
            process.standardOutput = output
            let status: Int32 = try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { waiter in
                    process.terminationHandler = { child in
                        waiter.resume(returning: child.terminationStatus)
                    }
                    do {
                        try Task.checkCancellation()
                        try process.run()
                        if Task.isCancelled, process.isRunning { process.terminate() }
                    } catch { waiter.resume(throwing: error) }
                }
            } onCancel: {
                if process.isRunning { process.terminate() }
            }
            try Task.checkCancellation()
            try #require(status == 0, "\(tool) failed. See the test output for details.")
        }
    #else
        // cfprefsd can retain the test bundle's defaults across temporary homes.
        private static func resetPreferences() -> Bool {
            guard let defaults = UserDefaults(suiteName: bundleID) else { return false }
            defaults.removePersistentDomain(forName: bundleID)
            return CFPreferencesAppSynchronize(bundleID as CFString)
        }
    #endif
}
