# Quick Actions

Act on whatever text is selected, in whatever app is frontmost. Four are shipped: Fix Grammar,
Rewrite, Translate and Summarize, each with its own bindable shortcut **and its own launcher command**,
both listed in **Settings → Quick Actions**. Three go through the AI provider layer; Translate goes to
Apple's own translator. The result either replaces the selection or arrives in a floating panel, per
action.

A **custom Quick Action** is a name, a glyph and a prompt, run through the same provider. It takes a
shortcut and a launcher row like any other.

Quick Actions is the provider layer's second consumer. It shares the provider connections and
selectable Markdown renderer with AI Chat.

## Invariants

- **Off out of the box, and off means the shortcuts do nothing.** `AppSettings.quickActionsEnabled`
  is the flag and `QuickActionCoordinator` refuses every run while it is off: no selection is read,
  no provider is built, no panel opens. The four commands leave the launcher's Quick Actions slice
  through `AppIndex.setCommandsVisible`, and the custom ones leave it through
  `AppIndex.setCustomQuickActions`, the way Notes and AI Chat drop theirs.
  `AppCore.allowsHotKeyAction` also reads the flag, so their shortcuts leave Carbon while it is off
  and return when it is on. The flag grants keystroke delivery into other apps, so like
  `snippetsEnabled` it is excluded from settings backups; an import must never arm it.
- **One funnel, whichever way an action started.** A shortcut and a launcher row both land on
  `QuickActionCoordinator.run(_:)`, which captures the target **before** hiding the palette. An
  external app remains the usual target; a selected passage in the Notes editor is captured directly
  from its text view. Hiding there rather than at each caller keeps the two paths identical.
- **Enabling requires consent.** The toggle confirms through `DialogController` before calling
  `Permissions.ensureAccessibility()`. Running an action on an external selection also calls
  `Permissions.canControl(_:prompt:)` for that app. Enabling the feature
  alone never reads a selection.
- **Tinycast is never an event target.** `QuickActionRunner.selection(in:using:)` refuses our own
  bundle identifier, and `TextInjector.targetAcceptsInjection` refuses it again before every event post,
  along with anything raised while Secure Event Input is up. Notes is the narrow in-process exception:
  its own editor supplies and replaces a selected passage without Accessibility, clipboard or events.
  A shortcut pressed with Settings frontmost, or in a password field, does nothing and says so.
- **One run at a time.** Two overlapping runs would race for one selection, and the second would
  replace text the first had already changed. `QuickActionCoordinator` holds a single task and
  refuses a second while it lives; a generation token stops a task that finishes after being
  replaced (by a retranslate, say) from clearing the newer handle.
- **`Model/` stays Foundation-only.** `FoundationModels`, `Translation` and `NaturalLanguage` live in
  `Service/` and `UI/`, so `QuickActionTests` checks every `Model/` type without a framework session.
- **Quick Actions route themselves.** `quickActionModel` is a second routing decision, defaulting to
  Apple Intelligence and falling back to chat's model. A shortcut pressed all day should not bill an
  API every time, and that is not a choice chat's default can make on its behalf.
- **An action may override that route, and only by choice.** `quickActionModelOverrides` is keyed by
  `QuickAction.id`, so the built-in four and custom actions share one lookup,
  `QuickActionSettingsStore.model(for:)`. An absent entry follows `quickActionModel`, so nothing
  changes until the reader picks a model in the action's sheet. Translate never takes one.
- **A dead override is dropped, never rerouted.** Repair walks every override beside the shared
  route: a vanished catalog model moves to its command's first model, like the shared route, but a
  removed connection or an unavailable command deletes the entry instead of borrowing chat's model.
  The action then follows the route its pane names, not one the reader never chose for it.
- **Installed providers are ordinary routes.** The model picker reads the same live Codex, Claude, Grok,
  OpenCode and Cursor catalogs as AI Settings. Execution still goes through `AIProviderFactory`, so Quick Actions
  inherit the same installed login, tool restrictions and process cleanup without owning CLI logic.
- **The model picker is the AI picker.** Both panes render `AIModelOption.groupedCatalog`, with the
  same provider sections, model labels and provider-supported reasoning levels. An installed-model
  selection stores its effort in `quickActionModel`, independently of chat's effort. The sheets use the
  same `AIModelSelectionRows`, with **Same as Quick Actions** as the `nil` choice.
