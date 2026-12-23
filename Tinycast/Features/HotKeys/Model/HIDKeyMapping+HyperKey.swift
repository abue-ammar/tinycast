extension HIDKeyMapping {
    static let capsLock: UInt64 = 0x7_0000_0039
    static let f18: UInt64 = 0x7_0000_006D
    static let rightControl: UInt64 = 0x7_0000_00E4

    static let capsLockToF18 = HIDKeyMapping(source: capsLock, destination: f18)
    static let capsLockToRightControl = HIDKeyMapping(source: capsLock, destination: rightControl)

    func replacingSource(in existing: [HIDKeyMapping]) -> [HIDKeyMapping] {
        existing.filter { $0.source != source } + [self]
    }

    func restoring(_ original: [HIDKeyMapping], in existing: [HIDKeyMapping]) -> [HIDKeyMapping] {
        guard existing.filter({ $0.source == source }) == [self] else { return existing }
        return existing.filter { $0.source != source } + original
    }

    func conflicts(with existing: [HIDKeyMapping]) -> Bool {
        existing.contains { $0.source == source && $0.destination != destination }
    }
}
