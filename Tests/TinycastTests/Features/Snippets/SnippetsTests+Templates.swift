import Foundation
import Synchronization
import Testing

@testable import Tinycast

extension SnippetsTests {
    typealias Engine = SnippetTemplateEngine

    @Test(arguments: [
        ("{datetime}", "Jul 24, 2026 at 1:05\u{202F}PM"),
        ("{day}", "Friday"),
        (#"{date offset="+1d"}"#, "Jul 25, 2026"),
        ("{day offset=-3d}", "Tuesday"),
        (#"{date offset="+2y +5M"}"#, "Dec 24, 2028"),
        (#"{time offset="+3h +30m"}"#, "4:35\u{202F}PM"),
        (#"{date locale="fr-FR"}"#, "24 juil. 2026"),
        (#"{date offset="-1d" format="yyyy-MM-dd"}"#, "2026-07-23"),
        ("{date format=yyyy-MM-dd}", "2026-07-24"),
        ("{date format=MMMM d, yyyy}", "July 24, 2026"),
        ("{date format=MMM d offset=+1d}", "Jul 25"),
        ("{date offset=+1d format=MMM d}", "Jul 25"),
        (#"{date format="yyyy|MM"}"#, "2026|07"),
        ("{date format=\u{201C}yyyy|MM\u{201D}}", "2026|07")
    ])
    func datesUseTheRequestedStyleOffsetAndLocale(_ template: String, _ expected: String) throws {
        #expect(Engine.expand(text: template, context: try Self.templateContext()).text == expected)
    }

    @Test(arguments: [
        #"{date offset="+1w"}"#, #"{date offset="d"}"#, #"{date format="yyyy" locale="fr-FR"}"#,
        "{date format=}", "{clipboard offset=-1}", "{clipboard | shout}", "{cursor | uppercase}",
        #"{argument name="Tone" options=", "}"#, "{date format=\u{201C}yyyy}", "{weather}",
        #"{date style="long"}"#, #"{date offset="+1d" offset="+2d"}"#, #"{date format="yyyy}"#,
        "{uuid offset=1}"
    ])
    func invalidPlaceholderStaysLiteral(_ template: String) throws {
        #expect(Engine.expand(text: template, context: try Self.templateContext()).text == template)
    }

    @Test(arguments: [
        ("{clipboard}", "  newest  "),
        ("{clipboard offset=1}|{clipboard offset=2}", "older|oldest"),
        ("{clipboard offset=9}", ""),
        ("{selection | uppercase}|{selection | lowercase}", "PICKED|picked"),
        ("{clipboard | trim}", "newest"),
        ("{clipboard | trim | uppercase}", "NEWEST"),
        ("{clipboard | raw}", "  newest  ")
    ])
    func clipboardHistoryAndSelectionSupportModifierPipelines(_ template: String, _ expected: String) throws {
        #expect(Engine.expand(text: template, context: try Self.templateContext()).text == expected)
    }

    @Test(arguments: [
        (#"{argument name="U" | percent-encode}"#, ["U": "a b/c?d&e=f~g-h"], "a%20b%2Fc%3Fd%26e%3Df~g-h"),
        (#"{argument name="J" | json-stringify}"#, ["J": "a\"b\\c\nd"], "a\\\"b\\\\c\\nd")
    ])
    func argumentModifiersEncodeValues(
        _ template: String, _ values: [String: String], _ expected: String
    ) throws {
        #expect(
            Engine.expand(text: template, context: try Self.templateContext(), userArguments: values).text
                == expected)
    }

    @Test func eachUUIDTokenDrawsItsOwnValue() throws {
        let counter = Mutex(0)
        let context = try Self.templateContext(makeUUID: {
            counter.withLock { number in
                number += 1
                return "uuid-\(number)"
            }
        })

        #expect(Engine.expand(text: "{uuid}|{uuid}", context: context).text == "uuid-1|uuid-2")
    }

    @Test func emptyClipboardHistoryExpandsToEmptyText() throws {
        let context = try Self.templateContext(clipboard: [], selection: "")
        #expect(
            Engine.expand(Self.record("/tmp/ph-empty.md", "[{clipboard}]"), snippets: [], context: context)
                .text == "[]")
    }

    @Test(arguments: [
        ([String: String](), "happy"),
        (["Tone": "sad"], "sad")
    ])
    func argumentDefaultYieldsToExplicitInput(_ values: [String: String], _ expected: String) throws {
        let result = Engine.expand(
            text: #"{argument name="Tone" default="happy"}"#, context: try Self.templateContext(),
            userArguments: values)
        #expect(result.text == expected)
        #expect(result.missingArguments.isEmpty)
    }

    @Test(arguments: [
        (
            #"{argument name="Tone" options="happy, sad, professional"}"#, "Tone",
            ["happy", "sad", "professional"]
        ),
        ("{argument options=\u{201C}a@x.dev, b@x.dev\u{201D}}", "Argument", ["a@x.dev", "b@x.dev"]),
        (#"{argument name="Repository"}"#, "Repository", [])
    ])
    func missingArgumentsCarryNamesAndChoices(_ template: String, _ name: String, _ choices: [String]) throws
    {
        let result = Engine.expand(text: template, context: try Self.templateContext())
        #expect(result.missingArguments == [.init(name: name, options: choices)])
    }

    @Test func straightQuoteInsideCurlyQuotesRemainsPartOfTheName() throws {
        let result = Engine.expand(
            text: "{argument name=\u{201C}Say \"hi\"\u{201D} default=x}", context: try Self.templateContext())
        #expect(result.text == "x")
        #expect(
            Engine.declaredArguments(in: "{argument name=\u{201C}Say \"hi\"\u{201D}}").map(\.name) == [
                "Say \"hi\""
            ])
    }

    @Test(arguments: [
        (
            #"{argument name="Tone" default="happy"}"#,
            [Engine.DeclaredArgument(name: "Tone", options: [], isOptional: true)]
        ),
        (
            #"{argument name="Tone" default="happy"}/{argument name="Tone"}"#,
            [.init(name: "Tone", options: [], isOptional: false)]
        ),
        (
            #"{argument name="Tone" options="happy, sad"}"#,
            [.init(name: "Tone", options: ["happy", "sad"], isOptional: false)]
        ),
        ("https://x.dev/?q={clipboard}", [])
    ])
    func argumentDeclarationsExposeRequirednessAndOptions(
        _ template: String, _ expected: [Engine.DeclaredArgument]
    ) {
        #expect(Engine.declaredArguments(in: template) == expected)
    }

    @Test func argumentDeclarationsFollowFirstAppearance() {
        let arguments = Engine.declaredArguments(
            in: #"{argument name="Repo"}/{argument name="Branch"}?q={argument name="Repo"}"#)
        #expect(arguments.map(\.name) == ["Repo", "Branch"])
    }

    @Test(arguments: [
        ("{date}|{time}", "Jul 24, 2026|1:05\u{202F}PM"),
        (
            #"{"generated":"{date}"}|struct { value: {time} }"#,
            "{\"generated\":\"Jul 24, 2026\"}|struct { value: 1:05\u{202F}PM }"
        )
    ])
    func namedSnippetsExpandDatesInsideLiteralBraces(_ template: String, _ expected: String) throws {
        let source = Self.record("/tmp/date-values.md", template)
        #expect(
            Engine.expand(source, snippets: [source], context: try Self.templateContext()).text == expected)
    }

    @Test func missingArgumentsStayLiteralAndSuppliedValuesDoNotBecomeTokens() throws {
        let template =
            #"C:{clipboard}|S:{selection}|D:{date format="yyyy-MM-dd HH:mm"}|"#
            + #"{argument name="First"}|{argument}|{argument name="First"}"#
        let source = Self.record("/tmp/values.md", template)
        let context = try Self.templateContext(clipboard: ["{date} 📋"], selection: "{cursor} selected")
        let missing = Engine.expand(source, snippets: [source], context: context)
        #expect(missing.missingArguments.map(\.name) == ["First", "Argument"])
        #expect(missing.text.hasSuffix(#"{argument name="First"}|{argument}|{argument name="First"}"#))

        let supplied = Engine.expand(
            source, snippets: [source], context: context,
            userArguments: ["First": "{clipboard}", "Argument": "{cursor}"])
        #expect(
            supplied.text
                == "C:{date} 📋|S:{cursor} selected|D:2026-07-24 13:05|{clipboard}|{cursor}|{clipboard}")
        #expect(supplied.cursorOffsetFromEnd == nil)
        #expect(supplied.missingArguments.isEmpty)
    }

    @Test func completingAPromptUsesTheCapturedExpansionContext() throws {
        let source = Self.record(
            "/tmp/prompt-context.md",
            #"{clipboard}|{selection}|{date format="HH:mm"}|{argument name="Value"}"#)
        let context = try Self.templateContext(clipboard: ["{date} 📋"], selection: "{cursor} selected")

        let before = Engine.expand(source, snippets: [source], context: context)
        let after = Engine.expand(
            source, snippets: [source], context: context, userArguments: ["Value": "Done"])

        #expect(after.text == before.text.replacingOccurrences(of: #"{argument name="Value"}"#, with: "Done"))
    }

    @Test func referencesUseCaseInsensitiveLookupAndStablePathPriority() throws {
        let source = Self.record("/tmp/references.md", "{snippet:cHiLd}|{snippet:!kEy}|{snippet:missing}")
        let first = Self.record("/tmp/z-child.md", "Z", name: "Child")
        let winner = Self.record("/tmp/a-child.md", "A", name: "Child", keyword: "!CHILD")
        let keyword = Self.record("/tmp/keyword.md", "K", name: "Other", keyword: "!Key")
        let result = Engine.expand(
            source, snippets: [first, keyword, source, winner], context: try Self.templateContext())
        #expect(result.text == "A|K|{snippet:missing}")
    }

    @Test(arguments: [#"{snippet name="Child"}"#, "{snippet:Child}"])
    func bothReferenceSpellingsExpandTheChild(_ template: String) throws {
        let child = Self.record("/tmp/ph-child.md", "nested", name: "Child")
        let source = Self.record("/tmp/ph-root.md", template)
        #expect(
            Engine.expand(source, snippets: [child, source], context: try Self.templateContext()).text
                == "nested")
    }

    @Test(
        arguments: [
            ("Disabled", "!disabled", "{snippet:Disabled}|{snippet:!disabled}"),
            ("Off", nil, #"{snippet name="Off"}"#)
        ] as [(String, String?, String)])
    func disabledSnippetsStayLiteral(_ name: String, _ keyword: String?, _ template: String) throws {
        let child = Self.record(
            "/tmp/disabled-child.md", "Secret", name: name, keyword: keyword, enabled: false)
        let source = Self.record("/tmp/disabled-references.md", template)
        #expect(
            Engine.expand(source, snippets: [child, source], context: try Self.templateContext()).text
                == template)
    }

    @Test func firstNestedCursorWinsAndAllCursorTokensDisappear() throws {
        let child = Self.record("/tmp/cursor-child.md", "👨‍👩‍👧‍👦{cursor}é{cursor}", name: "Cursor Child")
        let source = Self.record("/tmp/cursor-root.md", "🙂{snippet:Cursor Child}終{cursor}")
        let result = Engine.expand(source, snippets: [source, child], context: try Self.templateContext())

        #expect(result.text == "🙂👨‍👩‍👧‍👦é終")
        #expect(result.cursorOffsetFromEnd == 2)
    }

    @Test func nestedArgumentsFollowTheirExpandedOrder() throws {
        let child = Self.record(
            "/tmp/nested-arguments.md", #"{argument name="Nested"}|{argument name="Root"}"#,
            name: "Nested Arguments")
        let root = Self.record(
            "/tmp/argument-root.md",
            #"{argument name="Root"}|{snippet:Nested Arguments}|{argument name="Last"}"#)
        let result = Engine.expand(root, snippets: [root, child], context: try Self.templateContext())
        #expect(result.missingArguments.map(\.name) == ["Root", "Nested", "Last"])
    }

    @Test func referenceCyclesLeaveTheFirstRepeatedReferenceVisible() throws {
        let a = Self.record("/tmp/cycle-a.md", "{snippet:B}", name: "A")
        let b = Self.record("/tmp/cycle-b.md", "{snippet:A}", name: "B")
        #expect(Engine.expand(a, snippets: [a, b], context: try Self.templateContext()).text == "{snippet:A}")
    }

    @Test func referencesStopAtTheDepthLimit() throws {
        let records = (0...6).map {
            Self.record("/tmp/depth-\($0).md", $0 == 6 ? "End" : "{snippet:S\($0 + 1)}", name: "S\($0)")
        }
        let root = try #require(records.first)
        #expect(
            Engine.expand(root, snippets: records, context: try Self.templateContext()).text == "{snippet:S6}"
        )
    }

    @Test(arguments: [
        ("q={clipboard}", "q=a b&c"),
        ("{snippet:Child}", "{snippet:Child}"),
        ("{clipboard}", "a b&c"),
        ("{selection}", "a b&c"),
        ("{selectedText}", "a b&c"),
        ("{SelectedText}", "a b&c"),
        ("{selectedText | trim | uppercase}", "A B&C"),
        ("{selectedText offset=1}", "{selectedText offset=1}")
    ])
    func bareTemplatesAndSelectionAliasesExpandWithoutARecord(_ template: String, _ expected: String) throws {
        #expect(Engine.expand(text: template, context: try Self.urlContext()).text == expected)
    }

    @Test(
        arguments: [
            ("https://x.com/?q={clipboard}", [:], "https://x.com/?q=a%20b%26c"),
            ("https://x.com/a b?q={selection}", [:], "https://x.com/a b?q=a%20b%26c"),
            ("{clipboard | uppercase}", [:], "A%20B%26C"),
            ("{clipboard | raw}", [:], "a b&c"),
            ("{clipboard | percent-encode}", [:], "a%20b%26c"),
            (#"{argument name="A"}"#, ["A": "x y"], "x%20y"),
            ("{selectedText}", [:], "a%20b%26c")
        ] as [(String, [String: String], String)])
    func percentEncodingRunsAfterModifiersAndTargetsValues(
        _ template: String, _ values: [String: String], _ expected: String
    ) throws {
        let result = Engine.expand(
            text: template, context: try Self.urlContext(), userArguments: values, encoding: .percentEncoding)
        #expect(result.text == expected)
    }

    @Test(arguments: [
        ("a {selection} b", true), ("a {selectedText} b", true), ("{clipboard} {date}", false),
        ("{selection offset=1}", false)
    ])
    func readsSelectionRecognizesOnlyValidSelectionTokens(_ template: String, _ expected: Bool) throws {
        #expect(Engine.expand(text: template, context: try Self.urlContext()).readsSelection == expected)
    }

    @Test func snippetsCanUseTheAliasAndReportSelectionReadsInReferences() throws {
        let context = try Self.urlContext()
        let alias = Self.record("/tmp/alias.md", "[{selectedText}]")
        #expect(Engine.expand(alias, snippets: [], context: context).text == "[a b&c]")

        let child = Self.record("/tmp/quoting.md", "> {selection}", name: "Quoting")
        let root = Self.record("/tmp/quoted.md", "{snippet:Quoting}")
        #expect(Engine.expand(root, snippets: [child, root], context: context).readsSelection)
    }

    @Test(arguments: [
        ("{query}", ["Argument": "hi"], "hi"),
        ("{Query}", ["Argument": "hi"], "hi"),
        (#"{query name="Keyword"}"#, ["Keyword": "x"], "x"),
        (#"{argument name="query"}"#, ["query": "kept"], "kept")
    ])
    func queryAliasKeepsArgumentNamesAndParameters(
        _ template: String, _ values: [String: String], _ expected: String
    ) throws {
        #expect(
            Engine.expand(text: template, context: try Self.urlContext(), userArguments: values).text
                == expected)
    }

    private static func urlContext() throws -> Engine.ExpansionContext {
        try templateContext(clipboard: ["a b&c"], selection: "a b&c", hour: 0, minute: 0)
    }

    private static func templateContext(
        clipboard: [String] = ["  newest  ", "older", "oldest"], selection: String = "picked",
        hour: Int = 13, minute: Int = 5, makeUUID: @escaping @Sendable () -> String = { UUID().uuidString }
    ) throws -> Engine.ExpansionContext {
        let zone = try #require(TimeZone(secondsFromGMT: 0))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let time = try #require(
            calendar.date(from: DateComponents(year: 2026, month: 7, day: 24, hour: hour, minute: minute)))
        return Engine.ExpansionContext(
            clipboardHistory: clipboard, selection: selection, now: time, calendar: calendar,
            locale: Locale(identifier: "en_US_POSIX"), timeZone: zone, makeUUID: makeUUID)
    }
}
