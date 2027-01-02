import SwiftUI

/// Only a verified Store offer can update an installed bundle. Pins still allow an individual update.
struct ExtensionUpdates {
    struct Row: Identifiable {
        let entry: ExtensionIndexFile.Entry
        let listing: ExtensionStoreListing
        let updatedAt: Date?

        var id: String { entry.id }
    }

    private(set) var available: [Row] = []
    private(set) var recent: [Row] = []

    var canUpdateAll: Bool {
        available.contains { !$0.listing.isPinned && $0.listing.canInstall }
    }

    init(items: [ExtensionLibrary.Item], listing: (String) -> ExtensionStoreListing) {
        for item in items where item.bundle.origin == .store {
            let offer = listing(item.id)
            guard let entry = offer.entry else { continue }
            if offer.canUpdate {
                available.append(Row(entry: entry, listing: offer, updatedAt: nil))
            } else if let date = item.record.lastUpdatedAt, entry.version == item.manifest.version {
                recent.append(Row(entry: entry, listing: offer, updatedAt: date))
            }
        }
        recent.sort { ($0.updatedAt ?? .distantPast) > ($1.updatedAt ?? .distantPast) }
    }
}

struct ExtensionUpdatesView: View {
    let updates: ExtensionUpdates
    let library: ExtensionLibrary

    private var refresh: ExtensionStoreRefresh {
        library.mainApp.status.extensionStoreRefresh
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                HStack(spacing: Theme.Spacing.md) {
                    lastCheck.font(.callout).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    if refresh.isChecking {
                        ProgressView().controlSize(.small)
                    }
                    Button {
                        library.apply(.checkForUpdates)
                    } label: {
                        Label("Check for Updates", systemImage: "arrow.clockwise")
                            .labelStyle(.iconOnly)
                            .frame(
                                width: Theme.Size.settingsControlHeight,
                                height: Theme.Size.settingsControlHeight
                            )
                            .background(.quaternary, in: .rect(cornerRadius: Theme.Radius.barControl))
                            .contentShape(.rect)
                    }
                    .help("Check for Updates")
                    .settingsEnabled(!refresh.isChecking)
                    if !updates.available.isEmpty {
                        Button {
                            library.apply(.updateAll)
                        } label: {
                            Text("Update All")
                                .foregroundStyle(.white)
                                .padding(.horizontal, Theme.Spacing.xl)
                                .frame(height: Theme.Size.settingsControlHeight)
                                .background(.tint, in: .rect(cornerRadius: Theme.Radius.barControl))
                                .contentShape(.rect)
                        }
                        .settingsEnabled(updates.canUpdateAll)
                    }
                }
                .buttonStyle(.plain)
                if !updates.available.isEmpty {
                    section("Available Updates", rows: updates.available)
                } else if !refresh.failed, !refresh.isChecking, refresh.checkedAt != nil,
                    library.coordinator.hasScanned, library.mainApp.status.extensions != nil,
                    library.catalog != nil
                {
                    VStack(spacing: Theme.Spacing.md) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.largeTitle)
                            .foregroundStyle(Theme.Colors.success)
                            .accessibilityHidden(true)
                        Text("All extensions are up to date").font(.headline)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Theme.Spacing.xxxl)
                }
                if !updates.recent.isEmpty {
                    section("Recently Updated", rows: updates.recent)
                        .padding(.top, Theme.Spacing.md)
                }
            }
            .padding([.horizontal, .bottom], Theme.Spacing.xxl)
        }
    }

    @ViewBuilder private var lastCheck: some View {
        if refresh.failed {
            Label("Couldn't refresh", systemImage: "exclamationmark.triangle")
        } else if refresh.isChecking {
            Text("Checking for updates…")
        } else if let date = refresh.checkedAt {
            Text("Last checked \(date.formatted(date: .abbreviated, time: .shortened))")
        } else {
            Text("Not checked yet")
        }
    }

    private func section(_ title: LocalizedStringResource, rows: [ExtensionUpdates.Row]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text(title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
                .frame(minHeight: Theme.Size.storeGalleryButton)
            LazyVStack(spacing: Theme.Spacing.xl) {
                ForEach(rows) { row in
                    let entry = row.entry
                    let listing = row.listing
                    ExtensionLibraryCard(
                        name: entry.name, version: listing.versionChange ?? entry.version,
                        author: entry.author, commands: entry.commands, isPinned: listing.isPinned,
                        message: row.updatedAt == nil ? listing.installationMessage : nil,
                        release: entry
                    ) {
                        ExtensionStoreIcon(entry: entry)
                    } actions: {
                        if let date = row.updatedAt {
                            Text(date, style: .date).font(.callout).foregroundStyle(.secondary)
                        } else {
                            ExtensionStoreAction(id: row.id, listing: listing, library: library)
                        }
                    }
                }
            }
        }
    }
}
