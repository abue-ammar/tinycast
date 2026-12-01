# Swift Testing migration: status

Temporary; deleted with [README.md](README.md) in the last commit. Read the brief first.

**Done.** Every batch is done; the last commit deletes this folder.

Statuses: `todo`, `next`, `done <commit>`. Exactly one batch is `next`. Numbers are line counts of
the old harness.

## Phases

| Batch | Title                                  | Mode  | Rows | Status |
| ----- | -------------------------------------- | ----- | ---- | ------ |
| P0    | Docs describe the end state            | build | –    | done   |
| P1    | Pilot: target, host, runner, 4 suites  | plan  | 4    | done   |
| T     | Triage: find what does not belong      | build | –    | done   |
| R1    | Remove the benchmarks                  | build | 8    | done   |
| R2    | Remove approved candidates             | build | –    | done   |
| R3    | Remove the extension harnesses         | build | 13   | done   |
| P2    | Peer fixtures for self-run harnesses   | plan  | 3    | done   |
| B1    | Launcher, search, files                | build | 13   | done a2dcde17 |
| B2    | Calculator, calendar, dictionary       | build | 3    | done c1a0118e |
| B3    | Clipboard, emoji                       | build | 6    | done 6a15630e |
| B4    | Palette and design system              | build | 9    | done 20ad496a |
| B5    | Palette input                          | build | 9    | done ad72883a |
| B6    | Dictation, hotkeys, platform           | build | 9    | done 3addf9bd |
| B7    | Window management                      | build | 8    | done 3f51f98d |
| B8    | Commands, links, quick actions         | build | 6    | done 18817983 |
| B9    | Notes                                  | build | 2    | done 2eb500f7 |
| B10   | Settings, backup, sync, updates        | build | 8    | done c61798d2 |
| B11   | AI providers                           | build | 4    | done 253c6850 |
| B12   | AI chat and MCP                        | build | 3    | done 8f4fa35d |
| B13   | Raycast import                         | build | 1    | done 342e9fec |
| H     | Helper-only sources                    | plan  | 2    | done 64e55f1e |
| S1    | Stand-ins: small                       | plan  | 5    | done afb7fd6a |
| S2    | Stand-ins: hotkeys                     | plan  | 2    | done 06956558 |
| S3    | Stand-ins: snippets, dictation field   | plan  | 2    | done bf5b0321 |
| S4    | Stand-ins: clipboard, custom commands  | plan  | 2    | done 2cf7c752 |
| S5    | Stand-ins: uninstall, quicklinks       | plan  | 2    | done 9f429d20 |
| S6    | Stand-ins: app installation            | plan  | 1    | done 18b698c2 |
| F     | Final: clean-up and sign-off           | build | –    | done   |

Modes are explained in the brief: _plan_ means the session proposes and you approve before it
builds.

## P1 · Pilot

Infrastructure, in this order. Each item is a decision in the brief; this list is the work.

- [x] `project.yml`: `TinycastTests` (`bundle.unit-test`, sources `Tests/TinycastTests`, depends on
      `Tinycast`, hosted by the Debug app); `PRODUCT_MODULE_NAME: Tinycast` on the app; the `Tinycast`
      scheme's test action runs it. `xcodegen generate`.
- [x] Test host: `TinycastLaunch.main()` runs a bare `NSApplication` when hosting tests.
      Done: the host sees `XCTestConfigurationFilePath` and runs `NSApplication.shared.run()`, before
      `pinLanguage()` can write the dev app's prefs.
- [x] Signing works for the hosted bundle with the local self-signed identity and with
      `CODE_SIGNING_ALLOWED=NO`; write down whichever the runner needs.
      Both pass. The decision-6 command signs with `Tinycast Self-Signed` like any local build, so it
      never replaces the signed dev app in `build/DerivedData` with an unsigned one.
