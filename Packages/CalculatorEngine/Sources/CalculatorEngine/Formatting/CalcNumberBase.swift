enum CalcNumberBase: Int, Sendable {
    case binary = 2
    case octal = 8
    case decimal = 10
    case hexadecimal = 16

    init?(name: String) {
        switch name {
        case "bin", "binary": self = .binary
        case "oct", "octal": self = .octal
        case "dec", "decimal": self = .decimal
        case "hex", "hexadecimal": self = .hexadecimal
        default: return nil
        }
    }

    var name: String {
        switch self {
        case .binary: String(localized: "Binary", bundle: .module)
        case .octal: String(localized: "Octal", bundle: .module)
        case .decimal: String(localized: "Decimal", bundle: .module)
        case .hexadecimal: String(localized: "Hexadecimal", bundle: .module)
        }
    }

    var prefix: String {
        switch self {
        case .binary: "0b"
        case .octal: "0o"
        case .decimal: ""
        case .hexadecimal: "0x"
        }
    }
}
