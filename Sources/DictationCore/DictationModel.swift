import Foundation

public enum DictationModel: String, CaseIterable, Identifiable, Codable, Sendable {
    public struct ParakeetConfiguration: Sendable {
        public let joint: String
        public let blankToken: Int
        public let encoderUsesGPU: Bool
    }
    public enum Family: String, CaseIterable, Identifiable, Sendable {
        case parakeet = "Parakeet", qwen = "Qwen"
        public var id: Self { self }
    }
    case redux
    case ultra
    case qwenSmall = "qwen-0.6b"
    case qwenLarge = "qwen-1.7b"

    public var id: Self { self }
    public var family: Family {
        switch self {
        case .ultra, .redux: .parakeet
        case .qwenSmall, .qwenLarge: .qwen
        }
    }
    public var isQwen: Bool { family == .qwen }
    public var parakeetConfiguration: ParakeetConfiguration? {
        switch self {
        case .ultra, .redux:
            .init(joint: "JointDecisionv3", blankToken: 8192, encoderUsesGPU: self == .redux)
        case .qwenSmall, .qwenLarge: nil
        }
    }
    public var folderName: String { isQwen ? rawValue : "parakeet-\(rawValue)" }
    public var approximateInstalledMegabytes: Int {
        switch self {
        case .ultra: 632
        case .redux: 220
        case .qwenSmall: 940
        case .qwenLarge: 2352
        }
    }

    public var components: Set<String> {
        if isQwen { return ["encoder.mlmodelc", "decoder.mlmodelc", "embedding.mlmodelc", "config.json"] }
        guard let configuration = parakeetConfiguration else { return [] }
        return [
            "Preprocessor.mlmodelc", "Encoder.mlmodelc", "Decoder.mlmodelc",
            configuration.joint + ".mlmodelc", "parakeet_vocab.json"
        ]
    }

    public var requiredFiles: Set<String> { components.union(isQwen ? ["vocab.json", "merges.txt"] : []) }

    public var repository: String {
        switch self {
        case .ultra, .redux: "FluidInference/\(folderName)-coreml"
        case .qwenSmall: "UniMocha/Qwen3-ASR-0.6B-CoreML-INT8"
        case .qwenLarge: "UniMocha/Qwen3-ASR-1.7B-CoreML-INT8"
        }
    }

    public var revision: String {
        switch self {
        case .ultra: "95eaa59a39d4394f047a4dc5cce480388a60d1b6"
        case .redux: "8c5ef97a29cd120dc76b354b3f22b7fec3b486f9"
        case .qwenSmall: "27b7a26835d7c2cd1cf774b4c490eb5519ca71a0"
        case .qwenLarge: "06312fbac1383cd22e1000c28b017634e03251a2"
        }
    }
}
