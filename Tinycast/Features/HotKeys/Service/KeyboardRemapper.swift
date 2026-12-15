import Foundation

protocol RemappableKeyboard {
    var registryID: UInt64 { get }
    var name: String { get }
}

/// What the remapper needs from the HID system, so a suite never writes to a real keyboard.
@MainActor
protocol KeyboardMappingSystem: AnyObject, SendableMetatype {
    associatedtype Keyboard: RemappableKeyboard
    var keyboards: [Keyboard] { get }
    var onKeyboardConnected: ((Keyboard) -> Void)? { get set }
    func keyMappings(of keyboard: Keyboard) -> [HIDKeyMapping]
    func setKeyMappings(_ mappings: [HIDKeyMapping], on keyboard: Keyboard) -> Bool
    func watchConnections()
}

extension HIDEventSystem: KeyboardMappingSystem {}
extension HIDEventSystem.Keyboard: RemappableKeyboard {}

@MainActor
final class KeyboardRemapper<System: KeyboardMappingSystem> {
    private struct Recovery: Codable {
        let bootSessionID: String
        let keyboards: [String: SavedMapping]
    }

    private struct SavedMapping: Codable {
        let original: [HIDKeyMapping]
        var installed: HIDKeyMapping
        var pending: HIDKeyMapping?

        func ownedMapping(in existing: [HIDKeyMapping]) -> HIDKeyMapping? {
            let current = existing.filter { $0.source == installed.source }
            if current == [installed] { return installed }
            if let pending, current == [pending] { return pending }
            return nil
        }
    }

    enum Update {
        case unchanged, changed, unconfirmed, failed
    }

    private(set) var mapping: HIDKeyMapping?
    private(set) var sawKarabinerConflict = false
    var onKeyboardConnected: (() -> Void)?

    private let defaults: UserDefaults
    private let instanceLock: RemapInstanceLock?
    private let bootSessionID: String?
    private var savedMappings: [String: SavedMapping] = [:]
    private let systemFactory: () -> System?
    private lazy var system: System? = makeSystem()

    private static var recoveryKey: String { "hyperKeyKeyboardMappings" }

    init(
        defaults: UserDefaults, instanceLock: RemapInstanceLock? = nil,
        makeSystem: @escaping () -> System?
    ) {
        self.defaults = defaults
        self.instanceLock = instanceLock
        systemFactory = makeSystem
        bootSessionID = Self.currentBootSessionID()
        reloadRecovery()
    }

    private func reloadRecovery() {
        let recovery = defaults.data(forKey: Self.recoveryKey).flatMap {
            try? JSONDecoder().decode(Recovery.self, from: $0)
        }
        savedMappings = recovery?.bootSessionID == bootSessionID ? recovery?.keyboards ?? [:] : [:]
    }

    var keyboards: [System.Keyboard] { system?.keyboards ?? [] }

    var remappedKeyboardNames: [String]? {
        guard let mapping, let system else { return nil }
        let keyboards = system.keyboards
        guard !keyboards.isEmpty else { return nil }
        return keyboards.filter { system.keyMappings(of: $0).contains(mapping) }.map(\.name)
    }

    var overriddenKeyboardNames: [String] {
        guard let mapping, let system else { return [] }
        return system.keyboards.filter { keyboard in
            let existing = system.keyMappings(of: keyboard)
            guard mapping.conflicts(with: existing) else { return false }
            return savedMappings[String(keyboard.registryID)]?.ownedMapping(in: existing) == nil
        }.map(\.name)
    }

    @discardableResult
    func apply(_ mapping: HIDKeyMapping?) -> Update {
        self.mapping = mapping
        return reconcileAll()
    }

    func clearLeftovers() {
        guard mapping == nil else { return }
        reconcileAll()
    }

    func repair() -> Update {
        guard mapping != nil else { return .unchanged }
        return reconcileAll()
    }

    func retryUnconfirmed() {
        guard mapping != nil else { return }
        reconcileAll(retryingUnconfirmed: true)
    }

    private func makeSystem() -> System? {
        guard let system = systemFactory() else { return nil }
        system.onKeyboardConnected = { [weak self, weak system] keyboard in
            guard let self, let system else { return }
            _ = withOwnership(unavailable: Update.unchanged) {
                guard mapping != nil || savedMappings[String(keyboard.registryID)] != nil else {
                    return .unchanged
                }
                return update(keyboard, in: system)
            }
            onKeyboardConnected?()
        }
        system.watchConnections()
        return system
    }

