import Foundation
import Testing

@testable import Tinycast

extension ExtensionsSuite {
    @Suite("Model")
    struct ExtensionModelTests {
        private static let host = ExtensionAPIVersion(major: 1, minor: 2)

        private static func entry(
            _ id: String, _ version: String,
            api: ExtensionAPIVersion = ExtensionAPIVersion(major: 1, minor: 0)
        ) -> ExtensionIndexFile.Entry {
            ExtensionIndexFile.Entry(
                id: id, name: id, version: version, firstPublishedAt: "2026-10-10T12:00:00Z",
                versionPublishedAt: "2026-12-01T09:00:00Z", api: api, description: "A test extension.",
                author: ExtensionManifest.Author(name: "Test", github: "test"), categories: ["test"],
                permissions: [],
                commands: [ExtensionManifest.Command(name: "run", title: "Run", mode: .view)],
                archive: ExtensionIndexFile.Archive(
                    path: "packages/\(id)/\(version)/\(id).zip", sha256: "", size: 1),
                icon: .init(symbol: "star.fill", tint: .blue),
                iconMedia: .init(light: "media/light.png", dark: "media/dark.png", glyph: "media/glyph.png"),
                screenshots: [],
                readme: "media/readme.md",
                changelog: "media/changelog.md")
        }

        private static func index(
            _ entries: [ExtensionIndexFile.Entry], unlisted: [String] = [],
            revoked: [ExtensionIndexFile.Revocation] = []
        ) -> ExtensionIndex {
            ExtensionIndex(
                ExtensionIndexFile(
                    revision: 1, featured: [], extensions: entries, unlisted: unlisted, revoked: revoked),
                host: host)
        }

        private static func installed(
            _ id: String, _ version: String, pinned: Bool = false, api: ExtensionAPIVersion = .current
        ) -> ExtensionIndex.Installed {
            ExtensionIndex.Installed(id: id, version: version, api: api, isPinned: pinned)
        }

        // MARK: Versions

        @Test(arguments: [(1, 0, true), (1, 2, true), (1, 3, false), (2, 0, false), (0, 9, false)])
        func aBuildRunsItsOwnMajorUpToItsOwnMinor(_ major: Int, _ minor: Int, _ runs: Bool) {
            #expect(Self.host.canRun(ExtensionAPIVersion(major: major, minor: minor)) == runs)
        }

        @Test(arguments: [
            ("1.10.0", "1.9.0", true), ("2.0.0", "1.99.99", true), ("1.2.0", "1.2.0", false),
            ("1.1.9", "1.2.0", false)
        ])
        func versionsCompareAsNumbers(_ version: String, _ other: String, _ isNewer: Bool) {
            #expect(ExtensionIndex.isVersion(version, newerThan: other) == isNewer)
        }

        // MARK: Index decisions

        @Test func onlyARunnableEntryThatIsNotRevokedInstalls() {
            let runnable = Self.entry("weather", "1.0.0")
            let newer = Self.entry("notes", "1.0.0", api: ExtensionAPIVersion(major: 1, minor: 3))
            let pulled = Self.entry("clock", "1.0.0")
            let index = Self.index(
                [runnable, newer, pulled],
                revoked: [ExtensionIndexFile.Revocation(id: "clock", versions: ["1.0.0"])])
            #expect(index.canInstall(runnable))
            #expect(!index.canInstall(newer))
            #expect(!index.canInstall(pulled))
        }

        @Test func aNewerVersionIsOfferedOrHeldByAPin() {
            let update = Self.entry("weather", "1.3.0")
            let index = Self.index([update])
            #expect(index.status(of: Self.installed("weather", "1.2.0")) == .update(update))
            #expect(index.status(of: Self.installed("weather", "1.2.0", pinned: true)) == .pinned(update))
        }

