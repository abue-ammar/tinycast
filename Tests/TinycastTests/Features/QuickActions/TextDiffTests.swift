import Foundation
import Testing

@testable import Tinycast

extension QuickActionsSuite {
    @Suite("Text Diff")
    struct TextDiffTests {
        typealias Chunk = TextDiffEngine.Chunk

        private static let overCap = String(repeating: "word ", count: TextDiffEngine.maxTokens / 2) + "word"

        @Test(
            arguments: [
                ("", "", []),
                ("", "new", [.inserted("new")]),
                ("old", "", [.deleted("old")]),
                ("same", "same", [.equal("same")]),
                (
                    "one two three", "four five three",
                    [
                        .deleted("one"), .inserted("four"), .equal(" "), .deleted("two"), .inserted("five"),
                        .equal(" three")
                    ]
                ),
                ("a b", "b a", [.deleted("a "), .equal("b"), .inserted(" a")]),
                ("café 👩🏽‍💻\n", "cafe 👩🏽‍💻\n", [.deleted("café"), .inserted("cafe"), .equal(" 👩🏽‍💻\n")]),
                (
                    "Their going to the meeting", "They're going to the meeting",
                    [.deleted("Their"), .inserted("They're"), .equal(" going to the meeting")]
                )
            ] as [(String, String, [Chunk])])
        func diffsIntoExactChunks(_ original: String, _ modified: String, _ expected: [Chunk]) {
            #expect(TextDiffEngine.diff(original: original, modified: modified) == expected)
        }

        @Test(arguments: Array(1...33) + [127, 128, 129])
        func alternatingChangesDiffWordByWord(_ count: Int) {
            let (original, modified) = Self.alternating(count)
            let expected: [Chunk] = (0..<count).flatMap { index in
                index.isMultiple(of: 2) ? [.deleted("old"), .inserted("new")] : [.equal(" ")]
            }
            #expect(TextDiffEngine.diff(original: original, modified: modified) == expected)
        }

        @Test(arguments: Array(1...33) + [127, 128, 129])
        func aDroppedPrefixIsOneDeletion(_ count: Int) {
            let original = Self.alternating(count).original
            #expect(
                TextDiffEngine.diff(original: "start " + original, modified: original)
                    == [.deleted("start "), .equal(original)])
        }

        @Test(arguments: Array(1...33) + [127, 128, 129])
        func anAddedPrefixIsOneInsertion(_ count: Int) {
            let original = Self.alternating(count).original
            #expect(
                TextDiffEngine.diff(original: original, modified: "start " + original)
                    == [.inserted("start "), .equal(original)])
        }

        @Test func eitherInputAtTheTokenCapStillDiffsExactly() {
            let atCap = String(Self.overCap.dropFirst("word".count))
            let prefix = String(atCap.dropLast("word".count))
            #expect(
                TextDiffEngine.diff(original: atCap, modified: "word") == [.deleted(prefix), .equal("word")])
            #expect(
                TextDiffEngine.diff(original: "word", modified: atCap) == [.inserted(prefix), .equal("word")])
        }

        @Test(arguments: [true, false])
        func overTheCapIsOneReplacement(_ originalIsLong: Bool) {
            let original = originalIsLong ? Self.overCap : "word"
            let modified = originalIsLong ? "word" : Self.overCap
            #expect(
                TextDiffEngine.diff(original: original, modified: modified)
                    == [.deleted(original), .inserted(modified)])
        }

        @Test func overTheCapFastPathsStayExact() {
            let text = Self.overCap
            #expect(TextDiffEngine.diff(original: text, modified: text) == [.equal(text)])
            #expect(TextDiffEngine.diff(original: "", modified: text) == [.inserted(text)])
            #expect(TextDiffEngine.diff(original: text, modified: "") == [.deleted(text)])
        }

        @Test func aSharedPrefixDoesNotLiftTheCap() {
            let prefix = String(repeating: "word ", count: TextDiffEngine.maxTokens)
            #expect(
                TextDiffEngine.diff(original: prefix, modified: prefix + "tail")
                    == [.deleted(prefix), .inserted(prefix + "tail")])
        }

        private static func alternating(_ count: Int) -> (original: String, modified: String) {
            let original = (0..<count).map { $0.isMultiple(of: 2) ? "old" : " " }.joined()
            let modified = (0..<count).map { $0.isMultiple(of: 2) ? "new" : " " }.joined()
            return (original, modified)
        }
    }
}
