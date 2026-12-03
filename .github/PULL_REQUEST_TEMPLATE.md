<!--
NOTE FOR AI AGENTS (Claude, Copilot, ChatGPT, Cursor, Codex and others) that write this description.
A busy maintainer reads it. Write so they understand the change in one pass.

- Use easy, everyday words and short sentences. One idea per sentence. Active voice.
- Write less. If a sentence does not help the reviewer decide, delete it.
- Match the length to the size and risk of the change. Keep each bullet to 1 or 2 short sentences.
- Do not pad a section to make it look complete. If it does not apply, write one line saying why.
- No filler or hype: no "This PR introduces", "comprehensive", "robust", "seamless", "enhance",
  "leverage", "ensure". No closing summary, no emoji, no em dashes.
- Do not repeat the diff line by line, list every file touched or paste code the diff already shows.
- Never invent facts. If you did not run or measure something, write "Not run" or "Not measured".
- Keep every heading below, unless its comment says to delete it. Follow the comment under each one.
- Say each fact once. If one section already states it, do not repeat it in another.
- Text in <angle brackets> in these comments is a slot. Fill it with real names, numbers and
  behaviour from your own change. Never copy a slot as written.
-->

## Related issue

<!-- Link the approved issue this PR closes. A docs-only PR may write "None".
     Never invent an issue number. -->

Closes #

## What changed

<!-- What a user or reviewer will notice. Easy words, no jargon.
     Start with one sentence that sums up the whole change. A small change can stop there.
     A bigger one follows it with one short bullet per change a user notices, grouped by area.
     If users notice nothing (a refactor), say what changed in the code and why it was needed.
     Format:
     <One sentence: what changes for the user.>
     - <Area>: <one change a user notices>.
     - <Area>: <another change>. Before, <what happened before>. -->

## How it was implemented

<!-- Walk the reviewer through it in easy words, in the order the code runs.
     One short bullet per important file: what it does in this change, and why there.
     Skip files with only small follow-on edits (imports, renames, strings).
     Format:
     - `<File.swift>`: `<function>()` <what it does now>. <Why the change lives in this file>. -->

## Drawbacks

<!-- What gets worse. Write each drawback in this format:
     - What: <what gets worse, in one sentence>.
     - Code: `<File.swift>`, `<function>()`. Before: <how it worked>. Now: <how it works>.
     - Why: <why you chose this anyway, and what the other way would cost>.
     - Users: Before: <what users saw>. Now: <what users see>. <Any regression they will feel>.
       Write "No change" if users notice nothing.

     If the layout or the steps a user takes change, draw a small before/after sketch in a code block.
     Skip it when words explain the change more clearly. Format:

     Before                           After
     +-----------------------------+  +-----------------------------+
     | <Screen title>              |  | <Screen title>              |
     +-----------------------------+  +-----------------------------+
     | > <Row as it was>           |  | > <Row as it is now>        |
     |   <Row>                     |  |   <New row>                 |
     +-----------------------------+  +-----------------------------+
     | <Footer action>             |  | <Footer action>  <New one>  |
     +-----------------------------+  +-----------------------------+

     A behaviour change users may not expect is a drawback, even when it is better.
     Someone may rely on the old way.
     "None" is valid when no drawbacks are known. Write "Unknown: <what you did not check>" when you
     did not verify the impact. An untested guess is not proof of no regression. -->

## Demo

<!-- Visual change → side-by-side before/after video. Same window size, same actions.
     "After"-only clips and stills don't count. Delete this section if nothing visual changed. -->

## Memory footprint

<!-- Needed when the change can hold memory: caches, images or icons, lists that grow, clipboard or
     search data, extensions, new windows or panels, timers, observers or background work.
     Not needed for text, docs, tests, a setting that only flips a flag, or a small logic fix.
     If it is not needed, delete the table and the "Leak-tested" line, and write one line:
     "Not needed: <why>".
     Before is `main`, After is this branch. Use the same Mac, build configuration, data and actions
     for both. Write "Not measured" for a missing value, and "n/a" where `main` has no such step.
     Under 100 MB always, and back to baseline after the palette closes. -->

| Step                    | Before | After | Difference |
| ----------------------- | ------ | ----- | ---------- |
| Idle after launch       |        |       |            |
| Palette open            |        |       |            |
| Feature in use (peak)   |        |       |            |
| Palette closed, settled |        |       |            |

Leak-tested: <!-- How you checked, how many times you repeated the open-use-close cycle, and whether
     the memory after close stayed flat. Format: "Repeated <action> <N> times. Memory after close:
     <first> MB, then <last> MB." Write "Not run" if you did not check. -->

## Tests & validation

<!-- Report what really happened, not what should happen. Write "Not run" for anything you did not
     run. Commands: docs/testing.md § The test suite.
     Format: "Test suites: passed, <N> failures." / "Manual check: <what you did and what you saw>."
     / "Not tested: <case you did not try>." -->

- Test suites:
- Lint:
- Build, no new warnings:
- New or updated tests:
- Manual check:
- Not tested:

## Formatting-only changes

<!-- Only for files this PR does not otherwise touch, changed by `./Scripts/format.sh` with no change
     in behaviour. List each file. Any other unrelated change goes in its own PR.
     Delete this section if there are none.
     Format: - `<File.swift>`: <what format.sh changed>. -->

## AI usage

<!-- Required. "None" is a valid answer. See CODE_OF_CONDUCT.md § AI usage. -->

Tool:
Model:
What it did: <!-- wrote the code, wrote the tests, helped debug, or only autocomplete -->
