import Foundation

public nonisolated enum DictationWire {
    public static let sampleRate = 16_000
    public static let maximumSamples = sampleRate * 60 * 5
    public static let maximumMessageBytes = 64_000

    public struct Request: Codable, Sendable {
        public let id: UUID
        public let model: DictationModel
        public let directory: URL
        public let sampleCount: Int
        public let language: String?

        public init(id: UUID, model: DictationModel, directory: URL, sampleCount: Int, language: String?) {
            self.id = id
            self.model = model
            self.directory = directory
            self.sampleCount = sampleCount
            self.language = language
        }
    }

    public struct Response: Codable, Sendable {
        public enum Status: String, Codable, Sendable { case ready, result, failed }
        public let id: UUID
        public let status: Status
        public let text: String

        public init(id: UUID, status: Status, text: String = "") {
            self.id = id
            self.status = status
            self.text = text
        }
    }
}
