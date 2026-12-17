import Foundation

struct FlightNumber: Hashable, Sendable, SettingsFileRawValue {
    let rawValue: String

    init?(rawValue: String) {
        guard rawValue.utf8.count <= 40 else { return nil }
        let compact = rawValue.filter { !$0.isWhitespace }
        guard compact.allSatisfy(\.isASCII) else { return nil }
        let number = compact.uppercased()
        guard number.wholeMatch(of: /(?:[A-Z0-9]{2}|[A-Z]{3})[0-9]{1,4}[A-Z]?/) != nil else {
            return nil
        }
        self.rawValue = number
    }
}
