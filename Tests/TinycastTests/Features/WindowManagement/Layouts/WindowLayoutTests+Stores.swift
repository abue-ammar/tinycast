import CoreGraphics
import Foundation
import Testing

@testable import Tinycast

@MainActor
extension WindowManagementSuite.WindowLayoutTests {
    // MARK: The layout library

    @Test func anAddedLayoutIsListedAndFoundFromItsLauncherEntry() throws {
        let scratch = try ScratchDefaults("window-layouts")
        let store = WindowLayoutStore(defaults: scratch.defaults)
        let office = try store.add(Self.layout(entries: [Self.entry()]))
        #expect(store.layouts.map(\.name) == ["Office"])
        let id = try #require(WindowLayout.id(fromEntryID: office.entryID))
        #expect(id == office.id)
        #expect(store.layout(id: id)?.name == "Office")
    }

    @Test func anUpdateLandsAndKeepsTheIdentity() throws {
        let scratch = try ScratchDefaults("window-layouts")
        let store = WindowLayoutStore(defaults: scratch.defaults)
        var office = try store.add(Self.layout(entries: [Self.entry()]))
        office.name = "Desk"
        try store.update(office)
        #expect(store.layouts.map(\.name) == ["Desk"])
        #expect(store.layout(id: office.id) != nil)
    }

    @Test func aDuplicateTakesFreshIdentitiesAndItsFrontmostMarkFollows() throws {
        let scratch = try ScratchDefaults("window-layouts")
        let store = WindowLayoutStore(defaults: scratch.defaults)
        let entries = [Self.entry(), Self.entry(bundleID: "com.example.other")]
        let desk = try store.add(
            WindowLayout(name: "Desk", entries: entries, frontmostEntryID: entries[1].id))
        let copy = try #require(try store.duplicate(id: desk.id))
        #expect(copy.id != desk.id)
        #expect(copy.name == "Desk Copy")
        #expect(copy.entries.first?.id != desk.entries.first?.id)
        #expect(copy.frontmostEntryID == copy.entries[1].id)
    }

    @Test func removingReturnsTheRecordAndAnUnknownIDIsANoOp() throws {
        let scratch = try ScratchDefaults("window-layouts")
        let store = WindowLayoutStore(defaults: scratch.defaults)
        let office = try store.add(Self.layout(entries: [Self.entry()]))
        let copy = try #require(try store.duplicate(id: office.id))
        #expect(store.remove(id: copy.id)?.id == copy.id)
        #expect(store.layouts.count == 1)
        #expect(store.remove(id: UUID()) == nil)
    }

    @Test func committingAnUnchangedLayoutNotifiesNobody() throws {
        let scratch = try ScratchDefaults("window-layouts")
        let store = WindowLayoutStore(defaults: scratch.defaults)
        let office = try store.add(Self.layout(entries: [Self.entry()]))
        var changes = 0
        store.onChange = { _ in changes += 1 }
        try store.update(office)
        #expect(changes == 0)
    }

    @Test(arguments: [
        ("", WindowLayoutValidationError.emptyName), ("   ", .emptyName), ("Bad\0Name", .invalidCharacter)
    ])
    func aNameThatCannotBeShownIsRejected(_ name: String, _ error: WindowLayoutValidationError) throws {
        let scratch = try ScratchDefaults("window-layouts")
        let store = WindowLayoutStore(defaults: scratch.defaults)
        #expect(throws: error) { try store.add(Self.layout(name, entries: [Self.entry()])) }
    }