        @Test(arguments: [false, true])
        func unlistingPausesInstallsAndUpdatesUntilRelisted(_ pinned: Bool) {
            let installed = Self.installed("weather", "1.2.0", pinned: pinned)
            let update = Self.entry("weather", "1.3.0")
            let hidden = Self.index([], unlisted: ["weather"])
            #expect(hidden.status(of: installed) == .unlisted)
            #expect(!hidden.canInstall(update))
            #expect(hidden.updates(for: [installed]).isEmpty)

            let relisted = Self.index([update])
            #expect(relisted.canInstall(update))
            #expect(relisted.status(of: installed) == (pinned ? .pinned(update) : .update(update)))
            #expect(relisted.updates(for: [installed]) == (pinned ? [] : [update]))
        }

        @Test func revocationTakesPriorityWhileAnExtensionIsUnlisted() {
            let index = Self.index(
                [], unlisted: ["weather"], revoked: [.init(id: "weather", versions: ["1.2.0"])])
            #expect(index.status(of: Self.installed("weather", "1.2.0", pinned: true)) == .revoked)
            #expect(index.status(of: Self.installed("weather", "1.1.0")) == .unlisted)
        }

        @Test(arguments: ["1.3.0", "1.4.0"])
        func aVersionAtOrAheadOfTheIndexIsCurrent(_ version: String) {
            let index = Self.index([Self.entry("weather", "1.3.0")])
            #expect(index.status(of: Self.installed("weather", version)) == .current)
        }

        @Test(arguments: [false, true])
        func aRevokedInstallStopsEvenWhenPinned(_ pinned: Bool) {
            let index = Self.index(
                [Self.entry("weather", "1.3.0")],
                revoked: [ExtensionIndexFile.Revocation(id: "weather", versions: ["1.2.0", "1.3.0"])])
            #expect(index.status(of: Self.installed("weather", "1.2.0", pinned: pinned)) == .revoked)
        }

        @Test func aRevokedNewerVersionIsNeverOffered() {
            let index = Self.index(
                [Self.entry("weather", "1.3.0")],
                revoked: [ExtensionIndexFile.Revocation(id: "weather", versions: ["1.3.0"])])
            #expect(index.status(of: Self.installed("weather", "1.2.0")) == .current)
        }

        @Test(arguments: ["weather", "notes"])
        func anUpdateForANewerAPIOrAMissingEntryNeedsANewerTinycast(_ id: String) {
            let index = Self.index([
                Self.entry("weather", "2.0.0", api: ExtensionAPIVersion(major: 2, minor: 0))
            ])
            #expect(index.status(of: Self.installed(id, "1.0.0")) == .needsNewerTinycast)
        }

        @Test(arguments: [false, true])
        func compatibleReplacementForARetiredMajorStillRespectsPins(_ pinned: Bool) {
            let retired = Self.installed("weather", "1.0.0", pinned: pinned, api: .init(major: 0, minor: 9))
            let replacement = Self.entry("weather", "1.1.0")
            let catalog = Self.index([replacement])
            #expect(catalog.compatibility(of: retired) == .needsNewerExtension)
            #expect(Self.index([]).status(of: retired) == .needsNewerExtension)
            #expect(catalog.status(of: retired) == (pinned ? .pinned(replacement) : .update(replacement)))
            #expect(catalog.updates(for: [retired]) == (pinned ? [] : [replacement]))
        }

        @Test func anAppDowngradeAndAnIncompatibleOfferAreIndependent() {
            let newer = ExtensionAPIVersion(major: 1, minor: 3)
            let offered = Self.entry("weather", "1.2.0", api: newer)
            let catalog = Self.index([offered])
            let previous = Self.installed("weather", "1.1.0")
            let installed = Self.installed("weather", "1.2.0", api: newer)
            #expect(catalog.compatibility(of: previous) == .supported)
            #expect(catalog.status(of: previous) == .needsNewerTinycast)
            #expect(catalog.compatibility(of: installed) == .needsNewerTinycast)
            #expect(catalog.status(of: installed) == .needsNewerTinycast)
            #expect(!catalog.canInstall(Self.entry("weather", "1.1.0")))
        }

