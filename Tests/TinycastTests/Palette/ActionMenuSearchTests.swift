import Testing

@testable import Tinycast

/// The Actions menu filters with the launcher's own fuzzy matcher.
struct ActionMenuSearchTests {
    @Test func aWhitespaceOnlyQueryIsEmptyAndKeepsEveryAction() {
        let query = ActionMenuSearchQuery("  \n")
        #expect(query.isEmpty)
        #expect(query.score("Paste as Plain Text") != nil)
    }

    @Test func aMeaningfulQueryIsNotEmpty() {
        #expect(!ActionMenuSearchQuery("ptxt").isEmpty)
    }

    @Test func aNonContiguousQueryMatchesFuzzily() {
        #expect(ActionMenuSearchQuery("ptxt").score("Paste as Plain Text") != nil)
    }

    @Test func anUnmatchedActionIsRemoved() {
        #expect(ActionMenuSearchQuery("ptxt").score("Copy to Clipboard") == nil)
    }

    /// The strongest result is what drives the menu's highlight.
    @Test func anExactTitleOutscoresALongerOne() throws {
        let query = ActionMenuSearchQuery("paste")
        let exact = try #require(query.score("Paste"))
        let longer = try #require(query.score("Paste as Plain Text"))
        #expect(exact > longer)
    }

    @Test func matchingIgnoresCaseAndDiacritics() {
        #expect(ActionMenuSearchQuery("resume").score("Résumé") != nil)
    }

    @Test func outerWhitespaceDoesNotAffectMatching() {
        #expect(ActionMenuSearchQuery("  paste  ").score("Paste to Finder") != nil)
    }
}