    @Test func aLayoutWithNoEntriesIsRejected() throws {
        let scratch = try ScratchDefaults("window-layouts")
        let store = WindowLayoutStore(defaults: scratch.defaults)
        #expect(throws: WindowLayoutValidationError.noEntries) {
            try store.add(Self.layout("Empty", entries: []))
        }
    }

    @Test func aDuplicateNameIsRejectedWhateverItsCase() throws {
        let scratch = try ScratchDefaults("window-layouts")
        let store = WindowLayoutStore(defaults: scratch.defaults)
        try store.add(Self.layout("Office", entries: [Self.entry()]))
        #expect(throws: WindowLayoutValidationError.duplicateName) {
            try store.add(Self.layout("OFFICE", entries: [Self.entry()]))
        }
    }

    @Test func aHostileImportKeepsOnlySoundRecordsAndClampsWhatItKeeps() throws {
        let scratch = try ScratchDefaults("window-layouts")
        let store = WindowLayoutStore(defaults: scratch.defaults)
        let shared = UUID()
        let dropped = UUID()
        let kept = store.replace(with: [
            WindowLayout(id: shared, name: "Office", entries: [Self.entry()]),
            WindowLayout(id: shared, name: "Second", entries: [Self.entry()]),
            WindowLayout(name: "office", entries: [Self.entry()]),
            WindowLayout(name: "  ", entries: [Self.entry()]),
            WindowLayout(name: "Empty", entries: []),
            WindowLayout(
                name: "Clamped",
                entries: [
                    Self.entry(width: 9, height: -3, offset: CGPoint(x: .nan, y: 1e12)),
                    WindowLayoutEntry(id: dropped, bundleID: "  ", display: Self.display(1))
                ], frontmostEntryID: dropped)
        ])
        #expect(kept == 2)
        #expect(store.layouts.map(\.name) == ["Clamped", "Office"], "the first of each identity, in order")
        let clamped = try #require(store.layouts.first { $0.name == "Clamped" })
        let entry = try #require(clamped.entries.first)
        #expect(clamped.entries.count == 1, "an entry with no bundle id is dropped")
        #expect(clamped.frontmostEntryID == nil, "a mark on a dropped entry is cleared")
        #expect(entry.widthFraction == 1)
        #expect(entry.heightFraction == 0)
        #expect(entry.offset.x == 0, "a non-finite offset becomes none")
        #expect(entry.offset.y == WindowLayoutEntry.offsetLimit)
    }

    @Test func aReopenedLayoutStoreFindsEveryField() throws {
        let scratch = try ScratchDefaults("window-layouts")
        let stored = try WindowLayoutStore(defaults: scratch.defaults).add(
            WindowLayout(
                name: "Office", iconSymbol: "star", usesPreferredGap: false,
                entries: [Self.entry(width: 0.5, height: 0.25, anchor: .bottomRight)]))
        #expect(WindowLayoutStore(defaults: scratch.defaults).layouts == [stored])
    }

    /// Settings' own process writes the same defaults; the main app's copies adopt them on reload.
    @Test func aLayoutReloadAdoptsAnotherWritersLibraryAndFiresOnlyOnAChange() throws {
        let scratch = try ScratchDefaults("window-layouts")
        let writer = WindowLayoutStore(defaults: scratch.defaults)
        let reader = WindowLayoutStore(defaults: scratch.defaults)
        var changes = 0
        reader.onChange = { _ in changes += 1 }
        try writer.add(Self.layout(entries: [Self.entry()]))
        reader.reload()
        #expect(reader.layouts == writer.layouts)
        reader.reload()
        #expect(changes == 1)
    }

    // MARK: The custom-size library

    @Test func aCustomSizeReloadAdoptsAnotherWritersLibrary() throws {
        let scratch = try ScratchDefaults("window-sizes")
        let writer = CustomWindowSizeStore(defaults: scratch.defaults)
        let reader = CustomWindowSizeStore(defaults: scratch.defaults)
        let size = Self.customSize(width: .init(33.3333, .percent), height: .init(66.6667, .percent))
        try writer.add(size)
        reader.reload()
        #expect(reader.sizes == [size])
    }

    @Test func anAddedCustomSizeIsTrimmedFoundAndReportedOnce() throws {
        let scratch = try ScratchDefaults("window-sizes")
        let store = CustomWindowSizeStore(defaults: scratch.defaults)
        var changes = 0
        store.onChange = { _ in changes += 1 }
        let wide = try store.add(Self.customSize("  Wide  "))
        #expect(wide.name == "Wide")
        #expect(store.size(id: wide.id) == wide)
        #expect(changes == 1)
    }

    @Test(arguments: [
        ("wide", CustomWindowSizeValidationError.duplicateName), ("   ", .emptyName),
        ("Bad\0Name", .invalidCharacter)
    ])
    func aCustomSizeNameIsRefusedWhenUnusable(_ name: String, _ error: CustomWindowSizeValidationError) throws
    {
        let scratch = try ScratchDefaults("window-sizes")
        let store = CustomWindowSizeStore(defaults: scratch.defaults)
        try store.add(Self.customSize("Wide"))
        #expect(throws: error) { try store.add(Self.customSize(name)) }
    }

    @Test func aCustomSizeUpdatesInPlaceKeepsItsOwnNameAndStaysSorted() throws {
        let scratch = try ScratchDefaults("window-sizes")
        let store = CustomWindowSizeStore(defaults: scratch.defaults)
        var edited = try store.add(Self.customSize("Wide"))
        edited.name = "Narrow"
        edited.width = CustomWindowSize.Dimension(40, .percent)
        try store.update(edited)
        #expect(store.sizes == [edited])
        try store.update(edited)
        try store.add(Self.customSize("Alpha"))
        #expect(store.sizes.map(\.name) == ["Alpha", "Narrow"])
    }

    @Test func aCustomSizeRemovalReturnsTheRecordOnce() throws {
        let scratch = try ScratchDefaults("window-sizes")
        let store = CustomWindowSizeStore(defaults: scratch.defaults)
        let wide = try store.add(Self.customSize("Wide"))
        #expect(store.remove(id: wide.id) == wide)
        #expect(store.remove(id: wide.id) == nil)
    }

    @Test func aCustomSizeImportDropsBadRecordsAndClampsTheRest() throws {
        let scratch = try ScratchDefaults("window-sizes")
        let store = CustomWindowSizeStore(defaults: scratch.defaults)
        var outOfRange = Self.customSize("Imported")
        outOfRange.width.value = 0
        outOfRange.height.value = 400
        outOfRange.height.unit = .percent
        outOfRange.offset.x = -99_999
        let count = store.replace(with: [
            outOfRange, CustomWindowSize(id: outOfRange.id, name: "Twin"), Self.customSize(""),
            Self.customSize("imported")
        ])
        #expect(count == 1, "duplicate ids, empty names and duplicate names drop")
        #expect(store.sizes.first?.width.value == 1)
        #expect(store.sizes.first?.height.value == 100)
        #expect(store.sizes.first?.offset.x == -4000)
    }

    @Test func aReopenedCustomSizeStoreFindsEveryField() throws {
        let scratch = try ScratchDefaults("window-sizes")
        let stored = try CustomWindowSizeStore(defaults: scratch.defaults).add(
            Self.customSize(width: .init(70, .percent), anchor: .bottomLeft))
        #expect(CustomWindowSizeStore(defaults: scratch.defaults).sizes == [stored])
    }
}
