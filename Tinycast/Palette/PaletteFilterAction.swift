import Foundation

/// Which header menu ⌘P opens.
enum PaletteFilterAction: Equatable {
    case clipboardFilter
    case fileSearchFilter
    case emojiCategory
    case storeCategory
    case dictionaryScope
    case extensionFilter
    case aiModel
    /// No filter on the header, so the key stays with the search field.
    case ignored

    static func resolve(collapsed: Bool, mode: PaletteMode, hasExtensionFilter: Bool = false) -> Self {
        // The compact bar draws no header controls, so neither filter has a button to hang off.
        guard !collapsed else { return .ignored }
        switch mode {
        case .clipboard: return .clipboardFilter
        case .fileSearch: return .fileSearchFilter
        case .emoji: return .emojiCategory
        case .extensionStore: return .storeCategory
        case .dictionary: return .dictionaryScope
        case .extensionCommand: return hasExtensionFilter ? .extensionFilter : .ignored
        case .ai: return .aiModel
        default: return .ignored
        }
    }
}
