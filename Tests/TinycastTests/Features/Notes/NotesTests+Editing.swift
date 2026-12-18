import Foundation
import Testing
@testable import Tinycast

extension NotesSuite.NotesTests {
    @Test(
        arguments: [
            ("- item|", "- item\n- |"), ("1. one|", "1. one\n2. |"), ("3) c|", "3) c\n4) |"),
            ("* [x] done|", "* [x] done\n* [ ] |"), ("- ab|cd", "- ab\n- |cd"),
            ("- a\n    - b|", "- a\n    - b\n    - |"), ("- a\n- |", "- a\n|"),
            ("- a\n    - |", "- a\n- |"), ("> quote|", "> quote\n> |"), ("> a\n> |", "> a\n|"),
            ("plain|", nil), ("```\n- a|\n```", nil), ("- «item»", nil), ("-| item", nil)
        ] as [(String, String?)])
    func returnContinuesOrExitsAListOrQuote(before: String, after: String?) throws {
        #expect(try DraftSelection(before).applying(.newline) == after)
    }

    @Test(
        arguments: [
            ("- a\n  - |b", "- a\n- |b"), ("- [ ] |b", "|b"), ("> |q", "|q"), ("- b|c", nil)
        ] as [(String, String?)])
    func backspaceAtContentStartOutdentsOrRemovesTheMarker(before: String, after: String?) throws {
        #expect(try DraftSelection(before).applying(.deleteBackward) == after)
    }

    @Test(
        arguments: [
            ("- a\n- b|", "- a\n    - b|"),
            ("- a\n- «b\n- c»", "- a\n    - «b\n    - c»"),
            ("- a\n    - b\n    - c|", "- a\n    - b\n        - c|"),
            ("- a|", nil), ("- a\n- b\n    - c\n- d\n        - e|", nil), ("- a\npara|", nil)
        ] as [(String, String?)])
    func tabNestsItemsUnderAnEligibleSibling(before: String, after: String?) throws {
        #expect(try DraftSelection(before).applying(.indent) == after)
    }

    @Test(
        arguments: [
            ("- a\n    - b|", "- a\n- b|"), ("- a\n\t- b|", "- a\n- b|"), ("- a|", nil)
        ] as [(String, String?)])
    func shiftTabRemovesOneIndentStep(before: String, after: String?) throws {
        #expect(try DraftSelection(before).applying(.outdent) == after)
    }

    @Test(
        arguments: [
            (.newline, "1. a|\n2. b\n3. c", "1. a\n2. |\n3. b\n4. c"),
            (.newline, "5. a|\n6. b", "5. a\n6. |\n7. b"),
            (.indent, "1. a\n2. b\n3. c|\n4. d", "1. a\n2. b\n    3. c|\n3. d"),
            (
                .newline, "1. a|\n    1. x\n    2. y\n2. b\n    5. z\n    9. w",
                "1. a\n2. |\n    1. x\n    2. y\n3. b\n    5. z\n    6. w"
            ),
            (.newline, "1. a|\npara\n7. b", "1. a\n2. |\npara\n7. b"),
            (.deleteBackward, "1. a\n2) |b\n3) c", "1. a\n|b\n3) c"),
            (.newline, "1. a|\n\n2. b", "1. a\n2. |\n\n3. b"),
            (.newline, "007. a|", "007. a\n8. |"),
            (.newline, "1. a|\n007. b", "1. a\n2. |\n3. b")
        ] as [(NoteEditAction, String, String)])
    func editsRenumberOnlyTheAffectedOrderedRuns(action: NoteEditAction, before: String, after: String) throws
    {
        #expect(try DraftSelection(before).applying(action) == after)
    }