- [x] `Tests/TinycastTests/Support/`: the fixture-loading and scratch-directory helpers
      `docs/testing.md#writing-a-suite` names.
      `ScratchDirectory` (removed in `deinit`) and `Fixture.url(_:)` (the bundle's `Fixtures/` folder).
- [x] Delete `Scripts/run-tests.sh`, its call in `Scripts/sync-lsp.sh`, and any task or doc that runs
      it. Unconverted harnesses stay in `Tests/` uncompiled, as source for their batch.
- [x] `.swiftlint.yml` custom rules, no new script: the `Model/` purity rule, and the old-shape rules
      from `docs/testing.md#rewrite-never-transliterate` scoped to `Tests/TinycastTests/`. Prove each
      fails on a deliberately bad file, then delete that file. Remove `Scripts/check-tests.sh` and
      its call in `lint.sh`.
      Proved: probe files under `Model/` and `Tests/TinycastTests/` hit all 11 rules, comments and
      strings hit none; both probes deleted, lint clean.
- [x] `Scripts/sync-lsp.sh` and the VS Code build task index the test target (`build-for-testing`).
- [x] Xcode's test navigator lists and runs the suites, down to one test.
      `-enumerate-tests` lists every test and `-only-testing:'…/newCopyEndsTheWalk()'` runs one;
      the navigator itself is for the user to look at.
- [x] Add SweetPad to `.vscode/extensions.json`'s recommendations. The user confirms it lists and runs
      the suites in VS Code's Testing view; write any setting it needs into `.vscode/settings.json`
      and `docs/development.md#tests-in-the-editor`.
      Recommended; the Testing view awaits the user's check.
- [x] Measure one full run of the decision-6 command and write the wall time here.
      69 s cold (first build of the app and target), 5 s warm, 3 suites.
- [x] Confirm `docs/testing.md#writing-a-suite` matches what the pilot found; fix it, not the code,
      where they differ.
- [x] The 4 pilot suites are the reference every later batch copies: each is a from-scratch design,
      not a converted harness. Name them in the brief's Work section as the examples to follow.
      All four are named there.

Suites:

- [x] PasteSequenceTests · 159 · pure `Model/`
- [x] FormInputTests · 305 · AppKit on the main actor · 3 undo checks removed, see Removal candidates
- [x] MCPStdioTests · 172 · fixtures (`Tests/ai-fixtures/mcp-stub.js`)
- [x] AppleIntelligenceTests · 180 · opt-in `TINYCAST_TEST_APPLE_INTELLIGENCE`

## T · Triage

Read-only except for this file. Apply the brief's decision 13 to every unconverted harness and list
each candidate below, a whole harness or named cases, with its reason. Cheap signals first, then read
only what they flag:

```sh
grep -lE 'TINYCAST_TEST_|ProcessInfo.*environment' Tests/*.swift      # opt-in, machine-dependent
grep -lE 'NSWorkspace.*(open|launch)|NSRunningApplication' Tests/*.swift  # drives real apps
grep -lE 'ContinuousClock|DispatchTime|mach_absolute_time' Tests/*.swift  # timing
grep -LE 'expect|check|assert|precondition' Tests/*.swift             # prints, never checks
```

Then stop: the user answers each candidate before R2.

Done. Extension harnesses (R3) and benchmarks (R1) were left out. Two candidates, below. Every other
signal was a polling wait, a fixed system app (`/System/Applications/Calculator.app`), a stubbed
system call or a self-run peer; the last is an open problem, not a removal.

## R1 · Remove the benchmarks

Delete the 8 files below, `Scripts/benchmark-dictation.sh`, and every doc line that runs or cites them (`grep -rn
'PerformanceTests\|benchmark-dictation' docs AGENTS.md`). Keep measured numbers in `docs/` that
stand on their own; drop the command that produced them.

Done. Docs touched: `calculator.md`, `dictation.md` (the benchmark section), `file-search.md` and
`notes.md`; their numbers stay, and `testing.md`'s baseline row stands on its own.

- [x] FileSearchPerformanceTests · 68
- [x] CalcPerformanceTests · 122
- [x] ClipboardThumbnailPerformanceTests · 130
- [x] EmojiSearchPerformanceTests · 96
- [x] DictationPerformanceTests · 146
- [x] NotesEditorPerformanceTests · 144
- [x] TextDiffPerformanceTests · 110
- [x] ClipboardFilePerformanceTests · 150

## R2 · Remove approved candidates

Delete every **Removal candidates** row marked `approved`: the harness, or the named cases, and doc
lines that cite it. Move rows marked `keep` back to their batch. Candidates found later,
during a batch, are removed in F.

Done. No row was `keep`. The FormInputTests undo checks went in P1 and the Snippets sweep already
covers them. `RelaunchTests` is deleted, and so are `testLaunch`, its gate and its helpers in
`AppInstallationTests`; `launcher.md` drops the opt-in variable. The manual sweep gains
quit-and-relaunch under Settings and backup, and copy-aware launch, Quit, Restart, Force Quit and
Window Layout reuse under Launcher.

- [x] FormInputTests' 3 undo checks (removed in P1)
- [x] RelaunchTests · 211
- [x] AppInstallationTests: the 26 `testLaunch` checks

## P2 · Peer fixtures for self-run harnesses

Each of these runs its own executable as a peer process; hosted, that executable is the Debug app.
Replace every self-run with a peer script in `Fixtures/`, as `MCPStdioTests` does with
`mcp-stub.js`, launched by absolute path with its mode in its own environment. Localization reads the
app bundle's string tables per locale, with no relaunch. No app code changes.

Done. `resolved()` reads the resource's own bundle (user-approved app change), so a resource
pointed at a language's `.lproj` stands in for a relaunch. `Support/` gains `NodeScript` (`MCPStdioTests` uses it too) and
`ScratchDefaults`. Docs: `testing.md` (isolation, three rows), `ai.md`, `dictation.md`.

- [x] LocalizedResourceTests · 95 · 9 languages × 9 resources against each `.lproj`
- [x] DictationWorkerTests · 270 · `Fixtures/Dictation/dictation-worker-stub.js`, run by `node`'s
      absolute path; the competing process is `/usr/bin/lockf -t 0` on the download lock
- [x] AIProviderTests · 2,787 · one suite over 8 files; `Fixtures/AI/codex-app-server-stub.js`
      finds its log through `TC_CODEX_STUB_ROOT`; the captures moved to `Fixtures/AI/`

## B1 · Launcher, search, files

Done. Six suites moved in `36c67aa2` and seven in `a2dcde17`. The full decision-6 run and lint passed.

- [x] FuzzTests · 556 · the 20,000 seeded alignments take about 1 s in Debug at `-Onone`
- [x] FileSearchTests · 501
- [x] FileIndexTests · 295
- [x] FileSearchSessionTests · 247
- [x] MenuSearchTests · 525
- [x] WindowSwitchTests · 147
- [x] RankingTests · 118
- [x] ScopesTests · 265
- [x] AppNameTests · 302
- [x] FavoritesTests · 51
- [x] LauncherFileTests · 70
- [x] AppleShortcutTests · 77
- [x] FallbackTests · 126

## B2 · Calculator, calendar, dictionary

Done. The full decision-6 run and lint passed. `CalcTests` is one suite over eight files: the core,
`+Units`, `+Currency`, `+Dates`, `+TimeZones`, `+Phrases`, `+Wording` and `+NumberFormat`, each test a
table named for the old harness's section. All 1,941 top-level checks are rows, in their old
inputs and environment (fixture rates, offline, region, clock, zone, locale, number format); the
nested loops became cartesian `@Test(arguments:)`. Docs: `calculator.md`, `calendar.md` and
`testing.md`'s one-test example, plus `CurrencyFeed`'s doc comment.

Review fixes in `f2161d8c`: every doc's `xcodebuild test` command carries decision 6's
`-derivedDataPath build/DerivedData -quiet`, and doc comments past 100 characters are shortened.

- [x] CalcTests · 2,887 · 2,687 cases in 185 tests
- [x] CalendarTests · 795
- [x] DictionaryTests · 287

## B3 · Clipboard, emoji

Done. The focused and full decision-6 runs and lint passed. Clipboard search covers 14 queries ×
7 filters across 10 history states. The thumbnail helper signals after reading the source and uses a
pipe to hold the copy in flight. Emoji keyword checks load the packs from the hosted app bundle.

- [x] ClipboardTests · 1,051 · store, classification and color coverage across three files
- [x] ClipboardSyncTests · 219
- [x] ClipboardThumbnailTests · 226 · `Fixtures/Clipboard/thumbnail-helper.sh`
- [x] ClipboardSearchTests · 155
- [x] EmojiTests · 177
- [x] EmojiSearchTests · 242

## B4 · Palette and design system

Done. The focused and full decision-6 runs and lint passed. The catalog checks read the hosted app's
compiled `.lproj` tables instead of compiling or parsing the source `.xcstrings`; the build compiles
both catalogs. Docs: `testing.md` (the `LanguageTests` row and the tripwire baseline), `palette.md`,
`ui.md`, and `ExtensionFormMetrics`' doc comments.

Review fixes in `ddcbfea3`: plural forms are checked for every `AppLanguage`, each grid's row count
is pinned, the round trip keeps checking after an unresolved index, and `testing.md` explains how to
read the case count and lists the four suites that had no row.

- [x] PaletteSelectionTests · 420 · 4,902 cases in 39 tests, read from the result bundle; that
      count is the tripwire now, with the 729 grid shapes and 128 small shapes as arguments
- [x] AppearanceTests · 128
- [x] LanguageTests · 245
- [x] InterfaceSizeTests · 365 · rounding and growth also cover `menuRowSpacing` and
      `clipboardPreviewPixel`, which only the identity check had; the review added the six members
      the harness never listed (`radius.codeBlock`, `actionMenuWidth`, `chat…` and `dialogTextHeight`)
- [x] PalettePlacementTests · 386
- [x] ScrollRevealTests · 77
- [x] RedactionTests · 71
- [x] KeyboardFocusTests · 55
- [x] CalloutTests · 234 · instructions measured in every `AppLanguage`, not only translated ones

## B5 · Palette input

Done. Eight suites moved in `fb36fa60`; `CommandEscapeTapTests` followed in `ad72883a` once the user approved its
seam. The focused and full decision-6 runs and lint passed. `CompactBarTests` lives under
`Launcher/`, beside the `CommandID` and `CompactBarSelection` it guards, and `ASCIILayoutTests` under
`Platform/`. Docs: `ui.md` names the suite, and `testing.md` gains rows for the five suites that had
none (escape, filter, shortcut, Tab, ASCII layout) and restates the tap's row.

Review fixes in `5cf48e49`: the rapid show-and-hide test holds its first install and judges only finished
workers, the preserved-selection test checks the row was kept before the query clears it, and docs
say the compact bar's settings.json cases restate the schema's rule. The callback-on-main check stays:
naming a deadlock needs a blocking wait on main.

- [x] CommandEscapeTapTests · 244 · `CommandEscapeTap.Installer` seam (user-approved); 50 repeated
      runs passed
- [x] PaletteEscapeTests · 176
- [x] PaletteNavigationTests · 341
- [x] PaletteFilterTests · 87
- [x] ActionMenuSearchTests · 43
- [x] PaletteShortcutTests · 142
- [x] ASCIILayoutTests · 80
- [x] PaletteTabTests · 110
- [x] CompactBarTests · 109 · the settings.json cases restate the schema's accept rule on a holder:
      `AppSettings` reads `UserDefaults.standard`, so the real binding cannot be built in a test

## B6 · Dictation, hotkeys, platform

Done. Eight suites moved in `d8af697c`; the three seams the user approved followed in 3addf9bd with
`DictationCueTests` and the last cases. The focused and full decision-6 runs and lint passed.
`SharedStateMirrorTests` lives under `App/`, beside `SharedStateMirror.swift`; `PipeFramingTests`,
`IconCacheTests` and `EntryIconTests` under `Platform/`. Docs: `hotkeys.md` names the suite, and
`testing.md`'s `PipeFramingTests` row describes the Node peer.

- [x] DictationTests · 102
- [x] DictationCueTests · 42 · `DictationCueRunner(load:)` seam (user-approved)
- [x] DictationVolumeTests · 196 · every write checks a recoverable snapshot was on disk first
- [x] PipeFramingTests · 112 · peer `Fixtures/Platform/process-link-peer.js`; the replaced
      executable is checked on a scratch file through `LaunchedExecutable.Identity(path:)`
- [x] SharedStateMirrorTests · 97 · the scalar cases start from fresh mirrors
- [x] HotKeyTests · 748 · 475 cases in 83 tests
- [x] HyperKeyEngineTests · 378 · 122 cases in 35 tests
- [x] IconCacheTests · 276 · the system-tint checks own an `IconStyleSignal(defaults:)` over a
      `ScratchDefaults`
- [x] EntryIconTests · 211

## B7 · Window management

Done. The focused and full decision-6 runs and lint passed: 350 tests, 1,196 cases. The two
`SystemActions/` suites live under `SystemActions/`, the rest under `WindowManagement/`. The fuzz
sweeps take each display set (or display and gap) with each command (or gap) as arguments, and a
separate test pins that the sweep still exercises over 1,000 placements. Docs: `launcher.md`,
`window-management.md`, `window-layouts.md` and `window-rooms.md` name the suites, and `testing.md`
fixes `WindowCommandTests`' paths and gains rows for `WindowPresetTests` and `SpaceGestureTests`.

Review fixes: `.swiftlint.yml`'s custom rules open with one comment line, not two, and
`IconStyleSignal.bump()` says only `IconCache.invalidateStyled()` calls it. The branch review's other
findings stand by design: Recent reloads before the next query (B1), the Debug-only test host
(decision 2), `textSearchTask`'s read access (B3), and the test-host check, which F verifies.

- [x] SystemActionTests · 79
- [x] VolumeTests · 136
- [x] WindowCommandTests · 1,443 · 116 tests, 570 cases over five files: the core, `+Sizing`,
      `+Displays`, `+Memory` and `+Fuzz`
- [x] WindowPresetTests · 118
- [x] SpaceGestureTests · 229
- [x] WindowLayoutTests · 1,020 · 71 tests, 231 cases over four files: the core, `+Plan`,
      `+CustomSizes` and `+Stores`
- [x] WindowRoomTests · 921 · 90 tests, 178 cases over three files: the core, `+Plan` and `+Stores`
- [x] WindowFileTests · 181

## B8 · Commands, links, quick actions

Six suites moved in the batch commit; the focused, the 10-times-repeated `CustomCommandTests` and the
full decision-6 runs and lint passed. Two shell-environment cases were removed in the follow-up (see
Removal candidates); the third, an unknown command's 127 without the environment, is in the suite. `TextDiffTests` lives under `QuickActions/`, beside `QuickActionTests`.
Docs: `uninstall.md`, `quicklinks.md`, `custom-commands.md` and `quick-actions.md` name the suites,
and `testing.md` gains a `QuickActionTests` row, which it never had.

- [x] DeepLinkTests · 383 · 339 cases in 48 tests
- [x] CustomCommandTests · 717 · 77 cases in 66 tests over three files: the core, `+ScriptImport`
      and `+Runner`
- [x] UninstallTests · 701 · 168 cases in 47 tests; the cross-identity sweep runs once per app
- [x] QuicklinkTests · 660 · 80 cases in 50 tests; the external database is written through
      SQLite3's C API, not a `sqlite3` process
- [x] QuickActionTests · 476 · 60 cases in 52 tests
- [x] TextDiffTests · 73 · 125 cases in 10 tests; the 4,000-token cases run fast enough at `-Onone`

## B9 · Notes

The focused and full decision-6 runs and lint passed. Both suites live under `Notes/`.
`notes.md` names the suites and `testing.md` documents the private pasteboard path.

- [x] NotesTests · 1,393 · 297 cases in 91 tests
- [x] NotesEditorTests · 1,240 · 95 cases in 55 tests

Review fixes: last-note deletion starts with a nonempty note, the editor checks preloaded brackets,
and store persistence tests read the saved file directly where the original harness did.

## B10 · Settings, backup, sync, updates

All eight suites are migrated. The first six passed 264 focused cases across 91 tests.
`SettingsFileTests` and `UpdateCheckTests` passed 187 focused cases across 39 tests. The final
decision-6 run passed 16,891 cases with one opt-in test skipped and no runtime warnings.
Lint passed with no warnings in the touched files. The unsigned Debug build passed without warnings.

- [x] CloudSyncTests · 257
- [x] SettingsBackupTests · 118
- [x] SettingsFileTests · 423
- [x] BackupArchiveTests · 410
- [x] SettingsHistoryTests · 227
- [x] UpdatesTests · 382
- [x] UpdateCheckTests · 201
- [x] SupportTests · 99

Review fixes verify that Cloud Sync keeps excluded and unrelated records. The archive test
checks the path filter directly as well as checking for writes outside the destination.

## B11 · AI providers

The four suites live under `AI/`. The focused decision-6 run passed 646 cases in 72 tests.
The full run passed 17,537 cases with one opt-in skip and no runtime warnings. Lint passed
with no warnings in the migrated suites, and the unsigned Debug build passed without warnings.

Plan usage reads are released by the test and settlement is observed through the monitor's entries.
The Responses suite covers consumer cancellation reaching the running tool and the cancelled tool
loop ending before the next invocation. The syntax suite checks every prefix of all nine samples.

- [x] PlanUsageTests · 393 · 58 cases in 31 tests
- [x] AIResponsesTests · 378 · 30 cases in 17 tests
- [x] ChatMarkdownTests · 295 · 32 cases in 15 tests
- [x] SyntaxHighlightTests · 369 · 526 cases in 9 tests

## B12 · AI chat and MCP

`AIChatTests` lives under `AI/`, the MCP suites under `MCP/`. The focused decision-6 run passed 351
cases in 218 tests, and 20 repeated runs of the chat and MCP suites and 25 of `MCPOAuthTests` passed.
The full run passed 17,828 cases with one opt-in skip; lint passed with no warnings in these suites.
Docs: `testing.md` gains an `AIChatTests` row and describes the OAuth stub, `mcp.md` names the suites.

- [x] AIChatTests · 1,945 · 218 cases in 129 tests over six files: the core, `+Attachments`,
      `+History`, `+Markdown`, `+ToolLoop` and `+Surfaces`
- [x] MCPTests · 326 · 46 cases in 30 tests
- [x] MCPOAuthTests · 632 · 87 cases in 59 tests over three files; the stub moved to
      `Fixtures/MCP/` and takes a port of its own per test, so only the `CallbackListener` tests on
      4962 are `.serialized`; each stub owns a Keychain scope, removed with it

Review fixes: the user approved `MCPOAuthListener.close()`, so each listener test frees the fixed
port before the next, and 30 repeated runs passed. The OAuth suite owns its stub for the whole test,
and a stub whose port cannot be read is stopped. The SQL helper is `scalar(_:)`, and `MCPTests`
checks the handle and title of both server kinds.

## B13 · Raycast import

Not an extension test: it guards "Import from Raycast" (`.rayconfig`), which stays in the app.

One suite over two files under `Backup/`: the core (recognition, container, scrypt, gzip) and
`+Clipboard`. The focused and full decision-6 runs and lint passed: the full run took 110 s for 2,535
cases with one opt-in skip. Docs: `raycast-import.md`'s invariants name the suite and its cost.

The fixture carries its scrypt key, derived offline, and its gzipped header as bytes, so the
truncation sweep is `@Test(arguments: 8..<payloadStart)`. Only the two decrypt slices and the wrong
passphrase still derive: about 11 s each at `-Onone`, in parallel, inside the full run. No gate.
The old `prefix(11)` check is a row of the sweep. Each rejection now names its error, and an RFC 7914
vector pins `Scrypt` directly.

- [x] RaycastTests · 393 · 137 cases in 23 tests

Review fixes in `2ccd2055`: the unknown-schema test first checks that the literal header is
`header(schemaVersion: 3)` gzipped, the two cap checks share one 70 MB fixture, and the decoder's
invariant states its own reason. The clipboard tests stay in `Backup/`: decision 5 keeps one suite.

## H · Helper-only sources

The app target excludes these sources, so `@testable import Tinycast` cannot reach them. Decide how a
test target compiles them (for example a second, unhosted target that builds the helper sources
itself), record it under Decisions, then convert.

Done. The four helper-only files the suites need are listed by path in `TinycastTests`' sources, so
one target stays (decision 2) and the app still never links Vision, PDFKit or Core ML. The user
approved a `wait` seam on `ClipboardTextIndexer` (default `Task.sleep`), so the indexer tests step
through its delay, idle and retry waits instead of sleeping; the test-only `delay:` parameter is gone.
The focused, the 20-times-repeated `ClipboardTextTests` and the full decision-6 runs and lint passed.
Docs: `testing.md` says how a helper-only source reaches the target.

- [x] ClipboardTextTests · 380 · 28 tests over three files: the core (extraction), `+Store` (search
      and lifetime) and `+Indexer` (scheduling and retries)
- [x] DictationInferenceTests · 146 · 37 cases in 16 tests

Review fixes in `6f76b081`: the clearing test keeps a pinned clip through `clearAll()`, so the stale generation
alone rejects late text, and a stale OCR query is caught publishing to a filter-only search;
removing the query's guard fails it. The indexer scenario retries at once and refuses a busy Mac
behind waits that return at once, which would spin the main actor.

## S1 · Stand-ins: small

The number is how many app types the harness redeclares. Every S batch's plan shows the app-code
change before anything is written: the smallest seam that works, injected at `init` with the shipped
behaviour as its default, never on a hot path (search, ranking, calculation, drawing). The batch then
exercises the changed feature by hand in the Debug app and says so in its commit.

Done. Two seams, both user-approved: `SystemActionRunner.AudioProperties` carries the toggle's four
CoreAudio calls (default `.system`), and `LauncherSettingsFile` takes `installedEntries` in place of
`AppIndex`, which `AppCore` passes as `appIndex.apps`. The other stand-ins only made a harness
compile: the real `PaletteState`, `InstalledAIManager` (never reached on the OpenCode route),
`HotKeyManager` (registers nothing until `activate()`) and clipboard types serve the suites. The
focused run (83 tests), 20 repeated runs of the palette, microphone and OpenCode suites, the full
decision-6 run (2,661 passed, one opt-in skip) and lint passed. By hand in the Debug app: microphone
mute toggled both ways with the right HUD, and a `settings.json` app record's alias applied and
cleared. Docs: `testing.md`'s rows, `ai.md`, `clipboard.md`.

- [x] PaletteMenuClickTests · 267 · 20 tests, 21 cases; each press sequence starts from a fresh panel
- [x] MicrophoneMuteTests · 192 · 12 cases in 2 tests over a `FakeMicrophone` per test
- [x] OpenCodeMCPTests · 242 · 17 tests; the inline Python CLI is `Fixtures/AI/opencode-stub.js`,
      which reports what it saw for the test to check; the over-cap call now must fail
- [x] LauncherSettingsFileTests · 265 · 17 tests over the real stores and a `ScratchDefaults`
- [x] PasteboardTests · 402 · 42 cases in 25 tests; the `/private/tmp` durability case runs in a
      `ScratchDirectory(in:)` there, beside a `temporaryDirectory` row

Review fixes in `62b1085a`: each microphone toggle row pins its read-back device and one
default-input lookup, so the two single-row tests that repeated a fixture are gone; `testing.md`
describes the pasteboard durability cases as they are; the stub and `installedEntries` comments are
one line of why.

## S2 · Stand-ins: hotkeys

Done. `HotKeyRegistering` carries the Carbon registrations, and `KeyboardMappingSystem` carries
the HID client. The app defaults are `HotKeyCenter` and `HIDEventSystem`. The user approved injecting
the modifier tap installer so the double-Shift case can keep its binding while using a private Mach
port. The suites share neither preferences nor keyboard fixtures across tests.

The focused run passed all 92 cases. The full decision-6 run passed 2,724 tests with one
opt-in skip. Lint passed with no warnings in the S2 files, and the unsigned Debug build passed.
In the regular Tinycast Dev build, a Carbon shortcut opened the palette. The app changed Caps Lock
from the existing Right Control mapping to F18 on both keyboards, then restored both mappings and
cleared the recovery journal on quit. Docs updated in `testing.md` and `features/hotkeys.md`.

- [x] HyperKeyTests · 472 · 59 cases in 41 tests, including `HyperKeyTests+Remapper`
- [x] HotKeyDispatchTests · 268 · 33 cases in 24 tests

The review fix restored consecutive presses through the same Secure Input registration for both
Shift settings. The lock failure case again uses a path beneath an existing regular file.

## S3 · Stand-ins: snippets, dictation field

The focused suites and full decision-6 run passed. The full run reported 2,840 passed tests and
one opt-in skip. Lint and the unsigned Debug build passed. In Tinycast Dev, Search Snippets picked
up an external Markdown edit in a temporary library. The AI Chat mic started live capture, closing
the window canceled capture, and reopening returned the mic to idle. The smoke check used the
checked-in self-signed Dev configuration, matching the pre-S3 build's signing requirement.

- [x] SnippetsTests · 2,237 · 252 cases in 105 tests over seven files
- [x] DictationFieldTests · 524 · 15 cases in 11 tests

## S4 · Stand-ins: clipboard, custom commands

Done. Three seams, all user-approved. `ClipboardEditRunner` owns Edit Entry, with the dialog, the
HUD and the pasteboard injected; `ClipboardCoordinator.editClip` awaits it, and `Paster.copy` and
`copyPlainText` take a board. `CustomCommandListScreen` and `CustomCommandActionsMenu` take
`any CustomCommandHandling`, which `CustomCommandCoordinator` adopts, and the screen's empty-state
text is `emptyText`. The focused suites passed 20 repeated runs. Docs: `testing.md`'s two rows,
`clipboard.md`. By hand in Tinycast Dev: an edit that a "zqalpha" query hid cleared the query, stayed
selected as one row and reached the pasteboard. A custom command ran from the list and opened in
its editor, and a missed query showed "No matching commands". The library was not empty, so "No
custom commands yet" was not checked by hand.

Review fixes: `PaletteState.selectClip(_:in:)` lives beside `ClipboardCoordinator`, `testing.md`
names the new board parameters, and an over-long comment is shortened.

- [x] ClipboardCoordinatorTests · 301 · 19 cases in 7 tests; copies are read off a private board:
      the internal marker tells the in-place copy from an unmarked new one, and an unchanged
      `changeCount` means nothing was written
- [x] CustomCommandListTests · 171 · 10 cases in 9 tests

## S5 · Stand-ins: uninstall, quicklinks

`UninstallOperation` awaits confirmation, rechecks the exact installation through the quit operation,
and hands the selected items to the Trash runner after it exits. The quicklink coordinator receives
its UI and platform effects and returns the task for an asynchronous open. Its suite uses a scratch
library, isolated preferences, a private pasteboard, and SwiftUI layout to read the real argument
accessory. It checks both the directly summoned editor closing and navigation back to an open palette.

The focused run passed 33 cases in 24 tests. The full decision-6 run passed 2,880 tests with one
opt-in skip and no runtime warnings. Lint passed with no warnings in the changed files, and the
unsigned Debug build passed without warnings.

Review fixes restore coverage of the uninstall success message, the typed Settings deletion action,
and a draft whose disabled quicklink is deleted during editing. Cancelling an open task stops new
work and propagates cancellation to a pending launch or retry. The focused run passed 36 cases in
26 tests. The full decision-6 run passed 2,882 tests with one opt-in skip and no runtime warnings.
Lint and the unsigned Debug build passed with no warnings in the changed files.

- [x] UninstallCoordinatorTests · 189 · 4 confirmation and quit combinations
- [x] QuicklinkCoordinatorTests · 668 · 32 cases in 25 tests

## S6 · Stand-ins: app installation

`AppInstallationTests` uses the shipped index and stores with scratch app bundles and preferences.
The language cases use `.lproj` tables in place of the old self-relaunch and include a hosted case
where Foundation resolves the interface name while the index displays a different system name.

Review fixes restore pinned searches and the cached empty query before unpinning. The default
index's language lookup passed under a Russian interface override and failed when given the
interface preferences.

The suite passed 27 cases in 17 tests. The full decision-6 run passed 2,899 tests with one opt-in
Apple Intelligence skip and no runtime warnings. Formatting and lint passed for the changed suite,
and the unsigned Debug build passed without warnings.

- [x] AppInstallationTests · 420 · 27 cases in 17 tests

## F · Final

Done. The full decision-6 run passed in 120 s, lint is clean (72 warnings, none new, none in
`Tests/`), and the clean Debug `build-for-testing` and both Release builds have no warnings. Release
binary: 19,767,896 B against `main`'s 19,733,752 B (+0.17%); the `.app` holds no `.xctest`, test or
fixture file; `ENABLE_TESTABILITY` is `NO` for Release; `XCTestConfigurationFilePath` is absent from
launchd's environment, so a normal launch never takes the test-host branch. The user marked items
4–6 done and approved closing the migration.

`ScratchDefaults` leaked: cfprefsd's periodic flush rewrote an emptied domain's plist after `deinit`
deleted it, leaving one empty plist per scratch domain in `~/Library/Preferences` (about 8,000).
The first `ScratchDefaults` of a run now deletes every empty `tinycast-tests-*` plist, so at most
one run's leftovers remain. Docs: `AGENTS.md` and `testing.md` no longer describe converting a
harness; `testing.md`'s old-shape section is "What a suite never does".

- [x] `Tests/` holds only `TinycastTests/`, and `git grep -n run-tests` finds nothing but this folder.
- [x] Full suite, lint and a Debug build with no new warnings pass.
- [x] Release build, compared with `main` built the same way (`docs/testing.md#build-and-size-checks`):
      binary growth under 2%; no `.xctest` or test file inside the `.app`; `ENABLE_TESTABILITY` is
      `NO` for Release; the test-host check never fires outside a test run.
- [x] Launch and palette-open time no worse than `main`, read from the `AppCore.start` and
      `PaletteWindowController.show` signposts in Instruments (three runs each, median).
- [x] Manual regression sweep (`docs/testing.md#manual-regression-sweep`) on the Release build: Core,
      plus every feature whose app code an S or H batch changed.
- [x] Suites listed and runnable in Xcode's test navigator and, with SweetPad, in VS Code.
- [x] Removal candidates approved since R2 are deleted.
- [x] `git grep -n harness -- docs AGENTS.md CONTRIBUTING.md` finds only AI coding-CLI harnesses
      (`ai.md`, `mcp.md`) and the old baseline row in `testing.md`.
- [x] Delete `docs/swift-testing/` and the pointer in `AGENTS.md`.

## R3 · Remove the extension harnesses

Deleted, not converted. The Raycast extension runtime is on its way out (`ext/0-remove-raycast`
deletes it and these harnesses), so a Swift Testing rewrite would be thrown away, and keeping them
unrun would leave the old pattern in the tree. Delete each file, `Tests/ext-fixtures/`, their rows in
`docs/testing.md#what-to-run-when`, and doc lines that cite them (`docs/features/extensions.md`).
The extension code itself stays untouched.

Done. `testing.md` drops 8 rows; `extensions.md` keeps every fact the cited tests guarded but no
longer names them, and its runtime section now credits `test.mjs` alone (it always prints console
output, so `EXT_TEST_VERBOSE` is gone); `test.mjs` drops its pointer to `ExtensionTests`.

- [x] ExtensionTests · 3,153 · with `ExtensionTests+MenuBar` and `ExtensionFetchTests`
- [x] ExtensionStoreTests · 284
- [x] ExtensionFormTests · 309 · with `ExtensionListKeyTests`
- [x] ExtensionAccessoryTests · 236
- [x] ExtensionIconTests · 235
- [x] ExtensionCleanupTests · 234
- [x] ExtensionRefreshTests · 239
- [x] ExtensionMetadataTests · 119
- [x] ExtensionVersionTests · 98
- [x] ExtensionSignInTests · 134
- [x] ExtensionImageSizeTests · 56
- [x] SymbolsTests · 112 · `Extensions/Service/SymbolCatalog`
- [x] `Tests/ext-fixtures/`

## After this PR: native-extensions

Not part of this migration; recorded so it is not lost. Native-extensions development is paused until
this PR merges. Then merge `main` into `native-extensions` and its `ext/*` branches. Phase 0 edits about
15 harnesses this migration rewrites (`FuzzTests`, `PaletteEscapeTests`, `SettingsFileTests`, …):
redo those edits in the suites, and write Phase 0's `RaycastExtensionsMigrationTests` as a suite.

## Removal candidates

One row per candidate. The user writes `approved` or `keep` in the last column.

| Harness or case | Reason (decision 13) | Found in | Answer |
| --------------- | -------------------- | -------- | ------ |
| FormInputTests: undo restores the text typed before a programmatic insertion; that undo reaches the binding; a placeholder insertion stays undoable after a menu takes focus | They depend on AppKit's event-loop undo grouping, which the test host doesn't reproduce: under its running `NSApp` the group stays open across run-loop passes and events. Removed in P1; now in the manual sweep's Snippets section | P1 | approved |
| RelaunchTests (whole harness) | Drives real apps: it ad-hoc signs a copy of its own executable as a fixture app, launches it and reopens it through LaunchServices (`/usr/bin/open`), and waits up to 6 s of wall clock for each process event. The fixture's role is the harness's own `main()`; hosted by the app, it would need a test branch in app code, which decision 9 forbids. If approved, quit-and-relaunch belongs in the manual sweep | T | approved |
| AppInstallationTests: the 26 launch checks in `testLaunch` (opt-in `TINYCAST_TEST_APP_LAUNCH`), from "the first selected installation launches" to "fixture processes are cleaned up" | Drives real apps: it compiles a fixture app with `swiftc` at test time, launches, reopens, quits and force-quits it through LaunchServices, depends on workspace notifications a session may not deliver (it already skips two checks without them), and asserts a 5 s wall-clock grace period. The index, file-favourite, language-override and localized-index checks stay in S6. `keep` means an `.enabled(if:)` gate (decision 7) | T | approved |
| CustomCommandTests: with **Load shell environment** on, an rc-file-only alias resolves; a command reading stdin fails instead of hanging | Depends on this Mac's state: `zsh -i` sources the user's own `~/.zshrc`, and isolating it needs `setenv("ZDOTDIR")`, which a suite may not call. The user declined an environment seam on `ShellCommandRunner`; both cases are now manual check 21 in `custom-commands.md` | B8 | approved, never converted |

## Decisions log

Decisions made during the migration, beyond the brief's. Newest last.

- P1: the test host is detected by `XCTestConfigurationFilePath`, which Xcode 27 sets for Swift
  Testing too; it is the one branch app code takes on being under test, as decision 3 requires.
- P1: a test never calls `setenv`. `MCPStdioTests` launches its stub by absolute path and passes the
  mode in `MCPSecretStore.Secrets(environment:)`, so its tests run in parallel (user's choice (a)).
- P1: the host inherits `xcodebuild`'s environment, with no shell `PATH`; a stub run by `env node`
  gets the login shell's `node` linked beside it, which the locator puts first.
- P1: a suite never waits for SwiftUI. `layoutSubtreeIfNeeded()` on the host applies a changed binding
  to its AppKit view synchronously (`FormInputTests`).
- T: harnesses that run their own executable as a peer get peer scripts in `Fixtures/`, designed in
  plan batch P2 (user's choice). Localization reads the bundle's tables per locale, no relaunch.
- T: RelaunchTests and AppInstallationTests' `testLaunch` checks are removed (user approved); R2
  deletes them and adds quit-and-relaunch and app launch to the manual sweep.
- P2: a peer is a stub in `Fixtures/` installed by `NodeScript`; a launcher with no `PATH` of its own
  (`DictationWorker`) runs `node` by absolute path with the script as its first argument.
- P2: a cross-process lock is checked with `/usr/bin/lockf -t 0` (`EX_TEMPFAIL`); it takes the same
  `flock` as the code under test, so no second copy of that code runs (user's choice).
- P2: a `URLProtocol` fixture reads its behaviour from the request's host, never from static state,
  so parallel tests cannot see each other's mode.
- P2: `Task.immediate` orders writes that must be queued before the test goes on; it replaces the
  flag-and-`Task.yield` spins.
- P2: a test waiting on a peer's file watches it with a `DispatchSource` file-system source, never a
  polling loop; its handlers are formed in a `nonisolated` function, or they assert the main actor.
- P2 review: `MCPServerConnection` takes a `searchEnvironment` (default: the process's), so
  `MCPStdioTests` again proves a bare command is looked up on PATH, a case P1 had dropped.
- P2 review: `test_mutable_global` also catches a file-scope `var` behind attributes (`@MainActor var`).
- B1: the user approved pinning the Xcode Test action to English. The Run action follows macOS.
- B1: the user approved returning task handles from `FileSearchSession` and ordering an index
  refresh's visible search before its recents refresh. Tests await completion and use streams to
  control in-flight work.
- B2: a table whose rows pin different parts of one result takes a row type that evaluates its
  query and reads back only the part it pins (`CalcTests.Case`); each test stays
  `#expect(try row.actual() == row.expected)`. A row's environment is data on the row: zones and
  moments as identifiers and ISO strings, resolved with `#require`.
- B2 review: `FileSearchSession` keeps reloading Recent right after an index swap's rerun, on the
  worker, as B1 approved. That review preserved the hand-formatted argument tables.
- B3: the user approved read access to `ClipboardStore.textSearchTask`. The search suite awaits
  the exact requests it starts, including those superseded by a filter change or a hidden palette.
- B3 follow-up: the user requested committing the formatter output for the Calculator, Calendar,
  Clipboard and Emoji suites, including the argument table indentation.
- B4: a suite reads a language's strings from the hosted app's compiled `<code>.lproj`, never the
  source catalog, so it needs no working directory and checks what ships.
- B4: a count tripwire counts argument cases in the result bundle
  (`xcrun xcresulttool get test-results tests`); Swift Testing does not count `#expect` calls.
- B5: the user approved `CommandEscapeTap.Installer`, the tap's two CoreGraphics calls injected at
  `init` with `.hid` as the default. The suite hands out private ports and never posts an event.
- B5: a callback that must not wait for main is called on main itself, where a wait would deadlock;
  an action queued on the main actor has run once a later `Task {}` on it returns (FIFO).
- B5: a test waits for a worker thread to finish with a `pthread` key destructor set on that thread,
  never `NSThreadWillExit` (deprecated in macOS 26) or polling. A held fake system call blocks on a
  `Pipe` read the test releases, as B3's paused helper does across processes.
- B6: a suite over a process-wide cache (`IconCache`) is `@MainActor` with synchronous tests, so no
  other suite's check straddles its restyle; it is `.serialized` for its own `async` loads.
  `EntryIconTests` runs on the main actor for the same reason.
- B6: `HotKeyTests` sets `KeyShortcut.displayedHyperChord`, a main-actor global, and restores it
  within one synchronous test, so no other test sees the value.
- B6: a `ProcessLink` peer is a Node stub run by `node`'s absolute path, never the host's own
  Settings role. `ScratchDefaults` exposes its domain name for code that reads a domain by name.
- B6: the user approved three seams, each defaulting to the shipped behaviour:
  `DictationCueRunner(load:)` over a main-actor `Sound` protocol `NSSound` adopts;
  `LaunchedExecutable.Identity(path:)`; and `IconStyleSignal(defaults:)` with
  `SystemIconTheme(defaults:)`, which replaces `SystemIconTheme.current`, and `bump()` internal.
- B8: a streamed command that must still be running when the test checks it blocks on a `Gate`, a
  FIFO the test holds open read-write and writes a line to, as B3's paused helper does. It replaces
  the harness's "first output within 0.5 s of a 1 s sleep" checks. A stop's grace period is still
  checked against `ContinuousClock`, since the 2 s `SIGKILL` backstop is the subject's own deadline.
- B8: a pty transcript drops `\r` with `replacingOccurrences(of:with:)`. `String.replacing` works
  on `Character`s, where `\r\n` is one grapheme, so it leaves every line ending in place.
- B8: injected-syntax checks touch a marker inside the test's `ScratchDirectory`, never a fixed
  `/tmp` path that a failed run could leave behind for every later one.
- B9: `NotesTests` awaits observable store changes for autosave, search and relocation. A file
  presenter scoped to the scratch note lets a refresh, flush or edit start during a coordinated write.
- B9: `NotesEditorTests` drives mouse tracking synchronously in an offscreen host window with a
  synthetic down/up pair. Clipboard editing uses a private pasteboard.
- B10: the user approved a controllable save debounce and a callback after the settings repository
  handles a real monitor event. The content-folder tests pass a scratch Application Support root.
- B10: the user approved a controllable wait for the update pump. The suite awaits the existing
  task after cancellation and observes the next scheduled wait after restart with a fresh cache.
- B12: a Node peer serving HTTP listens on port 0 and prints `ready <port>`, one per test; a test
  waiting for the peer to hold a request long-polls an endpoint that answers once it does.
- B12 review: the user approved `MCPOAuthListener.close()`, which cancels and awaits the run that
  holds the fixed callback port. Each serialized listener test closes its listeners, replacing the
  harness's `bind` probe between tests.
- B12: a reply asks its provider for a stream on its own task, so `StalledProvider` also finishes
  a stream requested after `finishAll()`; the harness's bounded settle had hidden that it never did.
- B13: a fixture that needs a slow derive carries its output, derived offline; only the subject's
  own derives run, ungated, since they finish in parallel well inside the full run.

- H: a helper-only source is compiled into `TinycastTests` by path, so a suite reaches it without the
  app linking its frameworks; the helper's `@main` file stays out.
- H: the user approved `ClipboardTextIndexer(wait:)`, its three waits injected with `Task.sleep` as
  the default; a test holds a wait, reads its duration and resumes it.
- S1: the user approved `SystemActionRunner.AudioProperties` (the four CoreAudio calls, raw addresses
  kept so a suite checks which property is touched) and `LauncherSettingsFile(installedEntries:)`.
- S1: a CLI peer records what it was launched with to a file named in its launch environment, and
  the test checks the report; the stub itself asserts nothing.
- S1: `ScratchDirectory(_:in:)` roots scratch under another parent when the path is the subject.
- S2: the user approved injecting the modifier tap installer. The double-Shift binding uses a
  private Mach port while the real monitor updates the binding.
- S3: the user approved injecting the snippet reload wait and the text injector's clipboard-history
  effects and copy request. The watcher tests await real filesystem events and control the debounce.
- S3: the user approved isolated `AppSettings` preferences and injected dictation capture,
  transcription, presentation, ducking, cue playback, target lookup, clipboard output and waits.
  The suite awaits coordinator tasks and uses SwiftUI layout to apply composer rebinding and teardown.
- S4: an `AppCore`-bound coordinator is never built in a test. What a suite drives moves to a type
  taking only what it touches (`ClipboardEditRunner`), or the caller takes a protocol the coordinator
  adopts (`CustomCommandHandling`). A copy is checked on a private board, not counted.
- S5: the user approved an awaitable uninstall operation with injected confirmation, quit, Trash,
  and refusal notice. Quicklinks injects palette and platform effects while keeping the real
  `PaletteState` and store. The two opening entry points return a task when asynchronous work starts.
- S6: the user approved injecting `AppIndex`'s system-language reader, which defaults to
  `SystemLanguages.preferred` on each refresh. The suite selects an interface `.lproj` explicitly
  and indexes the scratch bundle with a separate system language.

## Open problems

What a session could not settle. The user answers these; a session never guesses past one.

None. F settled the last two: the locked-database test keeps its 5 s stall, and
`CustomCommandListTests` keeps reading `emptyText` (both user's choice).