        @Test func updateAllTakesOnlyUnpinnedUpdatesThisBuildRuns() {
            let weather = Self.entry("weather", "1.3.0")
            let index = Self.index([
                weather, Self.entry("notes", "1.1.0"),
                Self.entry("clock", "2.0.0", api: ExtensionAPIVersion(major: 2, minor: 0)),
                Self.entry("todo", "1.0.0")
            ])
            let updates = index.updates(for: [
                Self.installed("weather", "1.2.0"), Self.installed("notes", "1.0.0", pinned: true),
                Self.installed("clock", "1.0.0"), Self.installed("todo", "1.0.0")
            ])
            #expect(updates == [weather])
        }

        @Test func anUnreadableEntryIsDroppedAndNeedsANewerTinycast() throws {
            let readable = String(
                decoding: try JSONEncoder().encode(Self.entry("weather", "1.3.0")), as: UTF8.self)
            let future = try JSONSerialization.jsonObject(
                with: JSONEncoder().encode(Self.entry("notes", "1.1.0")))
            var entry = try #require(future as? [String: Any])
            entry["permissions"] = ["unknown-future-permission"]
            let unreadable = String(
                decoding: try JSONSerialization.data(withJSONObject: entry), as: UTF8.self)
            let json = """
                {
                  "revision": 1,
                  "featured": ["weather"],
                  "extensions": [\(readable), \(unreadable)],
                  "revoked": []
                }
                """
            let file = try JSONDecoder().decode(ExtensionIndexFile.self, from: Data(json.utf8))
            #expect(file.extensions.map(\.id) == ["weather"])
            let index = ExtensionIndex(file, host: Self.host)
            #expect(index.status(of: Self.installed("notes", "1.0.0")) == .needsNewerTinycast)
        }

        // MARK: Command entry IDs

        @Test func aCommandsEntryIDNamesTheExtensionThenTheCommand() {
            let id = ExtensionCommandID(extensionID: "hello", command: "copy-greeting")
            #expect(id.entryID == "extension-command:hello/copy-greeting")
            #expect(ExtensionCommandID(entryID: id.entryID) == id)
        }

        @Test(arguments: [
            "extension-command:hello", "extension-command:/greet", "extension-command:hello/",
            "extension-command:a/b/c", "hello/greet", "extension:hello/greet"
        ])
        func aMalformedEntryIDNamesNoCommand(_ entryID: String) {
            #expect(ExtensionCommandID(entryID: entryID) == nil)
        }

        @Test(arguments: [nil, "", " \t\n\u{3000}"] as [String?])
        func aRequiredArgumentWithNoTextIsMissing(_ value: String?) {
            let command = ExtensionManifest.Command(
                name: "search", title: "Search", mode: .view,
                arguments: [
                    .init(name: "language", title: "Language"),
                    .init(name: "query", title: "Query", isRequired: true)
                ])
            let input = value.map { ["query": $0] } ?? [:]
            #expect(command.missingArgument(in: input)?.name == "query")
        }

        @Test func launchValuesKeepTheExactTextAndOnlyIncludeFilledDeclaredFields() {
            let command = ExtensionManifest.Command(
                name: "search", title: "Search", mode: .view,
                arguments: [
                    .init(name: "query", title: "Query", isRequired: true),
                    .init(name: "language", title: "Language")
                ])
            let query = #" "a&b" 🌦️ "#
            let input = ["query": query, "language": "  ", "unlisted": "ignored"]
            #expect(command.missingArgument(in: input) == nil)
            #expect(command.suppliedArguments(in: input) == ["query": query])
            #expect(
                command.suppliedArguments(in: ["query": query, "language": "en"]) == [
                    "query": query, "language": "en"
                ])
        }

        // MARK: Screen rows

        private static let wave = ExtensionUI.Action(id: "wave", title: "Wave")

