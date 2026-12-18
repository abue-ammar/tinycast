import Foundation
import Testing

@testable import Tinycast

@Suite("Deep Links")
struct DeepLinkTests {
    static let scheme = "tinycast"
    static let snippetPath = "/Users/me/Snippets/Sign off ✍️.md"

    enum StoredRow: CaseIterable, Sendable {
        case customWindowSize, windowLayout, windowRoom, quickAction, customCommand, quicklink
        case appleShortcut

        var prefix: String {
            switch self {
            case .customWindowSize: CustomWindowSize.entryIDPrefix
            case .windowLayout: WindowLayout.entryIDPrefix
            case .windowRoom: Room.entryIDPrefix
            case .quickAction: CustomQuickAction.entryIDPrefix
            case .customCommand: CustomCommand.entryIDPrefix
            case .quicklink: Quicklink.entryIDPrefix
            case .appleShortcut: AppleShortcut.entryIDPrefix
            }
        }

        func action(_ id: UUID) -> HotKeyAction {
            switch self {
            case .customWindowSize: .customWindowSize(id: id)
            case .windowLayout: .windowLayout(id: id)
            case .windowRoom: .windowRoom(id: id)
            case .quickAction: .quickAction(id: id)
            case .customCommand: .customCommand(id: id)
            case .quicklink: .quicklink(id: id)
            case .appleShortcut: .appleShortcut(id: id)
            }
        }
    }

    static let namedActions: [HotKeyAction] =
        CommandID.allCases.compactMap(\.hotKeyAction)
        + SystemAction.ID.allCases.map { .systemAction(id: $0) }
        + WindowCommand.ID.allCases.map { .windowCommand(id: $0) }
        + [
            .snippet(id: "/Users/me/Snippets/a.md"),
            .extensionCommand(ExtensionCommandID(extensionID: "hello", command: "greet"))
        ]

    static let unnamedActions: [HotKeyAction] = [
        .togglePalette, .dictation, .app(bundleID: "com.apple.Safari"),
        .settingsPane(bundleID: "com.apple.Wallpaper-Settings.extension"), .command(.quit)
    ]

    // MARK: - Entry rows

    @Test(arguments: CommandID.allCases)
    func aCommandLinksOnlyWhenItTakesAShortcut(_ command: CommandID) {
        if let action = command.hotKeyAction {
            #expect(Self.roundTrip(command.rawValue) == action)
        } else {
            #expect(DeepLink.url(forEntryID: command.rawValue, scheme: Self.scheme) == nil)
        }
    }

    @Test(arguments: SystemActionCatalog.all)
    func aSystemActionRoundTrips(_ action: SystemAction) {
        #expect(Self.roundTrip(action.entryID) == .systemAction(id: action.id))
    }

    @Test(arguments: WindowCommandCatalog.all)
    func aWindowCommandRoundTrips(_ command: WindowCommand) {
        #expect(Self.roundTrip(command.entryID) == .windowCommand(id: command.id))
    }

    @Test(arguments: StoredRow.allCases)
    func aStoredRowRoundTripsByUUID(_ row: StoredRow) {
        let id = UUID()
        #expect(Self.roundTrip(row.prefix + id.uuidString.lowercased()) == row.action(id))
    }

    @Test(arguments: StoredRow.allCases)
    func aStoredRowsActionNamesItsEntryID(_ row: StoredRow) {
        let id = UUID()
        #expect(row.action(id).entryID == row.prefix + id.uuidString.lowercased())
    }

