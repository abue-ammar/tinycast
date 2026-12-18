import AppKit
import Testing
import XCUIAutomation

enum EndToEnd {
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
    static func run(_ steps: (XCUIApplication) throws -> Void) async throws {
        #if SWIFT_PACKAGE
            // Only Xcode supplies the signed target application and the UI automation session.
            try await runInXcode()
        #else
            let files = FileManager.default
            let home = files.temporaryDirectory.appending(
                path: UUID().uuidString, directoryHint: .isDirectory)
            try files.createDirectory(at: home, withIntermediateDirectories: true)
            defer { try? files.removeItem(at: home) }

            let app = XCUIApplication()
            try #require(app.state == .notRunning)
            let previous = NSWorkspace.shared.frontmostApplication
            defer {
                app.terminate()
                previous?.activate()
            }
            app.launchEnvironment["CFFIXED_USER_HOME"] = home.path
            app.launchArguments = [
                "-AppleLanguages", "(en)", "-animationsEnabled", "NO", "-automaticallyCheckForUpdates", "NO",
                "-clipboardEnabled", "NO", "-iCloudSyncEnabled", "NO"
            ]
            app.launch()
            try steps(app)
        #endif
    }

    #if SWIFT_PACKAGE
        @concurrent
        private static func runInXcode() async throws {
            let id = try #require(Test.current?.id)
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
                ])

            // A filter that matches no tests can still give xcodebuild a successful exit.
            let report = bundle.appendingPathExtension("json")
            defer { try? files.removeItem(at: report) }
            try Data().write(to: report)
            let output = try FileHandle(forWritingTo: report)
            defer { try? output.close() }
            try await execute(
                "/usr/bin/xcrun",
                [
                    "xcresulttool", "get", "test-results", "summary", "--path", bundle.path
                ], output: output)
            let result = try JSONDecoder().decode(Summary.self, from: Data(contentsOf: report))
            #expect(result.passedTests == 1, "Expected Xcode to run \(path)")
        }

        private struct Summary: Decodable {
            let passedTests: Int
        }

        private static func execute(
            _ tool: String, _ arguments: [String], output: FileHandle = .standardOutput
        ) async throws {
            let process = Process()
            process.executableURL = URL(filePath: tool)
            process.arguments = arguments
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
    #endif
}