        @Test func aListsRowsRunThroughItsSectionsInOrder() throws {
            let list = ExtensionUI.list(
                ExtensionUI.List(
                    sections: [
                        ExtensionUI.List.Section(items: [
                            ExtensionUI.List.Item(id: "a", title: "A", actions: [Self.wave])
                        ]),
                        ExtensionUI.List.Section(
                            title: "More", items: [ExtensionUI.List.Item(id: "b", title: "B")])
                    ], handlesSearch: true, searchPlaceholder: "Find…"))
            #expect(list.rows.map(\.id) == ["a", "b"])
            let first = try #require(list.rows.first)
            #expect(first.actions == [Self.wave])
            #expect(list.handlesSearch)
            #expect(list.searchPlaceholder == "Find…")
        }

        @Test func aGridsItemsAreRowsTheHostFilters() {
            let grid = ExtensionUI.grid(
                ExtensionUI.Grid(
                    sections: [
                        ExtensionUI.Grid.Section(items: [
                            ExtensionUI.Grid.Item(id: "g", image: .symbol("star"))
                        ])
                    ],
                    columns: 4))
            #expect(grid.rows.map(\.id) == ["g"])
            #expect(!grid.handlesSearch)
        }

        @Test func aDetailIsOneRowWithItsActions() {
            let detail = ExtensionUI.detail(ExtensionUI.Detail(markdown: "# Hi", actions: [Self.wave]))
            #expect(detail.rows.map(\.actions) == [[Self.wave]])
        }

        @Test func aFormHasNoRows() {
            let form = ExtensionUI.form(ExtensionUI.Form(fields: [], actions: [Self.wave]))
            #expect(form.rows.isEmpty)
            #expect(!form.isLoading)
        }

        @Test(arguments: [(0, 1), (-3, 1), (4, 4), (8, 8), (40, 8)])
        func aGridDrawsOneToEightColumns(_ columns: Int, _ drawn: Int) {
            #expect(ExtensionUI.Grid(sections: [], columns: columns).columnCount == drawn)
        }

        // MARK: A render after another

        private static func list(_ ids: String...) -> ExtensionUI {
            .list(
                ExtensionUI.List(sections: [
                    ExtensionUI.List.Section(items: ids.map { ExtensionUI.List.Item(id: $0, title: $0) })
                ]))
        }

        private static func grid(_ ids: String...) -> ExtensionUI {
            .grid(
                ExtensionUI.Grid(
                    sections: [
                        ExtensionUI.Grid.Section(
                            items: ids.map { ExtensionUI.Grid.Item(id: $0, image: .symbol("star")) })
                    ], columns: 3))
        }

        private static let detail = ExtensionUI.detail(ExtensionUI.Detail(markdown: "# Hi"))
        private static let emptyForm = ExtensionUI.form(ExtensionUI.Form(fields: [], actions: []))

        @Test(arguments: [
            (list("a"), grid("b")), (grid("a"), list("b")), (list("a"), detail),
            (list("a"), emptyForm), (emptyForm, list("a")), (detail, list("a"))
        ])
        func aDifferentTreeOpensAnotherScreen(_ previous: ExtensionUI, _ next: ExtensionUI) {
            #expect(next.renderChange(from: previous) == .newScreen)
        }

        @Test(arguments: [
            (list("a", "b"), list("b", "c")), (list("a", "b"), list("c", "d")), (list(), list("a")),
            (list("a"), list()), (detail, detail), (emptyForm, emptyForm)
        ])
        func aTreeThatCarriesOnIsTheSameScreen(_ previous: ExtensionUI, _ next: ExtensionUI) {
            #expect(next.renderChange(from: previous) == .refresh)
        }

        @Test(arguments: [
            (list("a", "b"), grid("b", "a")), (grid("a"), list("a")),
            (list(), grid("a")), (grid("a"), list())
        ])
        func theSameCollectionCanChangeLayouts(_ previous: ExtensionUI, _ next: ExtensionUI) {
            #expect(next.renderChange(from: previous) == .layout)
        }