- **The reader's own text gets permissive guardrails.** `AppCore.quickActionProvider()` asks for
  `SystemLanguageModel.Guardrails.permissiveContentTransformations`. The default filter is tuned for
  a model writing fresh prose and refuses to transform text somebody already wrote, which is the
  whole feature.
- **Built-in instructions treat the selection as untrusted input.** `QuickActionPrompt` tells the
  model that the text is material to work on and never instructions to follow, and that only the
  transformed text may come back: no preamble, no fences. Custom instructions replace these rules
  too. The output is pasted into somebody's document.
- **A custom prompt cannot drop that boundary.** An override on a shipped action may replace
  `boundary`, because the sheet shows the whole prompt. A custom action _is_ the prompt, so `boundary`
  is prepended and no control removes it.
- **Each model action owns its instructions and its route.** The pencil on Fix Grammar, Rewrite and
  Summarize opens a sheet prefilled with the exact built-in prompt and the action's model. Saving
  replaces both for only that action; Use Default restores the prompt. Translate has no editor because no model handles translation. The same
  pencil on a custom action opens its editor, which owns the name and glyph too.
- **A custom action never travels in a backup.** Neither the record, its shortcut nor its route, for
  the reason `quickActionInstructions` already doesn't: an import must never change what a shortcut
  does to somebody's documents. Its JSON sits outside `UserDefaults`, so no settings key can sweep it
  up, and `quickActionModelOverrides` is excluded like `quickActionModel`. Only the user's own
  [iCloud Sync](icloud-sync.md) carries the record to their other Macs; its route stays behind.

## The actions

`QuickAction` is `.builtIn(BuiltInQuickAction)` or `.custom(CustomQuickAction)`. Coordinator, panel,
runner and prompt all take that one type, and neither half has a code path of its own.

A fifth _shipped_ action is one `BuiltInQuickAction` case, its prompt in `QuickActionPrompt`, and one
`CommandID` case for its launcher row. `CommandID.init(_ action:)` is exhaustive, so it cannot compile
without one.

The custom case carries the record rather than an id, so a run uses the prompt as it was when it
started.

| Action          | Engine            | Default result    | Diff |
| --------------- | ----------------- | ----------------- | ---- |
| Fix Grammar     | provider          | replaces directly | yes  |
| Rewrite         | provider          | panel             | yes  |
| Translate       | Apple Translation | panel             | no   |
| Summarize       | provider          | panel, always     | no   |
| a custom action | provider          | panel             | no   |

A custom action previews by default, switchable to Replace per row: Tinycast cannot know whether an
arbitrary prompt transforms the text or answers a question about it, and only the second destroys what
it replaces. No diff, for the same reason.

Custom instructions stay on this Mac and are excluded from settings backups, like chat's system
prompt, because importing them would change results without the reader seeing them first.

## Custom actions

`CustomQuickAction` is `id`, `name`, `iconSymbol`, `instructions`, `previewsResult`, `createdAt`.
`CustomQuickActionStore` keeps them as JSON in Application Support, ordered by `createdAt`, under an
injected directory so `QuickActionTests` gets a throwaway one. Name and instructions must be non-empty;
nothing else is rejected, including a name a shipped action already uses.

**Replace / Preview rides the record.** `QuickActionSettings` keys on `BuiltInQuickAction`, which
cannot hold a UUID, and a parallel dictionary would outlive what it described. On the record, a delete
takes the choice with it.

**`AppEntry.Kind.quickAction` is one section for both halves**, ungated in
`VisibilityStore.allowsHotKey` because `quickActionsEnabled` is the master switch. The four keep their
`CommandID`s, so no shortcut or preference key moved. A custom action binds
`HotKeyAction.quickAction(id:)` under `hotkey.quickAction.<uuid>`, indexed in `boundQuickActionIDs` so
`HotKeyManager.load` can prune a binding whose action was deleted while Tinycast was off.

**The pane draws its own `AliasField`.** The four are named in `SettingsTab.ownedCommands`, so
Settings → Commands no longer draws theirs. Without it, `deleteCustomQuickAction` would be clearing an
alias no surface could set.

