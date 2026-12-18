import CoreFoundation
import Foundation
import Testing

@testable import FileIndexing
@testable import Tinycast

extension LauncherSuite {
    @MainActor
    @Suite("App Installation")
    struct AppInstallationTests {
        @Test func overlappingScopesAndSymlinksKeepOneRowPerInstallation() async throws {
            let apps = try await Installations()
            let copies = apps.launcher.results("Android Studio").entries.filter {
                $0.bundleID == apps.bundleID
            }
            #expect(copies.count == 4)
            #expect(Set(copies.map(\.id)).count == 4)
            #expect(Set(copies.map(\.url)) == [apps.stable, apps.old, apps.backup, apps.preview])
        }

        @Test func settingsUseTheFirstScopeRepresentativeEvenWhenThePreviewMatches() async throws {
            let apps = try await Installations()
            let index = apps.launcher.index
            let representatives = index.apps.filter { $0.bundleID == apps.bundleID }
            let representative = try #require(representatives.first)
            let previewMatch = try #require(index.matches("Android Studio Preview").first)
            #expect(representatives.count == 1)
            #expect(representative.url == apps.stable)
            #expect(index.matches("Android Studio").filter { $0.bundleID == apps.bundleID }.count == 1)
            #expect(previewMatch.url == apps.stable)
        }

        @Test(arguments: ["Stable", "Backup"])
        func copiesWithTheSameVersionShowTheirOwnFolders(_ folder: String) async throws {
            let apps = try await Installations()
            let url = apps.launcher.root.appending(
                path: "\(folder)/Android Studio.app", directoryHint: .isDirectory)
            let copy = try #require(apps.launcher.results("Android Studio").entries.first { $0.url == url })
            let subtitle = try #require(copy.subtitle)
            #expect(subtitle.contains(folder))
        }

        @Test func aDistinctVersionNeedsNoFolderAndASingleInstallationNeedsNoSubtitle() async throws {
            let apps = try await Installations()
            let older = try #require(
                apps.launcher.results("Android Studio").entries.first { $0.url == apps.old })
            let utility = try #require(apps.launcher.index.apps.first { $0.url == apps.utility })
            #expect(older.subtitle == "2025.2")
            #expect(utility.subtitle == nil)
        }

