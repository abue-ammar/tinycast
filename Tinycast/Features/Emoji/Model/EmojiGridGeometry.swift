/// Where the selection goes when pins or recent emoji move the cells under it.
enum EmojiGridGeometry {
    /// With one result or none, the caret keeps the horizontal arrows.
    static func horizontalMove(from selection: Int, by delta: Int, count: Int) -> Int? {
        guard count > 1 else { return nil }
        return min(max(selection + delta, 0), count - 1)
    }

    /// Keep the same visual slot after a pin disappears, falling back to the preceding last slot.
    static func selectionAfterRemovingPin(at index: Int, remainingCount: Int) -> Int {
        min(max(index, 0), max(remainingCount - 1, 0))
    }

    /// Follow the selected glyph through a rewritten section, clamping when it drops out.
    static func selection(
        _ sel: Int, afterSectionAt start: Int, changesFrom old: [String], to new: [String]
    ) -> Int {
        guard sel >= start else { return sel }
        let offset = sel - start
        guard offset < old.count else { return sel + new.count - old.count }
        if let moved = new.firstIndex(of: old[offset]) { return start + moved }
        return start + min(offset, max(new.count - 1, 0))
    }
}
