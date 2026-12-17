import SwiftUI

struct FlightDetailsScreen: PaletteScreen {
    let widgets: WidgetCoordinator

    var rows: [LauncherWidget] { [] }
    var hidesSearchField: Bool { true }
    var actsWithoutRows: Bool { true }

    private var route: FlightRoute? { widgets.flight?.result.route }

    private var primaryAction: (title: String, symbol: String) {
        if route != nil { return (String(localized: "Copy Flight Code"), "doc.on.doc") }
        if widgets.flightNumber == nil { return (CommandID.manageWidgets.name, "gearshape") }
        return (String(localized: "Refresh"), "arrow.clockwise")
    }

    var primaryActionTitle: String { primaryAction.title }

    func activate(at selection: Int) {
        guard let number = widgets.flightNumber else { return widgets.showSettings() }
        guard let route else { return widgets.refreshFlight() }
        widgets.copy(route.flightCode(fallback: number))
    }

    func secondary(at selection: Int) -> Bool { false }

    func perform(_ shortcut: PaletteShortcut, at selection: Int) -> Bool {
        switch shortcut {
        case .restart:
            widgets.refreshFlight()
        case .copyFile:
            guard let route, let arrival = route.arrival else { return false }
            widgets.copy(route.destination.timestamp(arrival, calendar: .current))
        default: return false
        }
        return true
    }

    func actions(at selection: Int) -> PopoverMenuContent? {
        let primary = primaryAction
        var items = [
            PopoverMenuItem(
                title: primary.title, systemImage: primary.symbol, shortcut: "↵"
            ) { activate(at: selection) }
        ]
        if let route {
            if route.arrival != nil {
                items.append(
                    PopoverMenuItem(
                        title: String(localized: "Copy Arrival Time"), systemImage: "clock", shortcut: "⇧⌘C"
                    ) {
                        _ = perform(.copyFile, at: selection)
                    })
            }
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Refresh"), systemImage: "arrow.clockwise", shortcut: "⌘R"
                ) {
                    widgets.refreshFlight()
                })
        }
        if widgets.flightNumber != nil {
            items.append(
                PopoverMenuItem(title: String(localized: "Flight Settings"), systemImage: "gearshape") {
                    widgets.showSettings(revealing: .section(.widgetsFlightTracker))
                })
        }
        return PopoverMenuContent(header: LauncherWidget.flightTracker.title, items: items)
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        AnyView(FlightDetailsView())
    }
}