    @discardableResult
    private func reconcileAll(retryingUnconfirmed: Bool = false) -> Update {
        guard mapping != nil || defaults.object(forKey: Self.recoveryKey) != nil else { return .unchanged }
        return withOwnership(unavailable: .failed) {
            guard mapping != nil || !savedMappings.isEmpty else { return .unchanged }
            guard bootSessionID != nil, let system else { return .failed }
            let keyboards = system.keyboards
            sawKarabinerConflict = false
            var unchanged = false
            var unconfirmed = false
            var changed = false
            for keyboard in keyboards {
                switch update(keyboard, in: system, retryingUnconfirmed: retryingUnconfirmed) {
                case .unchanged: unchanged = true
                case .changed: changed = true
                case .unconfirmed: unconfirmed = true
                case .failed: break
                }
            }
            // A single accepted write keeps setup live. Cleanup must cover every owned mapping.
            if mapping == nil, !savedMappings.isEmpty { return .failed }
            if changed { return .changed }
            if unchanged || keyboards.isEmpty { return .unchanged }
            return unconfirmed ? .unconfirmed : .failed
        }
    }

    private func withOwnership<Result>(unavailable: Result, _ operation: () -> Result) -> Result {
        guard let instanceLock else { return operation() }
        let wasHeld = instanceLock.isHeld
        guard instanceLock.acquire() else { return unavailable }
        defer { if !wasHeld { instanceLock.release() } }
        // Another owner may have changed the journal while this process was waiting.
        reloadRecovery()
        return operation()
    }

    @discardableResult
    private func update(
        _ keyboard: System.Keyboard, in system: System, retryingUnconfirmed: Bool = false
    ) -> Update {
        let id = String(keyboard.registryID)
        let existing = system.keyMappings(of: keyboard)
        let saved = savedMappings[id]
        let owned = saved?.ownedMapping(in: existing)
        guard let mapping else {
            guard let saved else { return .unchanged }
            guard let owned else {
                save(nil, for: id)
                return .unchanged
            }
            let restored = owned.restoring(saved.original, in: existing)
            guard system.setKeyMappings(restored, on: keyboard),
                system.keyMappings(of: keyboard).filter({ $0.source == owned.source }) == saved.original
            else { return .failed }
            save(nil, for: id)
            return .changed
        }

        let current = existing.filter { $0.source == mapping.source }
        if retryingUnconfirmed {
            // Another app may have taken over the key since the first write.
            guard let saved, (saved.pending ?? saved.installed) == mapping,
                owned != nil || current == saved.original
            else { return .unchanged }
        }
        if HyperKeyConflictPolicy.isKarabinerVirtualKeyboard(named: keyboard.name),
            mapping.conflicts(
                with: owned.map { $0.restoring(saved?.original ?? [], in: existing) } ?? existing)
        {
            sawKarabinerConflict = true
        }
        if current == [mapping] {
            if let saved {
                if owned == nil {
                    save(nil, for: id)
                } else if saved.pending != nil || saved.installed != mapping {
                    save(SavedMapping(original: saved.original, installed: mapping), for: id)
                }
            }
            return .unchanged
        }
        let wanted = mapping.replacingSource(in: existing)
        let original = owned != nil ? saved?.original ?? [] : current
        let pending = SavedMapping(
            original: original, installed: owned ?? mapping, pending: owned == nil ? nil : mapping)
        // Journal both sides of a route change before the HID write can outlive this process.
        save(pending, for: id)
        guard system.setKeyMappings(wanted, on: keyboard) else {
            save(saved, for: id)
            return .failed
        }
        // An acknowledged write may still leave the old route installed. Keep both recoverable.
        guard system.keyMappings(of: keyboard).filter({ $0.source == mapping.source }) == [mapping]
        else { return .unconfirmed }
        save(SavedMapping(original: original, installed: mapping), for: id)
        return .changed
    }

    private func save(_ mapping: SavedMapping?, for id: String) {
        savedMappings[id] = mapping
        if savedMappings.isEmpty {
            defaults.removeObject(forKey: Self.recoveryKey)
        } else if let bootSessionID,
            let data = try? JSONEncoder().encode(
                Recovery(bootSessionID: bootSessionID, keyboards: savedMappings))
        {
            defaults.set(data, forKey: Self.recoveryKey)
        }
    }

    private static func currentBootSessionID() -> String? {
        var size = 0
        guard sysctlbyname("kern.bootsessionuuid", nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: size)
        let status = bytes.withUnsafeMutableBytes {
            sysctlbyname("kern.bootsessionuuid", $0.baseAddress, &size, nil, 0)
        }
        guard status == 0 else { return nil }
        return String(bytes: bytes.prefix { $0 != 0 }, encoding: .utf8)
    }
}

extension KeyboardRemapper where System == HIDEventSystem {
    convenience init(defaults: UserDefaults = .standard, instanceLock: RemapInstanceLock? = nil) {
        self.init(defaults: defaults, instanceLock: instanceLock, makeSystem: HIDEventSystem.init)
    }
}
