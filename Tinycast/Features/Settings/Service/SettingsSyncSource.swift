import Foundation
import OSLog

@MainActor
final class SettingsSyncSource: SyncSource {
    private static let logger = Logger(subsystem: "com.tinycast", category: "CloudSync")

    let id = SyncSourceID.settings
    private let bindings: [String: SettingsFileBinding]
    private let commit: () -> [SettingsFileIssue]
    private let settings: AppSettings
    private(set) var setup: [String: [SetupFeature]] = [:]

    init(bindings: [SettingsFileBinding], commit: @escaping () -> [SettingsFileIssue], settings: AppSettings)
    {
        self.bindings = Dictionary(
            uniqueKeysWithValues: bindings.filter { SyncSettingScope.category(of: $0.key) != nil }
                .map { ($0.key.rawValue, $0) })
        self.commit = commit
        self.settings = settings
    }

    func observe() {
        _ = settings.launchAtLogin
        for binding in bindings.values { _ = binding.read() }
    }

    func snapshot() async -> [String: String]? {
        var versions: [String: String] = [:]
        var features: [String: [SetupFeature]] = [:]
        for (key, binding) in bindings {
            let value = binding.read()
            versions[key] = SyncVersion.of(SettingsFileFormat.render([binding.key: value]))
            let candidates = Self.setupFeatures(for: binding.key, value: value)
            if !candidates.isEmpty { features[key] = candidates }
        }
        let login = SyncSettingScope.launchAtLoginKey
        versions[login] = payload(login).map(SyncVersion.of)
        setup = features
        return versions
    }

    func payload(for key: String) async -> Data? {
        payload(key)
    }

    func apply(_ changes: SyncChanges) async -> Set<String> {
        var issues: [SettingsFileIssue] = []
        for (key, payload) in changes.upserts {
            if key == SyncSettingScope.launchAtLoginKey {
                if let enabled = SyncPayload.decode(Bool.self, from: payload),
                    enabled != settings.launchAtLogin
                {
                    settings.launchAtLogin = enabled
                }
                continue
            }
            guard
                let binding = bindings[key],
                let value = (try? SettingsFileFormat.parse(payload))?.values[binding.key]
            else { continue }
            issues += binding.write(value)
        }
        issues += commit()
        if let summary = SettingsFileIssue.summary(issues) {
            Self.logger.notice("Synced settings kept this Mac's value: \(summary, privacy: .public)")
        }
        return []
    }

    static func setupFeatures(for key: SettingsFileKey, value: SettingsFileJSON) -> [SetupFeature] {
        func isModifier(_ shortcut: SettingsFileJSON?) -> Bool {
            shortcut?.string.flatMap(HotKeySpelling.modifierBinding(from:)) != nil
        }

        let feature: SetupFeature
        let usesModifier: Bool
        switch key {
        case .hyperKey:
            guard let raw = value.string, let key = HyperKeyPhysicalKey(rawValue: raw), key != .none
            else { return [] }
            return [.hyperKey]
        case .launcherShortcut:
            return isModifier(value) ? [.modifierShortcuts] : []
        case .dictationShortcut:
            guard value.string != nil else { return [] }
            feature = .pane(.dictation)
            usesModifier = isModifier(value)
        case .windowLayouts, .windowRooms, .customWindowSizes:
            guard let items = value.items, !items.isEmpty else { return [] }
            feature = .pane(.windowManagement)
            usesModifier = items.contains { isModifier($0["shortcut"]) }
        case .windowShortcuts, .windowAliases:
            guard let members = value.members, members.contains(where: { $0.value.string != nil })
            else { return [] }
            feature = .pane(.windowManagement)
            usesModifier = key == .windowShortcuts && members.contains { isModifier($0.value) }
        default:
            guard let owner = launcherFeature(for: key), let members = value.members,
                members.contains(where: {
                    $0.value["shortcut"]?.string != nil || $0.value["alias"]?.string != nil
                })
            else { return [] }
            feature = owner
            usesModifier = members.contains { isModifier($0.value["shortcut"]) }
        }
        return usesModifier ? [feature, .modifierShortcuts] : [feature]
    }

    private static func launcherFeature(for key: SettingsFileKey) -> SetupFeature? {
        switch key {
        case .applications: return .pane(.applications)
        case .systemActions: return .pane(.systemActions)
        case .systemSettings: return .pane(.systemSettings)
        case .builtInCommands: return .pane(.commands)
        case .quicklinkCommands: return .pane(.quicklinks)
        case .aiCommands: return .pane(.ai)
        case .quickActionCommands: return .pane(.quickActions)
        case .fileSearchCommands: return .pane(.fileSearch)
        case .notesCommands: return .pane(.notes)
        case .snippetsCommands: return .pane(.snippets)
        case .navigationCommands: return .pane(.navigation)
        case .windowManagementCommands: return .pane(.windowManagement)
        case .clipboardCommands: return .pane(.clipboard)
        case .emojiCommands: return .pane(.emoji)
        case .calendarCommands: return .pane(.calendar)
        default: return nil
        }
    }

    private func payload(_ key: String) -> Data? {
        if key == SyncSettingScope.launchAtLoginKey { return SyncPayload.encode(settings.launchAtLogin) }
        guard let binding = bindings[key] else { return nil }
        return SettingsFileFormat.render([binding.key: binding.read()])
    }
}
