import Foundation

/// Whether the calculator follows the Mac's number format or always reads and writes English.
enum CalcNumberStyle: String, CaseIterable, Identifiable, Sendable {
    case system
    case english

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: String(localized: "System")
        case .english: String(localized: "English")
        }
    }
}
