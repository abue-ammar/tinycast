import SwiftUI

struct ExtensionPreferenceFields: View {
    let item: ExtensionLibrary.Item
    let library: ExtensionLibrary
    var command: ExtensionManifest.Command?

    private var preferences: [ExtensionManifest.Preference] {
        if let command { return command.preferences ?? [] }
        return item.manifest.preferences
    }

    var body: some View {
        ForEach(preferences, id: \.name) { preference in
            let key = ExtensionRecord.preferenceKey(preference.name, command: command?.name)
            let page = ExtensionPage(
                id: item.id, section: .preferences,
                command: command?.name, preference: preference.name)
            let value = item.record.value(of: preference, command: command?.name)
            let label = VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(verbatim: preference.title).settingsSearchHighlight(.installed(page))
                if let description = preference.description {
                    Text(verbatim: description).font(.caption).foregroundStyle(.secondary)
                }
            }
            if preference.kind == .checkbox {
                Toggle(
                    isOn: Binding(
                        get: { value == .bool(true) },
                        set: { edit(.checkbox(key, $0)) })
                ) { label }
            } else {
                LabeledContent {
                    field(preference, key: key, value: value)
                        .labelsHidden()
                        .multilineTextAlignment(.leading)
                } label: {
                    label
                }
            }
        }
    }

    @ViewBuilder
    private func field(
        _ preference: ExtensionManifest.Preference, key: String, value: ExtensionWire.Value?
    ) -> some View {
        let required = preference.isRequired ? Text("Required") : nil
        switch preference.kind {
        case .text:
            let prompt =
                if case .text(let text) = preference.defaultValue { Text(verbatim: text) } else { required }
            ExtensionTextField(
                title: preference.title, value: item.record[text: key], prompt: prompt,
                id: item.id, key: key, library: library)
        case .secret:
            ExtensionSecretField(
                title: preference.title, prompt: required, id: item.id, key: key, library: library)
        case .dropdown(let options):
            Picker(
                preference.title,
                selection: Binding(
                    get: { if case .text(let choice) = value { choice } else { "" } },
                    set: { edit(.text(key, $0)) })
            ) {
                if preference.defaultValue == nil {
                    if preference.isRequired { Text("Required").tag("") } else { Text("None").tag("") }
                }
                ForEach(options, id: \.self) { Text(verbatim: $0).tag($0) }
            }
        case .application, .file, .folder:
            ExtensionPreferencePicker(preference: preference, record: item.record, edit: edit, key: key)
        case .checkbox:
            EmptyView()
        }
    }

    private func edit(_ change: ExtensionEdit) {
        library.apply(.edit(id: item.id, change: change))
    }
}

private struct ExtensionTextField: View {
    let title: String
    let value: String
    let prompt: Text?
    let id: String
    let key: String
    let library: ExtensionLibrary

    @State private var draft: String?
    @State private var submitted: String?
    @FocusState private var focused: Bool

    var body: some View {
        let text = Binding(
            get: { draft ?? submitted ?? value },
            set: { text in
                draft = text
                library.mainApp.pendingExtensionText = (id, key, text)
            })
        return TextField(title, text: text, prompt: prompt)
            .focused($focused)
            .onSubmit { commit() }
            .onChange(of: focused) { _, editing in if !editing { commit() } }
            .onDisappear { commit() }
            .onExitCommand {
                clearDraft()
                focused = false
            }
    }

    private func clearDraft() {
        draft = nil
        if let pending = library.mainApp.pendingExtensionText, pending.id == id, pending.key == key {
            library.mainApp.pendingExtensionText = nil
        }
    }

    private func commit() {
        guard let draft else { return }
        clearDraft()
        guard draft != (submitted ?? value) else { return }
        submitted = draft
        library.apply(.edit(id: id, change: .text(key, draft))) { success in
            guard submitted == draft else { return }
            submitted = nil
            if !success, self.draft == nil { self.draft = draft }
        }
    }
}

private struct ExtensionSecretField: View {
    let title: String
    let prompt: Text?
    let id: String
    let key: String
    let library: ExtensionLibrary

    @State private var saved: String?
    @State private var draft = ""
    @State private var saving = false
    @State private var failed = false

    var body: some View {
        HStack {
            if failed {
                Text("The credentials could not be read from your login Keychain.").foregroundStyle(.orange)
                Button("Retry") { failed = false }
            } else if let saved {
                RevealableSecureField(title: title, text: $draft, prompt: prompt)
                Button("Save") {
                    let value = draft
                    saving = true
                    library.apply(.edit(id: id, change: .secret(key, value))) { success in
                        saving = false
                        if success { self.saved = value }
                    }
                }
                .settingsEnabled(draft != saved)
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .settingsEnabled(!saving)
        .task(id: failed) {
            guard !failed, saved == nil else { return }
            do {
                let value = try await ExtensionLibrary.secret(key, for: id)
                guard !Task.isCancelled else { return }
                saved = value
                draft = value
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }
}

private struct ExtensionPreferencePicker: View {
    let preference: ExtensionManifest.Preference
    let record: ExtensionRecord
    let edit: (ExtensionEdit) -> Void
    let key: String

    @State private var picking = false
    @State private var applicationTitle: String?
    @State private var failure = false

    private var isApplication: Bool { preference.kind == .application }
    private var selection: String? { isApplication ? applicationTitle : record[file: key]?.title }
    private var chooseTitle: LocalizedStringResource {
        switch preference.kind {
        case .application: "Choose App…"
        case .folder: "Choose Folder…"
        default: "Choose File…"
        }
    }

    var body: some View {
        HStack(spacing: Theme.Spacing.sm) {
            if let selection {
                Text(verbatim: selection)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Button("Remove", systemImage: "xmark.circle") {
                    if isApplication {
                        edit(.text(key, ""))
                    } else {
                        edit(.file(key, nil))
                    }
                    failure = false
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(selection)")
            } else if preference.isRequired {
                Text("Required").foregroundStyle(.secondary)
            }
            if failure {
                Text("The selection couldn’t be saved.").foregroundStyle(.orange)
            }
            Button(chooseTitle) { picking = true }
                .accessibilityLabel(Text(verbatim: preference.title))
                .accessibilityHint(Text(chooseTitle))
        }
        .settingsEnabled(!picking)
        .onChange(of: record[text: key], initial: true) { _, id in
            guard isApplication else { return }
            applicationTitle =
                if id.isEmpty {
                    nil
                } else {
                    NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)?
                        .deletingPathExtension().lastPathComponent ?? id
                }
        }
        .task(id: picking) {
            guard picking else { return }
            await pick()
            picking = false
        }
    }

    private func pick() async {
        failure = false
        do {
            if isApplication {
                guard let app = try await ExtensionFileAccess.pickApplication() else { return }
                try Task.checkCancellation()
                edit(.text(key, app.value))
            } else {
                let kind: ExtensionWire.FileKind = preference.kind == .folder ? .folder : .file
                guard let url = try await ExtensionFileAccess.presentPicker(kind, preference.title).first
                else {
                    return
                }
                let bookmark = try await ExtensionFileBookmark.create(for: url, kind: kind)
                try Task.checkCancellation()
                edit(.file(key, .init(title: url.lastPathComponent, bookmark: bookmark)))
            }
        } catch is CancellationError {
            return
        } catch {
            failure = true
        }
    }
}
