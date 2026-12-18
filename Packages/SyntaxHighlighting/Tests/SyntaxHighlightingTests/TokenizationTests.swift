import Foundation
import Testing

@testable import SyntaxHighlighting

@Suite("Tokenization")
struct TokenizationTests {
    private struct Example: Sendable {
        let language: String
        let code: String
        let expected: [(String, SyntaxKind)]
        let forbidden: [(String, SyntaxKind)]

        init(
            _ language: String, _ code: String, _ expected: [(String, SyntaxKind)],
            excluding forbidden: [(String, SyntaxKind)] = []
        ) {
            self.language = language
            self.code = code
            self.expected = expected
            self.forbidden = forbidden
        }
    }

    private static let examples: [Example] = [
        Example(
            "swift",
            """
            @MainActor struct Point: Codable {
                let x = 42 // origin
                func scaled(by factor: Double) -> Point { Point(x: "a\\(x)") }
                #if DEBUG
                #endif
            }
            """,
            [
                ("@MainActor", .attribute), ("struct", .keyword), ("Point", .type), ("Codable", .type),
                ("let", .keyword), ("42", .number), ("// origin", .comment), ("func", .keyword),
                ("scaled", .function), ("Double", .type), ("\"a\\(x)\"", .string), ("#if", .attribute)
            ], excluding: [("x", .keyword)]),
        Example("swift", "let a = foo.init(); b.self", [("init", .function)]),
        Example("swift", "let value = view.default", [("let", .keyword)], excluding: [("default", .keyword)]),
        Example(
            "python",
            """
            @dataclass
            class Point(Base):
                def __init__(self, x: int = 0):
                    self.label = f"v={x}"  # note
                    return None

            match command:
                case "go": pass
            MAX_SIZE = 10
            doc = \"\"\"two
            lines\"\"\"
            """,
            [
                ("@dataclass", .attribute), ("class", .keyword), ("Point", .type), ("Base", .type),
                ("def", .keyword), ("__init__", .function), ("self", .keyword), ("int", .type),
                ("f\"v={x}\"", .string), ("# note", .comment), ("None", .constant), ("match", .keyword),
                ("case", .keyword), ("MAX_SIZE", .constant), ("\"\"\"two\nlines\"\"\"", .string)
            ]),
        Example("python", "match = re.match(p, s)", [("match", .function)], excluding: [("match", .keyword)]),
        Example("python", "x = '#not a comment'", [("'#not a comment'", .string)]),
        Example(
            "js",
            """
            const total = items.reduce((a, b) => a + b, 0)
            console.log(`hello ${name}`)
            export type Alias = string
            """,
            [("const", .keyword), ("reduce", .function), ("log", .function), ("`hello ${name}`", .string)],
            excluding: [("type", .keyword)]),
        Example(
            "ts", "export type Alias = string",
            [("export", .keyword), ("type", .keyword), ("Alias", .type), ("string", .type)]),
        Example("ts", "type = 5", [("5", .number)], excluding: [("type", .keyword)]),
        Example(
            "ts", "let a = 0xFF + 1_000 + 3.5e-2 + .5",
            [("0xFF", .number), ("1_000", .number), ("3.5e-2", .number), (".5", .number)]),
        Example(
            "json", #"{"name": "tiny", "n": -1.5e3, "ok": true, "x": null, "list": ["a"]}"#,
            [
                ("\"name\"", .property), ("\"tiny\"", .string), ("1.5e3", .number), ("true", .constant),
                ("null", .constant), ("\"a\"", .string)
            ]),
        Example(
            "yaml",
            """
            name: tinycast  # the app
            list:
              - a: 1
              - "quoted": yes
            url: http://example.com/x
            """,
            [
                ("name", .property), ("# the app", .comment), ("list", .property), ("a", .property),
                ("1", .number), ("\"quoted\"", .property), ("yes", .constant), ("url", .property)
            ], excluding: [("http", .property)]),
        Example(
            "toml",
            """
            [server]
            host = "localhost" # name
            port = 8080
            """,
            [
                ("[server]", .type), ("host", .property), ("\"localhost\"", .string),
                ("# name", .comment), ("port", .property), ("8080", .number)
            ]),
        Example(
            "bash",
            """
            $ git commit -m "msg" # note
            if [ -f x ]; then echo $HOME ${PATH}; fi
            sudo rm -rf /tmp/x | grep foo
            """,
            [
                ("git", .function), ("-m", .attribute), ("\"msg\"", .string), ("# note", .comment),
                ("if", .keyword), ("-f", .attribute), ("then", .keyword), ("echo", .function),
                ("$HOME", .property), ("${PATH}", .property), ("fi", .keyword), ("sudo", .function),
                ("rm", .function), ("-rf", .attribute), ("grep", .function)
            ], excluding: [("commit", .function), ("foo", .function)]),
        Example("sh", "echo $# and ${#list[@]}", [("$#", .property)]),
        Example(
            "dockerfile", "FROM swift:6 AS build\nRUN swift build", [("FROM", .keyword), ("RUN", .keyword)]),
        Example(
            "sql", "select name, Count(*) from users where city = 'it''s' -- why\n/* block */ LIMIT 5",
            [
                ("select", .keyword), ("Count", .function), ("from", .keyword), ("where", .keyword),
                ("'it''s'", .string), ("-- why", .comment), ("/* block */", .comment), ("LIMIT", .keyword),
                ("5", .number)
            ]),
        Example("sql", "create table t (id int, name varchar(20))", [("int", .type), ("table", .keyword)]),
        Example(
            "c", "#include <stdio.h>\nint main(void) { printf(\"hi\"); return NULL; }",
            [
                ("#include", .attribute), ("<stdio.h>", .string), ("int", .type), ("main", .function),
                ("printf", .function), ("NULL", .constant)
            ]),
        Example(
            "rust",
            """
            fn main() { let s: &'static str = "x"; println!("{}", s); }
            #[derive(Debug)]
            struct Foo<'a> { x: &'a i32 }
            """,
            [
                ("fn", .keyword), ("main", .function), ("'static", .attribute), ("println", .function),
                ("#[derive(Debug)]", .attribute), ("Foo", .type), ("'a", .attribute), ("i32", .type)
            ]),
        Example("rust", "let c = 'x'", [("'x'", .string)]),
        Example(
            "go",
            "package main\nfunc (p Person) Name() string { return fmt.Sprintf(\"%d\", 1) }\ntype Person struct{}",
            [
                ("func", .keyword), ("Name", .function), ("Sprintf", .function), ("Person", .type),
                ("string", .type)
            ]),
        Example(
            "java", "@Override\npublic static void main(String[] args) {}",
            [("@Override", .attribute), ("public", .keyword), ("String", .type), ("main", .function)]),
        Example(
            "lua", "local function go() return nil end -- done\n--[[ block ]]",
            [("-- done", .comment), ("--[[ block ]]", .comment)]),
        Example(
            "php", "$name = strlen($input); // done",
            [("$name", .property), ("strlen", .function), ("// done", .comment)]),
        Example(
            "ruby", "def greet(name)\n  puts \"hi\"\nend",
            [("def", .keyword), ("greet", .function), ("end", .keyword)]),
        Example(
            "html",
            """
            <div class="a" id=b>text &amp; more<br/></div><!-- note -->
            <script>let x = 1</script><style>a { color: red }</style>
            """,
            [
                ("<div", .keyword), ("class", .property), ("\"a\"", .string), ("b", .string),
                ("&amp;", .constant), ("<br", .keyword), ("/>", .keyword), ("</div", .keyword),
                ("<!-- note -->", .comment), ("let", .keyword), ("1", .number), ("color", .property)
            ], excluding: [("text", .keyword)]),
        Example(
            "xml", "<?xml version=\"1.0\"?>\n<root xmlns:a=\"u\"/>",
            [("<root", .keyword), ("xmlns:a", .property)]),
        Example(
            "css",
            """
            @media (max-width: 600px) { a:hover, .btn#main { color: #fff; margin: 0 auto 12px; background: url(a.png) } }
            :root { --accent: rgb(10, 20, 30) !important; }
            """,
            [
                ("@media", .keyword), ("600px", .number), ("a", .keyword), (":hover", .attribute),
                (".btn", .type), ("#main", .type), ("color", .property), ("#fff", .number),
                ("margin", .property), ("12px", .number), ("url", .function), ("--accent", .property),
                ("rgb", .function), ("!important", .keyword)
            ], excluding: [("max-width", .keyword), ("a.png", .property)]),
        Example(
            "diff", "--- a/x\n+++ b/x\n@@ -1,2 +1,2 @@\n-old\n+new\n same",
            [
                ("--- a/x", .comment), ("+++ b/x", .comment), ("@@ -1,2 +1,2 @@", .type), ("-old", .deleted),
                ("+new", .inserted)
            ])
    ]