        @Test func versionsAreSearchableAndThePreviewKeepsItsName() async throws {
            let apps = try await Installations()
            apps.launcher.favorites.replace(keys: [apps.bundleID])
            let preview = try #require(
                apps.launcher.results("Android Studio").entries.first { $0.url == apps.preview })
            #expect(preview.name == "Android Studio Preview")
            #expect(apps.launcher.results("Android Studio 2025.2").entries.contains { $0.url == apps.old })
            let best = try #require(apps.launcher.results("Android Studio Preview").entries.first)
            #expect(best.url == apps.preview)
        }

        @Test func anAppFavoritePinsTheRepresentativeAndLeavesOtherCopiesInSearch() async throws {
            let apps = try await Installations()
            apps.launcher.favorites.replace(keys: [apps.bundleID])

            let results = apps.launcher.results("")
            let first = try #require(results.entries.first)
            #expect(results.favoriteCount == 1)
            #expect(first.url == apps.stable)
            #expect(results.entries.filter { $0.bundleID == apps.bundleID }.count == 4)
            let matches = apps.launcher.results("Android Studio").entries
            #expect(matches.filter { $0.bundleID == apps.bundleID }.count == 4)
        }

        @Test func suggestionsUseTheRepresentativeAfterTheAppIsUnpinnedAndVisited() async throws {
            let apps = try await Installations()
            let launcher = apps.launcher
            launcher.favorites.replace(keys: [apps.bundleID])
            #expect(launcher.results("").favoriteCount == 1)

            launcher.favorites.replace(keys: [])
            launcher.ranking.visit(itemKey: apps.bundleID, query: nil)

            let results = launcher.results("")
            let suggested = results.entries.prefix(results.suggestionCount).filter {
                $0.bundleID == apps.bundleID
            }
            #expect(results.favoriteCount == 0)
            #expect(suggested.map(\.url) == [apps.stable])
            await launcher.ranking.flush()
        }

        @Test func aliasesAndVisibilityApplyToEveryCopyOfAnApp() async throws {
            let apps = try await Installations()
            let launcher = apps.launcher
            launcher.aliases.setAlias("ide", for: apps.bundleID)
            #expect(launcher.results("ide").entries.filter { $0.bundleID == apps.bundleID }.count == 4)

            let shown = launcher.results("Android Studio").entries
            launcher.visibility.setItemVisible(false, forKey: apps.bundleID)
            #expect(launcher.results("Android Studio").entries.allSatisfy { $0.bundleID != apps.bundleID })
            launcher.visibility.setItemVisible(true, forKey: apps.bundleID)
            #expect(launcher.results("Android Studio").entries == shown)
        }

        @Test func removingCopiesInvalidatesSearchAndRestoresSingleInstallationActions() async throws {
            let apps = try await Installations()
            let launcher = apps.launcher
            let before = launcher.results("Android Studio").entries.filter { $0.bundleID == apps.bundleID }
            try #require(before.count == 4)
            for url in [apps.old, apps.backup, apps.preview] {
                try FileManager.default.removeItem(at: url)
            }
            await launcher.index.refresh()

            #expect(
                launcher.results("Android Studio").entries.filter { $0.bundleID == apps.bundleID }.count == 1)
            let remaining = try #require(launcher.index.apps.first { $0.bundleID == apps.bundleID })
            #expect(remaining.subtitle == nil)
            #expect(remaining.primaryInstallationID == nil)
        }

        @Test func foldersAppsAndFilesKeepTheirIdentityAndInsertionOrder() throws {
            let mixed = try MixedFavorites()
            let store = mixed.store
            let appKey = try #require(store.keys.dropFirst().first)
            #expect(store.isFavorite(mixed.folder))
            #expect(store.isFavorite(mixed.file))
            #expect(appKey == mixed.app.bundleID)
            #expect(
                store.orderedItems(entries: [mixed.app], files: [mixed.file, mixed.folder]).map(\.key)
                    == [mixed.folder.favoriteKey, mixed.app.preferenceKey, mixed.file.favoriteKey])
            #expect(FavoritesStore.Item.file(mixed.folder).id != mixed.folder.id)
        }

        @Test func savedFileFavoritesRestoreTheirPathsAndDirectoryHintsWithoutAnIndex() throws {
            let mixed = try MixedFavorites()
            let reloaded = FavoritesStore(defaults: mixed.preferences.defaults)
            let files = reloaded.files(homeDirectory: mixed.root)
            #expect(files.map(\.favoriteKey) == [mixed.folder.favoriteKey, mixed.file.favoriteKey])
        }

        @Test func exchangingVisibleFavoritesKeepsTheUnavailableSlot() throws {
            let mixed = try MixedFavorites()
            let store = mixed.store
            store.replace(keys: [
                mixed.folder.favoriteKey, "unavailable-app", mixed.app.preferenceKey, mixed.file.favoriteKey
            ])
            store.exchange(mixed.folder.favoriteKey, with: mixed.app.preferenceKey)

            #expect(
                store.keys == [
                    mixed.app.preferenceKey, "unavailable-app", mixed.folder.favoriteKey,
                    mixed.file.favoriteKey
                ])
            #expect(store.orderedItems(entries: [], files: []).isEmpty)
            #expect(store.keys.count == 4)
        }

        @Test func backupKeysRestoreMixedOrderAndAppOnlyOrderingOmitsFiles() throws {
            let mixed = try MixedFavorites()
            mixed.store.replace(keys: [
                mixed.folder.favoriteKey, "unavailable-app", mixed.app.preferenceKey, mixed.file.favoriteKey
            ])
            mixed.store.exchange(mixed.folder.favoriteKey, with: mixed.app.preferenceKey)

            let restored = FavoritesStore(defaults: mixed.preferences.defaults)
            restored.replace(keys: mixed.store.keys)
            let files = restored.files(homeDirectory: mixed.root)
            #expect(
                restored.orderedItems(entries: [mixed.app], files: files).map(\.key)
                    == [mixed.app.preferenceKey, mixed.folder.favoriteKey, mixed.file.favoriteKey])

            let ordered = restored.ordered([mixed.app])
            #expect(ordered.favorites == [mixed.app])
            #expect(ordered.rest.isEmpty)
        }

        @Test func filesAndFoldersCanBeRemovedIndependently() throws {
            let mixed = try MixedFavorites()
            let restored = FavoritesStore(defaults: mixed.preferences.defaults)
            restored.replace(keys: [
                mixed.app.preferenceKey, "unavailable-app", mixed.folder.favoriteKey, mixed.file.favoriteKey
            ])
            restored.toggle(mixed.folder)
            #expect(!restored.isFavorite(mixed.folder))
            #expect(restored.isFavorite(mixed.file))
            #expect(restored.keys.contains(mixed.app.preferenceKey))

            restored.remove(keys: [mixed.file.favoriteKey])
            #expect(!restored.isFavorite(mixed.file))
        }

        @Test(arguments: ["ru", "ja", "ko", "de", "fr", "es", "pt", "it", "nl", "sv"])
        func interfaceOnlyTranslationsDoNotChangeIndexedNamesOrSearchTerms(_ language: String) async throws {
            let launcher = try Launcher(systemLanguages: ["en"])
            let app = try LocalizedApp(in: launcher.root, systemLanguage: "en", interfaceLanguage: language)
            let bundle = try #require(Bundle(url: app.url))
            let preferred = Bundle.preferredLocalizations(
                from: bundle.localizations, forPreferences: [language])
            let bestLanguage = try #require(preferred.first)
            #expect(bestLanguage == language)
            let resources = try #require(bundle.resourceURL)
            let table = try #require(
                Bundle(url: resources.appending(path: "\(language).lproj", directoryHint: .isDirectory)))
            #expect(
                table.localizedString(forKey: "CFBundleDisplayName", value: nil, table: "InfoPlist")
                    == "InterfaceOnlyFixture")

            await launcher.scan(scopes: [app.url])
            let indexed = try #require(launcher.index.apps.first { $0.bundleID == app.bundleID })
            #expect(indexed.name == "SystemLanguageFixture")
            #expect(indexed.keywords == ["DeclaredFixtureName"])
            #expect(launcher.results("DeclaredFixtureName").entries.contains { $0.bundleID == app.bundleID })
            #expect(
                launcher.results("SystemLanguageFixture").entries.contains { $0.bundleID == app.bundleID })
            #expect(
                !launcher.results("InterfaceOnlyFixture").entries.contains { $0.bundleID == app.bundleID })
        }

        @Test func theDefaultIndexReadsMacOSLanguagePreferences() async throws {
            let globalLanguages =
                CFPreferencesCopyValue(
                    "AppleLanguages" as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser,
                    kCFPreferencesAnyHost) as? [String]
            let interfaceLanguages = Locale.preferredLanguages
            let systemLanguage = (globalLanguages ?? interfaceLanguages).first ?? "en"
            let interfaceLanguage = interfaceLanguages.first ?? "en"
            let launcher = try Launcher()
            let app = try LocalizedApp(
                in: launcher.root, systemLanguage: systemLanguage, interfaceLanguage: interfaceLanguage)

            await launcher.scan(scopes: [app.url])

            let indexed = try #require(launcher.index.apps.first { $0.bundleID == app.bundleID })
            #expect(indexed.name == "SystemLanguageFixture")
            #expect(
                launcher.results("SystemLanguageFixture").entries.contains { $0.bundleID == app.bundleID })
        }

        @Test func theIndexUsesSystemLanguageWhenFoundationResolvesTheInterfaceName() async throws {
            let launcher = try Launcher(systemLanguages: ["ru"])
            let app = try LocalizedApp(in: launcher.root, systemLanguage: "ru", interfaceLanguage: "en")
            let interfaceLanguage = try #require(Bundle.main.preferredLocalizations.first)
            #expect(interfaceLanguage == "en")
            let bundle = try #require(Bundle(url: app.url))
            #expect(bundle.appDisplayName == "InterfaceOnlyFixture")

            await launcher.scan(scopes: [app.url])
            let indexed = try #require(launcher.index.apps.first { $0.bundleID == app.bundleID })
            #expect(indexed.name == "SystemLanguageFixture")
        }

        @MainActor
        private struct Installations {
            let launcher: Launcher
            let bundleID = "com.example.android-studio"
            let stable: URL
            let old: URL
            let backup: URL
            let preview: URL
            let utility: URL

            init() async throws {
                launcher = try Launcher()
                let root = launcher.root
                stable = root.appending(path: "Stable/Android Studio.app", directoryHint: .isDirectory)
                old = root.appending(path: "Old/Android Studio.app", directoryHint: .isDirectory)
                backup = root.appending(path: "Backup/Android Studio.app", directoryHint: .isDirectory)
                preview = root.appending(path: "Beta/Android Studio Preview.app", directoryHint: .isDirectory)
                utility = root.appending(path: "Utility.app", directoryHint: .isDirectory)

                try writeApp(at: stable, id: bundleID, version: "2026.1")
                try writeApp(at: old, id: bundleID, version: "2025.2")
                try writeApp(at: backup, id: bundleID, version: "2026.1")
                try writeApp(at: preview, id: bundleID, version: "2026.2")
                try writeApp(at: utility, id: "com.example.utility", version: "1.0")
                try FileManager.default.createSymbolicLink(
                    at: root.appending(path: "Linked.app"), withDestinationURL: stable)

                await launcher.scan(scopes: [stable, root])
            }
        }

        @MainActor
        private struct Launcher {
            private let scratch: ScratchDirectory
            private let preferences: ScratchDefaults
            private let hotKeys: HotKeyManager
            let root: URL
            let ranking: LauncherRankingStore
            let aliases: AliasStore
            let visibility: VisibilityStore
            let favorites: FavoritesStore
            let index: AppIndex

            init(systemLanguages: [String]? = nil) throws {
                scratch = try ScratchDirectory("app-installations")
                preferences = try ScratchDefaults("app-installations")
                root = scratch.url.resolvingSymlinksInPath()
                let defaults = preferences.defaults
                ranking = LauncherRankingStore(fileURL: root.appending(path: "ranking.json"))
                aliases = AliasStore(defaults: defaults)
                visibility = VisibilityStore(defaults: defaults)
                favorites = FavoritesStore(defaults: defaults)
                hotKeys = HotKeyManager(defaults: defaults, center: FakeHotKeyCenter())
                if let systemLanguages {
                    index = AppIndex(ranking: ranking, aliases: aliases, systemLanguages: { systemLanguages })
                } else {
                    index = AppIndex(ranking: ranking, aliases: aliases)
                }
            }

            func scan(scopes: [URL]) async {
                let settings = AppSettings(defaults: preferences.defaults, domain: preferences.name)
                settings.searchScopes = scopes.map(\.path)
                settings.launcherShowsSuggestions = true
                settings.rootSearchSensitivity = .default
                index.start(settings: settings)
                await index.refresh()
            }

            func results(_ query: String) -> AppIndex.Results {
                index.orderedResults(
                    query: query, visibility: visibility, favorites: favorites, hotKeys: hotKeys)
            }
        }

        @MainActor
        private struct MixedFavorites {
            private let scratch: ScratchDirectory
            let preferences: ScratchDefaults
            let store: FavoritesStore
            let root: URL
            let app: AppEntry
            let folder: FileSearchResult
            let file: FileSearchResult

            init() throws {
                scratch = try ScratchDirectory("mixed-favorites")
                preferences = try ScratchDefaults("mixed-favorites")
                root = scratch.url
                let appURL = root.appending(path: "Fixture.app", directoryHint: .isDirectory)
                app = AppEntry(
                    id: appURL.path, name: "Fixture", url: appURL, bundleID: "com.example.fixture",
                    kind: .application)
                folder = FileSearchResult(
                    url: root.appending(path: "Projects"), isDirectory: true, homeDirectory: root)
                file = FileSearchResult(
                    url: root.appending(path: "Résumé #1? 100%.txt"), isDirectory: false, homeDirectory: root)
                store = FavoritesStore(defaults: preferences.defaults)
                store.toggle(folder)
                store.toggle(app)
                store.toggle(file)
            }
        }

        private struct LocalizedApp {
            let url: URL
            let bundleID = "com.tinycast.localized-fixture.\(UUID())"

            init(in root: URL, systemLanguage: String, interfaceLanguage: String) throws {
                url = root.appending(path: "Localized.app", directoryHint: .isDirectory)
                try writeApp(
                    at: url, id: bundleID, version: "1.0",
                    names: ["CFBundleDevelopmentRegion": "en", "CFBundleDisplayName": "DeclaredFixtureName"])
                let resources = url.appending(path: "Contents/Resources", directoryHint: .isDirectory)
                try writePlist(
                    ["CFBundleDisplayName": "SystemLanguageFixture"],
                    to: resources.appending(path: "\(systemLanguage).lproj/InfoPlist.strings"))
                if interfaceLanguage != systemLanguage {
                    try writePlist(
                        ["CFBundleDisplayName": "InterfaceOnlyFixture"],
                        to: resources.appending(path: "\(interfaceLanguage).lproj/InfoPlist.strings"))
                }
            }
        }

        nonisolated private static func writeApp(
            at url: URL, id: String, version: String, names: [String: String] = [:]
        ) throws {
            var info: [String: String] = [
                "CFBundleIdentifier": id,
                "CFBundleShortVersionString": version,
                "CFBundleVersion": "1",
                "CFBundleName": url.deletingPathExtension().lastPathComponent,
                "CFBundlePackageType": "APPL",
                "CFBundleExecutable": "Fixture"
            ]
            info.merge(names) { _, name in name }
            try writePlist(info, to: url.appending(path: "Contents/Info.plist"))
        }

        nonisolated private static func writePlist(_ plist: [String: String], to url: URL) throws {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(
                to: url)
        }
    }
}
