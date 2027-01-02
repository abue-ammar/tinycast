import SwiftUI

struct StoreSearchField: View {
    let prompt: LocalizedStringResource
    @Binding var query: String

    var body: some View {
        SettingsFilterField(prompt: prompt, query: $query)
            .padding(.horizontal, Theme.Spacing.lg)
            .frame(height: Theme.Size.settingsControlHeight)
            .background(.quinary, in: .rect(cornerRadius: Theme.Radius.barControl))
    }
}

private struct StoreFilterAnchor: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

struct StoreFilters<Results: View>: View {
    private enum Filter { case order, category, author }

    @Binding var search: ExtensionStoreSearch
    let orders: [ExtensionStoreSearch.Order]
    let categories: [String]
    let authors: [ExtensionManifest.Author]
    @ViewBuilder let results: () -> Results
    @State private var active: Filter?

    var body: some View {
        VStack(spacing: Theme.Spacing.md) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Spacing.md) {
                    searchField.frame(minWidth: Theme.Size.storeSearchMinimum)
                    filters.fixedSize()
                }
                VStack(spacing: Theme.Spacing.md) {
                    searchField
                    filters.font(.callout)
                }
            }
            .padding(.horizontal, Theme.Spacing.xxl)
            results()
        }
        .overlayPreferenceValue(StoreFilterAnchor.self) { anchor in
            if let active, let anchor {
                GeometryReader { proxy in
                    let button = proxy[anchor]
                    let width = Theme.Size.settingsPickerWidth
                    let trailing = proxy.size.width - width - Theme.Spacing.xxl
                    Color.clear.contentShape(.rect).onTapGesture(perform: dismiss)
                    picker(for: active)
                        .offset(
                            x: max(Theme.Spacing.xxl, min(button.midX - width / 2, trailing)),
                            y: button.maxY + Theme.Spacing.sm)
                }
            }
        }
    }

    private var searchField: some View {
        StoreSearchField(prompt: "Search extensions or commands…", query: $search.query)
    }

    private var filters: some View {
        HStack(spacing: Theme.Spacing.md) {
            button(.order, title: search.order.title)
            button(
                .category,
                title: search.category.map(ExtensionStoreSearch.categoryTitle)
                    ?? String(localized: "All Categories"))
            let author = authors.first { $0.github == search.author }
            button(.author, title: author?.name ?? String(localized: "All Authors"))
        }
        .buttonStyle(.plain)
    }

    private func button(_ filter: Filter, title: String) -> some View {
        Button {
            active = filter
        } label: {
            HStack(spacing: Theme.Spacing.sm) {
                Text(verbatim: title).lineLimit(1).minimumScaleFactor(0.9)
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down").font(.caption.bold()).accessibilityHidden(true)
            }
            .padding(.horizontal, Theme.Spacing.md)
            .frame(height: Theme.Size.settingsControlHeight)
            .background(.quaternary, in: .rect(cornerRadius: Theme.Radius.barControl))
            .contentShape(.rect)
        }
        .anchorPreference(key: StoreFilterAnchor.self, value: .bounds) { active == filter ? $0 : nil }
    }

    @ViewBuilder private func picker(for filter: Filter) -> some View {
        switch filter {
        case .order:
            let all = ExtensionStoreSearch.Order.name
            StoreFilterPicker(
                selection: $search.order,
                all: .init(id: all, title: all.title, icon: .symbol(all.symbol)),
                options: orders.filter { $0 != all }.map {
                    .init(id: $0, title: $0.title, icon: .symbol($0.symbol))
                }, dismiss: dismiss)
        case .category:
            StoreFilterPicker(
                selection: $search.category,
                all: .init(
                    id: nil, title: String(localized: "All Categories"), icon: .symbol("square.grid.2x2")),
                options: categories.map {
                    .init(id: $0, title: ExtensionStoreSearch.categoryTitle($0), icon: .symbol("tag"))
                }, dismiss: dismiss)
        case .author:
            StoreFilterPicker(
                selection: $search.author,
                all: .init(id: nil, title: String(localized: "All Authors"), icon: .symbol("person.2")),
                options: authors.map { .init(id: $0.github, title: $0.name, icon: .author($0)) },
                prompt: "Search authors…", dismiss: dismiss)
        }
    }

    private func dismiss() {
        active = nil
    }
}

private struct StoreFilterPicker<Value: Hashable>: View {
    struct Option: Identifiable {
        enum Icon {
            case symbol(String)
            case author(ExtensionManifest.Author)
        }

        let id: Value
        let title: String
        let icon: Icon

        func matches(_ query: String) -> Bool {
            if case .author(let author) = icon {
                return ExtensionStoreSearch.matches(author, query: query)
            }
            return query.isEmpty || title.localizedStandardContains(query)
        }
    }

    @Binding var selection: Value
    let all: Option
    let options: [Option]
    var prompt: LocalizedStringResource = "Search…"
    let dismiss: () -> Void
    @State private var query = ""
    @State private var highlighted: Int?

    var body: some View {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = options.filter { $0.matches(text) }
        let rows = min(7, max(1, matches.count))
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.menuPanel, style: .continuous)
        ScrollViewReader { proxy in
            SettingsPickerList(
                prompt: prompt, query: $query, visibleRows: rows,
                searchInset: Theme.Spacing.md + Theme.Spacing.sm
            ) {
                row(all, index: 0).padding(Theme.Spacing.sm)
                Divider()
            } rows: {
                if matches.isEmpty {
                    Text("No Results").foregroundStyle(.secondary)
                        .frame(height: Theme.Size.settingsRowIcon + Theme.Spacing.xl)
                }
                ForEach(matches.enumerated(), id: \.element.id) { offset, option in
                    row(option, index: offset + 1).id(offset + 1)
                }
            }
            .textFieldStyle(.plain)
            .glassEffect(.regular, in: shape)
            .clipShape(shape)
            .onAppear {
                if let index = options.firstIndex(where: { $0.id == selection }) {
                    proxy.scrollTo(index + 1, anchor: .center)
                }
            }
            .onChange(of: text) { _, _ in
                highlighted = text.isEmpty ? nil : 1
                proxy.scrollTo(1)
            }
            .onKeyPress(keys: [.upArrow, .downArrow]) { key in
                let index = min(matches.count, max(0, (highlighted ?? 0) + (key.key == .downArrow ? 1 : -1)))
                highlighted = index
                proxy.scrollTo(max(1, index))
                return .handled
            }
            .onSubmit {
                guard let highlighted else { return }
                if highlighted == 0 {
                    choose(all)
                } else if matches.indices.contains(highlighted - 1) {
                    choose(matches[highlighted - 1])
                }
            }
            .onExitCommand(perform: dismiss)
        }
    }

    private func choose(_ option: Option) {
        selection = option.id
        dismiss()
    }

    private func row(_ option: Option, index: Int) -> some View {
        SettingsPickerRow(title: option.title, checked: selection == option.id) {
            switch option.icon {
            case .author(let author):
                StoreAuthorMark(author: author, size: Theme.Size.settingsRowIcon)
            case .symbol(let symbol):
                Image(systemName: symbol).foregroundStyle(.secondary)
            }
        } action: {
            choose(option)
        }
        .background(
            highlighted == index ? Theme.Colors.selection : .clear,
            in: .rect(cornerRadius: Theme.Radius.barControl)
        )
        .onHover { if $0 { highlighted = index } }
    }
}