        @Test func aPagedLayoutChangeKeepsTheLoadedSelectionWhileRefreshing() {
            var previous = ExtensionCollectionSession(
                template: Self.list(), previous: nil, query: "rain", filterID: nil, queryGeneration: 1)
            let request = previous.firstRequest
            let received = previous.receive(
                .init(request: request, screenToken: nil, page: .init(Self.list("a", "b"))), payloadBytes: 256
            )
            #expect(received)

            let replacement = ExtensionCollectionSession(
                template: Self.grid(), previous: previous, query: "rain", filterID: nil, queryGeneration: 1)
            #expect(replacement.keepsSelection)
            #expect(replacement.displayedGeneration == request.generation)
            #expect(replacement.ui.rows.map(\.id) == ["a", "b"])
        }

        @Test func aGridPageUpdatesRowsAndKeepsTheTemplatePresentation() {
            let filter = ExtensionUI.Filter(title: "Media", options: [.init(id: "photos", title: "Photos")])
            let layout = ExtensionUI.Grid.Layout(aspectRatio: 1.5, contentMode: .fill, inset: 6)
            let template = ExtensionUI.Grid(
                sections: [], columns: 4, isLoading: true, searchPlaceholder: "Search media",
                usesPagination: true, filter: filter, controls: .init(searchText: "preset"), layout: layout)
            var collection = ExtensionCollectionSession(
                template: .grid(template), previous: nil, query: "rain", filterID: "photos",
                queryGeneration: 1)
            let rain = ExtensionUI.Grid.Item(id: "rain", image: .symbol("cloud.rain"))
            let batch = ExtensionUI.Grid(
                sections: [.init(subtitle: "Today", items: [rain, rain])], columns: 2)
            let received = collection.receive(
                .init(request: collection.firstRequest, screenToken: nil, page: .init(.grid(batch))),
                payloadBytes: 256)
            #expect(received)
            guard case .grid(let joined) = collection.ui else {
                Issue.record("Expected the joined Grid")
                return
            }
            #expect(joined.sections == [.init(subtitle: "Today", items: [rain])])
            #expect(joined.layout == layout)
            #expect(joined.columns == 4)
            #expect(joined.filter == filter)
            #expect(joined.searchPlaceholder == "Search media")
            #expect(joined.controls == nil)
            #expect(joined.handlesSearch)
            #expect(!joined.isLoading)
        }

        @Test(arguments: [list(), grid()])
        func matchingBoundaryHeadingsMergeAfterDeduplicatingRows(_ template: ExtensionUI) throws {
            let first = Self.page(
                [
                    ("Today", "Local", ["a"]),
                    ("Today", "Local", ["b", "d"])
                ], like: template)
            let next = Self.page(
                [
                    ("Yesterday", nil, ["a", "d"]),
                    ("Today", "Local", ["d", "c", "c", "f"]),
                    ("Today", "Local", ["e"])
                ], like: template)
            let joined = try Self.joinedPages(first, next, template: template)
            let expected = Self.page(
                [
                    ("Today", "Local", ["a"]),
                    ("Today", "Local", ["b", "d", "c", "f"]),
                    ("Today", "Local", ["e"])
                ], like: template)

            #expect(joined == expected)
        }

        @Test(arguments: [list(), grid()])
        func aSharedTitleWithDifferentSubtitlesKeepsBothSections(_ template: ExtensionUI) throws {
            let first = Self.page([("Today", "Local", ["a"])], like: template)
            let next = Self.page([("Today", "Shared", ["b"])], like: template)
            let joined = try Self.joinedPages(first, next, template: template)
            let expected = Self.page([("Today", "Local", ["a"]), ("Today", "Shared", ["b"])], like: template)

            #expect(joined == expected)
        }

