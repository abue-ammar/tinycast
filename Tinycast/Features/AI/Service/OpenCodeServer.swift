import Foundation

/// A private `opencode serve`, which exits once the stdin it was started with closes.
nonisolated final class OpenCodeServer: Sendable {
    private struct Ready: Decodable {
        let url: URL
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.connectionProxyDictionary = [:]
        return URLSession(configuration: configuration)
    }()

    private let process: Process
    private let input: FileHandle
    private let output: FileHandle
    private let authorization: String

    init(executable: URL, workspace: URL, environment: [String: String]) throws {
        try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
        let password = UUID().uuidString + UUID().uuidString
        authorization = "Basic " + Data("opencode:\(password)".utf8).base64EncodedString()
        let stdin = Pipe()
        let stdout = Pipe()
        input = stdin.fileHandleForWriting
        output = stdout.fileHandleForReading
        process = Process()
        process.executableURL = executable
        process.arguments = ["serve", "--stdio", "--port", "0"]
        process.currentDirectoryURL = workspace
        process.environment = environment.merging(["OPENCODE_PASSWORD": password]) { _, new in new }
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice
        try process.run()
    }

    func url() async throws -> URL {
        for try await line in output.bytes.lines {
            if let ready = try? JSONDecoder().decode(Ready.self, from: Data(line.utf8)) {
                return ready.url
            }
        }
        throw URLError(.cannotConnectToHost)
    }

    func get(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue(authorization, forHTTPHeaderField: "Authorization")
        let (data, response) = try await Self.session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        return data
    }

    func stop() {
        try? input.close()
        if process.isRunning { process.terminate() }
    }
}