    @Test(arguments: examples)
    private func grammarDistinguishesTokensInContext(_ example: Example) {
        let actual = spans(in: example.code, language: example.language)
        let missing = example.expected.map(Span.init).filter { !actual.contains($0) }
        let unexpected = example.forbidden.map(Span.init).filter { actual.contains($0) }
        #expect(missing.isEmpty)
        #expect(unexpected.isEmpty)
    }

    @Test func shellHashesInsideWordsDoNotStartComments() {
        let tokens = spans(in: "echo $# and a#b # note", language: "sh")
        #expect(tokens.filter { $0.kind == .comment }.map(\.text) == ["# note"])
    }

    @Test func angleBracketsInAComparisonDoNotOpenATag() {
        #expect(SyntaxHighlighter.tokens(in: "if a < b && c > d", language: "html").isEmpty)
    }

    @Test func aDiffContextLineHasNoToken() {
        let source = "--- a/x\n+++ b/x\n@@ -1,2 +1,2 @@\n-old\n+new\n same"
        let tokens = spans(in: source, language: "diff")
        #expect(tokens.map(\.text) == ["--- a/x", "+++ b/x", "@@ -1,2 +1,2 @@", "-old", "+new"])
    }

    @Test func tokenRangesAddressUTF16AfterAnEmoji() throws {
        let code = "let s = \"😀 café\" + 42"
        let number = try #require(
            SyntaxHighlighter.tokens(in: code, language: "swift").first {
                $0.kind == .number
            })
        let text = code as NSString
        try #require(NSMaxRange(number.range) <= text.length)
        #expect(text.substring(with: number.range) == "42")
    }
}
