enum ExtensionStoreSection {
    case discover, installed, updates, preferences
}

/// Browser semantics: choosing a pane truncates what was ahead, and re-choosing it is not a move.
struct SettingsHistory {
    private struct Location: Equatable {
        let tab: SettingsTab
        let page: ExtensionPage?
        var storeListingID: String?
        var storeSection: ExtensionStoreSection?
    }

    private var location: Location
    private var back: [Location] = []
    private var forward: [Location] = []

    var current: SettingsTab { location.tab }
    var extensionPage: ExtensionPage? { location.page }
    var storeListingID: String? { location.storeListingID }
    var storeSection: ExtensionStoreSection {
        location.storeSection ?? (current == .extensions ? .installed : .discover)
    }

    init(current: SettingsTab) {
        location = Location(tab: current, page: nil)
    }

    var previousIsInstalledList: Bool {
        back.last == Location(tab: .extensions, page: nil)
    }

    var canGoBack: Bool { !back.isEmpty }
    var canGoForward: Bool { !forward.isEmpty }

    mutating func select(
        _ tab: SettingsTab, page: ExtensionPage? = nil, storeListingID: String? = nil,
        storeSection: ExtensionStoreSection? = nil
    ) {
        let destination = Location(
            tab: tab, page: page, storeListingID: storeListingID, storeSection: storeSection)
        guard destination != location else { return }
        back.append(location)
        forward.removeAll()
        location = destination
    }

    mutating func removeExtension(_ id: String) {
        if location.page?.id == id {
            location = Location(tab: .extensions, page: nil)
        }
        func remaining(_ stack: [Location]) -> [Location] {
            var kept: [Location] = []
            for entry in stack where entry.page?.id != id && entry != kept.last {
                kept.append(entry)
            }
            if kept.last == location { kept.removeLast() }
            return kept
        }
        back = remaining(back)
        forward = remaining(forward)
    }

    mutating func goBack() {
        guard let previous = back.popLast() else { return }
        forward.append(location)
        location = previous
    }

    mutating func goForward() {
        guard let next = forward.popLast() else { return }
        back.append(location)
        location = next
    }
}