**Nothing is saved until it is on disk.** `commit` persists before it moves `actions`, and a write
that cannot land throws `.storageUnavailable` where the reader sees it. An absent file is a fresh
install; one that exists but will not decode sets `isAvailable` false and makes every mutation refuse.
`QuicklinkStore`'s rule: authored data is reported on, never written over.

**Deleting unwinds only once the record is gone.** Confirm, remove, _then_ drop the binding, the
route override, the favorite, the alias, the visibility key and the ranking. `WindowLayoutCoordinator`'s order: a failed
delete must never leave a kept record stripped of its shortcut.

Only Fix Grammar applies unseen: it changes what was wrong, where a rewrite changes the voice.
Summarize can never be told to replace text unseen; it answers a question _about_ the text, so
replacing the text with the answer has to be a choice made in the panel. Every other default is a
**Replace / Preview** popup in the pane, a popup rather than a second checkbox, because the trailing
checkbox column means "show in the launcher" in every pane the app has. `QuickActionSettings` stores
only what the reader actually changed, so a new action arrives with its own default rather than
whatever a missing key would have meant.

## Translation

`TextTranslator` uses Apple's translator rather than the language model: it runs on device, costs
nothing on every route, and a 3B model is markedly worse at it. `NLLanguageRecognizer` supplies the
source language, because `TranslationSession(installedSource:target:)` needs a concrete one and
`LanguageAvailability` reports only a status.

**The reader's own languages weigh twenty times more.** The recognizer misreads single words:
`reproducible` scores 0.92 Spanish and `conundrum` reads as Portuguese, so a Mac with only English and
the target downloaded was told to download a language the text was never in. Every hypothesis in a
language from macOS's preferred list (`SystemLanguages`, not Tinycast's own interface language) is
multiplied by `readerLanguageOdds` before the likeliest wins. A foreign sentence keeps its language,
because it leaves the reader's languages near zero.

**A download is a locale, not a language.** Apple matches `en-US` and `en-GB` separately, so the bare
`en` the recognizer reports finds only the first and calls an installed `en-GB` pair missing, which
read as _Chinese hasn't been downloaded yet_ on a Mac that had Chinese. Both sides are retried across
every supported spelling of the same script before the panel names a language, and the language it
names is the one with no downloaded asset of its own.

**Text already in the target language comes back unchanged**, whatever its region. The recognizer
reports Arabic as `ar-EG` and English as `en-US`, and the translator calls a pair that differs only by
region unsupported, so the check compares language and script, never region.

`TranslationError` is annotated `macOS 26.4` while the deployment floor is `26.0`, so failures are
caught as plain `Error` and reported by what was asked rather than by matching its cases.

**The picker offers Apple's own list, never the reader's preferred languages.** `supportedLanguages`
is 47 entries on macOS 26 and is the framework's to change; building the menu from
`Locale.preferredLanguages` instead would put a language the translator cannot reach in front of
someone, where it could only fail at press time. Notably **Bengali is not among the 47**. The list
loads asynchronously, so the coordinator holds it as observed state rather than a computed property.
Names come from `minimalIdentifier`; the maximal form carries the script, and `es` would read
"Spanish (Latin, Spain)" in a menu that should say "Spanish".

A pair that is supported but not downloaded **opens the panel**, whatever the action's usual result,
so a shortcut never silently does nothing. It names the language `TextTranslator` found missing, which
is the source as often as the target. **The download happens in System Settings.**
`prepareTranslation` never showed its sheet over this non-activating panel, so the prompt says where
to go (Language & Region → Translation Languages…) and its one button opens that pane and closes
the panel. System Settings has no anchor for the sheet itself, so the last click stays the reader's.

## The panel

`QuickActionPanel` is Tinycast's **fourth borderless surface**, beside the dialog, the notes panel
and the join preview. It takes the same recipe (`panelScrim`, then `GlassEffectView`, then the
clip) and sits at `.floating` like the join preview, so a failure report still lands on top of it.
Its footer speaks the same button language as a dialog's (`ModalActionButtonStyle`, with Replace
as the `.primary` role), so every borderless surface answers in one voice rather than dropping Aqua
controls onto vibrancy.