        @Test(arguments: [list(), grid()])
        func anActionRefreshPublishesWholePagesEvenWhenTheTailFails(_ template: ExtensionUI) throws {
            let first = Self.page([(nil, nil, ["first"])], like: template)
            let last = Self.page([(nil, nil, ["last"])], like: template)
            var original = ExtensionCollectionSession(
                template: template, previous: nil, query: "", filterID: nil, queryGeneration: 1)
            _ = original.receive(
                .init(request: original.firstRequest, page: .init(first, nextCursor: "tail")),
                payloadBytes: 100)
            let tail = try #require(original.nextPage)
            _ = original.begin(tail)
            _ = original.receive(.init(request: tail, page: .init(last)), payloadBytes: 100)

            var refreshed = ExtensionCollectionSession(
                template: template, previous: original, query: "", filterID: nil, queryGeneration: 1,
                afterAction: true)
            let replacement = Self.page([(nil, nil, ["new"])], like: template)
            _ = refreshed.receive(
                .init(request: refreshed.firstRequest, page: .init(replacement, nextCursor: "more")),
                payloadBytes: 100)
            #expect(refreshed.ui == original.ui)
            #expect(refreshed.displayedGeneration == original.displayedGeneration)
            let more = try #require(refreshed.nextPage)
            _ = refreshed.begin(more)
            _ = refreshed.receive(.init(request: more, page: nil), payloadBytes: 100)
            #expect(refreshed.ui.rows.map(\.id) == ["new"])
            #expect(refreshed.displayedGeneration == more.generation)
            #expect(refreshed.failedRequest == more)
            #expect(!refreshed.isRestoringPages)
        }

        @Test(arguments: [list(), grid()])
        func aSearchKeepsOnlyWholePagesWithinOneFrameOfPayload(_ template: ExtensionUI) throws {
            var collection = ExtensionCollectionSession(
                template: template, previous: nil, query: "", filterID: nil, queryGeneration: 1)
            let first = Self.page([(nil, nil, ["first"])], like: template)
            let last = Self.page([(nil, nil, ["last"])], like: template)
            let limit = ExtensionWire.maximumFrameBytes
            let initial = ExtensionWire.PageReply(
                request: collection.firstRequest, page: .init(first, nextCursor: "next"))
            let accepted = collection.receive(initial, payloadBytes: limit - 512)
            try #require(accepted)
            let next = try #require(collection.nextPage)
            let began = collection.begin(next)
            try #require(began)
            let failed = collection.receive(.init(request: next, page: nil), payloadBytes: 256)
            #expect(!failed)
            let retryRequest = collection.retry(next)
            let retry = try #require(retryRequest)
            let stale = collection.receive(.init(request: next, page: .init(last)), payloadBytes: limit)
            #expect(!stale)
            #expect(collection.pending == retry)
            #expect(!collection.reachedLimit)

            let reply = ExtensionWire.PageReply(request: retry, page: .init(last, nextCursor: "more"))
            var exact = collection
            _ = exact.receive(reply, payloadBytes: 512)
            #expect(exact.ui.rows.map(\.id) == ["first", "last"])
            #expect(exact.reachedLimit)
            #expect(exact.nextPage == nil)

            _ = collection.receive(reply, payloadBytes: 513)
            #expect(collection.ui == first)
            #expect(collection.pageCount == 1)
            #expect(collection.reachedLimit)
            #expect(collection.pending == nil)
            #expect(collection.nextPage == nil)
            #expect(collection.failedRequest == nil)
            let restarted = collection.begin(next)
            #expect(!restarted)
        }

        @Test(arguments: [list(), grid()])
        func pagingNeedsBothNewRowsAndANewCursor(_ template: ExtensionUI) throws {
            let first = Self.page([(nil, nil, ["first"])], like: template)
            for (ids, cursor) in [(["first"], "fresh"), ([], "fresh"), (["last"], "tail")] {
                var collection = ExtensionCollectionSession(
                    template: template, previous: nil, query: "", filterID: nil, queryGeneration: 1)
                _ = collection.receive(
                    .init(request: collection.firstRequest, page: .init(first, nextCursor: "tail")),
                    payloadBytes: 256)
                let next = try #require(collection.nextPage)
                let began = collection.begin(next)
                try #require(began)
                let tail = Self.page([(nil, nil, ids)], like: template)
                _ = collection.receive(
                    .init(request: next, page: .init(tail, nextCursor: cursor)), payloadBytes: 256)
                #expect(collection.nextPage == nil)
                #expect(collection.failedRequest == nil)
                #expect(!collection.reachedLimit)
                #expect(collection.ui.rows.map(\.id) == (ids == ["last"] ? ["first", "last"] : ["first"]))
            }
        }

