import SwiftUI

/// The installed extensions, each with its page.
struct InstalledExtensionsSection: View {
    @Environment(AppCore.self) private var core
    @Environment(ExtensionCoordinator.self) private var coordinator
    @Environment(MainAppLink.self) private var mainApp
    @State private var appControl = Permissions.appControlAccess()
    @State private var page: ExtensionPage?
    @State private var pendingUninstall: ExtensionLibrary.Item?
    @State private var uninstalling: ExtensionLibrary.Item?
    @State private var failure: String?

    private var library: ExtensionLibrary { ExtensionLibrary(coordinator: coordinator, mainApp: mainApp) }

    private var requested: ExtensionLibrary.Item? {
        library.items.first { $0.id == core.pendingExtensionEdit }
    }

    var body: some View {
        Section {
            let items = library.items
            if items.isEmpty {
                Text("Nothing here yet.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
            ForEach(items) { item in
                InstalledExtensionRow(
                    item: item, notice: item.appControlNotice(appControl),
                    onOpen: { open(item) })
            }
            if let failure {
                Label(failure, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
        } header: {
            SettingsSectionHeader(.extensionsInstalled)
        }
        .settingsEditorPanel(item: $page) { page in
            ExtensionPageView(
                page: page, library: library, appControl: $appControl,
                onUninstall: { pendingUninstall = page.item })
        }
        .confirmationDialog(
            pendingUninstall.map { String(localized: "Uninstall \($0.manifest.name)?") } ?? "",
            isPresented: uninstallBinding, presenting: pendingUninstall
        ) { item in
            Button("Uninstall", role: .destructive) { uninstalling = item }
        } message: { _ in
            Text(
                """
                The extension and its data move to the Trash. Its settings and shortcuts are deleted.
                """)
        }
        .onChange(of: requested?.id, initial: true) {
            guard let requested else { return }
            core.pendingExtensionEdit = nil
            open(requested)
        }
        .task(id: uninstalling?.id) {
            guard let item = uninstalling else { return }
            await uninstall(item)
            uninstalling = nil
        }
        // macOS doesn't announce the change, so it is read while the pane is open.
        .task {
            while !Task.isCancelled {
                appControl = Permissions.appControlAccess()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private var uninstallBinding: Binding<Bool> {
        Binding(get: { pendingUninstall != nil }, set: { if !$0 { pendingUninstall = nil } })
    }

    /// A page never opens without its secrets, or Save would delete the ones it couldn't read.
    private func open(_ item: ExtensionLibrary.Item) {
        do {
            page = ExtensionPage(item: item, secrets: try library.secrets(of: item))
            failure = nil
        } catch {
            failure = String(localized: "The credentials could not be read from your login Keychain.")
        }
    }

    private func uninstall(_ item: ExtensionLibrary.Item) async {
        do {
            try await library.uninstall(item.id)
            failure = nil
        } catch is CancellationError {
            return
        } catch {
            failure = String(localized: "\(item.manifest.name) couldn't be uninstalled.")
        }
    }
}

private struct InstalledExtensionRow: View {
    let item: ExtensionLibrary.Item
    let notice: String?
    let onOpen: () -> Void

    var body: some View {
        SettingsRow(
            title: item.manifest.name, subtitle: "\(item.manifest.version) · \(item.manifest.author.name)"
        ) {
            IconTile(item.bundle.icon(record: item.record), extent: IconCache.appIconBody)
                .accessibilityHidden(true)
                .frame(width: SettingsListMetrics.iconSize, height: SettingsListMetrics.iconSize)
        } trailing: {
            if let notice {
                Label(notice, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
            Button(action: onOpen) { Image(systemName: "gearshape") }
                .buttonStyle(.plain)
                .help("Edit \(item.manifest.name)")
                .accessibilityLabel("Edit \(item.manifest.name)")
        }
    }
}
