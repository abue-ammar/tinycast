import SwiftUI

struct ExtensionWidgetCard: View {
    @Environment(WidgetCoordinator.self) private var widgets
    @Environment(\.metrics) private var metrics
    let kind: LauncherWidget
    let session: ExtensionWidgetSession
    let active: Bool

    var body: some View {
        Group {
            if let snapshot = session.snapshot, !snapshot.rows.isEmpty {
                let timestamp = updated(snapshot.updated)
                Button {
                    widgets.activate(kind)
                } label: {
                    WidgetColumns(items: widgets.visible(snapshot.rows, for: kind), rows: 3) { row in
                        HStack(spacing: metrics.spacing.xs) {
                            Text(row.title)
                            if let value = row.value {
                                Spacer(minLength: 0)
                                Text(value).foregroundStyle(.secondary).monospacedDigit()
                            }
                        }
                        .help([row.title, row.value].compactMap { $0 }.joined(separator: " · "))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityHint(timestamp)
                .help(timestamp)
            } else {
                WidgetPlaceholder(kind: kind, status: status)
            }
        }
        .onChange(of: active, initial: true) { session.setVisible(active) }
        .onDisappear { session.setVisible(false) }
    }

    private var status: WidgetStatus {
        let title = widgets.title(for: kind)
        if session.failed {
            return WidgetStatus(title: title, detail: String(localized: "Couldn't refresh"))
        }
        guard session.snapshot != nil else { return .loading(title) }
        return WidgetStatus(title: title, detail: String(localized: "Nothing here yet"))
    }

    private func updated(_ date: Date) -> String {
        let time = date.formatted(date: .abbreviated, time: .standard)
        return String(localized: "Updated \(time)")
    }
}