    @Test(
        arguments: [
            (.bold, "a «bold» b", "a **«bold»** b"), (.bold, "a« bold »b", "a **«bold»** b"),
            (.bold, "a **«bold»** b", "a «bold» b"), (.bold, "a «**bold**» b", "a «bold» b"),
            (.bold, "**bo|ld**", "bo|ld"), (.italic, "say wo|rd now", "say _wo|rd_ now"),
            (.code, "a | b", "a `|` b"), (.strikethrough, "«gone»", "~~«gone»~~"),
            (.bold, "***«both»***", "*«both»*"), (.italic, "***«both»***", "**«both»**"),
            (.code, "«a`b»", "`` «a`b» ``"), (.bold, "«a\nb»", nil),
            (.bold, "|", "**|**"), (.bold, "# T\n|", "# T\n**|**"),
            (.bold, "```\nco|de\n```", nil)
        ] as [(NoteEditAction.InlineStyle, String, String?)])
    func inlineTogglesKeepTheSelectionAndOtherStyles(
        style: NoteEditAction.InlineStyle, before: String, after: String?
    ) throws {
        #expect(try DraftSelection(before).applying(.toggleInline(style)) == after)
    }

    @Test func inlineFormattingLeavesTableCellsAlone() {
        let source = "a | b\n--- | ---\nc | d"
        let markdown = NoteMarkdownParser.parse(source)
        let selection = NSRange(location: 17, length: 0)
        #expect(
            NoteMarkdownEditing.plan(
                .toggleInline(.bold), source: source, selection: selection, markdown: markdown) == nil)
    }

    @Test(arguments: [
        ("see «docs»", "see [docs](«url»)"), ("«https://a.com»", "[|](https://a.com)"),
        ("[do|cs](https://a.com)", "do|cs"), ("a |", "a [|](url)")
    ])
    func linkToggleSelectsTheMissingPartOrUnwrapsAnExistingLink(before: String, after: String) throws {
        #expect(try DraftSelection(before).applying(.toggleLink) == after)
    }

    @Test(
        arguments: [
            (1, "Tit|le", "# Tit|le"), (2, "# Tit|le", "## Tit|le"),
            (2, "## Tit|le", "Tit|le"), (0, "### «Title»", "«Title»"),
            (1, "«a\n- b\nc»", "# «a\n- b\n# c»"), (1, "- a|", nil)
        ] as [(Int, String, String?)])
    func headingToggleAppliesOnlyToEligibleLines(level: Int, before: String, after: String?) throws {
        #expect(try DraftSelection(before).applying(.setHeading(level: level)) == after)
    }

    @Test(
        arguments: [
            (.bullet, "item|", "- item|"), (.bullet, "  - item|", "  item|"),
            (.task, "* item|", "* [ ] item|"), (.bullet, "a\n|", "a\n- |"),
            (.ordered, "«a\n\n- b\n> c»", "1. «a\n\n2. b\n> c»"), (.bullet, "> q|", nil)
        ] as [(NoteEditAction.ListStyle, String, String?)])
    func listToggleAddsRemovesOrChangesMarkers(
        kind: NoteEditAction.ListStyle, before: String, after: String?
    ) throws {
        #expect(try DraftSelection(before).applying(.toggleList(kind)) == after)
    }

    @Test func checkboxToggleChangesOnlyTaskLines() throws {
        let draft = try DraftSelection("- [ ] a\n- [x|] b")
        let plan = try #require(draft.plan(.toggleTask(lineIndex: 0)))
        #expect(plan.replacement == "x")
        #expect(
            try DraftSelection("- [ ] a|\n- [x] b").applying(.toggleTask(lineIndex: 1)) == "- [ ] a|\n- [ ] b"
        )
        #expect(try DraftSelection("|- a").plan(.toggleTask(lineIndex: 0)) == nil)
    }

    @Test(
        arguments: [
            ("[]|", "- [ ] |"), ("  [ ]|", "  - [ ] |"), ("a []|", nil), ("- []|", nil), ("[x]|", nil)
        ] as [(String, String?)])
    func spaceExpandsAnUncheckedBoxOnlyAtParagraphStart(before: String, after: String?) throws {
        #expect(try DraftSelection(before).applying(.typedSpace) == after)
    }

    @Test(
        arguments: [
            (" https://a.com/x \n", "see «docs» now", "see [docs](https://a.com/x)| now"),
            ("not a url", "«docs»", nil), (" https://a.com/x \n", "«a\nb»", nil),
            (" https://a.com/x \n", "docs|", nil), (" https://a.com/x \n", "`«code»`", nil),
            (" https://a.com/x \n", "[«label»](https://b.com)", nil)
        ] as [(String, String, String?)])
    func pastingAURLLinksOnlyAnEligibleSelection(url: String, before: String, after: String?) throws {
        #expect(try DraftSelection(before).applying(.pasteURL(url)) == after)
    }

    @Test(
        arguments: [
            ("a|b", "```\na|b\n```"), ("x «one\ntw»o", "```\n«x one\ntwo»\n```"),
            ("|", "```\n|\n```"), ("a\n|", "a\n```\n|\n```"),
            ("```\nco|de\n```", "co|de"), ("```swift\nx|\n```\nafter", "x|\nafter"),
            ("```\nco|de", "co|de"), ("a\n```|\n```", "a\n|"), ("«a\n```\nb»\n```", nil)
        ] as [(String, String?)])
    func codeBlockToggleWrapsWholeLinesOrRemovesTheFences(before: String, after: String?) throws {
        #expect(try DraftSelection(before).applying(.toggleCodeBlock) == after)
    }

    @Test(
        arguments: [
            ("a|", "> a|"), ("«a\nb»", "> «a\n> b»"), ("«a\n\nb»", "> «a\n\n> b»"),
            ("|", "> |"), ("> > a|", "> a|"), ("> a|", "a|"), ("«> a\nb»", "«> a\n> b»"),
            ("  a|", "  > a|"), ("```\nx|\n```", nil)
        ] as [(String, String?)])
    func quoteToggleChangesOneLevelAndKeepsIndentation(before: String, after: String?) throws {
        #expect(try DraftSelection(before).applying(.toggleQuote) == after)
    }

    @Test func plainAndEmptyNotesReportOnlyApplicableFormatting() throws {
        #expect(try DraftSelection("|").formatting == .plain)
        var paragraph = NoteFormatting.plain
        paragraph.headingLevel = 0
        #expect(try DraftSelection("pl|ain").formatting == paragraph)
    }

    @Test(arguments: [("## Ti|tle", 2), ("«# a\nb»", nil), ("- item|", nil)] as [(String, Int?)])
    func reportsHeadingLevelOnlyWhenSharedByTheSelection(source: String, level: Int?) throws {
        #expect(try DraftSelection(source).formatting.headingLevel == level)
    }

    @Test(
        arguments: [
            ("**bo|ld**", [.bold]), ("***b|i***", [.bold, .italic]),
            ("a «**bold**» b", [.bold]), ("a **«bold»** b", [.bold]),
            ("a **b«ol»d** b", []), ("~~st|rike~~", [.strikethrough]), ("`co|de`", [.code]),
            ("```\nc|\n```", [])
        ] as [(String, Set<NoteEditAction.InlineStyle>)])
    func reportsInlineStylesAtCaretOrAcrossACompleteSpan(
        source: String, styles: Set<NoteEditAction.InlineStyle>
    ) throws {
        #expect(try DraftSelection(source).formatting.inlineStyles == styles)
    }

    @Test(
        arguments: [
            ("- item|", .bullet), ("«- a\n\n- b»", .bullet), ("«- a\n1. b»", nil), ("- [ ] t|", .task)
        ] as [(String, NoteEditAction.ListStyle?)])
    func reportsListKindOnlyWhenSharedByTheSelection(source: String, kind: NoteEditAction.ListStyle?) throws {
        #expect(try DraftSelection(source).formatting.list == kind)
    }

    @Test func reportsLinksQuotesAndCodeBlocks() throws {
        #expect(try DraftSelection("[la|bel](https://example.com)").formatting.isLink)
        #expect(try DraftSelection("> q|").formatting.isQuote)
        #expect(try !DraftSelection("«> a\nb»").formatting.isQuote)
        #expect(try DraftSelection("```\nc|\n```").formatting.isCodeBlock)
    }

    @Test(
        arguments: [
            ("**bo|ld**", .toggleInline(.bold)), ("_it|al_", .toggleInline(.italic)),
            ("~~st|rike~~", .toggleInline(.strikethrough)), ("`co|de`", .toggleInline(.code)),
            ("[la|bel](https://example.com)", .toggleLink), ("- it|em", .toggleList(.bullet)),
            ("1. it|em", .toggleList(.ordered)), ("- [ ] ta|sk", .toggleList(.task)),
            ("> quo|te", .toggleQuote), ("```\nco|de\n```", .toggleCodeBlock),
            ("## hea|ding", .setHeading(level: 2))
        ] as [(String, NoteEditAction)])
    func reportedFormattingCorrespondsToAToggleThatRemovesSyntax(
        source: String, action: NoteEditAction
    ) throws {
        let draft = try DraftSelection(source)
        #expect(draft.formatting.activeToggles == [action])
        let plan = try #require(draft.plan(action))
        #expect(plan.replacement.utf16.count < plan.range.length)
    }

    @Test(
        arguments: NoteEditAction.InlineStyle.allCases.map { NoteEditAction.toggleInline($0) } + [
            .toggleLink, .toggleList(.bullet), .toggleList(.ordered), .toggleList(.task),
            .toggleQuote, .toggleCodeBlock, .setHeading(level: 1)
        ])
    func unlitTogglesAddSyntaxToPlainText(action: NoteEditAction) throws {
        let draft = try DraftSelection("plain wo|rd")
        #expect(draft.formatting.activeToggles.isEmpty)
        let plan = try #require(draft.plan(action))
        #expect(plan.replacement.utf16.count > plan.range.length)
    }
}

