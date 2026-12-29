import Foundation

struct WidgetStatus: Sendable {
    enum Icon: Sendable { case corner, play, loading }

    let title: String
    let detail: String
    var icon: Icon = .corner

    static func loading(_ title: String, detail: String = String(localized: "Loading…")) -> Self {
        Self(title: title, detail: detail, icon: .loading)
    }

    static func retry(_ title: String) -> Self {
        Self(title: title, detail: String(localized: "Refresh to try again"))
    }

    static let chooseCity = Self(
        title: String(localized: "Weather unavailable"), detail: String(localized: "Choose City"))

    static let addFlight = Self(
        title: String(localized: "No flight added"), detail: String(localized: "Add a Flight"))

    static let calendarAccess = Self(
        title: String(localized: "Calendar access needed"),
        detail: String(localized: "Allow access to see your schedule"))

    static let noEvents = Self(
        title: String(localized: "Nothing on your calendar"), detail: String(localized: "Enjoy the free time")
    )

    static let calendarOff = disabled(String(localized: "Calendar is off"))
    static let notesOff = disabled(String(localized: "Notes is off"))
    static let aiOff = disabled(String(localized: "Tinycast AI is off"))

    private static func disabled(_ title: String) -> Self {
        Self(title: title, detail: String(localized: "Turn it on in Settings"))
    }

    static let idle = Self(
        title: String(localized: "Nothing playing"),
        detail: String(localized: "Play something in any app"), icon: .play)

    static let noNotes = Self(
        title: String(localized: "No notes yet"),
        detail: String(localized: "Create your first Tinycast Note"))

    static let noChats = Self(
        title: String(localized: "No chats yet"),
        detail: String(localized: "Open AI Chat to get started"))

    static let noUsage = Self(
        title: String(localized: "No usage to show"),
        detail: String(localized: "Connect an account in AI Settings"))

    static func recent(_ kind: LauncherWidget, count: Int, hideTitles: Bool) -> Self? {
        if count == 0 { return kind == .notes ? .noNotes : .noChats }
        guard hideTitles else { return nil }
        return Self(title: kind.title, detail: count.formatted())
    }
}
