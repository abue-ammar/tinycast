import Foundation
import Testing

@testable import Tinycast

extension AISuite {
    @MainActor
    @Suite("OpenCode Catalog", .timeLimit(.minutes(1)))
    struct OpenCodeCatalogTests {
        private let scratch: ScratchDirectory
        private let stub: NodeScript
        private let reportURL: URL

        init() async throws {
            scratch = try ScratchDirectory("opencode-catalog")
            stub = try await NodeScript("AI/opencode-server-stub.js", in: scratch, named: "opencode")
            reportURL = scratch.url.appending(path: "report.txt")
        }

        @Test func modelsAreReadOnceThePluginsHaveLoaded() async {
            let status = await check(mode: "ready")
            #expect(status.phase == .ready)
            #expect(status.models.map(\.id) == ["zai/glm-4.6"])
            #expect(status.version == "2.4.3")
        }

        @Test func noModelsAfterThePluginsHaveLoadedNeedsASignIn() async {
            #expect(await check(mode: "signedOut").phase == .signInRequired)
        }

        @Test func aServerThatCannotStartDoesNotReadAsSignedOut() async {
            let status = await check(mode: "exits")
            guard case .failed = status.phase else {
                Issue.record("expected a failure, got \(status.phase)")
                return
            }
        }

        @Test func pluginsThatNeverLoadTimeOut() async {
            await #expect(throws: URLError(.timedOut)) {
                try await models(mode: "stuck", timeout: .seconds(1))
            }
        }

        @Test func cancellingTheReadStopsTheServer() async throws {
            let read = Task { try await models(mode: "stuck", timeout: .seconds(30)) }
            try await expectReport("polled")
            read.cancel()
            await #expect(throws: (any Error).self) { try await read.value }
            try await expectReport("stopped")
        }

        @Test func aFinishedReadStopsTheServer() async throws {
            _ = try await models(mode: "ready", timeout: .seconds(30))
            try await expectReport("stopped")
        }

        private func check(mode: String) async -> InstalledAIStatus {
            let manager = InstalledAIManager(supportDirectory: scratch.url)
            let launch = InstalledAILaunch(
                commandPath: stub.executable.path, environment: variables(mode: mode))
            manager.launchSettings = { _ in launch }
            await manager.refresh(kind: .openCode).value
            return manager.status(for: .openCode)
        }

        private func models(mode: String, timeout: Duration) async throws -> [InstalledAIModel] {
            try await OpenCodeCatalogService.models(
                executable: stub.executable, workspace: scratch.url,
                environment: ExecutableLocator.environment(
                    running: stub.executable, adding: variables(mode: mode)),
                timeout: timeout)
        }

        private func variables(mode: String) -> [String: String] {
            ["TC_OPENCODE_STUB_MODE": mode, "TC_OPENCODE_STUB_REPORT": reportURL.path]
        }

        private func expectReport(_ state: String) async throws {
            let deadline = ContinuousClock.now + .seconds(10)
            while report != state, ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(20))
            }
            #expect(report == state)
        }

        private var report: String? {
            try? String(contentsOf: reportURL, encoding: .utf8)
        }
    }
}