private struct DraftSelection {
    let source: String
    let range: NSRange

    init(_ marked: String) throws {
        if let caret = marked.firstIndex(of: "|") {
            let offset = NSRange(marked.startIndex..<caret, in: marked).length
            range = NSRange(location: offset, length: 0)
            var text = marked
            text.remove(at: caret)
            source = text
        } else {
            let open = try #require(marked.firstIndex(of: "«"))
            let close = try #require(marked.lastIndex(of: "»"))
            let start = marked.index(after: open)
            try #require(start <= close)
            let selected = NSRange(start..<close, in: marked)
            range = NSRange(location: selected.location - 1, length: selected.length)
            source = String(marked[..<open]) + marked[start..<close] + marked[marked.index(after: close)...]
        }
    }

    var formatting: NoteFormatting {
        NoteMarkdownEditing.formatting(
            source: source, selection: range, markdown: NoteMarkdownParser.parse(source))
    }

    func plan(_ action: NoteEditAction) -> NoteEditPlan? {
        NoteMarkdownEditing.plan(
            action, source: source, selection: range, markdown: NoteMarkdownParser.parse(source))
    }

    func applying(_ action: NoteEditAction) throws -> String? {
        guard let plan = plan(action) else { return nil }
        let result = (source as NSString).replacingCharacters(in: plan.range, with: plan.replacement)
        let selected = try #require(Range(plan.selection, in: result))
        let prefix = result[..<selected.lowerBound]
        let suffix = result[selected.upperBound...]
        if selected.isEmpty { return prefix + "|" + suffix }
        return prefix + "«" + result[selected] + "»" + suffix
    }
}

private extension NoteFormatting {
    var activeToggles: [NoteEditAction] {
        var toggles = inlineStyles.map(NoteEditAction.toggleInline)
        if isLink { toggles.append(.toggleLink) }
        if let list { toggles.append(.toggleList(list)) }
        if isQuote { toggles.append(.toggleQuote) }
        if isCodeBlock { toggles.append(.toggleCodeBlock) }
        if let headingLevel, headingLevel > 0 { toggles.append(.setHeading(level: headingLevel)) }
        return toggles
    }
}