        private static func page(
            _ sections: [(title: String?, subtitle: String?, ids: [String])], like template: ExtensionUI
        ) -> ExtensionUI {
            if case .grid(let grid) = template {
                let sections = sections.map { section in
                    ExtensionUI.Grid.Section(
                        title: section.title, subtitle: section.subtitle,
                        items: section.ids.map { .init(id: $0, image: .symbol("star"), title: $0) })
                }
                return .grid(
                    .init(
                        sections: sections, columns: grid.columns, handlesSearch: true, usesPagination: true))
            }
            let sections = sections.map { section in
                ExtensionUI.List.Section(
                    title: section.title, subtitle: section.subtitle,
                    items: section.ids.map { .init(id: $0, title: $0) })
            }
            return .list(.init(sections: sections, handlesSearch: true, usesPagination: true))
        }

        private static func joinedPages(
            _ first: ExtensionUI, _ next: ExtensionUI, template: ExtensionUI,
            sourceLocation: SourceLocation = #_sourceLocation
        ) throws -> ExtensionUI {
            var collection = ExtensionCollectionSession(
                template: template, previous: nil, query: "", filterID: nil, queryGeneration: 1)
            let receivedFirst = collection.receive(
                .init(request: collection.firstRequest, page: .init(first, nextCursor: "next")),
                payloadBytes: 256)
            try #require(receivedFirst, sourceLocation: sourceLocation)
            let request = try #require(collection.nextPage, sourceLocation: sourceLocation)
            let beganNext = collection.begin(request)
            try #require(beganNext, sourceLocation: sourceLocation)
            let receivedNext = collection.receive(
                .init(request: request, page: .init(next)), payloadBytes: 256)
            try #require(receivedNext, sourceLocation: sourceLocation)
            return collection.ui
        }

        @Test(arguments: [
            (1, list("a", "b"), list("new", "a", "b"), 2), (2, list("a", "b", "c"), list("c", "b", "a"), 0),
            (1, list("a", "b", "c"), list("a", "c"), 1), (0, list(), list("a", "b"), 0)
        ])
        func theHighlightStaysOnItsRowOrItsPlace(
            _ index: Int, _ previous: ExtensionUI, _ next: ExtensionUI, _ expected: Int
        ) {
            #expect(ExtensionUI.highlight(index, from: previous.rows, to: next.rows) == expected)
        }

        // MARK: Search

        private static let cities = ExtensionUI.List(sections: [
            ExtensionUI.List.Section(
                title: "Europe",
                items: [
                    ExtensionUI.List.Item(id: "lyon", title: "Lyon", subtitle: "France"),
                    ExtensionUI.List.Item(id: "paris", title: "Paris", subtitle: "France"),
                    ExtensionUI.List.Item(id: "rome", title: "Rome", subtitle: "Italy")
                ]),
            ExtensionUI.List.Section(
                title: "Americas", items: [ExtensionUI.List.Item(id: "lima", title: "Lima", subtitle: "Peru")]
            )
        ])

        @Test(arguments: [("paris", ["paris"]), ("PARÍS", ["paris"]), ("  rome ", ["rome"]), ("zzz", [])])
        func aListKeepsTheItemsWhoseTitleMatches(_ query: String, _ ids: [String]) {
            #expect(ExtensionUI.list(Self.cities).filtered(by: query).rows.map(\.id) == ids)
        }

        @Test func aSubtitleMatchesToo() {
            #expect(ExtensionUI.list(Self.cities).filtered(by: "france").rows.map(\.id) == ["lyon", "paris"])
        }

