# SyntaxHighlighting

**Part of [Tinycast](../../README.md)** · [Local Swift package](Package.swift) · Swift 6.4 · macOS 26+

[Tinycast AI Chat](../../docs/features/ai.md#ai-chat) uses SyntaxHighlighting to identify
keywords, strings, comments and other tokens in code blocks as a reply streams in.
The package uses Foundation and has no third-party dependencies.

## Highlight a code block

Pass the code and the language name from the Markdown fence to
[`SyntaxHighlighter.tokens`](Sources/SyntaxHighlighting/SyntaxHighlighter.swift).

```swift
import Foundation
import SyntaxHighlighting

let code = #"let icon = "🌙" // night"#
let tokens = SyntaxHighlighter.tokens(in: code, language: "swift")
let source = code as NSString

for token in tokens {
    print(token.kind, source.substring(with: token.range), token.range)
}
```

| Kind      | Text       | UTF-16 range |
| --------- | ---------- | ------------ |
| `keyword` | `let`      | `{0, 3}`     |
| `string`  | `"🌙"`     | `{11, 4}`    |
| `comment` | `// night` | `{16, 8}`    |

The moon occupies two UTF-16 code units. Each token’s `NSRange` applies directly to the
original `NSString` or attributed string, even after an emoji.
[Tinycast’s chat renderer](../../Tinycast/Features/AI/Markdown/UI/ChatMarkdownRenderer.swift)
chooses the colors. Text outside the token ranges keeps its original styling.

## Language names and streaming

- Fence names are case-insensitive. Aliases such as `js`, `tsx` and `sh` work too.
  [SyntaxGrammar.swift](Sources/SyntaxHighlighting/SyntaxGrammar.swift) lists the supported names.
- While a reply streams, pass the whole block received so far. An unfinished string or
  comment can be highlighted through the end of the current text.
- Missing or unknown languages and blocks over 40,000 UTF-16 code units return an empty
  token list. The renderer can display the code as plain text.

## Run the tests

The [highlighting tests](Tests/SyntaxHighlightingTests) run with the rest of Tinycast.
Choose **Run All Tests** in VS Code or run this command from the repository root.

```sh
swift test --no-parallel
```