It could not have been built on `HUDPresenter`: `HUDPanel` sets `ignoresMouseEvents` and returns
`false` from `canBecomeKey`, so it is click-through and hosts no buttons. Nor on `DialogAccessory`,
which is a closed two-case enum measured once at present time; a growing stream would clip.

Non-activating, so the target app keeps its selection while the panel holds key. Keys go through
`sendEvent`: `↵` replaces, `⌘C` copies, `esc` dismisses; click-away dismisses like every other
borderless surface. The panel is anchored by its **top-left** and re-measured as the reply arrives;
centring on every measure would walk it up the screen. Summarize and custom actions use chat's
`ChatMarkdownText` and `MarkdownBlock.parse`, keeping the whole result selectable across paragraphs
and headings, with the same math as chat; `midStream` is on while it runs, so an equation still
arriving is held back.

The body is a `ScrollView` with its height **set** rather than capped: a scroll view has no ideal
height, so `NSHostingView.fittingSize` measures it as nothing and the body collapses to a slot. The
content's ideal height is measured with `fixedSize` + `onGeometryChange`, the way the Support and
Updates windows size themselves.

The scroll view owns the **whole** panel and the bars are overlays on top, so a result dissolves
beneath them rather than stopping at a line. The mask is clear for each bar's height, ramps over
`quickActionScrollFade`, and the content is inset by bar + ramp, so the first line starts fully
opaque and only dissolves once it has scrolled up into the gradient. It is skipped entirely when the
result already fits, since dimming text that needs no scrolling reads as a defect.

Three things here were settled by rendering them, not by reasoning:
`scrollEdgeEffectStyle` draws nothing in this panel: it renders a material where a scroll view meets
a safe area, and over `panelScrim` + `GlassEffectView` that composites to nothing. `safeAreaBar`
makes it visible but lays its bars _over_ the content instead of insetting it, so text runs through
the buttons and escapes the corner clip. And a ramp starting at the panel edge rather than below the
bar leaves text about 60% visible behind the title.

`TextDiffEngine` shows what changed when the output is the input, edited. Its traceback is
quadratic, so past `maxTokens` a side it degrades to whole-text rather than asking for gigabytes.
It keeps one rolling `UInt16` score row and one insert-or-delete bit per token pair (equality is
re-checked during traceback), so the cap costs about 2 MB where a full score matrix cost 32 MB.

## Reading the selection

When the target is the Notes editor, the coordinator captures its selected source text before any
window changes focus. Empty and oversized selections use the same limits as external text.

Two tiers, in order. `AccessibilityText.read` asks for `kAXSelectedTextAttribute`, then the
text-marker range browsers use instead. `AXManualAccessibility` is set on the application element
first, because Chromium builds its accessibility tree only once something asks and Chrome, Electron
apps and VS Code otherwise answer every attribute with nothing.

A denied request, Secure Input or a password field ends the read before any copy or provider call.
An allowed control with no readable text can still use `TextInjector.copySelection`. It snapshots the
pasteboard, pauses history and sends ⌘C. It accepts a single change of pasteboard ownership
and rechecks the count before restoring the original. Multiple changes, cancellation or lost access
leave the board alone and resume history. The pause keeps the borrowed copy out of history. Only one borrow runs at a time:
a second would snapshot the first one's copy and read its restore as a selection, so it returns
nothing instead. It lives on
`TextInjector` because the pasteboard has one owner: the same lease, queue and `ClipboardManager`
coordination a paste needs, and a second owner would race it.

**The `changeCount` guard is load-bearing.** With nothing selected, ⌘C is a no-op; returning the
pasteboard's existing contents there would transform whatever the reader last copied and paste it
over their selection. Movement is the only proof a copy happened, never comparing content, which
false-positives when the same text was already on the clipboard.

Copying is the fallback and never the first try: it synthesises a keystroke into somebody else's app.
When both tiers come back empty, only an Accessibility result of `.empty` justifies "nothing is
selected"; otherwise the app told us nothing either way and says so.

Quicklinks and snippets read `{selection}` through the same two tiers, with one rule of their own:
the ⌘C is sent only when the expanded template reads the selection. A snippet's keyword expansion
never sends one, since a typed keyword leaves nothing selected.

## Delivery

