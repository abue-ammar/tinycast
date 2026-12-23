# Engineering standards

Use these conventions alongside the [project invariants](../AGENTS.md#non-negotiables) and
[required checks](testing.md#definition-of-done). If code and documentation disagree, check the
affected behavior, tests and supported platforms before changing either.

## Posture

Tinycast supports macOS 26 and later, with macOS 27 strongly preferred. Use Swift 6 with complete
strict concurrency checking. Prefer modern Apple APIs such as Observation and `SMAppService`.
Check the SDK and compiler used locally and in CI. Guard newer APIs where necessary to keep
macOS 26 working.

Treat deprecated APIs as defects. Replace them in the code you touch when the successor supports
the required behavior. Keep an older call only where a supported system still needs it. Delete
obsolete wrappers once callers have migrated. Do not add speculative compatibility layers.

Carbon has two deliberate capability-gap uses. The global hotkey engine uses `RegisterEventHotKey`
because nothing modern can register a system-wide chord, and `CGEventTap` cannot see a lone modifier
press. `InputSourceSwitcher` uses HIToolbox's TIS APIs because they remain the public mechanism for
enumerating and selecting keyboard input sources. Neither use is inertia, and raw C pointers never
cross an asynchronous actor boundary.

Private SPI is a last resort for a capability no public API offers. Each is bound with `dlsym` in the
one file that uses it, so a macOS without it falls back instead of crashing. SPI that changes a macOS
setting runs only when the user asks and can be reversed: Bluetooth power, the Hyper Key remap, and
`SpotlightShortcut`, which turns off Spotlight's shortcut only through onboarding's Replace Spotlight.

## Architecture and feature organization

Full detail in [architecture.md](architecture.md); the rules a new feature has to satisfy:

- **One folder per feature** under `Tinycast/Features/<Name>/`. Keep small features flat and group
  larger ones by function, such as `AI/Chat/` and `AI/PlanUsage/`. Within a feature, use `Model/`
  for decisions, `Service/` for effects, `UI/` for views and coordinators, and `Settings/` for panes
  when these divisions help navigation.
- A component that can build and run its tests independently can live under `Packages/`. Keep the
  public API limited to what callers use. The app owns the UI, lifecycle and system access.
- **`Model/` may not import AppKit or SwiftUI.** Everything from the environment is injected: the clock,
  the filesystem, the home directory, the rates table. This is the enforced rule below.
- Follow the [ownership and startup rules](architecture.md#single-owner-core). Keep state with
  the feature that controls its lifetime. Wire app-wide dependencies in `AppCore`.
- A Settings pane lives with its feature. Only a pane no feature owns lives in `Settings/Panes/`.
- Shared visual primitives go in `DesignSystem/`, system shims in `Platform/`. Neither may depend on a
  feature.

Feature work reaches the app through a **coordinator**, called by `AppCore` and by views via
`@Environment`. Confirmation gates live in the coordinator, never in the runner, which is what lets
`ShellCommandRunner` and `SystemActionRunner` stay testable without a UI while the "are you sure?" step
remains unbypassable.

## Naming

A type's suffix says what it _is_. **Semantic correctness comes first**: pick the suffix that names the
responsibility honestly, and add a row here when none of them does. Do not rename a well-named type to
fit the table.

| Suffix        | Means                                                                         |
| ------------- | ----------------------------------------------------------------------------- |
| `Store`       | Owns persisted state and publishes it                                         |
| `Repository`  | File semantics a `Store` does not imply: conflict detection, revision checks  |
| `Coordinator` | A feature's action surface, called by `AppCore` and the palette               |
| `Controller`  | Owns one AppKit window or surface                                             |
| `Presenter`   | Owns presentation policy across surfaces: one-at-a-time, auto-dismiss, fade   |
| `Manager`     | Owns a subsystem's lifecycle _and_ its policy; started from `AppCore.start()` |
| `Service`     | A stateless capability other types call                                       |
| `Provider`    | Supplies values on demand, owning no policy about their use                   |
| `Monitor`     | Watches an external stream and reports changes; owns no policy                |
| `Scanner`     | Reads the filesystem or system state to produce candidates                    |
| `Runner`      | Performs one effectful operation on request                                   |
| `Scheduler`   | Repeats work on a timer whose tolerance lets macOS coalesce the wake          |
| `Launcher`    | An `NSWorkspace.open` wrapper specifically                                    |
| `Center`      | The Carbon registration layer specifically                                    |
| `Access`      | One surface's raw platform reads, shared so its walkers cannot disagree       |
| `Session`     | Transient state for one in-progress interaction                               |
| `State`       | Shared observable state that persists nothing itself                          |
| `Catalog`     | Pure static namespace over a built-in list                                    |
| `Index`       | A searchable collection, rebuilt as its inputs change                         |
| `Engine`      | A pure evaluator: input → output                                              |
| `Lexer`       | Splits text into classified token ranges in one pass; never rejects input     |
| `Policy`      | A pure decision: no state, no effects                                         |
| `Remapper`    | Keeps one HID key mapping on every matching device, including later arrivals  |
| `Lock`        | Holds a cross-process exclusive claim that the kernel frees on exit           |
| `Link`        | One process's typed line to another of this app's processes                   |
| `Mirror`      | Keeps two processes' copies of shared state in step                           |

Use `Manager` for a type that owns both lifecycle and policy. For example, `ClipboardManager` owns
polling, capture policy and the paste handshake. `HotKeyManager` persists bindings and drives Carbon
registration and double-tap dispatch. Check whether `Store`, `Monitor` or `Coordinator` describes
the responsibility more precisely.

`Registry` and `ViewModel` are retired: a static table is a `Catalog`, shared app state is a `State`.
SwiftUI-layer names (`View`, `Screen`, `Card`, `Row`, `Sheet`) are a separate vocabulary and are not
governed by this table.

### Files

- One top-level type per file, named for it. A `View` file is named for its view; a namespace `enum` for
  the namespace.
- Private nested helpers are free to be named for their job; the table governs top-level types only.
- `*.generated.swift` is emitted by a script in `Scripts/` and never hand-edited.

## Swift style

Match the surrounding code. Beyond that:

- **Early returns over nesting.** A `guard` at the top beats an `if` wrapping the body.
- `let` unless mutation is needed. No abbreviations in names: `index`, not `idx`.
- Use names that make the purpose of a value or operation clear. Split functions when their
  responsibilities can be understood and tested separately.
- Keep views declarative. Put business decisions in the feature's existing model, store or
  coordinator. Keep transient presentation state local to the view.
- Prefer composition over a long `body`. Extract a subview before extracting a `@ViewBuilder` helper.
- Errors surface through `DialogController` (something the user must acknowledge) or
  `MessageHUDController` (something transient). Never a `print`, never a silent `try?` on a path the user
  cares about.
- Diagnostics go through `Logger` with a per-subsystem category, and timings through
  `Platform/Signposts.swift`. Neither is a substitute for the other.
- Remove code made obsolete by the change after checking callers, stored data and supported systems.

## Concurrency and lifetime

- Keep UI and app state on `@MainActor`. Use synchronous calls for short operations. Preserve callback
  return values and event ordering. The project and packages leave default isolation unchanged.
- Prefer structured concurrency when work is asynchronous. Move blocking I/O and expensive computation
  off the main actor. Prefer `@concurrent` for an async function that must leave its caller's actor.
  Reserve `Task.detached` for independent work with explicit lifetime and cancellation handling.
- Prefer the owner's existing isolation. Introduce a dedicated actor only when concurrent access
  to mutable state requires independent isolation. Avoid unnecessary actor hops and preserve event
  ordering across suspension points.
- Use `Sendable` for model values shared across isolation boundaries and `sending` for exclusive
  ownership transfer. Protect small shared state with `Mutex`, which the compiler can check, before
  reaching for `@unchecked Sendable` or `nonisolated(unsafe)`. Use those only with a written reason,
  and never for convenience.
- Prefer compiler-enforced actor isolation. Use `MainActor.assumeIsolated` only when a synchronous
  callback guarantees main-actor execution and that guarantee cannot be expressed statically.
  Document the guarantee.
- Long-lived service tasks are stored and cancelled in `stop()` or `deinit`; SwiftUI `.task` follows
  the view lifetime. Every long-lived task has an owner and teardown.
- Cancellation is cooperative. Propagate it to detached or callback-backed work owned by the caller;
  do not swallow `CancellationError` as an ordinary failure or cancel shared work for one waiter.
- An `await` permits state to change. Before applying a result that can become obsolete, revalidate
  cancellation, operation identity and destination after suspension and at the mutation boundary.
- A continuation completes exactly once across success, failure and cancellation. Handle cancellation
  without leaving a waiter suspended, resuming twice or leaking owned producer work.
- Block observers go through the RAII `NotificationToken` (`Platform/NotificationToken.swift`), not a
  bare `addObserver` plus removal in `deinit`.
- A child process is started with `runObservingExit()` (`Platform/Processes/ProcessExit.swift`) and awaited
  through the `ProcessExit` it returns, never `waitUntilExit()`: that spins the calling thread's run
  loop, which on a GCD thread can miss the exit and block forever.
- Use `[weak self]` where a closure or task would form a cycle or retain its owner beyond the intended
  lifetime. Strong capture is valid for intentional bounded work; `[unowned self]` needs a guaranteed
  lifetime. Unwrapping weak `self` before a long suspension still retains it until the work finishes.
- `DispatchQueue.main.async` is not a fix for an ordering problem. If order matters, make it explicit.
- `ClipboardStore` uses `isolated deinit` for its SQLite teardown: the idiom to copy for a resource that
  must be torn down on its actor.

Two gotchas worth knowing before they cost an afternoon:

- **`withObservationTracking`'s `onChange` is a willSet hook.** It fires _before_ the write lands, so a
  re-read must be deferred into a `Task`, which is also where the tracking is re-armed, since the
  closure is one-shot. `AppCore` has one helper for this, `track`: reuse it there instead of writing
  another loop. Elsewhere prefer `for await` over `Observations` in an owned, cancelled task. It yields
  the current value first, then the latest value after each change, so quick writes can merge into one.
  Keep `withObservationTracking` where the first read must be synchronous.
- **A signpost interval leaks if the wrapped work throws.** The `.end` emit is skipped on the throw path
  unless it is in a `defer`. `Signposts.interval` already does this.

### Observation

Use `@Observable` for UI state rather than `ObservableObject` or `@Published`:

- `@ObservationIgnored` on memo caches and lazily-built collaborators. Without it, reading a memo
  registers a dependency and the view re-renders on its own cache fill.
- Never write a type annotation on `@Environment` for an `@Observable` type; the macro resolves the
  keyless overload by type, and an annotation changes which overload is chosen.
- **The compiler is blind to a missed injection site.** A view reading `@Environment(AppSettings.self)`
  from a hierarchy nobody injected into compiles and traps at runtime, so check the injection when adding
  a new hosting view.
- `swiftc -parse` does not expand macros. Use `-typecheck` when checking an `@Observable` type standalone.

## Performance and memory

- **Memory.** Aim for about 100 MB of RAM or less with Extensions off. With Extensions on, usage
  varies by workload. For 30–40 installed extensions, the rough target is under 350 MB total. Keep
  memory as low as possible after the palette closes, ideally back at baseline.
- Keep launch work small. Defer optional work until first use when possible. Preserve the order of
  startup operations that depend on one another.
- Avoid repeated work on the palette's summon and render paths.
- Release resources when their owner stops. Check callbacks and long-lived tasks for retain cycles.

Beyond that:

- **Measure before optimising, and measure before caching.** The app already caches what should be
  cached; a new cache needs a number, not an intuition. [testing.md](testing.md) has the recipes.
- Avoid repeated work and needless allocation in loops that run per keystroke or per row.
- Prefer a cheaper data structure to a cache over an expensive one.
- Do not add an abstraction to make something faster later.

## Simplicity and maintainability

- Prefer the simplest correct solution. Keep unrelated cleanup out of the change.
- Add an abstraction when it reduces complexity or makes a real effect testable. A single conformer
  can be enough for a useful protocol.
- Preserve behavior outside the request, including compatibility with existing data and supported
  versions of macOS.

## Comments

Prefer one-line comments under 100 characters. Explain constraints or invariants a reader cannot
infer from the code. Use multiple lines only when needed to document a public contract or safety
requirement. Keep useful explanations accurate as the code changes. Avoid narrating the code or
its change history.

## Accessibility

Every custom control carries a label and the traits that describe it. The palette is an entirely custom
control surface, so nothing comes for free: a row, a keycap chip, a footer pill and a dialog button all
need saying explicitly. Adding it as the view is written costs a line; retrofitting it costs a rewrite.

A label on a stack lands on each child, so a labelled stack is made one element first with
`.accessibilityElement(children:)`. Inside `.textSelection(.enabled)` a `Text` given a label is an
AppKit element whose label lookup calls itself until the stack overflows (the crash in #1860).

## Localization

Tinycast ships English plus German, Spanish, French, Japanese, Korean, Portuguese, Russian and
Simplified Chinese. App strings live in `Tinycast/Resources/Localizable.xcstrings`. Calculator
answers use the engine's own `Resources/Localizable.xcstrings` and `String(localized:bundle:)`
with `.module`. Run `./Scripts/sync-strings.sh` to update both catalogs from the compiler's extracted
keys. The six privacy prompts live in `InfoPlist.xcstrings`, keyed by their `Info.plist` key.

- **SwiftUI's own initializers localize literals already**: `Text("…")`, `Button("…")`, `.help("…")`
  and the rest take a `LocalizedStringKey`. A `String` _variable_ passed to them is shown verbatim, so
  the place that wrote the English is the place that localizes it.
- **A view that only ever labels takes `LocalizedStringResource`**, so its callers pass plain literals
  and the compiler still extracts them: `SettingsRowTitle`, `SettingsAnchor`, `SettingsSearchEntry`,
  `FormRow`, `FeatureSwitchSection`, `SettingsEditorHeader`, `SettingsFilterField`.
- **A `LocalizedStringResource` becomes a `String` through `resolved()`**, never `String(localized:)`:
  that overload can skip the bundle's string-table cache and reparse the whole table on every call.
- **Everything that also carries runtime text keeps `String`**, and its literal callers write
  `String(localized: "…")`: dialogs, HUD messages, `PopoverMenuItem`, AppKit menus and windows,
  `LocalizedError`, and every model `title`. `Model/` files use it too; it is Foundation.
- **One sentence is one literal.** Never assemble one with `+` or from localized fragments: the
  translation has to be free to reorder it. A long one is a `"""` literal with `\` continuations.
  Interpolate data (a name, a count), never a phrase.
- **A count is one interpolated string** (`"\(count) items"`) with plural variations in the catalog, never
  a `== 1 ?` branch.
- **Not language, not in the catalog**: glyphs, separators and samples are `Text(verbatim:)`.
- **Never localized**: anything from macOS or the user (app and pane names, user content) and
  persisted formats, identifiers, log text, prompts sent to a model, and what the calculator parses.
- **Tinycast's own command names are translated and stay findable in English**: `CommandID`,
  `SystemAction` and `WindowCommand` keep their English source as `englishName`, which the launcher
  indexes as an alternate title.

On a fresh installation, Tinycast selects the Mac's primary language if supported, otherwise English,
and saves that choice before any localization lookup. It does not keep following the Mac's language.
Settings › General › Language writes the same per-app `AppleLanguages` key as System Settings ›
Language & Region › Applications, and it applies on relaunch. An empty or unshipped stored list still
launches in English. Because that key also changes
`Locale.preferredLanguages` for this process, anything that indexes what the user _types_ (app
names, emoji keywords) reads macOS's own list through `SystemLanguages.preferred` instead.

## What is actually checked

The required checks live in [testing.md](testing.md#definition-of-done). Use your judgment for
anything else and explain the decision in the PR if the reason is unclear.