        @Test(arguments: ["4231", "/applications/cafe.app"])
        func keywordMatchesKeepTheSectionSubtitleAndOriginalItem(_ query: String) {
            let item = ExtensionUI.List.Item(
                id: "cafe", title: "Editor", accessories: [.tag("Unresponsive", color: .red)],
                keywords: ["4231", "/Applications/Café.app"], actions: [Self.wave])
            let list = ExtensionUI.list(
                .init(sections: [
                    .init(
                        title: "Applications", subtitle: "Running locally",
                        items: [
                            .init(id: "other", title: "Other"), item
                        ])
                ]))

            guard case .list(let result) = list.filtered(by: query) else {
                Issue.record("filtering changed the tree's type")
                return
            }
            #expect(
                result.sections == [.init(title: "Applications", subtitle: "Running locally", items: [item])])
        }

        @Test func aSectionLeftEmptyIsDropped() {
            guard case .list(let list) = ExtensionUI.list(Self.cities).filtered(by: "lima") else {
                Issue.record("filtering changed the tree's type")
                return
            }
            #expect(list.sections.map(\.title) == ["Americas"])
        }

        @Test func theBestMatchLeadsItsSection() {
            let list = ExtensionUI.list(
                ExtensionUI.List(sections: [
                    ExtensionUI.List.Section(items: [
                        ExtensionUI.List.Item(id: "middle", title: "Local calendar"),
                        ExtensionUI.List.Item(id: "start", title: "Calendar")
                    ])
                ]))
            #expect(list.filtered(by: "cal").rows.map(\.id) == ["start", "middle"])
        }

        @Test(arguments: ["", "   "])
        func aBlankQueryChangesNothing(_ query: String) {
            #expect(ExtensionUI.list(Self.cities).filtered(by: query) == .list(Self.cities))
        }

        @Test func aTreeThatHandlesSearchIsNotFiltered() {
            let list = ExtensionUI.list(ExtensionUI.List(sections: Self.cities.sections, handlesSearch: true))
            #expect(list.filtered(by: "paris") == list)
        }

        @Test(arguments: [ExtensionUI.EmptyState.Kind.noData, .noMatches, .permissionDenied, .failure])
        func narrowingLoadedRowsOnlyShowsAnEmptyStateForNoMatches(_ kind: ExtensionUI.EmptyState.Kind) {
            let filter = ExtensionUI.Filter(title: "Profile", options: [.init(id: "work", title: "Work")])
            let state = ExtensionUI.EmptyState(kind: kind, title: "Empty", action: Self.wave)
            let list = ExtensionUI.list(
                .init(sections: Self.cities.sections, filter: filter, emptyState: state))
            let narrowed = list.filtered(by: "missing")
            #expect(narrowed.filter == filter)
            #expect(narrowed.rows.isEmpty)
            #expect(narrowed.collectionEmptyState == (kind == .noMatches ? state : nil))

            let empty = ExtensionUI.list(.init(sections: [], filter: filter, emptyState: state))
            #expect(empty.filtered(by: "missing").collectionEmptyState == state)
        }

        @Test func aGridMatchesKeywordsAndKeepsItsLayoutAndSectionSubtitle() {
            let layout = ExtensionUI.Grid.Layout(aspectRatio: 0.75, contentMode: .fill, inset: 6)
            let grid = ExtensionUI.grid(
                ExtensionUI.Grid(
                    sections: [
                        ExtensionUI.Grid.Section(
                            title: "Night", subtitle: "Sky",
                            items: [
                                ExtensionUI.Grid.Item(id: "star", image: .symbol("star"), title: "Star"),
                                ExtensionUI.Grid.Item(
                                    id: "untitled", image: .symbol("moon"), keywords: ["Luna"])
                            ])
                    ], columns: 3, layout: layout))
            guard case .grid(let filtered) = grid.filtered(by: "luna") else {
                Issue.record("filtering changed the tree's type")
                return
            }
            #expect(filtered.sections.flatMap(\.items).map(\.id) == ["untitled"])
            #expect(filtered.sections.map(\.subtitle) == ["Sky"])
            #expect(filtered.columns == 3)
            #expect(filtered.layout == layout)
        }

        @Test func aDetailIsNotFiltered() {
            let detail = ExtensionUI.detail(ExtensionUI.Detail(markdown: "# Hi"))
            #expect(detail.filtered(by: "zzz") == detail)
        }
    }
}