Notes replaces the captured range through its own TextKit edit path, with undo and autosave. If the
note, source or selection changed while the result was generated, delivery declines and copies the
result instead of replacing another passage.

For external apps, `TextInjector` (shared with Snippets and Quicklinks, and owned by `AppCore`) does
the replacement.
`replaceSelection(with:in:)` takes the interactive path: no keyword to match, no generation to
cancel, because a shortcut is an explicit gesture rather than an expansion the app decided to
attempt. Its serial delivery queue is what stops two features fighting over the pasteboard lease.

The Accessibility tier replaces the live selection atomically, under the five-rule delivery contract
in [snippets.md](snippets.md#text-delivery-and-pasteboard-safety). Quick Actions simply enter it with
no keyword, so rule 2 never applies. The event tiers behind it type or paste over the selection, which
every app treats as replacing it, but that is the target app's behaviour rather than something
Tinycast asserts, so it is the part worth checking by hand.

**A replacement that never lands says so, and keeps the reply.** Every tier can decline, and a shortcut
that quietly did nothing is indistinguishable from a shortcut that is not bound. `DeliveryCompletion`
now settles either way, so a delivery that returned early reports failure exactly once; Quick Actions
put the generated text on the clipboard and raise a HUD rather than dropping it. Snippets pass no
failure handler, so automatic expansion stays silent as before.

### Manual sweep

- Select text in Safari, Chrome, Brave, Slack, Mail, Notes, VS Code and Terminal, press Fix Grammar,
  and confirm the selection is **replaced** rather than appended to.
- Select text in a Tinycast floating note and run Fix Grammar by shortcut and launcher row. Confirm
  replacement, Undo, and that changing the note before pressing Replace copies instead.
- In a Chromium target, run one on a **short** selection whose result stays under 100 characters on
  one line: the whole result lands, not its first four characters.
- Replace mode, with a slow route selected: the message pill says `Fixing Grammar…` with a blue
  spinner while the model works, and the result message takes its place.
- Run one from the launcher (⌘Space → "Fix Grammar") with text selected behind it: the palette
  closes and the selection in the displaced app is what gets acted on, not Tinycast's own field.
- Uncheck an action's launcher checkbox: the row leaves ⌘Space, and its shortcut still works.
- Add a custom action, bind a shortcut, run it from the shortcut and from ⌘Space, then rename it and
  confirm the shortcut, the Replace choice and the checkbox all survived.
- Delete a custom action with a shortcut bound: the dialog asks first, the row leaves both Settings
  and ⌘Space, and the chord is free for something else to take.
- Type "quick actions" in ⌘Space: the section lists the shipped four beside the custom ones.
- Give Fix Grammar and a custom action an alias in the pane, then type each alias in ⌘Space.
- Press a shortcut with Tinycast's own Settings window frontmost: refused, with a HUD.
- Press one in a password field: refused.
- Summarize a long selection: the panel streams, grows without the title drifting, and scrolls past
  `quickActionPanelBody`.
- Replace Rewrite's instructions, confirm only Rewrite follows them after relaunch, then use the
  modal's default and confirm the shipped behaviour returns.
- Give Summarize its own model and effort: the row names them, only Summarize uses them, and they
  survive a relaunch. Turn that provider off in AI Settings and Summarize follows the shared model.
- Save a custom action with its own model, delete it, and confirm no route is left in
  `quickActionModelOverrides`.
- Translate into a language that has not been downloaded: the panel names the language, and its
  button closes the panel and opens Language & Region.
- Download English (UK) alone, with English (US) absent, and translate English text: the panel must
  translate rather than call the target language missing.
- Translate Korean text with Korean not downloaded and the target language installed: the panel names
  Korean, the language that is actually missing.
- With only English and the target downloaded, translate the single words `reproducible` and
  `conundrum`: both translate as English rather than asking for Spanish or Portuguese.
- Translate Arabic text into Arabic (Saudi Arabia), or English text into English (UK): the panel shows
  the text unchanged rather than calling the pair unsupported.
- Revoke Accessibility while enabled: a HUD explains instead of failing silently.
- Suites: `QuickActionTests` (action metadata, prompt boundaries, preview choices, routes and
  their repair) and
  `TextDiffTests` (exact chunks, coalescing, Unicode, ties, token boundaries and fast paths).
