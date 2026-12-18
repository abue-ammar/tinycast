import Foundation
import Testing

@testable import SyntaxHighlighting

@Suite("Streaming")
struct StreamingTests {
    private static let prefixes = [
        ("swift", "@MainActor final class A { func f() { let s = \"\"\"\nx\n\"\"\" /* c */ } }"),
        ("python", "f\"a{b}\" rb'x' \"\"\"doc\"\"\" # c\n@d\nclass X(Y): pass"),
        ("html", "<a href=\"x\" b=c><!-- c --><script>var x = '1'</script></a> &amp"),
        ("css", "a:hover { color: #fff; background: url(x.png) } /* c */ @media (a: b) {}"),
        ("bash", "$ echo \"$a ${b}\" | grep -rn 'x' # c\nif [ -f x ]; then :; fi"),
        ("yaml", "- \"a\": b\n  c: 'd' # e\nurl: http://x"),
        ("rust", "#![allow(x)] fn f<'a>(x: &'a str) { println!(\"{}\", 'c'); }"),
        ("sql", "SELECT 'a''b', \"c\" FROM t -- x\n/* y"),
        ("diff", "@@ -1 +1 @@\n-a\n+b")
    ].flatMap { language, source in
        let units = Array(source.utf16)
        return (0...units.count).map { length in
            (language, String(decoding: units.prefix(length), as: UTF16.self))
        }
    }

    @Test(arguments: prefixes)
    func tokensInAnIncompleteBlockAreNonemptyDisjointAndInBounds(_ language: String, _ source: String) {
        let tokens = SyntaxHighlighter.tokens(in: source, language: language)
            .sorted { $0.range.location < $1.range.location }
        var end = 0
        for token in tokens {
            #expect(token.range.location >= end)
            #expect(token.range.length > 0)
            end = NSMaxRange(token.range)
        }
        #expect(end <= source.utf16.count)
    }

    @Test(arguments: [(-2, false), (2, true)])
    func blocksOverTheSizeLimitRemainPlain(_ offset: Int, _ plain: Bool) {
        let line = "let value = 42 // a line of code\n"
        let code = String(repeating: line, count: SyntaxHighlighter.sizeLimit / line.utf16.count + offset)
        #expect(SyntaxHighlighter.tokens(in: code, language: "swift").isEmpty == plain)
    }
}
