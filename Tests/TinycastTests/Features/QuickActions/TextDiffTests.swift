import Foundation
import Testing

@testable import Tinycast

extension QuickActionsSuite {
    @Suite("Text Diff")
    struct TextDiffTests {
        typealias Chunk = TextDiffEngine.Chunk

        static let overCap = String(repeating: "word ", count: TextDiffEngine.maxTokens / 2) + "word"

        @Test func everyLCSCellFitsInUInt16() {
            #expect(TextDiffEngine.maxTokens <= Int(UInt16.max))
        }

        @Test(
            arguments: [
                ("", "", []),
                ("", "new", [.inserted("new")]),
                ("old", "", [.deleted("old")]),
                ("same", "same", [.equal("same")]),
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

        @Test func adjacentChunksNeverShareAKind() {
            let chunks = TextDiffEngine.diff(original: "one two three", modified: "four five three")
            for (first, second) in zip(chunks, chunks.dropFirst()) {
                #expect(Self.kind(of: first) != Self.kind(of: second))
            }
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

        @Test(arguments: [TextDiffEngine.maxTokens - 1, TextDiffEngine.maxTokens])
        func inputsAtTheTokenCapStillDiffExactly(_ count: Int) {
            let original = (0..<count).map { $0.isMultiple(of: 2) ? "word" : " " }.joined()
            let suffix = String(original.dropFirst(4))
            #expect(
                TextDiffEngine.diff(original: original, modified: "ward" + suffix)
                    == [.deleted("word"), .inserted("ward"), .equal(suffix)])
        }

        @Test(arguments: [(overCap, "short"), ("short", overCap)])
        func overTheCapIsOneReplacement(_ original: String, _ modified: String) {
            #expect(
                TextDiffEngine.diff(original: original, modified: modified)
                    == [.deleted(original), .inserted(modified)])
        }

        @Test(
            arguments: [
                (overCap, overCap, [.equal(overCap)]),
                ("", overCap, [.inserted(overCap)]),
                (overCap, "", [.deleted(overCap)])
            ] as [(String, String, [Chunk])])
        func overTheCapFastPathsStayExact(_ original: String, _ modified: String, _ expected: [Chunk]) {
            #expect(TextDiffEngine.diff(original: original, modified: modified) == expected)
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

        private static func kind(of chunk: Chunk) -> String {
            switch chunk {
            case .equal: "equal"
            case .inserted: "inserted"
            case .deleted: "deleted"
            }
        }
    }
}
