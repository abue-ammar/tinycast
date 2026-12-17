import SwiftUI

struct RaycastBackupNotice: View {
    @Environment(\.metrics) private var metrics
    let title: String
    let screenHeight: CGFloat
    private static let acknowledgedKey = "raycastBackupNoticeAcknowledged"

    enum Choice: Int {
        case gotIt, guide, dismissed
    }

    static func show(
        enabled: Bool, defaults: UserDefaults,
        present: @MainActor (DialogRequest) async -> Int, openGuide: () -> Void
    ) async {
        guard enabled else { return }
        let choice = Choice(rawValue: await present(request))
        guard !Task.isCancelled else { return }
        switch choice {
        case .gotIt: defaults.set(true, forKey: acknowledgedKey)
        case .guide: openGuide()
        case .dismissed, nil: break
        }
    }

    struct Pill: View {
        @Environment(AppSettings.self) private var settings
        @Environment(\.metrics) private var metrics
        @AppStorage(acknowledgedKey) private var acknowledged = false
        let readNotice: () -> Void

        var body: some View {
            if settings.extensionsEnabled, !acknowledged {
                Button(action: readNotice) {
                    HStack(spacing: metrics.spacing.sm) {
                        SymbolImage(
                            name: "exclamationmark.triangle.fill", size: metrics.scaled(16),
                            monochrome: true
                        )
                        .accessibilityHidden(true)
                        Text("Notice").font(metrics.typography.bar.weight(.semibold))
                    }
                    .foregroundStyle(Theme.Colors.destructive)
                    .padding(.horizontal, metrics.spacing.xl)
                    .frame(height: metrics.size.menuButton)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .glassEffect(
                    .regular.tint(Theme.Colors.destructive.opacity(0.16)).interactive(), in: Capsule()
                )
                .fixedSize()
                .help("About Raycast extensions")
                .padding(.leading, metrics.spacing.md)
            }
        }
    }

    struct GotItButton: View {
        @Environment(\.metrics) private var metrics
        @State private var remaining = 10
        let title: String
        let singleLine: Bool
        let onActivate: () -> Void

        var body: some View {
            Button(action: onActivate) {
                HStack(spacing: metrics.spacing.sm) {
                    Text(title)
                    if remaining > 0 {
                        Text(Duration.seconds(remaining), format: .time(pattern: .minuteSecond))
                            .monospacedDigit()
                    }
                }
                .fixedSize(horizontal: singleLine, vertical: false)
            }
            .buttonStyle(.modalAction(.standard))
            .disabled(remaining > 0)
            .task {
                while remaining > 0 {
                    try? await Task.sleep(for: .seconds(1))
                    guard !Task.isCancelled else { return }
                    remaining -= 1
                }
            }
        }
    }

    static var request: DialogRequest {
        DialogRequest(
            title: String(localized: "About Raycast extensions"), symbol: nil,
            actions: [
                DialogAction(title: String(localized: "Got it")),
                DialogAction(title: String(localized: "How to back up"))
            ],
            defaultIndex: Choice.guide.rawValue, cancelIndex: Choice.dismissed.rawValue,
            accessory: .raycastBackup(
                screenHeight: NSScreen.underCursor?.visibleFrame.height ?? Theme.Size.panelHeight))
    }

    static func width(metrics: InterfaceMetrics) -> CGFloat {
        metrics.scaled(540)
    }

    var body: some View {
        ViewThatFits(in: .vertical) {
            letter
            ScrollView { letter }
                .scrollBounceBehavior(.basedOnSize)
        }
        .frame(maxHeight: availableHeight)
    }

    private var availableHeight: CGFloat {
        let buttons = metrics.size.dialogButtonHeight * 2 + metrics.spacing.md
        return screenHeight * 0.8 - buttons - metrics.spacing.dialogInset * 2 - metrics.spacing.xxl
    }

    private var letter: some View {
        VStack(alignment: .leading, spacing: metrics.spacing.dialogInset) {
            HStack(spacing: metrics.spacing.xl) {
                BrandArtwork.Mark(height: metrics.size.dialogSymbolContainer)
                VStack(alignment: .leading, spacing: metrics.spacing.xxs) {
                    Text("A note from Abue Ammar")
                        .font(metrics.typography.rowTrailing)
                        .foregroundStyle(Theme.Colors.textSecondary)
                    Text(title)
                        .font(metrics.typography.markdownHeading1)
                        .accessibilityAddTraits(.isHeader)
                }
            }
            VStack(alignment: .leading, spacing: metrics.spacing.xs) {
                Text("Thanks for using Tinycast!")
                Text("This is the only way I can reach you, so I wanted to give you a heads-up.")
            }
            VStack(alignment: .leading, spacing: metrics.spacing.sm) {
                Text("The next Tinycast update will remove Raycast extensions.")
                    .fontWeight(.semibold)
                Text("Please back up your extension data on each Mac before updating.")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(metrics.spacing.xl)
            .background(Theme.Colors.controlSurface, in: .rect(cornerRadius: metrics.radius.card))

            VStack(alignment: .leading, spacing: metrics.spacing.sm) {
                Text("I’m focusing on native Tinycast extensions that can do more with less memory.")
                Text("I may bring Raycast support back as a native extension in its own repository.")
            }
            VStack(alignment: .leading, spacing: metrics.spacing.xs) {
                Text("To keep using Raycast extensions, stay on this version.")
                Text("Homebrew can also update Tinycast when you run `brew upgrade`.")
                    .font(metrics.typography.rowTrailing)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
        }
        .font(metrics.typography.rowTitle)
        .lineSpacing(metrics.spacing.xxs)
        .fixedSize(horizontal: false, vertical: true)
    }

    struct Guide: View {
        @Environment(SettingsNavigationState.self) private var navigation
        @State private var expanded = false
        let readNotice: () -> Void
        private static let title = String(localized: "Back up your Raycast extensions")
        static let target = SettingsTarget.row(.extensionsExtensions, title)

        var body: some View {
            Section {
                DisclosureGroup(isExpanded: $expanded) {
                    VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                        Text(
                            "Under Installed, open each extension and note its name, settings, aliases and shortcuts."
                        )
                        Text(
                            "Use each extension’s export option if it has one, or copy important entries into a private document."
                        )
                        Text("Open your saved files to make sure you have everything you need.")
                        Text("Tinycast backups don’t include extension data.")
                            .foregroundStyle(.secondary)
                        Text(
                            "If you sync Raycast extensions, updating one Mac can remove them from your other Macs too."
                        )
                        .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                } label: {
                    HStack {
                        SettingsRowTitle(.extensionsExtensions, verbatim: Self.title)
                            .fontWeight(.semibold)
                        Spacer()
                        Button("Read notice again", action: readNotice)
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                }
            }
            .onChange(of: navigation.scrollRequest, initial: true) { _, request in
                if request?.target == Self.target { expanded = true }
            }
        }
    }
}
