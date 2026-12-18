import Foundation

nonisolated enum OpenCodeCatalogService {
    private struct PluginList: Decodable {
        struct Plugin: Decodable {}

        let data: [Plugin]
    }

    private static let pollInterval = Duration.milliseconds(50)

    static func models(
        executable: URL, workspace: URL, environment: [String: String],
        timeout: Duration = .seconds(30)
    ) async throws -> [InstalledAIModel] {
        let server = try OpenCodeServer(
            executable: executable, workspace: workspace, environment: environment)
        defer { server.stop() }
        return try await withThrowingTaskGroup(of: [InstalledAIModel].self) { group in
            defer { group.cancelAll() }
            group.addTask {
                try await withTaskCancellationHandler {
                    try await models(from: server)
                } onCancel: {
                    server.stop()
                }
            }
            group.addTask {
                try await Task.sleep(for: timeout)
                throw URLError(.timedOut)
            }
            guard let models = try await group.next() else { throw CancellationError() }
            return models
        }
    }

    /// OpenCode answers before its plugins load, and the models come from those plugins.
    private static func models(from server: OpenCodeServer) async throws -> [InstalledAIModel] {
        let url = try await server.url()
        let plugins = url.appending(path: "api/plugin")
        while try await JSONDecoder().decode(PluginList.self, from: server.get(plugins)).data.isEmpty {
            try await Task.sleep(for: pollInterval)
        }
        let catalog = try await server.get(url.appending(path: "api/model"))
        return InstalledAIModel.openCodeCatalog(String(bytes: catalog, encoding: .utf8) ?? "")
    }
}