    @Test func aSnippetsFilePathSurvivesPercentEncoding() {
        #expect(
            Self.roundTrip(StoredSnippet.entryIDPrefix + Self.snippetPath) == .snippet(id: Self.snippetPath))
    }

    @Test(arguments: namedActions)
    func anActionsEntryIDParsesBackToIt(_ action: HotKeyAction) {
        #expect(action.entryID.flatMap(HotKeyAction.init(entryID:)) == action)
    }

    @Test(arguments: unnamedActions)
    func anActionWithoutAnEntryIDHasNoLink(_ action: HotKeyAction) {
        #expect(action.entryID == nil)
    }

    @Test func aCommandsLinkReadsAsItsEntryID() {
        #expect(
            DeepLink.url(forEntryID: "command:clipboard-history", scheme: Self.scheme)?.absoluteString
                == "tinycast://command/clipboard-history")
    }

    @Test func aLinkIsBuiltInTheSchemeItIsGiven() {
        #expect(
            DeepLink.url(forEntryID: "window-command:left-half", scheme: "tinycast-dev")?.absoluteString
                == "tinycast-dev://window-command/left-half")
    }

    @Test func schemeAndKindAreCaseInsensitive() {
        #expect(Self.resolve("TINYCAST://Window-Command/left-half") == .windowCommand(id: .leftHalf))
    }

    @Test func anUppercaseUUIDStillResolves() {
        let id = UUID()
        #expect(Self.resolve("tinycast://quicklink/\(id.uuidString.uppercased())") == .quicklink(id: id))
    }

    // MARK: - Refusals

    @Test(arguments: ["/Applications/Safari.app", "command:nope", "extension-command:hello"])
    func anEntryIDOutsideTheLinkableRowsHasNoLink(_ entryID: String) {
        #expect(DeepLink.url(forEntryID: entryID, scheme: Self.scheme) == nil)
    }

    @Test(arguments: [
        ("tinycast-dev://command/clipboard-history", "tinycast"),
        ("tinycast://command/clipboard-history", "tinycast-dev")
    ])
    func aLinkThatIsNotThisBuildsBuiltInFallsThrough(_ link: String, _ scheme: String) {
        #expect(Self.parse(link, scheme: scheme) == nil)
    }

    @Test(arguments: ["tinycast://command", "tinycast://command/", "tinycast://command/nope"])
    func aMissingOrUnknownCommandDoesNotResolve(_ link: String) {
        #expect(Self.resolve(link) == nil)
    }

    @Test(arguments: [
        "tinycast://search/more", "tinycast://settings", "tinycast://settings/ai/providers",
        "tinycast://note/a/b.md", "tinycast://note/.", "tinycast://note/..", "tinycast://note/%2E%2E",
        "tinycast://chat/nope", "tinycast://window-size"
    ])
    func aMalformedRouteIsRefused(_ link: String) {
        #expect(Self.parse(link) == nil)
    }

    // MARK: - Routes

    @Test(arguments: [
        ("tinycast://", DeepLink.launcher(fallbackText: nil)),
        ("tinycast://search?fallbackText=2%2B2", .launcher(fallbackText: "2+2")),
        ("tinycast://settings/Permissions", .settings(slug: "permissions")),
        ("tinycast://command/clipboard-history", .entry(.command(.clipboardHistory), .none)),
        (
            "tinycast://system-action/set-volume?fallbackText=40",
            .entry(.systemAction(id: .setVolume), DeepLinkInput(fallbackText: "40"))
        )
    ])
    func aRouteParsesToItsDestination(_ link: String, _ expected: DeepLink) {
        #expect(Self.parse(link) == expected)
    }

    @Test func aNotesLinkReadsBackAsItsFileName() {
        let note = "Groceries & plans?.md"
        let url = DeepLink.url(forNote: note, scheme: Self.scheme)
        #expect(url.flatMap { DeepLink(url: $0, scheme: Self.scheme) } == .note(name: note))
    }

    @Test func aChatsLinkReadsBackAsItsID() {
        let chat = UUID()
        let url = DeepLink.url(forChat: chat, scheme: Self.scheme)
        #expect(url.flatMap { DeepLink(url: $0, scheme: Self.scheme) } == .chat(id: chat))
    }

    @Test func onlyALinkFromOutsideMayOpenAQuicklink() {
        let quicklink = HotKeyAction.quicklink(id: UUID())
        #expect(DeepLinkSource.outside.mayRun(quicklink))
        #expect(!DeepLinkSource.tinycast.mayRun(quicklink))
        #expect(DeepLinkSource.tinycast.mayRun(.command(.searchFiles)))
    }

    // MARK: - Input

    @Test(arguments: [("fallbackText=caf%C3%A9%20%F0%9F%98%80", "café 😀"), ("FALLBACKTEXT=hi", "hi")])
    func fallbackTextIsPercentDecodedUnderAnyCase(_ query: String, _ expected: String) throws {
        #expect(try #require(Self.input(query)).fallbackText == expected)
    }

    @Test(arguments: ["fallbackText=", "launchType=background"])
    func anEmptyOrUnknownParameterIsNoInput(_ query: String) throws {
        #expect(try #require(Self.input(query)).isEmpty)
    }

    @Test(arguments: [
        ("arguments=%7B%22Query%22%3A%22rust%22%7D", DeepLinkInput.Arguments.named(["Query": "rust"])),
        ("arguments=%5B%22a%22%2C%22b%22%5D", .positional(["a", "b"])),
        (
            "arguments=%7B%22n%22%3A3%2C%22x%22%3A1.5%2C%22b%22%3Atrue%2C%22z%22%3Anull%7D",
            .named(["n": "3", "x": "1.5", "b": "true", "z": ""])
        )
    ])
    func argumentsDecodeAsTheTextAFieldWouldHold(_ query: String, _ expected: DeepLinkInput.Arguments) throws
    {
        #expect(try #require(Self.input(query)).arguments == expected)
    }

    @Test(arguments: [
        ("context=%7B%22name%22%3A%22Docs%22%7D", DeepLinkInput.Context.fields(["name": "Docs"])),
        (
            "context=%5B%7B%22name%22%3A%22A%22%7D%2C%7B%22name%22%3A%22B%22%7D%5D",
            .list([["name": "A"], ["name": "B"]])
        )
    ])
    func contextIsAnObjectOrABatchOfThem(_ query: String, _ expected: DeepLinkInput.Context) throws {
        #expect(try #require(Self.input(query)).context == expected)
    }

    @Test(arguments: [
        "arguments=nope", "arguments=%7B%22a%22%3A%7B%7D%7D", "context=%5B%22a%22%5D",
        "context=%5B%7B%22a%22%3A%5B%5D%7D%5D",
        "fallbackText=" + String(repeating: "a", count: DeepLinkInput.maximumParameterBytes + 1)
    ])
    func malformedOrOversizedInputRefusesTheLink(_ query: String) {
        #expect(Self.input(query) == nil)
    }

    @Test func theCapCountsBytesSoCombiningMarksCannotHideInOneCharacter() {
        let marks = "a" + String(repeating: "\u{301}", count: DeepLinkInput.maximumParameterBytes)
        #expect(DeepLinkInput(queryItems: [URLQueryItem(name: "fallbackText", value: marks)]) == nil)
    }

    // MARK: - Field values

    private static let search = ExtensionManifest.Command(
        name: "search", title: "Search", mode: .view,
        arguments: [
            .init(name: "query", title: "Query", isRequired: true),
            .init(name: "mode", title: "Mode", kind: .choice, options: ["All", "Exact"], defaultValue: "All"),
            .init(name: "token", title: "Token", isRequired: true, kind: .secure)
        ])

    @Test func extensionLinksCarryOnlyTheDraftsDeclaredPublicValues() throws {
        let id = ExtensionCommandID(extensionID: "example", command: "search")
        let draft = ["query": " C++ & café ", "mode": "Exact", "token": "secret", "other": "private"]
        let values = Self.search.linkArguments(in: draft)
        #expect(values == ["query": " C++ & café ", "mode": "Exact"])
        #expect(Self.search.linkArguments(in: ["query": "  ", "token": "secret"]).isEmpty)
        let input = DeepLinkInput(arguments: .named(values))
        let url = try #require(DeepLink.url(forEntryID: id.entryID, scheme: Self.scheme, input: input))
        #expect(DeepLink(url: url, scheme: Self.scheme) == .entry(.extensionCommand(id), input))
        #expect(DeepLinkConsentPolicy.requiresConsent(.extensionCommand(id), input: .none))
        #expect(
            DeepLinkConsentPolicy.parts(ofKey: DeepLinkConsentPolicy.key(entryID: id.entryID, input: input))?
                .input == input)
        #expect(input.arguments(for: Self.search) == values)
        #expect(Self.search.missingArgument(in: values)?.name == "token")
        #expect(DeepLinkInput.none.arguments(for: Self.search) == [:])
    }

    @Test func copiedExtensionArgumentsRespectTheSizeOfTheSerializedParameter() throws {
        let id = ExtensionCommandID(extensionID: "example", command: "search")
        let overhead = #"{"query":""}"#.utf8.count
        let text = String(repeating: "a", count: DeepLinkInput.maximumParameterBytes - overhead)
        let full = DeepLinkInput(arguments: .named(["query": text]))
        let url = try #require(DeepLink.url(forEntryID: id.entryID, scheme: Self.scheme, input: full))
        #expect(DeepLink(url: url, scheme: Self.scheme) == .entry(.extensionCommand(id), full))

        let fallback = try #require(
            DeepLinkInput(queryItems: [.init(name: "fallbackText", value: text + "a")]))
        let draft = try #require(fallback.arguments(for: Self.search))
        let oversized = DeepLinkInput(arguments: .named(Self.search.linkArguments(in: draft)))
        #expect(DeepLink.url(forEntryID: id.entryID, scheme: Self.scheme, input: oversized) == nil)
    }

    @Test func fallbackTextFillsOnlyAnUnambiguousTextFieldAndKeepsChoiceDefaults() throws {
        let input = DeepLinkInput(fallbackText: "C++ & café")
        let values = try #require(input.arguments(for: Self.search))
        #expect(values == ["query": "C++ & café"])
        #expect(Self.search.suppliedArguments(in: values) == ["query": "C++ & café", "mode": "All"])
        let fields = try #require(Self.search.arguments)
        let multiple = ExtensionManifest.Command(
            name: "two", title: "Two", mode: .view, arguments: [fields[0], .init(name: "next", title: "Next")]
        )
        let noText = ExtensionManifest.Command(
            name: "none", title: "None", mode: .view, arguments: Array(fields.dropFirst()))
        #expect(input.arguments(for: multiple) == nil)
        #expect(input.arguments(for: noText) == nil)
    }

    @Test(arguments: [
        ["other": "x"], ["query": "ok", "token": "secret"], ["token": ""], ["mode": "invalid"], ["mode": ""]
    ])
    func linksAndSiblingLaunchesRejectTheEntireInvalidInput(_ values: [String: String]) {
        #expect(!Self.search.acceptsLaunchArguments(values))
        #expect(DeepLinkInput(arguments: .named(values)).arguments(for: Self.search) == nil)
    }

    @Test(arguments: [
        "fallbackText=first&fallbackText=second", "arguments=%7B%7D&other=value", "context=%7B%7D",
        "fallbackText=x&arguments=%7B%7D", "launchType=background"
    ])
    func anExtensionLinkCannotSmuggleExtraParameters(_ query: String) {
        #expect(Self.parse("tinycast://extension-command/example/search?" + query) == nil)
    }

    @Test func extensionLinksNeverTakePositionalArgumentsOrPrivateContext() {
        #expect(DeepLinkInput(arguments: .positional(["value"])).arguments(for: Self.search) == nil)
        #expect(DeepLinkInput(context: .fields(["query": "private"])).arguments(for: Self.search) == nil)
    }

    @Test func positionalValuesFillFieldsInOrderAndDropExtras() {
        let input = DeepLinkInput(
            fallbackText: "ignored", arguments: .positional(["main", "fix", "x", "extra"]))
        #expect(
            input.fieldValues(names: Self.fieldNames, fieldID: Self.position)
                == ["$1": "main", "$2": "fix", "$3": "x"])
    }

    @Test func aNamedValueFillsOnlyTheFirstFieldOfThatName() {
        let input = DeepLinkInput(arguments: .named(["Branch": "main", "Other": "y"]))
        #expect(input.fieldValues(names: Self.fieldNames, fieldID: Self.position) == ["$1": "main"])
    }

    @Test func withoutArgumentsFallbackTextFillsTheFirstField() {
        let names = ["Query", "Site"]
        let input = DeepLinkInput(fallbackText: "rust")
        #expect(input.fieldValues(names: names, fieldID: { names[$0] }) == ["Query": "rust"])
    }

    @Test func noInputFillsNothing() {
        #expect(DeepLinkInput.none.fieldValues(names: Self.fieldNames, fieldID: Self.position).isEmpty)
    }

    // MARK: - Settings

    @Test func everySettingsTabHasASlugOfItsOwn() {
        let slugs = SettingsTab.allCases.map(\.slug)
        #expect(Set(slugs).count == slugs.count)
    }

    @Test func eachSlugOpensItsOwnTab() {
        for tab in SettingsTab.allCases {
            #expect(SettingsTab(slug: tab.slug) == tab, "settings/\(tab.slug)")
        }
    }

    @Test func anUnknownSlugOpensNothing() {
        #expect(SettingsTab(slug: "nope") == nil)
    }

    // MARK: - Encoding

    @Test(arguments: [
        DeepLinkInput(fallbackText: "a & b = c + d # é 😀 %20"),
        DeepLinkInput(arguments: .named(["Query": "x/y?z", "Site": ""])),
        DeepLinkInput(arguments: .positional(["a", "", "c"])),
        DeepLinkInput(context: .fields(["name": "Docs", "link": "https://a.b/?q=1"])),
        DeepLinkInput(fallbackText: "t", context: .list([["name": "A"], ["name": "B"]]))
    ])
    func aBuiltLinkReadsBackAsItsInput(_ input: DeepLinkInput) throws {
        let url = try #require(
            DeepLink.url(forEntryID: "command:search-files", scheme: Self.scheme, input: input))
        #expect(DeepLink(url: url, scheme: Self.scheme) == .entry(.command(.searchFiles), input))
    }

    @Test func aLinkWithNoInputHasNoQuery() throws {
        let url = try #require(DeepLink.url(forEntryID: "command:search-files", scheme: Self.scheme))
        #expect(url.query == nil)
    }

    @Test func aSummaryShowsTheInputAsItWasSent() {
        #expect(DeepLinkInput(arguments: .named(["q": "rust"])).summary == #"{"q":"rust"}"#)
    }

    @Test func aLongSummaryIsCut() {
        let summary = DeepLinkInput(fallbackText: String(repeating: "x", count: 500)).summary
        #expect(summary.count == 161)
        #expect(summary.hasSuffix("…"))
    }

    // MARK: - Window size

    @Test func aWindowSizeLinkCarriesItsSize() throws {
        let json = #"{"width":"1200","height":"60%","anchor":"top-left","x":"10","y":"-20"}"#
        let encoded = try #require(json.addingPercentEncoding(withAllowedCharacters: .alphanumerics))
        let size = try #require(Self.windowSize(in: "tinycast://window-size?arguments=" + encoded))
        #expect(size.width == .init(1200, .points))
        #expect(size.height == .init(60, .percent))
        #expect(size.anchor == .topLeft)
        #expect(size.offset == .init(x: 10, y: -20))
    }

    @Test func aWindowSizeLinkKeepsFractionalPercentages() throws {
        let size = try #require(CustomWindowSize(linkFields: ["width": "33.3333%", "height": "66.6667%"]))
        #expect(size.width == .init(33.3333, .percent))
        #expect(size.height == .init(66.6667, .percent))
    }

    @Test func anchorAndOffsetDefault() throws {
        let size = try #require(CustomWindowSize(linkFields: Self.sizeFields))
        #expect(size.anchor == .center)
        #expect(size.offset == .zero)
    }

    @Test(arguments: [
        ("width", "0"), ("width", "101%"), ("width", "100.01%"), ("height", "0.99%"),
        ("width", "800.5"), ("height", "big"), ("anchor", "middle"), ("x", "5000")
    ])
    func anOutOfRangeFieldIsRefusedNotClamped(_ field: String, _ value: String) {
        var fields = Self.sizeFields
        fields[field] = value
        #expect(CustomWindowSize(linkFields: fields) == nil)
    }

    @Test func aSizeNeedsBothSides() {
        #expect(CustomWindowSize(linkFields: ["width": "800"]) == nil)
    }

    // MARK: - Consent

    @Test(arguments: [
        (HotKeyAction.command(.clipboardHistory), false),
        (.command(.createQuicklink), false),
        (.command(.pasteSequentially), true),
        (.command(.openCamera), true),
        (.windowCommand(id: .leftHalf), true),
        (.customCommand(id: UUID()), true)
    ])
    func onlyAnActionThatReachesOutsideTinycastAsks(_ action: HotKeyAction, _ asks: Bool) {
        #expect(DeepLinkConsentPolicy.requiresConsent(action) == asks)
    }

    @Test func aScreenWithNoInputNeverAsks() {
        #expect(!DeepLinkConsentPolicy.requiresConsent(.command(.searchFiles), input: .none))
    }

    @Test func anyInputAsksSinceAPageChoseIt() {
        #expect(DeepLinkConsentPolicy.requiresConsent(.command(.searchFiles), input: Self.downloads))
    }

    @Test func aGrantWithInputNeverCoversTheRowWithout() {
        #expect(
            DeepLinkConsentPolicy.key(entryID: Self.consentEntryID, input: Self.downloads)
                != DeepLinkConsentPolicy.key(entryID: Self.consentEntryID, input: .none))
    }

    @Test func aGrantCoversOnlyItsExactInput() {
        #expect(
            DeepLinkConsentPolicy.key(entryID: Self.consentEntryID, input: Self.downloads)
                != DeepLinkConsentPolicy.key(
                    entryID: Self.consentEntryID, input: DeepLinkInput(fallbackText: "~/")))
    }

    @Test func aKeyReadsBackEvenWithAQuestionMarkInAPath() throws {
        let key = DeepLinkConsentPolicy.key(entryID: Self.consentEntryID, input: Self.downloads)
        let parts = try #require(DeepLinkConsentPolicy.parts(ofKey: key))
        #expect(parts.entryID == Self.consentEntryID)
        #expect(parts.input == Self.downloads)
    }

    @Test func aPlainKeyIsTheRowAlone() throws {
        let parts = try #require(DeepLinkConsentPolicy.parts(ofKey: "system-action:lock-screen"))
        #expect(parts.input == .none)
    }

    // MARK: - Helpers

    private static let fieldNames = ["Branch", "Message", "Branch"]
    private static let sizeFields = ["width": "800", "height": "600"]
    private static let consentEntryID = "snippet:/Users/me/What?.md"
    private static let downloads = DeepLinkInput(fallbackText: "~/Downloads/")

    private static func position(_ index: Int) -> String { "$\(index + 1)" }

    private static func parse(_ link: String, scheme: String = scheme) -> DeepLink? {
        URL(string: link).flatMap { DeepLink(url: $0, scheme: scheme) }
    }

    private static func resolve(_ link: String) -> HotKeyAction? {
        guard case .entry(let action, _)? = parse(link) else { return nil }
        return action
    }

    private static func input(_ query: String) -> DeepLinkInput? {
        guard case .entry(_, let input)? = parse("tinycast://command/clipboard-history?" + query) else {
            return nil
        }
        return input
    }

    private static func windowSize(in link: String) -> CustomWindowSize? {
        guard case .windowSize(let size)? = parse(link) else { return nil }
        return size
    }

    private static func roundTrip(_ entryID: String) -> HotKeyAction? {
        guard let url = DeepLink.url(forEntryID: entryID, scheme: scheme),
            case .entry(let action, _)? = DeepLink(url: url, scheme: scheme)
        else { return nil }
        return action
    }
}
