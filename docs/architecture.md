# Architecture

How Tinycast is wired together. Per-feature internals live in [features/](README.md#features);
conventions for writing new code live in [standards.md](standards.md).

## The layering

Independently of the folder tree, every mature subsystem has converged on the same four layers, and the
test suites and the purity check in `./Scripts/lint.sh` are what hold them apart.

```
┌─ PURE ─────────────────────────────────────────────────────────────────────┐
│ Foundation only. No AppKit, no clock, no network, no filesystem. Every     │
│ environment fact is an injected parameter.                                 │
│ ⇒ Tested as shipped by a suite, so it cannot drift.                        │
│                                                                            │
│ SearchRelevance · LauncherMatch · EntryNaming · ScriptRomanization ·       │
│ LauncherOrder · LauncherSuggestions · LauncherRankingStore · SearchScopes · │
│ FileSearch{Query,Result,Scope} ·                                           │
│ CalculatorEngine · EmojiCatalog · EmojiGridGeometry · PaletteGridGeometry · │
│ SystemAction ·                                                             │
│ VolumeLevel ·                                                              │
│ WindowCommand · WindowPlacementEngine · WindowActionMemory · WindowLayout/* ·      │
│ CustomWindowSize{,Store} · Room/* ·                                        │
│ Uninstall{Target,SearchRoot,Rules,Protection,Plan} ·                       │
│ Quicklink{,Destination,Store,Archive} · AppleShortcut · Notes/Model/* ·    │
│ Snippets/Model/* ·                                                         │
│ ShellCommandRunner · DoubleTap{Modifier,Detector} · ClipboardStore ·       │
│ RaycastDecoder · Scrypt · AppSettingsKey · SettingsBackupCoverage          │
│ SettingsFile{JSON,Key,Value,Format,Binding,Issue,Identity} ·               │
│ HotKeySpelling · WindowManagementFileFormat ·                              │
│ MeetingLink · MeetingEvent · UpcomingWindow · MeetingDay · MenuBarSummary  │
│ AutoJoinPolicy · EventDraft · SupportReminderSchedule ·                    │
│ MenuSearch{Item,Shortcut,Query,TreeNode,SnapshotPolicy,Target} ·           │
│ WindowSwitch{Entry,Order,Query}                                            │
└──────────────────────────────────┬─────────────────────────────────────────┘
                                   │ consumed by
┌─ EFFECT ─────────────────────────▼─────────────────────────────────────────┐
│ All platform I/O, one folder per feature.                                  │
│ AppIndex · FileIndexer · SettingsPaneScanner ·                             │
│ AXWindowAccess · AXScreens · WindowInventory · WindowLayoutRunner ·        │
│ RoomWindowSweep · RoomRunner ·                                             │
│ IconCache · WindowMover · UninstallScanner · UninstallRunner ·             │
│ SystemActionRunner · QuicklinkLauncher · TextInjector ·             │
│ SnippetKeywordListener · NotesRepository · CurrencyRateStore · Paster ·    │
│ HotKeyCenter · HyperKeyTap · KeyboardRemapper · ModifierTapMonitor ·       │
│ SecureInputMonitor · RunningAppsMonitor ·                                  │
│ CalendarStore · MeetingLauncher · MeetingClock · CameraSession ·           │
│ SupportReminderStore · AXMenuAccess · WindowZOrder · WindowSwitchSweep ·   │
│ AppleShortcutRunner · SettingsFileRepository · SettingsFileMonitor ·       │
│ WindowManagementSettingsFile                                               │
└──────────────────────────────────┬─────────────────────────────────────────┘
                                   │ published through
┌─ OBSERVABLE STATE ───────────────▼─────────────────────────────────────────┐
│ @MainActor @Observable stores, sessions, indices and state types           │
└──────────────────────────────────┬─────────────────────────────────────────┘
                                   │ rendered by
┌─ VIEW ───────────────────────────▼─────────────────────────────────────────┐
│ SwiftUI screens, views and each feature's coordinator: declarative, thin   │
└────────────────────────────────────────────────────────────────────────────┘
```

Larger features group related work together and use the following directories where useful.

- **`Model/`: pure.** Foundation only, plus SQLite3 or CoreGraphics where the data demands it.
  Everything from the environment is **injected**: `CalcEngine` takes `now` / `calendar` / `rates`,
  `LauncherRankingStore` takes `now` and its file URL, `WindowActionMemory` takes `now` as a parameter,
  `UninstallRules` is handed directory _names_ rather than URLs, and `QuicklinkStore` is handed the home
  directory. This is the layer that **decides** things.
- **`Service/`: effects.** Stores, monitors, runners, scanners and AppKit glue. Every `AXUIElement`
  call, `CGEventTap`, `NSWorkspace.open`, `URLSession` request, `FileManager` walk and CoreAudio read
  lives here. This is the layer that **does** things.
- **`UI/` and `Settings/`: views**, plus the feature's coordinator. Declarative, thin, holding no policy.

The rule is checkable, which is the point: **a file under `Model/` may not import AppKit or SwiftUI**,
and `./Scripts/lint.sh` fails when one does. A `Model/` type that a suite cannot build without the
running app is the signal that an effect leaked into the decision layer.

The boundary keeps effects out of decisions: `CalcEngine.evaluate` is handed a finished
`CurrencyRates?` rather than reaching for one, which is what keeps it Foundation-only and testable.
Confirmation gates live in the coordinator, never in the runner, which is why `ShellCommandRunner`
and `SystemActionRunner` stay testable without a UI while the "are you sure?" step still cannot be bypassed.

Each `PaletteScreen` supplies its selectable rows in visible order. `PaletteState` clamps the
selection to that row count. The shared primitives in `DesignSystem/` and system shims in
`Platform/` may not depend on a feature.

## Local packages

The [root package](../Package.swift) compiles the app sources as a library for indexing and tests.
Only Xcode builds the app entry point, which requires the signed bundle's identity and Info.plist.
Both build systems compile the three helper executables and link the same shared libraries.
`FileIndexing` owns the index format, crawler and queries. `DictationCore` defines the models,
audio segmentation and worker messages. `ProcessIO` handles length-prefixed messages for the
dictation helper and the app's other processes.

Each local package owns its tests. The root manifest points to those same test directories so
SwiftPM and VS Code can run the app and both packages together. The `Tinycast` scheme includes
each package’s test target directly. The root manifest also exposes `TinycastEndToEndTests` for
discovery. Selecting a UI test runs it in Xcode’s [isolated app](testing.md#end-to-end-ui-tests).

- [CalculatorEngine](../Packages/CalculatorEngine/Package.swift) owns evaluation, number formatting,
  clock formatting, the generated tables and localized answers. The app supplies the clock, calendar,
  regional preferences and rate snapshot. It also owns history and network access.
- [SyntaxHighlighting](../Packages/SyntaxHighlighting/Package.swift) returns token kinds and UTF-16
  ranges for a code block. Chat chooses the colours and renders the text.

## Single-owner core

`AppCore.shared` (`App/AppCore.swift`) is a `@MainActor` singleton owning every long-lived thing in the
app: the stores (`AppIndex`, `ClipboardStore`, `SnippetsStore`, `QuicklinkStore`, `CustomCommandStore`,
`FavoritesStore`, `VisibilityStore`, `AliasStore`, `LauncherRankingStore`, `CalculatorHistoryStore`,
`CurrencyRateStore`, `FrequentEmojiStore`, `CalendarStore`), the managers, monitors and clocks
(`ClipboardManager`, the opt-in `ClipboardTextIndexer`, the opt-in `SettingsFileRepository`, the
`SettingsBindingSet` it shares with iCloud Sync,
`HotKeyManager`, `HyperKeyManager`, `RunningAppsMonitor`,
`SnippetKeywordListener`), the shared state
(`AppSettings`, `PaletteState`, `FileSearchSession`, `MenuSearchSession`, `UninstallSession`,
`MeetingClock`), `NotesStore`, the twenty-two feature coordinators (`CloudSyncCoordinator` owns the
opt-in iCloud Sync session) and the
window controllers.

`AppDelegate.applicationDidFinishLaunching` calls `AppCore.shared.start(launchedByUser:)` and nothing
else; the delegate only reads the launch Apple Event to tell a plain open from a login-item or URL
launch. That is the one wiring point, and `start` reads as the app's whole boot sequence in one screen.

**Feature actions live on that feature's coordinator, and a view must never reach past a coordinator
into a store to mutate it.** That is the rule; `AppCore` holds only the closure wiring that connects a
hotkey to a coordinator. Views inject `AppCore` through `@Environment` and use it as the _locator_ for
those coordinators: `core.quicklinkCoordinator.deleteQuicklink(…)` is the shape, and the alternative
is injecting fifteen coordinators separately for no gain. Reading a store off `AppCore` to render it is
fine too; deciding something with one is what the rule forbids. `showNotice`, `confirm`,
`reportFailure`, `showMessage` and `pickVolume` are forwarders on `AppCore` itself, so
`DialogController` and `MessageHUDController` stay single-owned.

New long-lived state belongs on `AppCore`, wired in `load()` when Settings' own process needs it too,
otherwise in `start()`. Do not create a competing singleton: this is a singleton, not a container.

`start(launchedByUser:)` is the main app's boot: `load()` (preferences applied, stores read, hotkey bindings
loaded, nothing registered, tapped or polled), then everything that runs an engine. `startSettings()` is
the Settings process's: `load()` plus its line to the main app. Neither role checks the other's at run
time; the split is the boundary.

Clipboard text recognition runs outside the process. `AppCore` owns the indexer;
the stateless `ClipboardTextWorker` runs one bundled `ClipboardTextHelper` per item, from
`Contents/Helpers`, and reaps it before returning. Vision's and PDFKit's allocations therefore belong
to a process that exits, and the helper (which has no database, clipboard or settings access) is
handed an input path and answers with bounded text down a pipe. Its `thumbnail` mode writes the
clipboard's downscaled image copies, so a full-size decode stays out of the app unless that fails.

Dictation similarly runs its model adapters in a bundled helper, with bounded in-memory audio and
text over pipes. The coordinator keeps microphone capture, UI and insertion in Tinycast; the model
store starts the helper on demand and reaps it after the selected idle delay or a model switch.
`AppCore` owns the audio ducker and starts volume recovery on every launch, even when Dictation is off.

## Entry points and windows

`TinycastLaunch` (`@main`) pins the interface language, then runs `TinycastApp`, which declares
only two `MenuBarExtra` scenes: Tinycast's own item and the
calendar's, each inserted by one preference and independent of the other; everything else visible is
driven imperatively from AppKit. Notes' item and the AI usage gauge are `NSStatusItem`s their
coordinators add and remove (`NotesCoordinator`, `PlanUsageCoordinator`), since a gauge drawn per
read and a menu of hosted rows are AppKit's to own.

- **Command palette**: a borderless floating `NSPanel` (`Palette/PalettePanel.swift`) hosting SwiftUI
  via `NSHostingView`, managed by `PaletteWindowController`. It toggles between a compact bar and the
  full launcher by resizing the window. The controller **solely** owns the frame, resolved once per show
  to a top-left anchor so it grows downward, and the hosting view sets `sizingOptions = []` so SwiftUI
  never drives the window size; without that the hosting view resizes the panel to fit content and the
  top edge drifts on the compact↔expanded swap. The panel auto-dismisses on `windowDidResignKey`,
  unless a modal panel holds key.
  See [features/palette.md](features/palette.md).
- **Settings**: runs in its own process, so its memory leaves when the window closes. See
  [The Settings process](#the-settings-process).
- **Onboarding**: a titled `NSWindow` in `Windows/AppWindowController.swift`, owned by
  `OnboardingCoordinator`. SwiftUI `Window` scenes are unreliable for accessory apps, so this is
  deliberate. Its lifecycle is independent of the palette's in both directions, and it stays accessory
  rather than registering Dock ownership, so closing it can open the palette without an
  activation-policy change stealing focus. Closing is Skip: Get Started and the close button both
  land in the launcher and mark onboarding done, so a quit partway shows it again from the start.
  Settings › General › Welcome guide replays it.
- **Notes**: a persistent, titled, non-activating `NotesPanel` managed by `NotesWindowController`.
  Its height fits the note up to 860pt and AppKit autosaves the frame; its TextKit 2 editor renders
  Markdown over the literal source, switches among local Markdown files and stays visible on focus
  loss. The displayed string is the canonical file source; there is no source/display mapping.
  See [features/notes.md](features/notes.md).
- **AI Chat**: a titled `AppWindowController` window owned by `AIChatCoordinator`: an
  `NSSplitViewController` with a collapsible sidebar of saved chats beside the open conversation, as
  Settings is built. The conversation lives on `AppCore.aiChats`, not the window, so closing it cancels
  nothing. Quick AI is the same feature's palette screen. See [features/ai.md](features/ai.md).
- **The main menu**: shaped by `TinycastApp`'s `.commands`, which rebinds ⌘Q to Close Window for the AI
  Chat window. It is only ever on screen while a titled window is open, so it is those windows' menu
  bar. It must stay declarative. Settings' process declares its own, in `SettingsApp`.
- **Dialogs**: borderless `DialogPanel`s driven by `DialogController`, the app's only presenter for
  confirmations, failure reports and value prompts outside Settings, whose panes ask with SwiftUI's
  sheet-style `confirmationDialog` or `alert`. Presentation is `async`, so nothing blocks the main
  actor, and the presenter refuses a second dialog while one is up; that, not a flag, is what stops a
  held hotkey stacking dialogs.
- **Support**: a titled `AppWindowController` window owned by `SupportCoordinator`, sized to the
  height its content measured. Every route into it (the palette's menu circle, Settings → About, the
  menu bar, the launcher, and the 30-day reminder) lands on `showSupport()`, which is what moves the
  reminder's anchor. See [features/support.md](features/support.md).
- **The camera surfaces**: a borderless, non-activating `CameraPanel` at `.floating`, in two
  shapes over one `CameraSession`: `CameraPreviewController`, owned by `CalendarCoordinator`, gates a
  join and doubles as auto join's confirmation; `CameraCoordinator`, owned by `AppCore`, is the
  standalone `Open Camera` command. See [features/camera.md](features/camera.md) and
  [features/calendar.md](features/calendar.md).
- **HUDs** are separate, because a dialog asks and a HUD reports: `MessageHUDController` (the pill) and
  `VolumeHUDController` (the level box), both over a shared `HUDPresenter` that owns the
  one-at-a-time, auto-dismiss and fade policy. See [ui.md](ui.md#dialogs--hud).

`NSAlert` is never used, and that is load-bearing. Appearance is a setting: `AppCore.applyAppearance()`
assigns `NSApp.appearance` from `AppSettings.appearance`, and `.system` assigns `nil` so AppKit follows
macOS by itself. Nothing else in the app sets an appearance. Animations take the same shape:
`AppCore.applyMotion()` projects `AppSettings.animationsEnabled` into `Motion.isEnabled` and re-points
every live `AnimatedPanel` (see [ui.md](ui.md#non-negotiable-invariants)), and `AppCore.applyIconStyle()`
projects `AppSettings.iconStyle` into `IconCache.style` (see [ui.md](ui.md#icon-pack)).

## Processes

Tinycast is the main app and the processes it starts, and each of those links to the main app alone.

| Process               | Runs                                                              | Lives                                  |
| --------------------- | ----------------------------------------------------------------- | -------------------------------------- |
| Main app              | every engine and every long-lived store                           | launch to quit                         |
| Settings              | this executable again, `--role=settings`                          | while its window is open               |
| Color sampler         | this executable again, `--role=color-sampler`, with AppKit’s picker | one foreground color selection         |
| `ClipboardTextHelper` | text recognition and the thumbnail for one clipboard item         | one item                               |
| `FileIndexHelper`     | the File Search crawl                                             | one crawl                              |
| Tinycast Dictation    | the dictation model adapters, as a helper app with its own bundle | until the idle delay or a model switch |
| An extension          | one installed extension's commands, never a `ProcessRole`         | until `stop` or the idle delay         |

Three rules decide where new work runs:

- **A role is Tinycast.** A `ProcessRole` runs this executable, so it holds Tinycast's privacy grants,
  Keychain items, preferences and `AppPaths`, and only Tinycast's own code runs in one. Code from anyone
  else never runs as a role, so it never holds Tinycast's identity.
- **The main app is the hub.** Only it runs engines. Another process asks it for work and mirrors what it
  knows, and never talks to a third: Settings sends a backup import to the main app rather than running
  it.
- **A process lives as long as its work.** On macOS 27 a long-lived process keeps the pages its freed
  memory used, so work with a large passing peak gets a process that exits when the work ends. A headless
  Swift process also costs about 4 MB before it does anything, so always-on work joins a process that is
  already running rather than starting one of its own.

`ProcessLink.spawn` starts any executable with a typed link on its stdin and stdout, its own frame
limit and, when asked, a pipe for its stderr, and `App/ProcessLink+Role.swift` starts this one as a
role. A role speaks this build's `Codable` types, so
both ends must be one build: `Platform/Processes/LaunchedExecutable.swift` pins the executable's file identity at
launch, and a role never starts once an update or a rebuild has replaced it; Settings then offers a
relaunch.

## The Settings process

Opening Settings starts a second instance of this same executable, `--role=settings`
(`App/ProcessRole.swift`), and closing the window ends it. Process lists show it as Tinycast (Settings)
for as long as the window is open; LaunchServices has no public way to name one process apart from its
bundle, so `Platform/Processes/ProcessDisplayName.swift` sets that name through its SPI, and a macOS without it
keeps plain Tinycast. On macOS 27, malloc keeps freed small blocks dirty, so a view tree
torn down in the main app would never return its pages; a process that exits returns all of them. The
same binary means one identity: preferences, Keychain items, privacy grants and `AppPaths` are shared,
and nothing is copied.

- **Lifecycle.** `SettingsCoordinator` keeps its API. In the main app it fronts a
  `SettingsProcessController`, which spawns the child with `ProcessLink.spawn` (stdin and stdout pipes,
  `Platform/Processes/ProcessLink.swift`, framed by `Sources/ProcessIO/PipeFraming.swift`) and serves it. In the child it
  fronts the `SettingsWindowController`. The child's `SettingsApp` carries the menus, sets `.regular`
  before any window exists, and ends on the window's close or on the main app's end of stream. On
  close, Settings sends pending edits and waits asynchronously for the main app to acknowledge them.
  It exits after one second if the peer stalls. The main app reopens Settings when an outstanding
  show request reaches a closing process.
- **Focus.** macOS lets only the app the user just addressed bring another forward, so the child asks
  (`.activate`) once its window is up and the main app calls `activate(from:)`.
- **State.** The main app owns shortcut writes, deletion of launcher items and their cross-store
  references, and backup work. Settings asks for those changes and reads the resulting state through
  the mirror. The live clipboard database opens only in the main app. For other preferences,
  `App/SharedStateMirror.swift` sends
  Settings' pending defaults edits to the main app, which orders them with its own edits and
  acknowledges the resulting values. Dictionary edits merge by entry. Scalar values and encoded
  collections are atomic. Settings reapplies later unacknowledged edits when a value arrives, so a
  pane keeps the user's latest input while the main app catches up. Each process writes the
  resulting values into its defaults before its stores reload, since cfprefsd delivers writes late.
  Quicklinks, chat presets, custom quick actions, the login item and the learning stores (ranking,
  frequent emoji, calculator history) are domains, re-read whole; the ranking's write settles before the
  peer is told. A store a pane writes outside defaults must be a `SharedDomain`, or the main app writes
  its stale copy back; `AppCore` binds every case in a switch, so a new one fails to build until both
  roles can re-read it.
  Every `reload()` assigns only what differs, so side effects still run from the main app's `track` sinks,
  and `AppSettings.reload()` switches over every `AppSettingsKey`, so a new key fails to build until it
  is adopted.
- **Work only the main app can do** goes as a `SettingsAction`: the palette editors, rooms, running a
  layout, iCloud Sync, the file index, dictation models, the settings file, updates and Support. MCP
  edits, authentication, backup operations and an extension's settings use the same request and reply
  lifecycle. Losing the
  connection finishes all pending requests. Status comes back as `MainAppStatus`, rebuilt under
  observation and sent when it changes. While the log is visible, Developer Mode requests the
  selected run's current standard error. Panes use `MainAppLink` for both.
- **Shortcut recording** pauses the main app's engines through `HotKeyManager.isRecordingInSettings`; the
  child's own `HotKeyManager` is loaded but never activated, so it registers nothing.

## Observation

35 types are `@MainActor @Observable`. Nothing uses `ObservableObject` or `@Published`, and views read
state through `@Environment` rather than `@EnvironmentObject`.

Three things about this model are easy to get wrong:

- **`@ObservationIgnored` on memo caches** and lazily-built collaborators. Without it, reading a memo
  registers a dependency and the view re-renders on its own cache fill. `AppCore`'s coordinators are all
  `@ObservationIgnored private(set) lazy` for this reason.
- **Never annotate `@Environment` with a type** for an `@Observable` value. The macro resolves the
  keyless overload by type, and an explicit annotation changes which overload is chosen.
- **The compiler cannot see a missed injection site.** A view reading `@Environment(AppSettings.self)`
  from a hierarchy nobody injected into compiles fine and traps at runtime, so check the injection when
  adding a hosting view.

`AppCore.track` is the pattern for reacting to a settings change outside a view.
`withObservationTracking`'s `onChange` is a **willSet** hook (it fires before the write lands and is
one-shot), so the closure defers the re-read into a `Task` and re-arms the tracking there. Both halves
are required; removing the `Task` reads the old value.

## Concurrency

The target builds in **Swift 6 language mode**, so data-race violations are hard errors. Almost
everything is `@MainActor`; cross-actor model types are `Sendable`. Heavy and IO-bound work (the app
scan, image decode, the settings-pane scan, shell execution, the FX rate fetch) is pushed off-main as
`nonisolated static` functions driven by `Task.detached`. There is exactly one actor, deliberately.

House idioms for the sharp edges:

- Block-observer lifetimes go through the RAII `NotificationToken` (`Platform/NotificationToken.swift`)
  rather than removal in a `deinit`.
- `ClipboardStore` uses `isolated deinit` for its SQLite teardown.
- Raw Carbon and C pointers are decoded to plain values before crossing into actor code (see
  `hotKeyCarbonEventHandler`).
- `HealthTicker` (`Platform/HealthTicker.swift`) is the one shared timer for periodic health checks, so
  the event taps do not each own one.

## The tree

Start with the feature in `Tinycast/Features/`. Small features such as Apple Shortcuts stay flat.
Chat, plan usage, layouts and rooms each keep their own models and UI together.

```
Tinycast/
  App/              @main, AppDelegate, AppCore (the composition root), ProcessRole, SettingsApp,
                    SharedStateMirror
  DesignSystem/     Theme (the token source), KeyCapChip, SymbolImage,
                    GlassEffectView, PopoverMenu, SettingsComponents, Scrolling/, Interaction/
  Platform/         system shims and shared utilities, including Files/, Images/, Input/,
                    Localization/, Permissions/, Processes/ and Compression/
  Resources/        the string catalogs, emoji keyword tables and NowPlaying.js
  Palette/          the palette shell: PalettePanel, PaletteWindowController, RootPaletteView,
                    the PaletteScreen protocol, PaletteCoordinator, PaletteState, PaletteMode
  Windows/          the non-palette AppKit surfaces: AppWindowController, Dialog/, HUD/, About/
  tinycast.icon/    the app icon
  Assets.xcassets/  bundled image sets
  Features/
    AI/             Chat/, Markdown/, PlanUsage/, Providers/, Settings/ and Tools/
    Calculator/     palette, history, preferences and exchange-rate fetching
    Clipboard/      Model/, Service/, UI/ and Settings/
    Extensions/     Model/, Service/, UI/ and Settings/
    WindowManagement/
                    shared placement and window access, Layouts/ and Rooms/
    …               one directory per feature
    Settings/       the Settings shell only: SettingsCoordinator, its window and process controllers,
                    the main app link, the root/sidebar/detail views, the chrome,
                    navigation types, SettingsTab, AppSettings, AppSettingsKey, the settings file
                    (Model/, Service/, SettingsFileSchema), and Panes/ for cross-feature settings
Helpers/            ClipboardTextHelper/, DictationHelper/ and FileIndexHelper/
Sources/            DictationCore/, FileIndexing/ and ProcessIO/
Packages/
  CalculatorEngine/    Package.swift, Sources/CalculatorEngine/, Tests/CalculatorEngineTests/
  SyntaxHighlighting/  Package.swift, Sources/SyntaxHighlighting/, Tests/SyntaxHighlightingTests/
Tests/
  TinycastTests/
    Features/       one folder per feature, with subfolders for larger areas
    App/            app composition and shared state
    DesignSystem/   shared controls, appearance and keyboard focus
    Migrations/     tests removed with their migration
    Palette/        palette shell, selection and navigation
    Platform/       system services and helpers
    Support/        shared test utilities
    Fixtures/       bundled test inputs
  TinycastEndToEndTests/
    Calculator/     history deletion, cancellation and persistence
    CustomCommands/ argument entry, confirmation, execution and output
    DeepLinks/      cold launch, repeated opens and input consent
    Dictionary/     local lookups and keyboard navigation
    Emoji/          search, pinning and skin tone rendering
    Extensions/     launcher fields for a developer extension
    Notes/          empty state, editing, formatting, switching and cancelling Trash
    Onboarding/     first-run navigation, completion and relaunch
    Palette/        selection, visibility, favorites, menus, Escape and Pop to Root Search
    Quicklinks/     link creation, inline fields and option menus
    Snippets/       template editing, expansion into Notes, rename and deletion
    Support/        isolated launches, keyboard actions and Xcode test selection
Scripts/            data generation, packaging, linting and formatting
```

Each helper has its own executable target. A new file under `Helpers/DictationHelper/`, for example,
goes into the dictation helper alone. Put code shared by the app and helper in the relevant library.

Every `SettingsTab` maps to one `…SettingsView`, and each is a stock `Form` with
`.formStyle(.grouped)` (see [ui.md](ui.md#settings)). A pane lives with its feature; only a pane no
feature owns (General, Navigation, Permissions) lives in `Settings/Panes/`. The four launcher-category panes
(Applications, System Settings, System Actions, Commands) are thin wrappers over the shared
`LauncherItemsSection`; Apple Shortcuts pairs its feature switch with the same `LauncherItemsList`.

`SettingsTab` and `SettingsSection` both identify by the case itself, never by an index. A selectable
`List` flattens section and row IDs into one namespace, so overlapping `Int` IDs make SwiftUI drop
whole sidebar groups; `SettingsHistoryTests` pins the two namespaces apart.
