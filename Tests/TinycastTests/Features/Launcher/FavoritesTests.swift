import Testing

@testable import Tinycast

extension LauncherSuite {
    @Suite("Favorites")
    struct FavoritesTests {
        @Test(
            arguments: [
                (18, 0, "1"), (19, 1, "2"), (20, 2, "3"), (21, 3, "4"), (23, 4, "5"),
                (22, 5, "6"), (26, 6, "7"), (28, 7, "8"), (25, 8, "9"), (29, 9, "0")
            ] as [(UInt16, Int, Character)])
        func physicalKeySelectsTheSlotWithItsDigit(_ keyCode: UInt16, _ index: Int, _ digit: Character) {
            #expect(FavoriteSlots.index(forKeyCode: keyCode) == index)
            #expect(FavoriteSlots.digit(at: index) == digit)
        }

        @Test func unknownKeyHasNoSlot() {
            #expect(FavoriteSlots.index(forKeyCode: 0) == nil)
        }

        @Test(arguments: [-1, 10])
        func outOfRangeSlotsHaveNoDigit(_ index: Int) {
            #expect(FavoriteSlots.digit(at: index) == nil)
        }
    }
}
