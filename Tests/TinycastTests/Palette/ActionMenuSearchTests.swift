import Testing

@testable import Tinycast

extension PaletteSuite {
    @Suite("Action Menu Search")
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

        @Test func filteredSubmenusKeepTheirSectionAndResolveFromTheCurrentMenu() throws {
            let group = PopoverMenuItem.Submenu(
                id: "more",
                content: PopoverMenuContent(
                    header: "More",
                    items: [
                        PopoverMenuItem(title: "Unavailable", icon: .blank, isEnabled: false),
                        PopoverMenuItem(title: "Copy Address", icon: .blank)
                    ]))
            let menu = PopoverMenuContent(items: [
                PopoverMenuItem(title: "Other", icon: .blank),
                PopoverMenuItem(title: "Remove", icon: .blank, sectionTitle: "Manage", startsSection: true),
                PopoverMenuItem(title: "More", icon: .blank, submenu: group)
            ])
            let filtered = menu.matching(ActionMenuSearchQuery("more")).content
            #expect(filtered.items.map(\.title) == ["More"])
            #expect(filtered.items.first?.sectionTitle == "Manage")
            let child = try #require(filtered.submenu(at: ["more"]))
            #expect(child.items.map(\.isSelectable) == [false, true])
            #expect(
                child.matching(ActionMenuSearchQuery("addr")).content.items.map(\.title) == ["Copy Address"])

            let updated = PopoverMenuContent(items: [
                PopoverMenuItem(title: "More", icon: .blank, isEnabled: false, submenu: group)
            ])
            #expect(updated.submenu(at: ["more"]) == nil)
        }
    }
}
