# Testing and verification

The shared Xcode scheme and the root Swift package each run the app and both local packages’
Swift Testing suites together. The [end-to-end UI tests](#end-to-end-ui-tests) run separately
because they take focus on the desktop.

## Definition of done

Run the applicable checks locally on the final inputs. Fix any docs the change made inaccurate in
the same commit. Choose manual checks from the sweep below based on the behavior you touched.

| Change                                   | Local checks                                                                              |
| ---------------------------------------- | ----------------------------------------------------------------------------------------- |
| App, packages, tests or build inputs     | [Full suite](#the-test-suite) with **no new Debug warnings** and [lint](#lint)            |
| Documentation or agent instructions only | Check changed links, commands and `git diff --check`                                      |
| Tooling only                             | Exercise the changed tool and its failure paths. Check the app too if its inputs changed. |

For app work, use focused tests during iteration when they help. Run the full suite once when the
edits settle. The test action builds the Debug app. Lint includes purity, test structure, settings
search and translations.

Reuse passing results across follow-ups, commits and PRs when the files and environment each check
used are unchanged. Include uncommitted files, generated resources, fixtures, dependencies and build
settings in that comparison. If unsure, rerun the affected check. Report what ran and what was reused.

## The test suite

The `Tinycast` Xcode scheme runs `TinycastTests`, `CalculatorEngineTests` and
`SyntaxHighlightingTests` with one worker.

```sh
xcodebuild test -project Tinycast.xcodeproj -scheme Tinycast -destination "platform=macOS,arch=$(uname -m)" \
    -derivedDataPath build/DerivedData -parallel-testing-enabled NO -quiet
```

For a focused run, append `-only-testing:TinycastTests/PaletteSuite` or
`-only-testing:CalculatorEngineTests/ArithmeticTests`.

VS Code’s **Run All Tests** uses Swift Testing’s default parallelism. To run the same suites
from the repository root, use

```sh
swift test
```

After a successful focused `xcodebuild test` or `build-for-testing`, use the Xcode command above with
`test-without-building` in place of `test` and omit `-only-testing`. This requires unchanged app and test
inputs, scheme, destination, toolchain, flags and DerivedData. After any build input changes, use
`test` so Xcode updates the products. A focused pass alone never covers the full suite.

Run one heavy command at a time. Retry a failed test in isolation with `test-without-building` on
the same products and report both outcomes.

`-quiet` leaves the build's errors and each failed check with its values. Xcode's test navigator
and [VS Code’s Testing view](development.md#tests-in-the-editor) can run a single test.

The Test action runs the host in English so assertions on localized text use the same language
on every Mac. The Run action uses the system language.

In Xcode, `Tinycast Dev.app` hosts `TinycastTests`. The SwiftPM runner used by VS Code loads the
same tests without launching the app. Both use `@testable import Tinycast`. Use `Bundle.tinycast`
for app resources and `Fixture.url` for files in the test bundle.
The hosted test target includes the clipboard extractor and the dictation tensor, tokenizer and mel
sources from the helper folders. SwiftPM tests import the helper targets directly. The signed app
keeps Vision and Core ML in helper processes. File Search uses PDFKit for its own previews.
When hosting `TinycastTests`, `TinycastLaunch` sees the test session and runs a
bare `NSApplication`, so no hotkey, menu-bar item, monitor or preference load runs underneath a suite.

The shared `Tinycast` scheme uses one test runner for `TinycastTests`. Keep each test's scratch
state [isolated](#isolation) so tests can also run safely in parallel. Use `.serialized` only when
tests in a suite share an exclusive resource, such as the fixed callback port in `CallbackListenerTests`.
Add a one-line comment naming that resource.

Suites test the **shipped sources**, never a copy. The pure layer's boundary is held by
`./Scripts/lint.sh`, which fails when a `Model/` file imports AppKit, SwiftUI or Cocoa, and by the
injected environment: a `Model/` type handed its clock, filesystem and rates is one a suite can test
deterministically. A `Model/` type a suite cannot build without the running app is the signal that an
effect leaked into a decision.

### End-to-end UI tests

Use an unlocked macOS session. Xcode may request permission to automate the desktop on the first run.

- In VS Code, expand **TinycastEndToEndTests → DesktopTests**. Select a feature or a test.
- In Terminal, start each SwiftPM filter with `TinycastEndToEndTests`, as in the example below.
- In Xcode, choose the **TinycastEndToEnd** scheme and press ⌘U.

The default SwiftPM run and VS Code’s **Run All Tests** mark UI tests as skipped. Selecting
the UI target on its own runs each selected case through Xcode and checks that its result bundle
contains the requested test and layout.
Use the scheme directly for the whole suite so Xcode can build and launch the runner once.

```sh
swift test --filter 'TinycastEndToEndTests.*escapeClearsSearchBeforeClosing'

xcodebuild test -project Tinycast.xcodeproj -scheme TinycastEndToEnd -destination "platform=macOS,arch=$(uname -m)" \
    -derivedDataPath build/DerivedData -parallel-testing-enabled NO -quiet
```

The `EndToEnd` configuration builds the same app target with Debug behavior, a dedicated
`com.abueammar.tinycast.dev.e2e` identifier, and no iCloud entitlement. Swift Testing drives
the app through XCUIAutomation. Each case gets a temporary home with a fresh exchange rate
cache. Relaunches within a case reuse that home. The runner terminates the test app and restores
the previous app after each case.

Onboarding starts at Welcome. Shared palette flows run in **both compact and expanded mode**.
The compact shortcut test runs only in compact mode. The tests cover keyboard focus, mouse clicks,
menus, argument entry, widgets, deep links and Pop to Root Search. Relaunch checks cover onboarding,
favorites, search visibility, calculation history, deep-link consent, emoji pins, Notes, quicklinks
and snippets.

- macOS can retain preferences across temporary homes. The runner clears the dedicated E2E
  defaults domain before and after each case while the app is stopped. Its shared-preference
  entitlement names only that domain. Leave a preference out of the launch arguments when
  testing that it survives `relaunch()`.
- The Settings tests check the child process lifetime and change Emoji through the temporary
  home's `settings.json`. Verify the controls inside the Settings window in the manual sweep.
- Quicklinks and outside links use `tinycast-dev-e2e://`. The custom command prints its arguments
  and appends them to a file in the temporary home. The extension argument test uses a manifest
  alone. The [packed Hello test](#packed-hello-extension) drives a running extension.
- Snippets expand into a test note. The emoji test checks the selected tone without pasting.
  Notes cancels Move to Trash. The store tests cover actual removal with an injected Trash folder.
- Tab opens Quick AI with an empty query. A second Tab carries the unsent draft back to search
  with Clipboard disabled. Define Word uses the Mac’s enabled dictionaries.

Command-Escape needs Accessibility access for **Tinycast Dev E2E**. On a Mac already set up
for that check, prefix the Xcode command with `TEST_RUNNER_TINYCAST_TEST_COMMAND_ESCAPE=1`
or the SwiftPM command with `TINYCAST_TEST_COMMAND_ESCAPE=1` and select the command-Escape test.
Keep the [physical keyboard check](#manual-regression-sweep) for the system-reserved chord.

The Clipboard History test starts with two rows in the test app’s own database. Live capture is
opt-in and requires an empty Mac clipboard. Prefix the Xcode command with
`TEST_RUNNER_TINYCAST_TEST_CLIPBOARD=1` or the SwiftPM command with `TINYCAST_TEST_CLIPBOARD=1`.
This case puts a unique sample on the Mac’s clipboard. Other clipboard managers can record it.
The runner removes its sample after the check and leaves any newer copy alone.

Add suites in `Tests/TinycastEndToEndTests/<Feature>/` as nested types in `extension DesktopTests`.
The parent suite serializes keyboard use and gates desktop access. Follow
[`PaletteTests`](../Tests/TinycastEndToEndTests/Palette/PaletteTests.swift) and use
`@Test(arguments: Launch.palettes)` with `EndToEnd.run`. Wait for the relevant control or
value before the next action. The delayed reset test waits through the shortest real timeout
because reopening sooner cancels the reset.

### Packed Hello extension

The integration cases in `ExtensionSessionTests`, `ExtensionHostCallTests` and
`ExtensionSignatureTests` need a packed `hello.tcext`. The UI case in
`ExtensionNavigationTests` uses the same bundle. The launcher widget case needs Hello 1.10.0
or later. Run `swift run tinycast build hello` and `swift run tinycast pack hello`
in `tinycast-extensions` to create `extensions/hello/.build/hello.tcext`. Pass the absolute
path as `TINYCAST_TEST_HELLO_BUNDLE` to SwiftPM or `TEST_RUNNER_TINYCAST_TEST_HELLO_BUNDLE`
to `xcodebuild`. These cases skip when the variable is absent.

### Writing a suite

```swift
import Foundation
import Testing

@testable import CalculatorEngine

@Suite("Arithmetic")
struct ArithmeticTests {
    @Test(arguments: [("2+2", "4"), ("2^3^2", "512"), ("5!", "120")])
    func display(_ query: String, _ expected: String) throws {
        let display = try #require(Self.display(of: query))
        #expect(display == expected)
    }

    @Test func tooDeepAnExpressionHasNoResult() {
        #expect(Self.display(of: String(repeating: "1+", count: 128) + "1") == nil)
    }

    private static func display(of query: String) -> String? { … }
}
```

- **Where to put a test** — Mirror the feature under `Tests/TinycastTests/Features/<Feature>/`.
  Shared areas such as `App/`, `DesignSystem/`, `Palette/` and `Platform/` sit beside `Features/`.
  Package suites stay in `Packages/<Name>/Tests/<Name>Tests/`.
- **Grouping** — A feature with multiple suites has a parent such as `ClipboardSuite`.
  Declare `ClipboardSearchTests` inside `extension ClipboardSuite` and give it `@Suite("Search")`.
  The navigator shows **Clipboard → Search**. A feature with one suite can use its own name directly.
  Keep the type and file names aligned. Split a long suite into `<Suite>+<Topic>.swift` files.
- **Shared inputs** — Put helpers in `Support/` and bundled files in `Fixtures/`.
  Use `Fixture.url("MCP/mcp-stub.js")` to locate a bundled file.
- **Shape** — Put `@Test` functions in a struct. Use `@MainActor` when the subject requires it.
  Per-test setup goes in `init`. Use a `final class` with a `deinit` for cleanup or hold a
  helper from `Support/` that cleans up after itself.
- **Names.** A test's name says the behaviour it pins: `tooDeepAnExpressionHasNoResult`. Add a
  display string only when a name cannot carry it.
- **Tables.** A list of cases is `@Test(arguments:)`, one argument per case, so a failure names its
  input. Two parallel lists go through `zip`.
- **Checks.** `#expect` for every check; `#require` where the rest of the test cannot run without it,
  such as unwrapping. `#expect(throws:)` for errors.
- **Waiting.** An `async` test awaits its subject. A callback is awaited with `confirmation`, and a
  state change on an `@Observable` subject with `for await … in Observations { … }` under a
  `.timeLimit`. A bounded wait is for a subject that itself has a deadline; never `sleep` until
  something is probably done. A fake standing in for a blocking system call may hold its caller's
  thread on a `Pipe` read the test writes to, as `CommandEscapeTapTests`' `Gate` does; the test awaits.
- **Traits, not code paths.** An environment gate is `.enabled(if:)` and a hang guard `.timeLimit`.
  A test body never reads `ProcessInfo` to decide whether to run. Fix or delete a failing test; one that
  must wait is `.disabled("reason")` or `withKnownIssue("reason")`, with `.bug` where one is filed.
- **Crashes.** Code meant to stop the process is an exit test, `#expect(processExitsWith:)`.

#### What a suite never does

A suite is written for Swift Testing, never as a script of checks that a `main()` runs in order.

- **One test per behaviour.** Each test must work independently, in any order and under parallel
  execution. Never one `@Test` that runs everything.
- **The check sits in the test.** A helper builds an input or reads a result, such as `display(of:)`
  above. One that must check takes `sourceLocation: SourceLocation = #_sourceLocation` and passes it to
  `#expect`, so a failure still points at the test's own line.
- **Helpers throw.** An error in a fixture reaches the test; `try?` with a default would hide it.
- **No mutable `static` state.** Shared, immutable fixtures are `static let`. Anything a test changes is
  its own, created in `init`; a value scoped to one test is a `@TaskLocal`.
- **No hand-rolled waiting.** A test waits with `async`/`await` or `confirmation`, never a
  semaphore, a `RunLoop` spin or a sleep.
- **`Issue.record`** only where no expression can state the check.

SwiftLint applies the same custom rules in `.swiftlint.yml` to app and package suites.

- stopping the host outside an exit test: `exit`, `fatalError`, `precondition`, `assert` and their
  `…Failure` forms;
- shared mutable state: a stored `static var`, or a `var` at file scope, attributes such as
  `@MainActor` included, `@TaskLocal` aside;
- blocking waits: `DispatchSemaphore`, a `RunLoop` or `CFRunLoop` spin,
  `Thread.sleep`, `sleep`, `usleep`;
- shared system state: `UserDefaults.standard`, `UserDefaults()`, the general pasteboard;
- a skip without a reason: `.disabled()`, a bare `withKnownIssue`;
- `XCTest`.

A test that passed before a change passes after it. There is no "I'll fix it next commit". If a change genuinely invalidates a check, the check is rewritten in the same commit
with the reason in the message.

### Isolation

Under the default Xcode scheme, `Bundle.main` in `TinycastTests` is `Tinycast Dev.app`, with access to the dev channel's
real state. Under SwiftPM the runner supplies `Bundle.main`. Both have access to your login session.
Keep test state separate from the apps you use.

- **Preferences:** a `UserDefaults(suiteName:)` unique to the test, removed afterwards: a
  `ScratchDefaults` from `Support/`, held for as long as the test uses it. Never `UserDefaults.standard`.
- **Files:** a UUID-named directory under `temporaryDirectory`, removed afterwards: a
  `ScratchDirectory` from `Support/`, held for as long as the test uses it. Never the real `AppPaths`
  or Application Support.
- **Process environment:** never `setenv`. Suites can share a process, so a variable a test
  needs travels in what it launches, as `MCPStdioTests` passes its stub's mode. The host inherits
  `xcodebuild`'s environment, not your shell's, so it has no shell `PATH`: a `NodeScript` from
  `Support/` installs a Node stub with the shell's `node` linked beside it.
- **Peers:** a suite never relaunches the host to play the other side of a pipe. A stub script in
  `Fixtures/` stands in, as `DictationWorkerTests`' worker and `AIProviderTests`' Codex app-server do.
- **Keyboard focus.** Keep unit-test windows hidden. Send synthetic events directly to a private
  responder or test the routing decision. An offscreen key window can still intercept typing.
- Use `NSPasteboard.withUniqueName()` for **pasteboard** tests. Only the opt-in
  [Clipboard History UI test](#end-to-end-ui-tests) drives the Mac’s clipboard.
- **Keychain:** a scope unique to the run, removed on completion.

`NotesEditorTests` exercises native editing with `writeSelection(to:types:)` and
`readSelection(from:)` on `NSPasteboard.withUniqueName()`. Native Copy and Cut write to the general
pasteboard, where a running Tinycast would record test data as a genuine copy. `PasteboardTests`
also uses a private pasteboard. `ClipboardManager.fileURLs(on:volatileRoots:)` and
`Paster.write(_:store:to:)` each take the thing they act on as a parameter: a seam that exists so the
test never has to reach for the shared board. Its scratch tree lives under `temporaryDirectory`, which
is itself a volatile root, so the cases about _reading_ files inject an empty root list and the
durability cases run against the shipped roots, with a staged file in `/private/tmp` (a
`ScratchDirectory(_:in:)`) and one in `temporaryDirectory`. File URL boards also cover the capture
cap, exact ordering, rejected prefixes, duplicates and symlinks using private fixtures. The reader cases
add the limit boundaries and the predicate call counts. `Paster.copy(_:store:to:)` and
`copyPlainText(_:to:)` take a board the same way, and `ClipboardEditRunner(pasteboard:)` passes its
own, so `ClipboardCoordinatorTests` reads Edit Entry's copy off a private board.

When a test needs to control an effect (a quit, a Trash move, a Carbon registration), the type under
test takes that effect as an injected dependency. A test never redeclares an app type to stand in for
it, and app code never branches on whether it is under test.

### What to run when

If a change touches anything in the right column, the suite on the left is mandatory.

| Suite                                                     | Guards                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    |
| --------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `FuzzTests`                                               | `Launcher/Model/LauncherMatch.swift`, `LauncherOrder.swift`, `LauncherSuggestions.swift`, `EntryNaming.swift`, `ScriptRomanization.swift`, `SearchRelevance.swift`, `LauncherRankingStore.swift`: **a new ranking complaint is a new case in its `denseIndex`**                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           |
| `FileSearchTests`                                         | `Sources/FileIndexing/Model/`: folding, masks, scoring, ignore rules, priors, scopes                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      |
| `FileIndexTests`                                          | `FileIndexCrawler`, `FileIndexSnapshot`, `FileIndex`: a real fixture crawled, written, mapped, searched and live-updated                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  |
| `HelperExecutableTests`                                   | All three embedded helpers are executable at the URLs used by the app and the SwiftPM runner.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             |
| `FileSearchSessionTests`                                  | serialized query execution, coalescing, cancellation and refresh                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          |
| `MenuSearchTests`                                         | `MenuSearch/Model/` decisions, `MenuSearch/Service/` session filtering, the shared `FuzzyMatch` scorer                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    |
| `ActionMenuSearchTests`                                   | Action-menu query normalization and shared fuzzy matching                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| `AppInstallationTests`                                    | Multiple app copies, app-wide preferences and system-language names and search terms; file-favorite persistence, mixed ordering, hidden slots and restoration through the existing favorite key list                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      |
| `FavoritesTests`                                          | Favorite slots, digit labels and physical key codes                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| `RankingTests`                                            | `Launcher/Model/LauncherRankingStore.swift`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| `ScopesTests`                                             | `Launcher/Model/SearchScopes.swift`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| `AppNameTests`                                            | `Platform/Localization/AppDisplayName.swift`: every path that names a scanned bundle                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      |
| `LanguageTests`                                           | `AppLanguage` and the app and calculator catalogs: every language's compiled tables, privacy prompts, and plural forms and independent counts selected at runtime                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         |
| `LocalizedResourceTests`                                  | `Platform/Localization/LocalizedResource.swift`: `resolved()` matches `String(localized:)` in every language, for plain, contextual, interpolated, plural and missing keys                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                |
| `CalculatorEngineTests`                                   | Arithmetic, currencies, dates, number formats, phrases, time zones, units and wording                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     |
| `CurrencyRateStoreTests`                                  | On-demand exchange rates, independent fiat and crypto caches, expiry, manual refresh, retries and shared requests                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         |
| `CalendarTests`                                           | all of `Calendar/Model/` plus `EventEditorSession`: links, join window, day buckets, draft and form focus                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| `ClipboardSearchTests`                                    | Ordinary and OCR result ordering, opt-in lifecycle, cancellation, pins and type filters                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| `ClipboardTextTests`                                      | Apple Vision/PDF extraction, scheduling, retry backoff and recovery                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| `PasteSequenceTests`                                      | `Clipboard/Model/PasteSequence.swift`: the walk's order, its end, and what starts it over                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| `ClipboardTests`                                          | `Clipboard/Model/ClipboardStore.swift`, `ClipboardFilter.swift`, `ClipboardFileKind.swift`, the colour trio                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| `ClipboardSyncTests`                                      | `Clipboard/Service/ClipboardSyncSource.swift` between two real stores: text keyed by content, owned images with their blob, files kept home, deletions of every duplicate, paused while off or closed                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     |
| `ClipboardCoordinatorTests`                               | Edit Entry selection across query/type changes and pins, failed writes, deletion during editing and cancellation; `ClipboardEditRunner` on an isolated database and a private pasteboard                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  |
| `ClipboardThumbnailTests`                                 | `Platform/Images/ImageThumbnail.swift` copies against the real store: a remove or clear mid-copy leaves none, same-named JPEG/PNG copies stay apart, a timeout or cancel frees the queue, and a failed or unreadable copy falls back to the original; a stand-in script plays the helper                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  |
| `PasteboardTests`                                         | `Clipboard/Service/ClipboardManager.swift` capture and `Paster.write`: what a Finder copy reads as, and what a file or image entry writes back                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            |
| `EmojiTests`                                              | `Emoji/Model/EmojiCatalog.swift`, `EmojiGridGeometry.swift`, `Palette/PaletteGridGeometry.swift`, the generated data and keyword packs                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    |
| `EmojiSearchTests`                                        | `Emoji/Service/EmojiIndex.swift`, `FrequentEmojiStore.swift`, `Scripts/gen-emoji.js`'s keyword format, multilingual search                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                |
| `CommandEscapeTapTests`                                   | `Palette/CommandEscapeTap.swift`: worker run-loop dispatch that never waits for main, timeout recovery, stale actions, installation cancellation and teardown; an injected `Installer` hands out private ports, and no event is posted                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    |
| `PaletteNavigationTests`                                  | `Palette/PaletteState.swift`'s screen motions (`prepare`, `replace`, `push`, `pop`), when a form owns the keyboard, and hover arming, pointer drift, scroll disarming and highlight tokens                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                |
| `CompactBarTests`                                         | Compact shortcut order, selection boundaries, zero-to-four slots, identifiers, isolated preferences and invalid settings-file rejection                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| `WidgetTests`                                             | Launcher widgets, placement and keyboard selection, local preferences and settings files, weather, system counters, playback progress and shared plan readings                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            |
| `FlightTests`                                             | Flight number validation and settings, response handling, airport times and delays, aircraft positions, cache expiry, rate limits and cancellation                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        |
| `PaletteEscapeTests`                                      | `Palette/PaletteEscapeAction.swift`, `CommandEscapeTap.isChord`: what each Escape press undoes, under both Escape preferences and the compact root                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        |
| `PaletteFilterTests`                                      | `Palette/PaletteFilterAction.swift`: which header menu ⌘P opens on each screen, collapsed or not                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          |
| `PaletteShortcutTests`                                    | `Palette/PaletteShortcut.swift`: every row chord, which need the expanded palette and which close an open menu                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            |
| `PaletteTabTests`                                         | `Palette/PaletteTabAction.swift`: the Tab ring, with chat or the clipboard turned off, and sub-screens exiting it                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         |
| `ASCIILayoutTests`                                        | `Platform/Input/ASCIIKeyboardLayout.swift`: named keys keep SwiftUI's key; letters recover from an ASCII layout                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           |
| `PaletteSelectionTests`                                   | `Palette/PaletteState.swift` selection bounds and `Launcher/UI/LauncherScreen.swift` row order, including widgets, cards, favorites, files and fallbacks                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  |
| `InterfaceSizeTests`                                      | `DesignSystem/InterfaceMetrics.swift`, `Features/Settings/InterfaceSize.swift`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            |
| `AppearanceTests`                                         | `DesignSystem/Theme.swift`'s colours, `Settings/AppAppearance.swift`, `Platform/Images/SystemIconTheme.swift`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             |
| `FormInputTests`                                          | Native field/textarea sizing, editing alignment, placeholders, Tab, Unicode selection, undo and code fonts                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                |
| `PalettePlacementTests`                                   | `DesignSystem/Theme.swift`, `Palette/PalettePlacement.swift`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              |
| `ScrollRevealTests`                                       | `DesignSystem/Scrolling/SelectionReveal.swift`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            |
| `RedactionTests`                                          | `DesignSystem/RedactedPlaceholder.swift`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  |
| `KeyboardFocusTests`                                      | `DesignSystem/Interaction/KeyboardFocus.swift`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            |
| `PaletteMenuClickTests`                                   | `Palette/PalettePanel.swift`: click dismissal and forwarding of subsequent presses, scroll dismissal on native forms and header-field boundary arrows                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     |
| `PaletteSearchFieldTests`                                 | `Palette/PaletteSearchField.swift` covers query alignment at each interface size, focus changes, screen prompts and accessibility labels, horizontal scrolling, line break cleanup, clearing and editor bounds for search, inline arguments and menu search.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              |
| `HyperKeyEngineTests`                                     | Hyper chord transitions for every physical key, device-bit holds, own-bit and other-Shift residue, released modifiers, the Quick Press rule, repeats and interruption recovery                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            |
| `HotKeyTests`                                             | `HotKeys/Model/DoubleTapModifier.swift`, `DoubleTapDetector.swift`, `ModifierKey.swift`, `ModifierKeyDetector.swift`, `HotKeyBinding.swift`, `HotKeySpelling.swift`, `HyperKey.swift`, `HIDKeyMapping.swift`, `HotKeyAction.swift`, `Service/KeyShortcut.swift`, and the command→action mapping in `Launcher/Model/CommandID.swift`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| `HyperKeyTests`                                           | `HotKeys/Model/HIDKeyMapping.swift`, `HyperKeyConflictPolicy.swift`, `Service/KeyboardRemapper.swift`, `RemapInstanceLock.swift`: mapping ownership, refused writes, crash recovery, device reconnection, conflict severities, Modifier Keys and Karabiner parsing, another app taking over Caps Lock, one process per Hyper Key; fake keyboards behind `KeyboardMappingSystem`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           |
| `HotKeyDispatchTests`                                     | `HotKeys/Service/HotKeyManager.swift`, `ModifierTapMonitor.swift`. Secure Input side isolation, shared Control registrations, press and release routing, action allowance, binding reload, Settings recording and onboarding conflicts. Uses scratch preferences, fake Carbon registrations and a private Mach port.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      |
| `DeepLinkTests`                                           | `DeepLinks/Model/`, `HotKeys/Model/HotKeyAction+EntryID.swift`, `Settings/SettingsTab.swift`: every bindable command, window command and system action round-trips through its link and its entry ID, stored rows by UUID, snippet paths through percent-encoding, case folding, the channel's scheme, input decoding, encoding and its refusals (bytes, not characters), batches, field filling, consent classes and keys, the quicklink loop rule, note, chat and window-size links, and every Settings tab slug                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        |
| `DictationTests`                                          | `Sources/DictationCore/DictationModel.swift`, `DictationTextFormatter.swift`: model paths and text formatting                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             |
| `DictationFieldTests`                                     | Composer rebinding and teardown, cancellation, queued and failed live insertion, cue order and Bluetooth delay using real editors and synthetic audio                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     |
| `DictationCueTests`                                       | System dictation sound paths, stop-before-play ordering and missing resources, without playing audio                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      |
| `DictationVolumeTests`                                    | Volume recovery across fade steps, user changes, output switching, failed writes and cancellation; injected audio controls only                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           |
| `DictationInferenceTests`                                 | Dictation byte BPE, Fourier/mel features and non-overlapping audio chunks; no downloaded models                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           |
| `DictationWorkerTests`                                    | Dictation's framed channel, worker reuse/switching, removal, cancellation and broken pipes against a Node stub worker; downloads through a URLProtocol fixture, with `lockf` as the competing process                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     |
| `PipeFramingTests`                                        | `Sources/ProcessIO/PipeFraming.swift`, `ProcessLink.swift`, `LaunchedExecutable.swift`: a frame round-trips, both size bounds hold, a clean end of stream reads nil, a link to a Node peer (`Fixtures/Platform/process-link-peer.js`) delivers large frames in order and closes once, an oversized message to a stalled peer closes it, a second child inherits no pipe of the first, a child's stderr reaches the pipe it was given, a link's own frame maximum holds, `terminate` ends a stopped child, and an executable rewritten or swapped is replaced                                                                                                                                                                                                                                                                                                                                                                                                                                              |
| `ExtensionModelTests`                                     | `Extensions/Model/` and `Extensions/UI/Collections/ExtensionCollectionSession.swift` cover Store index decisions and precedence, Update All, unreadable entries and indices, API and numeric version checks, command entry IDs, screen rows, List and Grid search and ranking, empty sections, blank and extension-managed queries, screen changes and highlight restoration. Paging checks cover cumulative bytes, duplicate IDs, repeated cursors and stale retries.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    |
| `ExtensionFormSessionTests`                               | `Extensions/UI/Forms/ExtensionFormSession.swift`: start values, what a render keeps and replaces, a reset, added and dropped fields, a dropdown's lost choice, focus order                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                |
| `MarkdownInlineTests`                                     | Extension Detail layout, document references and headings, inline images and math, code colours and Mermaid flow diagrams                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| `ExtensionRecordTests`                                    | `Extensions/Model/ExtensionRecord.swift`: the values a run is sent, the ones that no longer fit their preference left out, a secret never read from the record, which required preferences are missing, the menu bar and background defaults, which commands show in the menu bar and which refresh in the background, a hidden menu bar command never refreshing; and which permissions need Accessibility                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| `InstalledExtensionStoreTests`                            | `Extensions/Service/InstalledExtensionStore.swift` on a scratch file and Keychain scope: a record read back by the next store, a secret in the Keychain and never in the file, a cleared secret's item removed, a record saved alone keeping the secret, a removed extension leaving nothing, a failed write keeping nothing                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              |
| `ExtensionAuthorizationTests` and `CallbackListenerTests` | Account-scoped credentials, one rotation for concurrent callers, expired authorization codes, revoked refresh, account switching, sign-out during refresh, uninstall, and callbacks arriving after cancellation. Device sign-in covers the poll interval, backoff, approval, refusal, expiry and cancellation during a pending grant.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     |
| `ExtensionFileAccessTests`                                | Exact picker choice, same-name replacement, local bookmark storage, folder boundaries, cancellation, staged export collisions, targeted file and bookmark opens, and ordering the capture handoff. Multiple selections cover source order, partial failures, temporary targets and overflow. Open With covers the default handler, a different selection, cancellation, missing or removed apps, replaced files and lost read access.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     |
| `ExtensionHostCallTests`                                  | Both disable switches in `ExtensionManager` reject late calls and drop queued runs. `ExtensionHostCallRunner` checks clipboard and selection disclosures, target permissions and foreground paste. Packed Hello exercises allowed and denied selection and paste with simulated targets. File paste covers scoped selections, staged file sizes, snapshot lifetime, failed writes, lost destinations and permission changes. The suite also covers opening Permissions and extension settings, sibling launches and failures, subtitle and menu invalidation scope, Automation targets and consent, cancellation and power assertion grants.                                                                                                                                                                                                                                                                                                                                                              |
| `ExtensionSnapshotStoreTests`                             | `Extensions/Service/ExtensionSnapshotStore.swift` on a scratch file: public snapshot and last-success restoration, private snapshots staying in memory, old unclassified snapshots purged, a loading refresh keeping the previous result, policy changes and account invalidation clearing snapshots, and subtitle and scheduler timestamp persistence                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    |
| `ExtensionUIAppKitTests`                                  | `Extensions/UI/ExtensionUI+AppKit.swift`: a shortcut key's menu key equivalent and modifier mask, one a menu can't show, named and hex colours, one Tinycast can't read                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| `ExtensionActionShortcutTests`                            | `Extensions/UI/ExtensionActionShortcut.swift`: the palette's navigation, app and text-editing chords left to it, one normalized chord for matching and its label, shifted characters from a key and from a native key event, the base chord before its shifted glyph, and the first enabled action past disabled rows and submenus, keeping its preview origin                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            |
| `ExtensionBundleImageTests`                               | Menu bar symbol sizing and tint, missing artwork, a status item keeping its last picture rather than its title while a new one decodes, bounded staged images, same-path replacement, symlink refusal, and animated preview frame delays and first-frame display                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          |
| `ExtensionUninstallTests`                                 | `Extensions/Service/ExtensionUninstallRunner.swift`: the bundle and its data trashed, a developer's link removed while their build stays, a failed trash keeping the data                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| `ExtensionSessionTests`                                   | `Extensions/Service/ExtensionSession.swift` against a Node stub (`Fixtures/Extensions/extension-session-stub.js`): a stale render dropped, requests and renders still arriving after a normal stop, invalidation rejecting late requests and renders, a run stopped at its time limit with that reason, none while shown and the limit counting again once hidden, an input sent before launch following `start`, a process that ignores `stop` killed, the idle stop and none while shown, a failed spawn ending once, every input arriving with the revision the user saw, the UI change callback skipping a late render and firing at the end, a toast's action wait answered by a press and ended by a changed action, a closed toast or a stop. Opt-in against the packed `hello`: start → render → event → render → stop, all four types, a search and a form submit, a no-view request, `finish` once and the stop after it, a scheduled menu bar run rendering its menu and stopping at its limit |
| `ExtensionRefreshSchedulerTests`                          | `Extensions/Service/ExtensionRefreshScheduler.swift` with an injected wait and clock: a schedule firing each interval with a tenth as tolerance, the first wait counting from the last refresh, overdue commands each refreshing once, a removed one never firing again, an unchanged one keeping its timer while a changed one starts over, and nothing wanted cancelling every timer                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    |
| `ExtensionDeadlineSchedulerTests`                         | Sleep and relaunch expiry, generation checks, duplicate suppression, silent timers, disable, uninstall and recovery from a failed write in `Extensions/Service/ExtensionDeadlineScheduler.swift` with an injected clock and a scratch file                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                |
| `ExtensionProcessControllerTests`                         | Stale rows, modeled PID reuse during confirmation, an exit at signal dispatch, partial group results, cancellation, protected worker processes and bounded targets                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        |
| `ExtensionPowerSchedulerTests`                            | Overlapping recurring reasons share a hold, missing and repeated local times, overnight windows, pause, stale generations, app lifetime, AC and display options, invalid edits, relaunch, disable and uninstall                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           |
| `ExtensionSignatureTests`                                 | `Extensions/Service/ExtensionSignatureService.swift`: a missing team ID, a quoting id and another signer's bundle refused; opt-in, the ad-hoc signed `hello` refused                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      |
| `SharedStateMirrorTests`                                  | `App/SharedStateMirror.swift`: Settings' defaults edits keep pending input, merge dictionary entries, converge in the main app's order and never echo                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     |
| `FallbackTests`                                           | `Launcher/Model/Fallback.swift`, plus the `CommandID` and `Quicklink` ids it is built from                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                |
| `DictionaryTests`                                         | `Dictionary/Model/DictionaryEntry.swift`, `DictionaryMarkup.swift`: a real XHTML record and the plain-text fallback, read into page blocks                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                |
| `CalloutTests`                                            | `DesignSystem/Theme.swift`, `HotKeys/UI/CalloutPlacement.swift`, the recorder instructions in `Localizable.xcstrings`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     |
| `SystemActionTests`                                       | `SystemActions/Model/SystemAction.swift`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  |
| `MicrophoneMuteTests`                                     | Native input mute, delayed confirmation, device switches and failures; `SystemActionRunner.AudioProperties` stands in for CoreAudio                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| `VolumeTests`                                             | `SystemActions/Model/VolumeLevel.swift`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| `WindowCommandTests`                                      | `WindowManagement/Model/WindowCommand.swift`, `WindowPlacementEngine.swift`, `WindowActionMemory.swift`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| `WindowSwitchTests`                                       | Window identity, title fallback, search fields and ordering                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| `WindowPresetTests`                                       | `WindowManagement/Model/WindowShortcutPreset.swift`: the preset tables, the apply plan and `matching`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     |
| `SpaceGestureTests`                                       | `WindowManagement/Model/SpaceGesture.swift`: the Dock-swipe field tables, the 16.16 encoding and the payload bytes                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        |
| `WindowLayoutTests`                                       | `WindowManagement/Layouts/Model/` and `WindowManagement/Model/CustomWindowSize*.swift`: the layout record, its geometry and its inverse, the plan and the store, reloads included; custom sizes' units, frames and store                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  |
| `WindowRoomTests`                                         | `WindowManagement/Rooms/Model/`: every room layout and its minimum sizes, the grid, arrangement reading, window matching, parking, the plan, Tab's choices, going back and the three stores                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| `CustomCommandTests`                                      | Command storage and execution, a reload of another writer's library, editor drafts, argument identities and dynamic keyboard focus                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        |
| `CustomCommandListTests`                                  | Browser result snapshots, observation, row actions and empty-library messages, over a recording `CustomCommandHandling`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| `UninstallTests`                                          | all five pure files in `Uninstall/Model/`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| `UninstallCoordinatorTests`                               | Confirmation, the exact installation quit gate, success and refusal feedback, and busy-state release through recorded effects                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             |
| `QuicklinkTests`                                          | all of `Quicklinks/Model/`, plus editor drafts and placeholder selection                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  |
| `QuicklinkCoordinatorTests`                               | Opening and cancellation, selection fallback, argument prompts and hotkeys, editor navigation and feature gates, the Settings deletion action, literal copy and Finder requests                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           |
| `AppleShortcutTests`                                      | `AppleShortcuts/AppleShortcut.swift`: the `shortcuts list` parser and entry ids                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           |
| `SnippetsTests`                                           | Markdown, template expansion, editor and argument drafts, repository races, file watching, keyword listener lifecycle, and private pasteboard delivery                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    |
| `NotesTests`                                              | all of `Notes/Model/` and `Notes/Service/`, including the Markdown parser, edit plans and reveal policy, plus the real fuzzy matcher and signposts                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        |
| `NotesEditorTests`                                        | the Notes editor, rendered and literal, with real TextKit 2 and AppKit editing objects: styling, reveal, layout fragments, keys, chords, clicks beside hidden syntax, checkboxes and links                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                |
| `RaycastTests`                                            | `Backup/Service/RaycastDecoder.swift`, `Scrypt.swift`, `Platform/Compression/Zlib.swift`, `Clipboard/Model/RaycastClipboardImport.swift` and import-time clipboard retention                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              |
| `IconCacheTests`                                          | `Platform/Images/IconCache.swift`: row sizing at 1×/2×, warm reuse, stamp and style invalidation, bitmap release, fitted geometry across all 256 alpha values, and that a row icon draws identically to the 96px one                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      |
| `EntryIconTests`                                          | `EntryIcon`: that each case draws, caches and prints apart from the others, and that a moved `FileIconStamp` retires the bitmap decoded before it                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         |
| `QuickLookPolicyTests`                                    | `Platform/Files/QuickLookPolicy.swift`: the types the system previews, the ones it draws as an icon, and a folder named like a file                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| `QuickActionTests`                                        | `QuickActions/Model/` and `QuickActionSettingsStore`: action metadata, prompt boundaries, preview choices, per-action routes and their repair, and the custom-action store's refusal to overwrite what it could not read                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  |
| `TextDiffTests`                                           | `QuickActions/Model/TextDiffEngine.swift`: exact chunks, coalescing, Unicode, ties, token-cap boundaries and fast paths                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| `CloudSyncTests`                                          | `CloudSync/Model/` and `Settings/Model/SettingsFileKey.swift`: record names, the ledger's diff, last-write-wins, edit-beats-delete, echo-free apply and re-fetch skip, category merge, device identity and pending edits across schema changes, unknown records and ordered favorites, setting scope (every feature switch, folder and device stays local) and entry-key spelling                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         |
| `SettingsBackupTests`                                     | `Settings/AppSettingsKey.swift`, `Backup/Model/SettingsBackupCoverage.swift`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              |
| `SettingsFileTests`                                       | Settings keys and value tokens, JSON round trips and issues, import and replace, debounced saves and flush, real file monitoring and symlinks, and per-channel paths on scratch storage                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| `WindowFileTests`                                         | `WindowManagement/Model/WindowManagementFileFormat.swift`: command shortcuts, custom sizes, layouts and rooms as settings.json spells them, hand edits and bad records                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    |
| `LauncherSettingsFileTests`                               | Launcher settings application: invalid records, partial edits, deferred bundles, shortcut moves and records outside search scopes; isolated preferences, injected installed entries and a `HotKeyManager` never activated                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| `LauncherFileTests`                                       | Launcher settings records, ordering, omitted fields and validation of hand edits                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          |
| `BackupArchiveTests`                                      | all of `Backup/Model/`, plus `Backup/Service/BackupStaging.swift`: the bundle, the archive, and every `SettingsBackup` field in exactly one slice that a crafted file cannot widen                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        |
| `SettingsHistoryTests`                                    | Settings Back and Forward, sidebar and search identities, result ranking, section reveal requests and highlights                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          |
| `UpdatesTests`                                            | `Updates/Model/`: version precedence, channel filtering, install route, readiness                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         |
| `UpdateCheckTests`                                        | Update pump startup and request cancellation, cache freshness and offer suppression on restart, independent manual checks and one-shot install reports                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    |
| `SupportTests`                                            | `Support/SupportReminderSchedule.swift`: when the support reminder comes due, a clock moved backwards, giving week                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        |
| `AIProviderTests`                                         | `AI/Providers/`, `AI/Tools/` and `AISettingsStore`: instruction composition, provider requests and streams, route settings, protocol framing, CLI launch encodings and queued Codex writes across cancellation, timeout and Stop against a Node stub app-server                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           |
| `AIResponsesTests`                                        | OpenAI Responses routing, request parts, stream decoding, tool continuation, turn budgets and cancellation                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                |
| `PlanUsageTests`                                          | Claude and Codex limits and reset credits, window pace, pinning, alerts, display text and overlapping monitor reads                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| `OpenCodeCatalogTests`                                    | Reading OpenCode's models from a private server: the wait for plugins, signed out against failed, timeout, cancellation and shutdown                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      |
| `OpenCodeMCPTests`                                        | OpenCode's per-turn MCP bridge and installed CLI launch, authentication, scoped catalog, consent dispatch, serial calls, result budgets and cancellation                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  |
| `AppleIntelligenceTests`                                  | On-device status, snapshot deltas, transcript assembly and error mapping                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  |
| `SyntaxHighlightingTests`                                 | every grammar's tokens, language aliases, the size limit and streaming prefixes                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           |
| `AIChatTests`                                             | `ChatSession` requests and budgets, attachments, `ChatHistoryStore` saves, repair, retention, renames and pins, Markdown blocks and math, choices, citations, find, the tool loop and the chat surfaces                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| `ChatMarkdownTests`                                       | Selectable Markdown rendering, find highlights, link filtering and display and inline math                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                |
| `MCPTests`                                                | `MCP/Model/` and `MCPSettingsStore`: JSON-RPC framing, handles, tool names, output flattening, trust, `@server` addressing, the shape a vendor CLI is handed, and which servers Tinycast leaves to that CLI                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| `MCPStdioTests`                                           | `MCP/Service/` against a stub server: handshake, listing, calling, and every way one can go away                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          |
| `MCPOAuthTests`                                           | OAuth parsing, RFC 7636 PKCE, discovery and resource binding, loopback callback validation/cancellation, dynamic registration, supplied client credentials and their token-endpoint authentication, Keychain token rotation, concurrent refresh, the wider margin for a token lent to a CLI, redirects and one-retry 401 handling                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         |

`MCPStdioTests` copies `Fixtures/MCP/mcp-stub.js` into a scratch directory, links the `node` the
login shell finds beside it (the locator puts a server's own folder first on its `PATH`), and launches
it by absolute path with its mode in the connection's environment. One test names it bare and hands
the connection a search `PATH` of that folder, so a name like `npx` is still proven to be looked up. The stub reads fd 0 synchronously and writes replies with `fs.writeSync`, so a reply reaches the pipe before
an exit mode finishes.

Completion checks use bounded state waits; exclusion windows and intentional timeout cases keep their
observation delays.

`MCPOAuthTests` runs `Fixtures/MCP/mcp-oauth-stub.js` with `node`, one stub per test on a loopback
port the stub picks and announces, so those tests run in parallel. `CallbackListenerTests` shares
the callback on `127.0.0.1:4962` with extension authorization. Each test releases the port
before the next runs. Each stub removes its own Keychain scope when it stops.

### Purity checks

The `model_purity` rule in `.swiftlint.yml` rejects AppKit, SwiftUI and Cocoa imports in package
sources, every feature's `Model/` directories (including nested ones) and the pure files in flat
features. Keep those files covered when moving them.

Beyond the imports, the injected-environment half is not mechanically checkable, so it is worth an eye
when touching a pure file:

- `CalculatorEngine` still takes its clock via `now`/`calendar`, its rates via `rates` and its
  separators via `format`
- `Uninstall/Model/`'s deciding half still receives directory **names** and a `PathFacts`, never URLs
- `HotKeys/Model/DoubleTap*` still take the clock as a parameter
- Window Management models still touch no `NSScreen` and make no AX calls, including rooms and layouts
- `Quicklinks/Model/` is still handed the home directory rather than reading it
- `Sources/FileIndexing/Model/` is still handed the home directory rather than reading it

## Build and size checks

Keep `build/DerivedData` for the normal signed Debug build and tests. Use a separate DerivedData
directory for experimental flags such as `-vfsoverlay`. Run a separate build only when checking
a distinct configuration, such as unsigned Debug or Release for a size comparison.

```sh
xcodebuild build -project Tinycast.xcodeproj -scheme Tinycast -configuration Debug \
  -derivedDataPath build/strings CODE_SIGNING_ALLOWED=NO
xcodebuild build -project Tinycast.xcodeproj -scheme Tinycast -configuration Release \
  CODE_SIGNING_ALLOWED=NO
find ~/Library/Developer/Xcode/DerivedData -name "Tinycast*.app" -maxdepth 6 -print -quit
```

- Zero **new** warnings. Pre-existing ones are not your problem; new ones are.
- No `@unchecked Sendable`, `nonisolated(unsafe)` or `assumeIsolated` added without a stated reason.
- The type-checker did not time out. `LauncherList.rows` already carries an explicit annotation for
  this reason; the fix for a timeout is an annotation, not a restructure.
- Release binary growth under **2%** for an ordinary change.

### Lint

```sh
./Scripts/lint.sh
```

SwiftLint checks [model and package imports](#purity-checks) and flags tests that touch shared
state, block or stop the host ([What a suite never does](#what-a-suite-never-does)). Errors block
the check. Warnings are advisory. Run [the formatter](development.md#formatting) separately.
Where a rule is wrong, switch it off for that line and say why:
`// swiftlint:disable:next <rule> - <reason>`. A disable left open for the rest of a file is an error.

The script then runs `Scripts/check-settings-search.js`, one check SwiftLint can't: every
`SettingsAnchor` must be claimed by a section, and every row in `SettingsSearchCatalog` must be
marked by a `SettingsRowTitle`. Either gap compiles and reads fine, and fails only at runtime as a
search result that navigates and then sits there.

`Scripts/check-localizations.js` checks the app, privacy prompt and calculator catalogs for missing translations.

## Performance measurement

`Platform/Signposts.swift` emits eight intervals on the `com.tinycast.perf` subsystem: `AppCore.start`,
`AppIndex.scan`, `AppIndex.rank`, `PaletteWindowController.show`, `UninstallScanner.discover`,
`UninstallScanner.measure`, `Notes.search` and `FileIndexer.update`. Open the Time Profiler or
`os_signpost` instrument in Instruments and filter to that subsystem; nothing needs recompiling.

There are no benchmark tools in the repository. Measure a change with Instruments and these signposts,
on the build that ships it.

`Signposts.interval` owns an explicit `defer` around the wrapped work on purpose. The obvious spelling
leaks the interval when the work throws, because the `.end` emit is skipped on the throw path and the
instrument then shows an interval that never closes.

Measure before optimising, and measure the same way twice. For cold launch: quit fully, relaunch, time
it three times, take the median.

Aim for about 100 MB of RAM or less with Extensions off. With Extensions on, usage varies by
workload. For 30–40 installed extensions, the rough target is under 350 MB total. Keep memory as
low as possible after the palette closes, ideally back at baseline.

### Recorded baselines

Measured at the end of the 2026 refactor, on `main`. Useful as orders of magnitude, not as contracts.

|                                           | Value                                                                                                                                                                |
| ----------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Release binary                            | 3,655,736 B (from 3,471,592 B at the start of the refactor)                                                                                                          |
| Resident memory                           | 40–80 MB in normal use                                                                                                                                               |
| `SettingsPaneScanner` warm scan           | 0.014 ms (16.5 ms cold), 52 panes                                                                                                                                    |
| Largest view / owner                      | `RootPaletteView` 662 lines, `AppCore` 284 lines                                                                                                                     |
| Comment density                           | 1,653 of 27,289 source lines (6.1%)                                                                                                                                  |
| The old harness suite                     | ~15 s wall clock, 11-way parallel (~98 s serial, ~140 s before either)                                                                                               |
| `SnippetKeywordPolicy` match              | 7 µs/keystroke at 50 keywords, 59 µs at 1,000; the `lowercased()` is 0.09 µs of it                                                                                   |
| `ClipboardStore.pinnedItems`              | 27–127 µs per uncached search, 1,000-row window; no cache earns its invalidation yet                                                                                 |
| Rendered Notes editor, 100,000 characters | 30 ms install and full restyle; 7.5, 5.9 and 3.3 ms per character typed at the end, middle and start (5.2, 3.1 and 0.6 ms with rendering off); 0.6 ms per caret move |
| `count items of trash`                    | 5,000 ms against a cold Finder on an _empty_ Trash, 110 ms warm: why AppleScript is detached                                                                         |

Launch time, allocation counts and RSS have never been captured as numbers. The signposts are in place,
so any of them can be taken from `main` whenever a change makes it worth knowing.

## Manual regression sweep

Run the core sweep for any change that touches the palette. Run the scoped section for each
feature you touched. Budget about five minutes plus three per section.

Run against the **Debug channel** (`Tinycast Dev.app`, `com.abueammar.tinycast.dev`). It has its own
prefs, caches, TCC grants and login item, so this cannot disturb an installed copy.

### Core

- Palette hotkey opens the launcher; pressing it again closes it; Escape clears a non-empty query,
  then hides on a second press; clicking away closes it
- Search a mode command (Clipboard History, Search Emoji, Search Quicklinks, Search Files, Quick AI)
  and run it: Escape returns to the launcher **with the query still typed and the row still
  selected**, and the next press clears it. On the same screen opened from its own global hotkey,
  Escape with an empty query hides the palette
- ⌘esc from any depth lands on an empty root search with the window still open; **must be checked
  on a real keyboard**: macOS claims the chord, so `CommandEscapeTap` is the only thing that
  delivers it and it needs Accessibility granted to the running build. With the palette closed, ⌘esc
  still does whatever macOS does with it. Open a menu or dialog over the palette and verify ⌘esc
  passes through while the palette is not key; after dismissing it, the palette chord works again
- A bare ⌫ in an empty field walks the same path Escape does
- General ▸ Escape Key Behavior set to `Close window and pop to root`: Escape on sub-screens closes
  the window, and reopening lands on the root search whatever Pop to Root Search says
- Reopening focuses the search field with an empty query, in the same position and at the same size
- Type in Search, Tab into a quicklink or command argument, then return to Search. The query stays
  level throughout. Open Snippets and Quicklinks and check the first typed letter against each prompt
- Move the pointer slowly from search, arguments, menu search and form fields into the surrounding
  space. The I-beam should return to an arrow at each edge. Check the hidden search area on forms.
- Compact mode: typing expands it, and the search bar does **not** shift vertically during the swap
- Compact mode: the opening frames show no shortcut fill beneath the query before the buttons emerge
- Compact mode: configure zero through four unique shortcuts, replace/remove them and move them up/down;
  disabling a feature hides its button without losing its configured position, and Settings marks
  it Off in the list and lists it under Off in both menus
- Compact mode: Left/Right traverses Search and the visible buttons without wrapping; Down expands
  Search or opens a selected shortcut, Return opens only a shortcut, and typing/pasting starts Search
- Compact mode: Escape at expanded root clears text and collapses in one press, then closes, under
  both preferences
- Compact mode: a round button per enabled configured shortcut; the
  capsule fills the rest, the whole width with none on. Each summon and each cleared query buds them out
  of the capsule's end, the last one never clipped at the window's edge; with Show animations off they
  appear in place. Mouse and keyboard activation open the command immediately, without a fuse,
  delayed reveal or shortcut shapes beneath the expanded panel. Show Notes opens its window
- Compact mode: arrow navigation tints the selected glass circle and uses a white monochrome glyph;
  inspect its native contour at actual size in both appearances, without a second fill or stroke;
  the left capsule and rightmost button must remain whole through opening, hovering, and selection,
  and expanding/collapsing after a drag must preserve the visible bar’s top-left position;
  Emoji & Symbols uses the same outlined glyph as the launcher in both Light and Dark
- Verify compact selection in the live glass compositor in both appearances; an offscreen view bitmap
  omits the material and cannot prove selection contrast
- Compact Shortcuts settings: command names sit beside their icons; replacement menus and borderless
  move/remove controls work without stretching the labels across the row
- The expanded header leaves even room above the query and below it, before the first section
- With a CJK IME: the placeholder clears as soon as composition starts and the composing text never
  overlaps it; cancelling composition brings the placeholder back, and the list filters only once the
  candidate is committed; check on a second summon too, where first responder never moved
- Typing filters instantly; ↑/↓ move the highlight and scroll it into view without yanking the list
- ⌃N/⌃P move the highlight as ↓/↑ do; ⌃F/⌃B step compact shortcuts or the emoji grid's selection, and the caret elsewhere
- In the emoji grid, ⇧←, ⌥←, ⌘← and ⌘⇧← edit the query while the selection stays put; with one
  result or none, bare ←/→ move the caret
- The highlight always sits on the row the footer pill describes
- With a calculation typed, the calculator card is first and is selected first
- ⌘↵ on a number, unit or money card puts the answer in the search bar with the caret after it, so
  ` * 2` typed straight away extends it (from ⌘K too); a date or time card offers neither
- With macOS set to a decimal-comma region (Italian), `2,3 + 1,5` answers `3,8`, `max(2,5; 3)`
  answers `3`, and ↵ pastes `3,8`; General ▸ Calculator ▸ Number format `English` restores `2.3 + 1.5`
  and re-renders past Calculator History in the chosen format
- Section headers appear in order: Favorites, Applications, System Settings, Quicklinks, Snippets,
  System Actions, Window Management, Custom Commands, Commands
- With a non-ASCII input source active, ⌘K opens Actions; ↑/↓ move it, ↵ activates, Escape closes it
- In either ⌘K Actions panel, typing filters immediately in the bottom search band without changing
  the palette query; sections survive filtering, **No Results** is centred, and no dissolve covers the
  last row. The native caret blinks; mouse drag and ⌘A select text; ←/→ move through it; ↑/↓ still
  move the menu highlight. Escape clears a non-empty query, then closes the menu on the next press
- The bottom-left app menu also searches from its bottom band; every header menu (including Emoji
  categories, File Search filters) searches from its top band
- The app menu opens at the ⌘K Actions menu's height with Check for Updates and Changelog, a
  separator, About, Support, then Settings partially visible; Settings and, after a separator, Quit
  scroll fully into view with the pointer or arrow keys. Filtering to fewer rows shrinks the menu
- A long menu opens with unchanged row insets; while scrolling, rows can reach the panel edges
- A click in the palette but outside its menu closes only the menu; a click outside the palette
  closes both, regardless of the menu query; the next summon accepts typing immediately
- Click the menu search field, pause, then dismiss by clicking the other footer control. The next
  click opens that control's menu once and leaves it open, including when the clicks form a double click
- Footer menus are about 30pt wider; their row hover keeps the shared 10pt menu-row corner
- Tab toggles launcher ↔ clipboard; bare Backspace on an empty query backs out of a sub-screen
- Launching an app focuses it; escaping the palette returns focus to the app you came from
- Paste from clipboard history lands in that app, not in Tinycast
- No flash, flicker or reflow on open, and row metrics unchanged

### Clipboard

- A copy appears at the top within about a second; an image copy records a thumbnail
- Search is correct both under and over three characters
- The type filter searches from its top band, retains its active checkmark when matched, and shows
  centred **No Results** without changing the clipboard query; its native field supports selection
- ⌘. pins and the highlight follows the row into Pinned; ⌘⌫ deletes; ⌘↵ copies without pasting
- With enough pins to fill the list, opening it (the first show after launch too) highlights the
  newest clip, centred with pins above; clearing a query or the filter lands there again
- ⌃X deletes the selected entry and ⌃⇧X clears the history, from the list and from an open ⌘K menu
- ⌃⇧X asks first, through Tinycast's own dialog; Cancel and Esc both leave every entry in place
- ↵ pastes into the previous app; ⌥↵ pastes without closing the palette
- Focus a Tinycast note over a browser text field. Check Paste, Paste as Plain Text, ⌥↵ and
  Paste Sequentially insert only in the note. Leave the note open, focus the browser field
  and check that Paste inserts only there. Repeat with Copy as the default and ⌘↵ for Paste.
- ⌃⌘↵ pastes as plain text: a text entry as typed, a file entry as its path rather than the file
- Default action ▸ Paste as Plain Text: ↵ pastes plain, ⌃⌘↵ pastes, ⌘↵ still copies; an image
  entry's ↵ still pastes the image and its ⌘K menu has no plain row
- ⇧⌘T on an image row and on an image-file row copies the recognized text, and the ⌘K menu carries
  the same Copy Text row
- The "Reading text…" progress pill appears while the helper runs and is replaced by the outcome:
  **Copied text**, or **No text found** when nothing was recognized
- Copy Text on a vanished row reports by kind: "That file has moved or been deleted." for a
  referenced file, "That image is no longer available." for a pruned blob
- Copy Text works with clipboard text search off: the helper is bundled either way
- Copying something else while "Reading text…" shows leaves that copy on the pasteboard, and the
  pill says **Clipboard changed, text not copied**
- A tall phone screenshot and a full-width Retina screenshot copy each line once, whole, in order
- ⌘Y and ⌘K → Quick Look open a captured image, titled **Image**, and a copied PDF; a text entry, a ZIP and a
  folder have no row and ⌘Y does nothing; Escape and ⌘Y close it onto the same row, and holding ⌘Y keeps it open
- With Quick Look open, deleting the entry from its right-click menu closes the panel
- A copy from an excluded app (Settings ▸ Clipboard ▸ Excluded Applications) is **not** recorded
- Password-manager copies are still not recorded
- Off (Settings ▸ Clipboard ▸ Enable Clipboard History): nothing new is recorded, the launcher rows
  and their shortcuts are gone, the menu-bar row is gone, and Tab rings straight past the screen
- Off then on again: existing clips come back; Clear history erases them while it is still off
- Paste Sequentially, bound to a shortcut: copy A, B, C, and three presses paste C, B, A into
  the field in front; a fourth says **Nothing left to paste**; a new copy or a minute's pause
  starts over from the newest; the history's order is unchanged afterwards; holding the shortcut
  or double-pressing it fast never pastes one entry twice
- Block a sequential paste after staging its entry. The next press retries the same entry.
  A copy made during the delay must survive and must never be pasted by the pending action.
- On 27.3, allow one editor and exclude another. Check Quick Actions, Quicklinks and snippets
  in both. A refused read or password field must never send ⌘C. Cancel a pending read and copy
  something new. Confirm it survives and the next copy reaches history.
- Revoke access while reading menus or viewing window rows. Check that old rows cannot activate
  the app. Run a layout with both editors. The excluded one must never launch or gain focus.
  Enter a Room with both and verify that other windows stay visible.
- Check Return and ⌥↵ in TextEdit, Chrome and a sandboxed app's Open or Save panel. Verify each
  shortcut inserts once in the intended field. Check emoji, files and extension text and file
  pastes. Change focus or quit the target during the delay. No other app should receive a paste.
- A text, link, image and file row each drag into another app; a click still selects, a double
  click still pastes, and a right click still opens ⌘K

### Launcher and icons

- Start device sign-in from a packed extension with a test issuer. Verify the code stays visible
  when you open the verification page. Cancel with Escape and check that polling stops. Approve
  a fresh request, close the command and let a background worker refresh without a prompt.
  Sign out and check that reopening the command requires a new sign-in.
- Open a packed extension with a slow first load. Check that only the centered puzzle piece
  and **Loading…** appear. Reopen with cached rows and verify they stay visible during refresh.
  The header should show no spinner in either case.
- Open a packed List with a saved filter other than the first option. Check the first search
  or page request and the filter value. Change the choice, open a detail and go Back. Reopen
  the command with that choice removed and check for one request using the first option.
- Select a valid image and a corrupt image in Finder. Run a packed extension that converts
  each selected file, then repeat with the file picker. Check that one succeeds, the other
  reports a failure and both originals are unchanged. Cancel a new selection and verify the
  previous targets still work. Select 65 items and check that the command explains the limit.
- Run Open With on a temporary file from a filtered extension list. Check that the default app
  is marked. Press Escape and verify the query and row stay selected. Press Return again, use
  the arrows to choose another app and press Return. Verify the file opens there and the default
  stays unchanged.
- For the optional widget row, follow the [widget sweep](features/widgets.md#verification).

- Every installed app appears; Settings panes appear under System Settings; running apps show the dot
- Icons render with no placeholder flash on reopen, and Settings ▸ Applications scrolls without hitching,
  even with the scrollbar thumb dragged from end to end in under a second
- An app removed since the last open drops out after a reopen
- Learned ranking still surfaces your habitual result for a short query
- Return from a packed extension row and a nested Form. Try keeping and clearing the launcher
  query, then type without clicking. Verify the command stops and its visit saves no search term.
  A delayed return after Back or reopening the palette must leave the active screen alone.
- An application row drags onto the Dock and into a Finder window as a copy, never a move, and a
  landed drop hides the palette; a click still launches; no other kind of row drags
- With two copies of one app indexed (same bundle ID, different folders), ↵ on each opens that
  copy, even while the other runs, and only the copy that runs shows the dot. ↵ on a running copy
  reopens it rather than starting a second process. A Window Layout that includes the app reuses
  whichever copy already runs instead of opening the other
- Quit, Restart and Force Quit act on the selected copy and leave its sibling running. Restart
  waits for an app that takes a moment to exit, then reopens that copy; an app that refuses to quit
  (a save sheet left standing) stays open, and Restart relaunches nothing

### Hotkeys

- The palette, clipboard, emoji, File Search, and all three Notes shortcuts fire; a per-app shortcut
  toggles that app
- Recording captures a shortcut, and the old binding does not fire while recording
- A conflicting binding is rejected and names its current owner
- A double-tap binding fires; Hyper Key remaps and its status dot is green
- Each Hyper Key choice (Caps Lock and all eight Left/Right modifiers) sends the chord.
  Quick Press is offered for Caps Lock only, with original-key and Escape actions. Hyper Key never
  requests Input Monitoring
- Plug in a second keyboard: Caps Lock is Hyper there too. Change Hyper Key to a modifier while
  disconnected, then reconnect: Caps Lock works normally again
- An unused Escape action still fires after a long hold; Caps Lock ignores very brief accidental
  presses while off, yet any press turns it off. A combo never triggers Quick Press. With Caps Lock
  input-source switching on, a short press switches sources only while Caps Lock is off
- Right Command as Hyper with Left Command held keeps the chord; Left Shift as Hyper with Include
  Shift off sends ⌃⌥⇧⌘K when Right Shift is held with K
- Run Tinycast Dev next to Tinycast: the second reads Blocked and names the first; quitting the
  first hands the Hyper Key over without a relaunch
- Revoke Accessibility while Hyper is live: the key goes back to normal. Grant it again: Hyper
  returns within a couple of seconds without a relaunch
- Lock the screen: Caps Lock types capitals in the password field; unlocking restores Hyper. Sleep
  and wake do the same
- With Raycast running, Diagnostics… lists it as a warning and Hyper keeps working. Turn on Raycast's
  Hyper Key on Caps Lock: Settings reads Taken Over in red, names the keyboards and Raycast, and
  Diagnostics… lists it under Apps Changing Keys
- With Hyperkey running, the status reads Blocked and a HUD names it; quitting Hyperkey restores
  Hyper without a relaunch. Diagnostics… lists BetterTouchTool as a warning when it runs
- Remap Caps Lock in Keyboard ▸ Modifier Keys: Diagnostics… reports it with the keyboard's name
- In a password field, Hyper with Caps Lock shows the Secure Input HUD at once. Turn on Secure Input
  Compatibility: a Hyper shortcut now fires there, and Diagnostics… names the Secure Input holder
- With Secure Input held, record Hyper+J with and without Secure Input Compatibility: both save ✦J,
  never F18 or ⌃J, and a quick Hyper+J leaves Caps Lock off
- Quit Tinycast: Caps Lock types capitals again on every keyboard, the built-in one included
- With Karabiner-Elements running and Caps Lock left alone there, Hyper with Caps Lock still works;
  quit Tinycast and Karabiner's own remaps keep working. Remap Caps Lock in Karabiner instead:
  Diagnostics… reports a Karabiner conflict
- Every binding survives quit and relaunch
- `Enable Commands` off leaves every pane-owned command listed, searchable and firing: Notes,
  Clipboard, Emoji, File Search, Snippets, Quicklinks, Calendar, AI and the two layout commands

### Uninstall

- The launcher's Uninstall action opens the scan screen; the bundle is first, leftovers sorted by path
- Rows appear with no loading copy at any point; folder sizes fill in behind them and totals climb
- Locked rows cannot be checked. Filtering by name still works.
- Revoke Full Disk Access before confirmation and verify that
  protected leftovers stay in place. Use disposable fixtures only.
- Confirming moves items to the Trash and they are **recoverable from it**
- A running app exits before any files move, including a menu-bar app or one launched during confirmation
- An app that refuses to quit leaves every item in place after the grace period
- Search for Accessibility, Device Control and Data Access, and System & App Protection Override.
  All three reach the same row. Its title matches System Settings on 26, 27.0–27.2 and 27.3+.
  Check long titles in compact onboarding. On 27.3, a selected-app grant must never show a green
  all-app grant. Returning from System Settings updates the row without requesting access.
- Without Full Disk Access, check **Open Privacy Settings…** in Permissions and File Search.
  On 27.3 and later, verify the directions are visible without hovering and both buttons open
  Privacy & Security. Select Full Disk Access manually. Earlier systems open it directly.
- With Full Disk Access granted, protected leftovers become selectable; administrator-only items stay locked
- Escaping mid-scan cancels promptly with no spinner left behind
- Hiding and immediately restoring the screen never strands an in-flight file icon as a placeholder

### Quicklinks

- A quicklink opens its destination; `{argument}` prompts in order and Backspace steps back
- `{selection}` with nothing selected opens nothing and shows "Couldn’t get the selected text". With
  a required `{argument}` too, the argument is asked for first
- In an allowed editor that omits AX selection, a `{selection}` quicklink still
  opens with the selected text, the clipboard holds what it held before, and Clipboard History gains
  no entry for the selection. Repeat it ten times to be sure
- With **Pass selected text as argument** on, select text and press a quicklink's shortcut: its first
  free-text argument is filled and the link opens. Blank selection or an `options=` first argument still
  prompts; Return on the row in the launcher never fills from the selection
- Opening Search Quicklinks normally focuses search; a readable selection opens directly.
  Custom-command argument prompts still focus their first missing field
- In the launcher and Search Quicklinks, open Actions with ⌘K and close with ⌘K or Escape. Immediately
  type a query, use the arrows and press Return; the palette must accept keyboard input again
- Pin, duplicate, delete and Open with Default all behave; import and export round-trip
- Display order is pinned first by pin time, then by name

### Apple Shortcuts

- Off out of the box: the pane lists nothing and no shortcut reaches the launcher
- Switching on lists every shortcut with the Shortcuts app's icon; ↵ on a row runs it
- A shortcut added in Shortcuts appears on the next launcher open
- A row's hotkey runs it with the palette closed; switching the feature off silences it
- Unchecking a row hides it from search, and its hotkey still fires
- Deleting a shortcut in Shortcuts frees its alias and hotkey on the next launcher open
- A shortcut that fails shows Tinycast's dialog with the tool's error

### File Search

- With File Search **off**: Search Files is absent, its shortcut no-ops, and no index folder exists
- Without Full Disk Access the pane shows **Required** and explains how to add Tinycast if it is
  missing. Both ↵ in the palette and the button open Privacy & Security. Choose Full Disk Access on
  27.3 and later. Indexing starts as soon as Tinycast detects access. If macOS requires a relaunch,
  quit and reopen Tinycast and check that indexing starts.
- The first build shows a rising item count in Settings and the palette, then a final count and date;
  Activity Monitor shows the helper's memory, and Tinycast's own footprint is back at its baseline after
- Enabling in Settings exposes Search Files immediately; it persists across relaunch and backup import
- Disabling during a query cancels it, returns the open screen to the launcher and deletes the index
- File Search and Quicklinks remain independently visible in all four enabled/disabled combinations
- An empty query lists recent files under home; a filename query returns only entries beneath the scopes
- Files under home rank above system, hidden and bundle files with the same name
- Creating, renaming and deleting a file in `~/Desktop` shows in results within a second
- **Rebuild Index** rebuilds while the old index keeps answering
- Return opens, Command-Return reveals in Finder, and Copy Path keeps the palette open with a HUD
- ⌘Y and ⌘K → Quick Look open an image, PDF, text file and movie, and the movie plays; a `.yml`, `.zip` or
  folder has no row and ⌘Y does nothing
- Escape, Space and ⌘Y close Quick Look onto the same row, and typing reaches the search field
- With Quick Look open, clicking another app closes it and the palette; it also opens over a full-screen app
- A file and a folder drag into Finder as copies and into a browser's upload field; a cancelled drag
  flies back and leaves the palette up, a landed one hides it
- Replacing a query quickly never lets an older result list overwrite the current query
- A broad `.` search can be scrolled end to end; leaving it releases its fitted icons, and repeating the
  cycle does not raise the post-close memory floor
- Replacing the whole disk with one folder narrows results to it after the rebuild; restoring the default
  brings them back
- A cleared scope list returns nothing and never hangs
- A missing scope shows the warning triangle without failing the rest of the index
- Reselect the same scope after a failed scan. Confirm the helper retries it. Cancelling the
  picker changes nothing. Change roots during a query and verify that old hits and Recent clear.
- Use two scratch folders. Block one and rebuild. Files from the readable folder still appear.
  On a test account, revoke and restore Full Disk Access. The blocked files stay out of results.
- The pattern field takes a click; **Add** and Return add `*.log`, which takes effect after the rebuild
- **Add Folder…** adds a `~/…` pattern, and that folder's files leave the results after the rebuild
- Built-in ignore rows carry no remove button; user rows do, and a duplicate or blank is refused
- Recording a shortcut opens the palette straight into File Search, hidden from the launcher or not
- Search Files is absent from Settings ▸ Commands, and `Enable Commands` off leaves its shortcut live
- Export, clear both lists and the shortcut, re-import: all three return, defaults undo not duplicated
- **Include file results in the launcher** off (the default): a typed filename lists no Files section
- **Include file results in the launcher** on: three or more characters list up to five files between Results and the
  fallbacks; two do not. ↵ opens, ⌘↵ reveals, the copy, paste and ⌃X chords act
  on the row, and a row drags out as a copy
- Choosing the Search Files fallback right after opens on the same results without a pause
- With Pop to Root Search delayed, close and reopen before the timeout: the launcher keeps its query
  and file results. Let the timeout expire, or use Immediately: reopening starts with an empty query

### Notes

- With Notes **off**: all three commands are absent, their shortcuts no-op, and the Notes directory is
  not created
- Enabling in Settings projects Show Notes, Create Note, and Search Notes immediately; the pane's
  visibility checkboxes and recorders are the only ones; Settings > Commands lists none of the three
- Show Notes opens the last active note and focuses an already visible window without hiding it
- Create Note makes one unique Untitled file, including as the first action in an empty channel
- Command-P and the Browse button focus search, arrows move selection, Return opens, and Command-N
  creates
- Empty switcher search reads the complete recent list; title and body searches rank correctly and a
  superseded query never publishes
- An Untitled note titles itself from its first line as it is typed, in the title bar and, after the
  autosave, in the browse list; naming it replaces that, and clearing the name brings it back
- Inline rename updates the Markdown filename without changing source, and starts from that filename
  even where the row shows a derived title; collisions receive a suffix
- Delete confirms through Tinycast, moves the file to Trash, and selecting another note never loses an
  unsaved edit
- An existing `Floating Note.md` appears as an ordinary note without conversion
- A note using every construct renders in Dark and Light: sized headings, emphasis, strikethrough,
  inline code, coloured links, bullets, numbers, checkboxes with space between tasks, lists nested at
  two and four spaces, quote bars, a code band with its language label, and a rule
- The caret's line shows raw Markdown in the tertiary colour and re-renders when the caret leaves; a
  multi-line selection reveals every selected line, and Select All shows the whole source
- Dragging a selection across rendered lines does not jump under the pointer; the lines reveal on
  mouse-up
- Clicking another app renders the whole note; clicking back reveals the caret line again
- Inside a code block both fences show and Markdown inside it stays literal
- A table shows as its literal source in the code font, with no styling inside it; adding the `| --- |`
  row under existing rows turns them all into the table at once
- Bullets, numbers and checkboxes are a neutral gray, bullet, numbered and task items are evenly spaced,
  and revealing a bullet or numbered line leaves its text where it was
- A checkbox click toggles without moving the caret, autosaves, and Command-Z restores it; the file on
  disk shows `[x]`
- A link click opens the browser, a click at the label's edge places the caret, a `file:` link does
  nothing, and a link on the caret's line is editable text
- Return continues and leaves lists and quotes, Tab and Shift-Tab nest, ordered lists renumber, `[] `
  becomes a task, and every formatting shortcut works and undoes in one step
- Pasting a URL over selected text makes a link; pasting anything else is plain text
- Copy from a rendered line pastes raw Markdown into another app; a snippet keyword expands inside a
  rendered note and is styled at once
- The derived title of an Untitled note shows no Markdown markers
- A narrow window wraps list items under their text, not under the marker
- A bullet, task or numbered item whose first word is wider than the window keeps a whole marker on
  its first line of text, and its checkbox toggles where it is drawn
- Typing new lines, wrapping text, and pasting grow the note vertically without changing its width,
  and deleting shrinks it back to the 180pt floor; the top edge stays put until growth reaches the
  screen's bottom, then the window moves up. It stops at 860pt or the screen's usable height and
  scrolls. A dragged height holds through typing, note switches and a relaunch, and Fit Window to
  Note in the title bar fits the window again; a width-only drag never stops fitting. Switching
  to a shorter note shrinks it. Repeat with rendering on and off, Find and the formatting bar open,
  and on a secondary display
- Typing, Return and Delete in a bulleted list, in its last item and in the middle, grow or shrink the
  window by whole rows and never shrink it for a frame, scroll the first line away or flash the
  scrollbar
- Click just before the first letter of a bullet item, again and again, and type: the text always
  joins the item, never lands before its `- `. →, ⌘← and ↑ onto the item stop at its first letter,
  and ← from there moves to the end of the line above. On another line, click right at the edge of
  bold or code text: the caret sits beside it, never between its hidden `**` or backticks
- With Render Markdown **off**, the note is fully literal (markers visible, links inert, task syntax
  plain) and Return, Tab, Delete, and formatting-looking shortcuts keep native plain-text behavior;
  flipping it back re-renders without dirtying the note or touching undo
- Edit one note, switch to a shorter note, then Undo and Redo: the new note remains intact and the app
  does not terminate
- With rendering on and off, ⌘Z undoes and ⇧⌘Z redoes typing, deletion and paste while another app's
  menu bar is visible; both update the footer and autosave the restored source. Editing after undo
  discards redo; reopening a note after switching away starts with no history
- Marked-text input, emoji, combining marks, Copy, Cut, Paste, Select All, Undo, and Redo preserve
  exact source; ⌘F finds occurrences in the active note with rendering on and off, and Escape closes
  the find bar before hiding Notes
- An empty note shows `Start writing…`; ⌘F moves it below the find bar without overlap, and closing Find
  restores its position. The footer's word and character counts are right after typing, pasting and
  undoing, and after switching notes
- With Render Markdown and Show Formatting Bar on, the band under a note holds the word and character
  counts on the left and the round formatting button on the right; with either setting off, the old
  centred counts footer is back and nothing else moved
- The bar starts collapsed, ⌥⌘T and the round button both expand and collapse it, the buttons slide out
  from behind that button, and the state survives switching notes, hiding the window and a relaunch
- Every bar button applies its formatting, undoes in one step with ⌘Z, and autosaves; clicking keeps the
  caret where it was and the caret's line stays revealed
- Buttons light for the selection: inside bold, on a list, quote, heading or code line; clicking a lit
  button removes that formatting and the button goes dark
- Hovering a button shows its name and shortcut above it, fully visible and not clipped by the capsule;
  the heading button's tooltip does not show while its menu is open
- The heading menu opens above the capsule, aligned to its left edge, shows the current level checked,
  and applies a level on click; it closes on Escape, on a click anywhere in the note window (including
  the heading button itself, which must not reopen it), on typing, on ⌘P, and when another app is clicked
- At the smallest window size all eleven controls show and the counts are hidden, the note's text keeps
  its inset in both states, the heading menu still opens in full above the capsule, and widening the
  window brings the counts back
- ⌥⌘C and ⇧⌘B toggle a code block and a quote; with Render Markdown off they do nothing special
- Settings > Notes > Show Formatting Bar is disabled while Render Markdown is off, Settings search for
  "formatting" lands on it, and a backup round trip restores it
- With Show in Menu Bar on, the Notes icon appears at once; a click shows Notes and a second click
  hides it, and right-, Control- and Option-click open Create Note and Search Notes. Turning the
  setting or Notes off removes the icon, and a ⌘-dragged position survives a relaunch
- With VoiceOver, the bar reads as "Formatting" with each button named, lit ones as selected, the round
  button announcing Expanded or Collapsed, and the heading button its level; menu rows read their titles
  and the current one as selected
- Traffic lights sit top-left, the title is centred **on the window**, and the capsule is top-right, all
  on one line; the yellow light is disabled and green zooms
- Each capsule button shows a hover capsule and a native tooltip, and fires its action
- Dragging the title bar moves the window and dragging an edge resizes it; both survive relaunch
- Clicking another app leaves the panel visible; Escape, Command-W, and the red light hide it
- Command-Q does nothing anywhere; with Settings in front, Command-W closes Settings
- Hiding restores the previous external app or Tinycast window
- Open Notes Folder opens Finder with the active Markdown file selected, or the folder with no note
- Hide a saved checklist, reset its boxes in another editor, and reopen: the boxes match the file
- Reopen an unchanged note: Undo still works; an external content change starts fresh history
- Remove the active file while hidden: reopening selects a remaining note or shows the empty state
- Deleting every note closes the browse list and leaves one clean empty state with no counts;
  Command-N from there creates and selects one note
- The browse list fades only at its bottom edge and rests opaque once it reaches the end
- Quitting inside the debounce window saves the last edit
- Over a light desktop, the corner matches the palette's, the shadow follows it, and no dark edge shows
  around the glass controls

### Snippets

- With snippets **off**: no launcher entries, no keyword expansion, and no permission prompt at launch
- Enabling shows the consent dialog **before** the Accessibility prompt
- Declining leaves the feature off and prompts for nothing
- After enabling, a keyword expands in a text field; an argument-bearing snippet prompts then delivers
- A `{selection}` snippet inserted from Search Snippets or its shortcut wraps text selected in an app
  Accessibility can't read, and the clipboard is restored afterwards
- Editing a snippet file externally reloads it
- In the snippet editor's text area (the same field as the quicklink and custom command editors), type
  a word, then insert a placeholder from its menu: ⌘Z removes only the placeholder, and the snippet
  keeps the typed word. Insert one again after clicking the menu away from the field: ⌘Z still
  removes just it. `FormInputTests` can't check this, because the test host doesn't reproduce
  AppKit's per-event undo grouping

### Calculator and currency

- `2+2` shows a card; ↵ copies and records to history; unit and date conversions work
- In Calculator History, ⌃X deletes a row and ⌃⇧X clears the history behind a confirmation
- Launch and idle time make no rate requests. `$10 + $5` and `1 BTC to SATS` work offline
- In the launcher and Calculator History, a cold `10 USD to EUR` loads only fiat. Return does nothing
  while rates load. A fresh result copies immediately. Manual refresh checks again
- Relaunch with fresh saved rates. The first conversion answers without flashing the download message
- Offline, expired rates show their date after the request fails. With no cache, the card reports
  that rates are unavailable. A new conversion can retry after one minute offline or 30 minutes for
  other failures. Relaunching during either delay makes no automatic request
- A bare amount (`1 usd`) answers in the Mac's region currency, and follows a change to
  System Settings ▸ General ▸ Language & Region without a relaunch, and nothing prompts for location
- A crypto query (`1 btc`, `0.5 sol to eur`) answers, and `1 usd to btc` stays in plain notation
- `1000 usd in eur/12` converts and then divides; copying preserves the euro amount and code.
  `100km/h in m/s / 2` retains the compound target, and `1000 usd in eur / 0` stays silent

### Calendar and meetings

- With Calendar **off**: no launcher entries, no card, no permission prompt at launch
- Enabling shows the consent dialog **before** the macOS prompt; declining prompts for nothing
- After Calendar permission is reset, Settings ▸ Calendar offers `Allow Calendar Access…` and asks
  again; after denial it offers System Settings instead
- With a meeting four minutes out, an empty palette shows the card on top, provider glyph and all
- The countdown steps on the minute boundary rather than on a keystroke
- ↵ joins: a Zoom link opens the Zoom app, and the browser where no app claims the scheme
- Typing a character swaps the card for the calculator's; ↑/↓ never lands on a phantom row
- Unchecking a calendar drops its events from the launcher and My Schedule, and survives a relaunch
- `Show in launcher` off drops the meeting entries from the launcher, yet typing `My Schedule`
  still finds the command, and it still lists the meetings
- Adding or deleting an event in Calendar.app updates an open palette without a reopen
- A meeting with no link is listed and searchable, and answers Open in Calendar rather than Join
- Two upcoming meetings with titles in reverse alphabetical order appear earliest first in the
  launcher's Meetings section and the `Meetings` category listing, even after opening the later one
- Import a backup taken with Calendar on: it comes back **off**, and no calendar toggle travels
- Calendar in Menu Bar on Disabled: the calendar item is gone and Tinycast's own item is unaffected;
  turning `Show in menu bar` off leaves an enabled calendar item in place, and both off leaves neither
- On Meeting Title with Show Upcoming Events at 5 minutes, the title and countdown appear at T-5 and
  step on the minute boundary, not on a keystroke
- `Only show events with meetings` hides a linkless event and shows it again when unchecked
- `Hide when there are no upcoming events` removes the item whenever it would show only the glyph or
  `No upcoming events`: on Today after the last event, on 5 minutes between meetings too. It returns
  with the next event and never moves the `Calendar in Menu Bar` picker off its choice
- Hide Current Event on Automatically clears the entry at the start and hands the space to the next
  event inside its lead time; on 5 minutes it lingers counting up, then clears
- Clicking the calendar item opens `Join <title>`, `Open in Calendar...`, `My Schedule` and
  `Calendar Settings...` and nothing else; the second opens that event in Calendar.app, while a bare
  click never joins
- Camera Preview on: ↵ on the join card opens the panel **already showing live video**: no black
  frame, no blank mid-preview; ↵ joins, Esc drops the join; the camera light goes out with the
  panel, and the first run prompts once, before any panel appears
- With Open Camera or the join card up, changing a video effect in Control Center leaves the preview
  live; the next click outside both the panel and system UI then closes it, and Esc does once the
  panel is clicked
- A meeting that ends leaves the launcher results and `My Schedule` on the same minute boundary it
  leaves the menu bar, with the palette open or closed over the end
- Auto Join on: the meeting opens itself at its start, **once**: dismiss it and it does not return.
  With confirm on and camera preview off, the dialog asks first
- Arming Auto Join during a meeting already under way joins nothing
- `Only join known meeting services` on: an event whose only link is a booking page or document
  neither asks nor opens at its start, while a Zoom or Meet event beside it still joins; the join
  card still offers both
- Sleeping over a meeting's start and waking past it reloads the events; one still inside the window
  joins, one long past does not
- Create Event opens the launcher form with only Title, Start and Duration, defaulting to Now and
  30 min. Blank and whitespace-only titles disable the action, including ⌘↵. Tab/Shift-Tab cycle the
  fields; Return/Space/Down open a focused choice, and Escape closes that menu before the form.
- Back or Escape restores the search and selection that opened Create Event; a hotkey-opened form
  closes instead. Disabling Calendar closes the editor, and revoked permission cannot write an event.
- Create Event writes to the default calendar and shows up on the card, the schedule and the launcher
  without a relaunch; start offsets are measured at save, not when the editor opens.
- Arrow keys move the caret in the event title field, and still step the Set Volume slider.
- Every command row of Settings ▸ Calendar has Add Alias, Record Hotkey and a checkbox, and none of
  the five appears in Settings ▸ Commands
- Export with auto join and camera preview on, import onto a clean profile: both come back **off**,
  while the menu-bar settings carry over

### File favorites

- In Search Files, use ⌘K → Add to Favorites on a folder and ⇧⌘F on a file. Open root search with an
  empty query: both appear with app favorites in insertion order, including after relaunch.
- Move files and apps across each other with ⌥⌘↑/↓ and the matching menu actions; selection follows
  the moved row. Remove a favorite through either path; selection stays within Favorites.
- Hold ⌘ and check that each displayed ⌘1–⌘0 opens that favorite, including with the meeting card
  above Favorites and from the compact palette. The chords slide in from the trailing edge and
  vanish at once on release; ⌘, never shows them before Settings opens, even with ⌘ held past the delay.
- Search for a saved filename, including a short query and accented text: the favorite appears once.
  Turn off launcher file results and verify saved files remain available. Disable File Search and verify they disappear.
  Re-enable it: their order returns.
- Export and import settings: the mixed order survives. Move or remove a saved file: opening reports
  the failure and Remove from Favorites still works.

### System actions and window management

- A confirmation-gated action (Restart, Quit All) confirms, showing the subject's own glyph
- Restart and Shut Down follow "Reopen windows when logging back in": after logging back in,
  apps and windows reopen with it on and stay closed with it off. Check both actions and settings
  from the launcher and a global hotkey
- Empty Trash confirms while Finder's "Show warning before emptying the Trash" is on, and runs
  without a dialog once it is off
- Switch between volume and microphone commands before the HUD fades. The same panel switches
  between a speaker with a level bar and a microphone with a label. Check all three interface sizes
- Toggle Microphone Mute works from the launcher and a global hotkey with the palette closed.
  The HUD shows a red slashed mic for `Microphone Muted` and a plain mic for `Microphone Unmuted`.
  Input audio follows that state. Input gain and output audio stay unchanged.
  Switch the default input and repeat. An unavailable or externally controlled mute reports failure.
  Rapid repeats while a change is pending are ignored
- Holding a bound hotkey does **not** stack dialogs
- Lock Screen locks from a global hotkey with the palette closed, including a Hyper-key binding
- Window commands move the window you were last in; cycle-on-repeat steps ½ → ⅓ → ⅔
- "Top Half" lands flush with the top of the visible frame, on a secondary display too
- A command with the Notes window focused places Notes, not the app behind it
- Cycling, Restore, custom sizes and display moves all work on Notes and on Settings
- Fullscreen on Settings toggles it; on the Notes window it does nothing
- With the note switcher open a command places Notes; the switcher and HUDs are never placed
- Rooms: create one from Switch Room; ⇥ glides the preview through its layouts; ↵ lands its windows
  with the gap, hides other apps and parks their extra windows; quitting, `kill -9` then relaunching, and
  turning Window Management off each bring every window back.
  Repeat on two displays and with Reduce Motion on
- Rooms by shortcut: entering one shows the room HUD (never with the preview); Switch to Previous
  Room toggles between the last two, including two presses during the first transition. With a
  different room previewed, the shortcut fades that preview and shows the destination HUD. Tidy
  Current Room puts moved windows back

### Deeplinks

Debug answers `tinycast-dev://`; use that scheme for every link below.

- ⇧⌘C on a command, window command, system action and quicklink row says Deeplink copied; ⌘K lists
  Copy Deeplink there, and not on an application or a System Settings pane. A row's link starts
  `tinycast-dev://`
- Type into a quicklink's and a custom command's argument fields, then ⇧⌘C: the link carries the
  values, and opening it fills the same fields
- Copy an extension command link with text, a choice and a secure field filled. Open it in a
  fresh Dev process. Only text and choice travel in the URL, and the launcher asks for the secure
  field again. Try an invalid choice and check that no consent dialog appears.
- Remove a developer link while the consent dialog is open. Always Allow must leave the worker
  stopped and the allowance list unchanged.
- Right-click a shortcut field in Settings (a command, a quicklink): Copy
  Deeplink copies its link. The onboarding shortcut keys and General's App Launcher field offer no menu
- The note switcher's link button, and Copy Deeplink in the AI Chat sidebar and window menu, copy a
  link that reopens that note or chat; a renamed note's old link reports the missing file
- `open -g` each copied link with the palette closed: it runs what the row's shortcut runs
- Quit Tinycast, then `open -g` a command link: the app starts and runs it
- Open a window command's link with a plain `open` (no `-g`): after the question, it moves the
  window of the app you were in, not Tinycast
- Open a command's link twice: it toggles, as its shortcut does. Turn the feature off: the link shows
  a HUD naming it and runs nothing
- Hide a command from launcher search: its link still runs. Open a mistyped link, or a quicklink
  link with a made-up UUID: a HUD says it can't open it, and nothing asks
- The first link to a window command, system action or quicklink asks. Return chooses Cancel. Run
  Once runs it and asks again next time; Always Allow runs it and never asks again. Settings →
  General → Deeplinks lists it; remove it there and the next link asks again. A clipboard-history
  link with no input never asks. Export a backup: the allowed list is not in it
- `search?fallbackText=echo%20hi` asks first and shows `echo hi`; Cancel leaves the launcher closed.
  Always Allow it: the same link no longer asks, `search?fallbackText=echo%20bye` still does
- Open two asking links back to back: only the first asks; the second runs nothing
- `command/search-files?fallbackText=~/Downloads/`, `command/clipboard-history?fallbackText=a`,
  `command/switch-windows?fallbackText=a` and `search?fallbackText=2%2B2` (after allowing) open their
  screen already searching. `command/ai-chat?fallbackText=hi` types into Quick AI and
  `command/ai-chat-window?fallbackText=hi` into the window, and neither sends
- A quicklink `https://example.com/?q={argument}`: `?arguments=%7B%22Argument%22%3A%22x%22%7D` and
  `?fallbackText=x` both open `?q=x`; with no input it asks for the argument. A custom command with
  one argument and `?arguments=%5B%22x%22%5D` runs with `$1` = `x`
- `command/create-quicklink?context=%7B%22name%22%3A%22Docs%22%2C%22link%22%3A%22https%3A%2F%2Fexample.com%22%7D`
  opens the editor filled in; Cancel saves nothing. `command/create-snippet?fallbackText=hello` and
  `command/create-note?fallbackText=hello` start with `hello`
- `command/create-quicklink?context=` with a list of two, one already in the library: it asks to add
  two, showing each name and link, adds one, and the HUD says so. The same for `create-snippet`,
  whose question shows names
- Select text in TextEdit, then run Create Snippet from its hotkey and from the launcher: the editor
  starts with that text, and the clipboard is untouched
- `system-action/set-volume?fallbackText=30` sets 30% with no picker; `?fallbackText=300` reports the
  link before asking and changes nothing. `note/..` reports it too
- `window-size?arguments=%7B%22width%22%3A%22800%22%2C%22height%22%3A%2260%25%22%7D` sizes the front
  window to 800 pt by 60%; `"width":"0"` reports the link
- `?arguments=nope` on any link: a HUD says it can't open it, and nothing runs
- `settings/permissions` opens Settings on Permissions; `settings/nope` shows the HUD
- A quicklink whose link is `tinycast-dev://window-command/left-half` moves the window without
  asking. One whose link is another quicklink's says it can't, and nothing loops

### Settings and backup

- General → Automatically check for updates defaults on; turn it off and relaunch: it stays off,
  no background check or update offer occurs, and Check for Updates still works. Re-enable it:
  checks resume. Settings search for "updates" reveals the toggle; settings.json edits and a backup
  round trip preserve the choice.
- Settings → About shows the update row: "Last checked" with a relative time after a check, "Checking
  for updates…" while Check Now runs, and the local-build line in a Dev build
- Every pane renders and the sidebar switches without flicker
- Activity Monitor shows a Tinycast Dev (Settings) row while Settings is open, and it is gone a moment
  after the window closes; the main app's own footprint stays flat after visiting every pane
- Settings comes to the front from the menu bar, ⌘, in the palette, the launcher's Settings command,
  About, `tinycast-dev://settings/<pane>` sent from another app, and the Dock icon's reopen
- ⌘Q in Settings closes only Settings; quitting or killing the main app closes Settings too
- Close Settings and immediately open it on another pane. The new process lands on the requested
  pane. Repeat after saving a shortcut and verify the shortcut is still bound.
- Rebuild the Debug app while it runs, then open Settings: a relaunch dialog appears instead, and
  Relaunch brings back a Tinycast whose Settings opens
- Quit Tinycast from the app menu with dictation running and a note edited a moment before: it exits
  within a few seconds with the note saved, and a second ⌘Q during that wait changes nothing.
  Relaunch from the update pill or the rebuild dialog brings back one responsive Tinycast after the
  old one has gone, and the relaunch opens the palette; opening it again from Finder shows it too
- While a shortcut records in Settings, the main app's shortcuts stay silent (⌃Space opens nothing and
  the recorder reports the conflict); `kill -9` the Settings process mid-recording and they work again
- A palette editor opened from Settings (custom command, quicklink, snippet, room) saves, and the
  pane lists the change; a delete in the pane leaves the launcher at once
- Saving a new quicklink, snippet or custom command shows a "… created" HUD, and saving an edit shows
  "… saved", whether the editor closes or returns to its browser; a failed save shows none
- Favorite a launcher item while a Settings deletion confirmation is open for a different favorite.
  Confirm the deletion and verify the new favorite survives.
- Mirrored status updates live: File Search indexing, iCloud Sync, a dictation model download,
  MCP server state, Hyper Key status and diagnostics
- A feature switch takes effect in the launcher immediately; every setting survives relaunch
- Export produces a `.tinycast`; import applies it and reports a per-category summary, and the
  launcher shows the imported ranking, frequent emoji, calculator history, pins, notes and clips at once
- Untick a category on export, and the import picker greys that row out rather than offering it
- Untick a category on **import** and confirm it did not arrive, while the ticked ones did
- An image clip round-trips and still renders; the archive can then be deleted without breaking it
- A file whose `manifest.json` `format` was hand-edited is refused **with a message naming it**
- Cancelling the save panel leaves nothing in `~/Library/Caches/com.abueammar.tinycast.dev/backup-staging/`
- **`snippetsEnabled` is not in the exported file**, and importing does not enable snippets
- Nothing in the extracted tree names a Keychain item or an AI conversation
- Export only Quicklinks: the file holds `quicklinks.json` with their shortcuts, and importing it
  restores both without touching settings; every Not Included row shows its reason on hover

### Search visibility and import setup

- Assign a shortcut to Search Emoji & Symbols. Clear its checkbox and verify the command
  leaves search, the shortcut stays editable and works, and the hidden state is explained.
- Hover over the first checkbox in Emoji & Symbols and one in Applications. The small **Show in
  search** help tag should be fully visible, even in the last row. Move to a different control
  and check that the old label disappears.
- **Enable Emoji Search** starts on. Turn it off with the picker open and check that the launcher
  returns, the compact button disappears and the shortcut stops working. Turn it on again and
  verify the same shortcut, hidden state, compact slot, pins and appearance return.
- Repeat with Search Files. Turn off File Search and verify the saved shortcut stops dispatching.
  Turn it back on and verify that the shortcut returns with the original search visibility.
- Disable a quicklink and a custom command with their switches. Verify both shortcuts stop.
- Import a Raycast export in onboarding and in Backup. Check the summary, unsupported bindings,
  the current owner of any conflicting shortcut, and the absence of unchecked categories.
- Import the same snippets twice with Snippets off. Cancel Set Up and verify the files exist once
  and expansion stays off. Accept the confirmation and check keyword expansion with access granted.
- Restore a Notes-only archive from the launcher. Verify setup is offered if Notes is off and
  returning to Backup after visiting another pane retains the report until Done.
- With shortcut monitoring unavailable, restore a double-Command launcher shortcut and a hidden
  double-Shift Emoji shortcut. Check for one **Modifier-only shortcuts** access request. After
  granting access, the request disappears and the Emoji row says the shortcut still works.

### iCloud Sync

Needs a Dev build signed with `Config/Local.xcconfig` ([signing.md](signing.md)). A second macOS user
signed in to the same Apple ID is a second Mac on one machine.

- A self-signed contributor build shows "iCloud Sync needs a signed release build" and nothing crashes
- Turning sync on asks first, then shows "Setting up…" and settles on "Up to date"; the counts match
- Join with Snippets disabled and no Notes folder. Verify waiting categories appear and setup
  is offered. Turn on Notes without opening its editor and verify notes arrive. Cancel Snippets
  setup and verify the first Mac's switches stay unchanged. After accepting, check both counts.
- Disconnect a previously synced notes folder and retry. Verify no remote note is deleted.
- On the second Mac: notes, snippets, quicklinks, a hotkey, an alias, a favorite and an appearance
  change arrive; no note is rewritten or renamed when both Macs already held it
- Edit the same note on both while offline: the later edit wins; an open note with unsaved typing
  keeps it and uploads it
- Delete a note on one Mac: it moves to the Trash on the other
- A clashing hotkey keeps each Mac's own choice and is not bounced back
- Unchecking a category stops it in both directions; checking it again merges rather than deletes
- Remove the other Mac: it turns sync off there and says why
- Delete iCloud Data turns sync off on every Mac and leaves their data
- Signing out of iCloud shows the reason; signing back in resumes on its own

### Clean install

The realistic storage failure is a store that crashes on an absent file rather than starting empty.
Wipe the Dev channel and check that path directly:

```sh
rm -rf ~/Library/Caches/com.abueammar.tinycast.dev
rm -rf "$HOME/Library/Application Support/com.abueammar.tinycast.dev"
rm -rf ~/.config/tinycast-dev
defaults delete com.abueammar.tinycast.dev 2>/dev/null || true
tccutil reset Accessibility com.abueammar.tinycast.dev 2>/dev/null || true
```

- Launches with every store directory absent: no crash, no hang; onboarding runs
- With no saved app language, onboarding uses the primary system language if supported, otherwise
  English; a saved language stays unchanged on relaunch
- The onboarding intro dims only the display where the wizard opens. The window is revealed from
  the logo, at the launcher's default position on that display. The soft circular edge is the only
  part of the window that fades. The logo stays visible throughout. The menu bar and the desktop
  brighten together, and the native shadow becomes visible as the dimming clears. With Reduce
  Motion or Tinycast animations disabled, the wizard appears directly with its shadow
- Welcome leads straight to the pasting step. Without Accessibility, Skip continues to import, and
  Grant Access or Return opens System Settings. Once access is granted, Skip goes away and the button
  becomes Next. Each short page is centered between the top of the window and the footer. Next and
  Back slide the pages in opposite directions.
  Escape leaves the wizard open on every step. Closing the wizard opens the launcher, as Get
  Started does, and onboarding does not return on relaunch. Quit Tinycast partway, during the intro
  or on any step: the next launch shows onboarding again from the intro. Settings › General ›
  Welcome guide › Show Again replays it from the intro, in front of the Settings window.
- Try both the Raycast file picker and a Finder drop. A recognized export shows its passphrase field.
  The passphrase field keeps the system focus ring, hidden and visible. Toggling the eye while
  editing keeps the selection.
  Before an export is chosen, Skip is violet and Return skips the step.
  Return activates Import once a passphrase and at least one category are set.
  Open and close the category row: check the chevron rotation and the scroll in both directions.
  Click anywhere on a category tile to toggle it. Selected tiles and Select All use Tinycast violet.
  Click the selected file row to replace the export. Its × clears the passphrase and selection.
  The export stays on disk.
  Choosing an invalid file hides the passphrase and categories.
- On the last step, check Launch at login reflects the current setting after importing or skipping.
  Without clicking anything, hold modifiers: the keys follow them. Type a shortcut: it is saved at
  once and survives Back and Next. Type one Tinycast already uses: the card names its owner. A lone
  modifier tap records nothing; a double tap does. Without Accessibility, a double tap shows the
  Grant Access notice and pressing it again does not finish onboarding; granting clears the notice.
  Press the saved shortcut and verify the keys respond before the palette opens, ready for typing.
  Onboarding has no Dock entry.
  With no binding, check that ⌘ Space is offered when available. With Spotlight on ⌘ Space, Replace
  Spotlight binds ⌘ Space and unticks Spotlight in System Settings › Keyboard › Keyboard Shortcuts;
  it stays off after logging out and back in. Undo ticks it again and clears the binding. With
  another app using ⌘ Space, Replace Spotlight leaves Spotlight on and shows the warning below the
  keys; record a different shortcut. Return activates the violet Get Started button even without a
  binding.
  Settings still adds a Dock entry while open and removes it when the last ordinary window closes
- Palette opens and lists apps; clipboard, quicklinks, snippets and calculator history are all empty
  and all accept a first entry
- Notes creates no directory until Show, Create, or Search is first used, then accepts its first edit
- **Every setting shows its intended default.** Walk the panes: this is what catches a broken
  absence-versus-`false` read
- Quit and relaunch: everything created above persisted
- Nothing was written outside `com.abueammar.tinycast.dev/`. Channel isolation is not negotiable: a
  Dev build writing into the stable app's directory is a defect even though the data is disposable
