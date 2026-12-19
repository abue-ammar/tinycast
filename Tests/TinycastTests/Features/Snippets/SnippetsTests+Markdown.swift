import Foundation
import Testing

@testable import Tinycast

extension SnippetsTests {
    private static let codecFile = URL(filePath: "/tmp/codec.md")

    @Test func markdownRoundTripsEscapedScalarsAndPreservesBodyBoundaries() throws {
        let snippet = Snippet(
            name: "Quote \" slash \\ line\nreturn\rtab\t雪", text: "\nFirst body line\n\nLast body line\r\n",
            keyword: "!\"\\\n\t", isEnabled: false, showsConfirmation: true)
        let source = SnippetMarkdownSerializer.serialize(snippet)

        let frontmatter = [
            "---", #"name: "Quote \" slash \\ line\nreturn\rtab\t雪""#, #"keyword: "!\"\\\n\t""#,
            "enabled: false", "show_confirmation: true", "---", ""
        ].joined(separator: "\n")
        #expect(source.hasPrefix(frontmatter))
        let decoded = try SnippetMarkdownSerializer.parse(content: source, fileURL: Self.codecFile)
        #expect(decoded == snippet)
        #expect(decoded.text == "\nFirst body line\n\nLast body line\r\n")
    }

    @Test(
        arguments: [
            ("Safe\"\nenabled: false", nil, "\nenabled: false\nenabled:"),
            ("Safe\r\nenabled: false", "!key\r\nshow_confirmation: false", "Safe\r\nenabled")
        ] as [(String, String?, String)])
    func quotedScalarsCannotAddFrontmatterLines(
        _ name: String, _ keyword: String?, _ forbidden: String
    ) throws {
        let snippet = Snippet(name: name, text: "Body", keyword: keyword)
        let source = SnippetMarkdownSerializer.serialize(snippet)

        #expect(!source.contains(forbidden))
        #expect(try SnippetMarkdownSerializer.parse(content: source, fileURL: Self.codecFile) == snippet)
    }

    @Test func crlfFrontmatterConsumesOnlyItsStructuralBoundary() throws {
        let source = "---\r\nname: \"CRLF\"\r\nshow_confirmation: true\r\n---\r\n\r\nBody\r\n"
        let snippet = try SnippetMarkdownSerializer.parse(content: source, fileURL: Self.codecFile)
        #expect(snippet.showsConfirmation)
        #expect(snippet.text == "\r\nBody\r\n")
    }

    @Test func missingOptionsDefaultOffAndOnlyAnExplicitPinIsSerialized() throws {
        let snippet = try SnippetMarkdownSerializer.parse(
            content: "---\nname: \"No HUD\"\n---\nBody", fileURL: Self.codecFile)
        #expect(!snippet.showsConfirmation)
        #expect(!snippet.isPinned)
        #expect(!SnippetMarkdownSerializer.serialize(snippet).contains("pinned"))

        let pinned = Snippet(name: "Pinned", text: "Body", isPinned: true)
        let source = SnippetMarkdownSerializer.serialize(pinned)
        #expect(
            source.hasPrefix(
                "---\nname: \"Pinned\"\nenabled: true\nshow_confirmation: false\npinned: true\n---\n"))
        #expect(try SnippetMarkdownSerializer.parse(content: source, fileURL: Self.codecFile) == pinned)
    }

    @Test func interiorDelimitersRemainInTheBody() throws {
        let snippet = try SnippetMarkdownSerializer.parse(
            content: "---\nname: \"Delimiter Body\"\nenabled: true\n---\nFirst\n---\nLast\n",
            fileURL: Self.codecFile)
        #expect(snippet.text == "First\n---\nLast\n")
    }

    @Test func inexactOpeningDelimiterLeavesTheEntireSourceInTheBody() throws {
        let source = "--- not frontmatter\n\nBody"
        let snippet = try SnippetMarkdownSerializer.parse(
            content: source, fileURL: URL(filePath: "/tmp/body-only-name.md"))
        #expect(snippet.name == "Body Only Name")
        #expect(snippet.text == source)
    }

    @Test(arguments: ["---\nname: \" \\t \"\n---\nBody", "---\nname: \"\"\n---\nBody"])
    func blankFrontmatterNamesFallBackToTheFilename(_ source: String) throws {
        let snippet = try SnippetMarkdownSerializer.parse(
            content: source, fileURL: URL(filePath: "/tmp/blank-name-file.md"))
        #expect(snippet.name == "Blank Name File")
    }

    @Test(arguments: [
        "---\r\nname: \"Safe\r\nenabled: false\"\r\n---\r\nBody",
        "---\npinned: yes\n---\n", "---\nshow_confirmation: TRUE\n---\n",
        "---\nname: \"Broken\"\n", "---\nname: \"Broken\"\n--- \n", "---\nname: Broken\n---\n",
        "---\nname: \"Bad\\q\"\n---\n", "---\nenabled: FALSE\n---\n", "---\nname: \"A\"\nname: \"B\"\n---\n",
        "---\nshowInLauncher: false\n---\n", "---\nunknown: \"value\"\n---\n",
        "---\ncategory: \"Work\"\n---\n", "---\nshow_in_launcher: true\n---\n",
        "---\nshow_hud: true\n---\n"
    ])
    func invalidFrontmatterReportsTheSourcePath(_ source: String) {
        let error = #expect(throws: SnippetMarkdownSerializer.ParseError.self) {
            try SnippetMarkdownSerializer.parse(content: source, fileURL: Self.codecFile)
        }
        #expect(error?.localizedDescription.contains(Self.codecFile.path) == true)
    }
}
