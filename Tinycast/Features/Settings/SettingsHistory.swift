/// Browser semantics: choosing a pane truncates what was ahead, and re-choosing it is not a move.
struct SettingsHistory {
    private struct Location: Equatable {
        let tab: SettingsTab
        let page: ExtensionPage?
    }

    private var location: Location
    private var back: [Location] = []
    private var forward: [Location] = []

    var current: SettingsTab { location.tab }
    var extensionPage: ExtensionPage? { location.page }

    init(current: SettingsTab) {
        location = Location(tab: current, page: nil)
    }

    var canGoBack: Bool { !back.isEmpty }
    var canGoForward: Bool { !forward.isEmpty }

    mutating func select(_ tab: SettingsTab, page: ExtensionPage? = nil) {
        let destination = Location(tab: tab, page: page)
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
