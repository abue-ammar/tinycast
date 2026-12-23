import Foundation

/// One `UserKeyMapping` entry, usages packed as `page << 32 | usage` the way IOKit stores them.
struct HIDKeyMapping: Hashable, Codable, Sendable {
    let source: UInt64
    let destination: UInt64

    static let sourceKey = "HIDKeyboardModifierMappingSrc"
    static let destinationKey = "HIDKeyboardModifierMappingDst"

    init(source: UInt64, destination: UInt64) {
        self.source = source
        self.destination = destination
    }

    init?(dictionary: [String: Any]) {
        guard let source = Self.usage(dictionary[Self.sourceKey]),
            let destination = Self.usage(dictionary[Self.destinationKey])
        else { return nil }
        self.init(source: source, destination: destination)
    }

    var dictionary: [String: Any] {
        [Self.sourceKey: NSNumber(value: source), Self.destinationKey: NSNumber(value: destination)]
    }

    static func mappings(from value: Any?) -> [HIDKeyMapping] {
        (value as? [Any] ?? []).compactMap { ($0 as? [String: Any]).flatMap(HIDKeyMapping.init) }
    }

    // Property lists hand back NSNumber; a hand-built dictionary may hold plain integers.
    private static func usage(_ value: Any?) -> UInt64? {
        switch value {
        case let number as NSNumber: return number.uint64Value
        case let integer as Int: return UInt64(exactly: integer)
        case let integer as UInt64: return integer
        default: return nil
        }
    }
}
