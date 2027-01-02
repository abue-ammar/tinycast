# App launcher & root search

`AppIndex.scan()` runs off-main and keeps each distinct application path in launcher results.
Settings and app pickers retain one representative per bundle ID: the earliest scope wins;
within one folder, the newest `CFBundleShortVersionString` does.

Copies sharing a bundle ID keep app-wide aliases, visibility, ranking, favorites and global shortcuts.
Favorites and Suggestions show the representative, while the other copies remain in ordinary results.
Version subtitles distinguish copies; equal or missing versions also show the containing folder.
Return opens the selected path with running-application substitution disabled, so a different running
version cannot replace it. Restart also reopens the selected path. Bundle-ID-based operations such as
Window Layouts retain macOS's default running-application substitution. Uninstall is unavailable while
indexed copies share the bundle ID, because their support files and preferences may be shared.

The `AppInstallationTests` suite covers the shipped index, app-wide preferences and localized app
names. Launching, quitting and restarting a chosen copy is checked by hand, in the
[manual sweep](../testing.md#launcher-and-icons).

## Invariants

- **`AppEntry.Kind` is the only thing that says what an entry is.** One case per launcher section, per
  `VisibilityStore` category and per Settings pane. Never re-derive a category by sniffing an entry ID.
  A new category means a new case, a slice in `AppIndex.publishEntries()`, and the matching filter in
  `LauncherList.rows`, in that order.
- **A category's switch is a master switch, not a list filter.** `VisibilityStore.isKindEnabled` gates
  `orderedResults` _and_ `HotKeyManager.perform`, so `Enable Applications` off stops the per-app chords
  as well as the rows. Its Settings switch stays available while the application
  list disables beneath it: the guard sits in the one dispatch funnel, the way each feature switch
  already guards its own. The per-item checkbox beside it is the narrow tool: it hides one row and
  leaves that row's shortcut firing, and **Hide from Search** in the ⌘K menu ticks that checkbox off for the
  kinds whose pane can tick it back on. A new category must be wired into
  `VisibilityStore.allowsHotKey`, or its chords keep running while its pane reads off.
- **One command, one pane, one switch.** `SettingsTab.ownedCommands` is the whole table of which pane
  lists a command's shortcut, alias and launcher checkbox. A feature that names its commands there
  already decides whether they exist, so `Enable Commands` neither lists nor gates them: two switches
  over one row is how somebody ends up with Notes on and its shortcut dead. Everything the table does
  not name belongs to Settings › Commands and answers to that switch.
- **The ranking lives in pure files.** `Model/LauncherMatch.swift` (the scorer),
  `Model/LauncherOrder.swift` (the comparator) and `Model/LauncherSuggestions.swift` are
  Foundation-only and pure. `FuzzTests` exercises the shipped code. Changing a rule means changing
  [Ranking](#ranking), never adding a tuning constant.
- **`Model/EntryNaming.swift` is the only place a name is decided, for every kind alike.** A producer
  fills `EntryNaming.Sources` (title, alternate titles, subtitle, keywords) and `profile(for:)`
  lowers it to the `SearchProfile` the comparator reads. A new naming criterion picks one of those four
  fields; needing a fifth means the criterion was modelled wrong.
- **`EntryNaming.profile` runs over every kind, once per index change**, so a naming rule can never
  apply to applications and quietly skip snippets, and nothing is built per keystroke. `AppIndex.scan`
  names the app slice on its own, off-main: transliterating a CJK index is ICU work, and
  `publishEntries` runs on the main actor whenever any unrelated slice changes.
- **Tinycast never translates a name it did not write.** Apps, panes, quicklinks and snippets read
  the way their source names them. A built-in command shows its translated name and
  keeps its English source as an alternate title, so `clipboard` finds it in every language.
- **The fields stay separate.** Which field matched is half of what the comparator reads: an exact
  subtitle, an exact alternate title and a keyword hit are three different rules.
- **`Model/SearchScopes.swift` and `Model/LauncherRankingStore.swift` are pure too**: the ranking store
  takes its clock via `now` and its path via `fileURL`, for `ScopesTests` and `RankingTests`.

## Search scopes

`SearchScopes` (`Launcher/Model/SearchScopes.swift`) owns the paths; the list is user-editable in
Settings → Applications → Search Scopes and persisted as `AppSettings.searchScopes`.
A scope is either a directory or a single `.app`
bundle, stored tilde-abbreviated so the UI reads cleanly and a settings backup stays portable.

Enumeration descends **one subfolder deep**: a scope's own `.app` children, plus any inside an
immediate subfolder, are indexed. That catches vendor-folder installs like
`/Applications/Blackmagic Design/DaVinci Resolve.app` without the folder needing its own scope
(#256). The walk stays bounded rather than fully recursive: an `.app` bundle is a leaf except for
its `Contents/Applications` and `Contents/Developer/Applications` folders, where Xcode ships
Instruments, Icon Composer and Simulator, and a subfolder nested deeper than one level still needs
its own scope.

Directory symlinks work as scopes, subfolders, and embedded-app folders. App paths stay under the
configured scope, not the resolved target. The scan skips links back to an ancestor directory to
prevent cycles.

Within one folder, bundles are listed newest `CFBundleShortVersionString` first, compared as numbers
so `26.6` outranks `9.4`. A tie or an unreadable version falls back to Finder's name order. Because
the first copy represents its bundle ID, the newest Xcode in `/Applications` represents the app in
Settings and Favorites, and the embedded apps follow their parent. Scope order still comes first:
listing an older copy as its own earlier scope pins it (#1288). Search retains every copy.

The defaults cover `/Applications` and `/System/Applications` plus their `Utilities` folders,
`/System/Library/CoreServices/Applications`, the cryptex apps under
`/System/Volumes/Preboot/Cryptexes/App/System/Applications` (this is the only place Safari really
lives; `/Applications/Safari.app` is a symlink flagged hidden, so `.skipsHiddenFiles` never sees it),
`~/Applications`, and `/System/Library/CoreServices/Finder.app`.

Finder ships as an individual bundle scope rather than by adding `/System/Library/CoreServices`,
which holds ~120 background-agent bundles. There is no reliable way to filter those: `LSUIElement`,
`LSBackgroundOnly` and "declares no icon" each also exclude legitimately launchable apps: Stats,
Tinycast itself, Mission Control, Siri, Time Machine, Screenshot, System Information, Font Book.
Don't reintroduce such a heuristic.

`AppIndex.start(settings:)` observes `$searchScopes`, so an edit re-indexes immediately; overlapping
refreshes collapse into a single trailing scan.

## Search fields

| Field            | What lands in it                                                                                                                          | Compared against          | Ranks                              |
| ---------------- | ----------------------------------------------------------------------------------------------------------------------------------------- | ------------------------- | ---------------------------------- |
| title            | the display name                                                                                                                          | the query read into Latin | yes                                |
| alternate titles | the bundle's names in the user's other languages and English, a renamed bundle's file name, `CFBundleAlternateNames`, a snippet's keyword | the query as typed        | yes                                |
| subtitle         | a row's own subtitle: a second copy's version, or what a command acts on                                                                  | the query read into Latin | yes                                |
| keywords         | the declared Info.plist name, a meeting's calendar, and the title and subtitle joined both ways                                           | the query read into Latin | no: they only make an entry appear |

An entry appears when the user's alias is an exact or prefix hit, or when any field passes the
sensitivity; an alias that is neither counts as one more alternate title. Bundle identifiers and
executable names are not matched.

## Ranking

`FuzzTests` pins the scorer's values and every rule of the comparator.

### The scorer

`LauncherMatch.match` finds the best alignment of the query over one field's text:

| Matched character                                         | Points |
| --------------------------------------------------------- | -----: |
| the query's first, on the text's first                    |      4 |
| on a word start (just after a separator)                  |      3 |
| anywhere else, a separator on the same separator included |      2 |
| a separator on a different one, like a space on `-`       |      1 |
| not adjacent to the previous match                        |     −1 |

Separators are space, tab, newline and `- . / ( ) [ ]`. In an ASCII name a word also starts at a capital
after a lowercase letter (`OrbStack`), at a letter after a digit (`1Password`), and at the last capital
of a run that a lowercase letter follows (`BBEdit`), so `stack` finds OrbStack while `code` stays
mid-word in Xcode. A query separator with nothing to land on is skipped. An equal text is `exact`, above
every score. The alignment keeps a running maximum, so a row costs O(text).

### Sensitivity

**Search sensitivity** in Settings › General › Search decides how loose a hit may be. _L_ is the query
length less its skipped separators:

| Setting             | A hit shows when      |
| ------------------- | --------------------- |
| Low                 | it aligns at all      |
| Medium, the default | `score ≥ 1.5·(L−2)+4` |
| High                | `score > 2·L`         |

Medium is the default: a run inside a word (`code` for Xcode, `pec` for Accessibility Inspector) shows,
and so does a gapped hit that starts on a word (`pec` for Previous Track), each ranked below the
stronger hits. High keeps both out while initials (`vsc`) and later words (`chrome`) still land; Low
shows anything that aligns.

### The comparator

The first rule that separates two entries decides:

1. An exact alias.
2. A boosted term (`ai` and `chat` for AI Chat), unless the other entry is used more.
3. Past three characters, an exact title or alternate title.
4. An exact past search term.
5. An exact subtitle.
6. An alias prefix.
7. A past search term that starts with the query.
8. A past search term of three or more characters that the query runs at most three past.
9. The best score over the title, alternate titles and subtitle.
10. Frecency.
11. The title's own score.
12. A title or alternate title that starts with the query, so `ap` puts App Store above AirPort
    Utility, which reaches the same score by skipping to `Port`.
13. Kind priority.
14. The name, compared numerically.

Two entries that both meet rule 3 go by search-term strength, then frecency; both meeting rule 4 go by
frecency; both meeting rule 5 go by frecency, then the title's own score. The tiebreak settles the rest
(what the empty list sorts by too) and is frecency, then having an alias, then kind priority, then the
name. Rule 5 applies at any length, while rule 3 only protects an exact title past three characters.

### Kind priority and boosts

- **Apps win the ties.** `KindDescriptor.rankPriority` puts applications (4) above command-like kinds
  (3), quicklinks (2), and System Settings panes and meetings (1), so a first-party app is never
  shadowed by the Tinycast command named after it: Calculator over Calculator History.
- **One boosted command.** Only AI Chat carries boosted terms (`CommandID.boostedTerms`); boosting Show
  Notes would shadow Apple's Notes.
- **Two entries with the same alias** fall through to the next rule.

`settings` is the case these were measured against. Apple declares `Settings` in System Settings'
`CFBundleAlternateNames`, so it is an exact alternate title and wins rule 3; the command is named
`Tinycast Settings`, like About, Quit and Support Tinycast, so nothing ties it there.

## One fold, everywhere

The launcher and `BundleLocalization` share `SearchNormalization.fold`. It applies NFC precomposition,
strips format scalars, then folds with `[.caseInsensitive, .diacriticInsensitive, .widthInsensitive]`
and `locale: nil`.
`SearchText` applies it once per field and once per query, learned search terms are stored in it, and
alternate-name dedup, category lookup and rename dedup all call it. A full-width IME query therefore
matches, and is learned, under the same key. ASCII text skips ICU entirely on a fast scalar check.

## Names in the user's language

`BundleLocalization` reads both `InfoPlist.loctable` and `<code>.lproj/InfoPlist.strings` for
macOS's own languages (`SystemLanguages.preferred`) plus English, not `Locale.preferredLanguages`,
which turns into Tinycast's interface language once one is picked, and would rename every app. This matters because `CFBundle` resolves only
`InfoPlist.strings`, and every app under `/System/Applications` translates in the loctable alone, so
all 65 of them read English on every Mac, whatever language it is set to.

A tag carrying a script is read under more codes, because no one folder name covers it: a
`zh-Hans-US` Mac also reads `zh-Hans`, the folder most third-party apps ship, then its own region
`zh_US`, then `zh_CN`, the script's home region and the key Apple's own loctables use. A region is read
only when it writes the tag's script, so `zh-Hans-HK` skips the Traditional `zh_HK`, and `zh-Hant-HK`
reads `zh_HK` before `zh_TW`. A tag without a script otherwise keeps its exact, underscore and
bare-language forms. Bokmål (`nb`) additionally reads `no` after `nb`, because Apple's Norwegian
loctables use that key; an explicit `nb.lproj` still wins. Other languages, including Nynorsk (`nn`),
gain no alias.

The user's own language wins the **display name**, so a row reads the way Finder reads it. The rest,
English included, ride along as alternate titles, matched as typed and never transliterated.

**A bundle ships no table for the language it is already written in, so `CFBundleDevelopmentRegion`
places its untranslated name (an app's file name, a pane's `Info.plist`) in the walk at that
language's own position.** Apple omits a loctable's `en` key exactly when the base name already says
it in English: `Tips.app`, `Calculator.app` and `AppleIDSettings.appex` all do, and without this the
walk fell straight past English into whatever _second_ language the Mac listed, so an English Mac
with Russian under it labelled them `Советы` and `Аккаунт Apple`. A real table for that same language
replaces the base name outright: `VoiceMemos.app` does ship `en`, so `Voice Memos` is its English
name, and a pane's `TrackpadExtension` is never indexed for `text` to find. The app scan still adds
every file name as an alternate title. Reading the `en_GB` those bundles _do_ carry is the wrong
repair: it relabels `Print Center` as `Print Centre`. Below the development region the walk carries on,
so every language under it stays indexed as an alternate title. The region is canonicalized before it is
matched, because `CFBundleDevelopmentRegion` still ships its pre-BCP-47 spelling: Safari's and
Terminal's read `English`. Norwegian development regions resolve as Bokmål, and both `nb` and `no`
translations are checked before falling back to the untranslated name. `AppDisplayName.inInfo` reads
the `-macos` variant of each key before the bare one, the way `CFBundle` does: Image Playground's
loctable spells the bare `CFBundleDisplayName`
`Playground` and only the suffixed key `Image Playground`. A non-English user finds their app by the
name they see _and_ by the English name the vendor advertises.

### Non-Latin names

A title, subtitle or keyword in another script is matched through its Latin reading, and the query is
read the same way, so a name typed in its own script is still an exact hit. `ScriptRomanization.latin`
routes per script and keeps one space between words, which is what lets both `wx` and `weixin` reach
`微信` (`wei xin`) through word starts: no initials are minted.

| Script          | Rule                                                        | Example                 |
| --------------- | ----------------------------------------------------------- | ----------------------- |
| Han             | ICU `.mandarinToLatin`                                      | `微信` → `wei xin`      |
| Japanese        | the kana only; ICU would read the kanji as Mandarin         | `メモ帳` → `memo`       |
| Cyrillic        | an explicit BGN table; ICU is scientific, and users are not | `Телеграм` → `telegram` |
| everything else | ICU `.toLatin`                                              | `Ελληνικά` → `ellenika` |

It fires only when transliteration actually changes the letters: `Adobe — Creative Cloud` and
`Café Noir` are Latin already. **Kanji readings are not solved, only routed**: a Japanese app whose
name is pure kanji gets a Mandarin reading, which is why the English localization is indexed too.

**Only what an entry is called in the user's languages is indexed.** Spotlight's
`kMDItemAlternateNames` merges every language a bundle ships (Safari's lists `浏览器` and `사파리`), so
romanizing them would let `ll` and `sap` find Safari on an English Mac. Nothing reads Spotlight:
localized names come from `BundleLocalization`, which walks the same loctables Spotlight indexes
(every `kMDItemDisplayName` in the default scopes is among its names), and an app's other names come
from its own Info.plist.

A renamed bundle is the other half. A Finder rename never touches `CFBundleDisplayName`, so the
on-disk basename is indexed as an alternate title: rename `Slack.app` to `Work Chat.app` and both find
it. Each installed copy keeps its own names and URL; a renamed copy never lends its name to a
different installation.

### Subtitles

A subtitle is the row's own: a second installed copy's version, or what a command acts on. It ranks
like a title in rule 9, and an exact one is rule 5, by usage, then by the title's own score, then by
name. The subtitle does not name the entry, so a title scoring the same wins rule 11.

### Category search

A query that _equals_ a category's name lists that whole category under its section header, in the
order the section shows when the field is empty. The section title and singular label,
`Snippets`/`Snippet` or `Window Management`/`Window Command`, come straight from `KindDescriptor`.
An entry whose display name equals the query joins the listing: `System Settings` still shows the
installed application above its panes.

At three characters or more, a prefix at the start of either name or one of its words also includes
the category. `win` and `window` include Window Management and Window Layouts; `window man` and
`management` include Window Management alone. Exact names select their own category first.
`LauncherOrder.CategoryQuery` uses the shared fold and collapses whitespace, so case, accents,
full-width text and pasted whitespace behave alike. Mid-word substrings and fuzzy subsequences
never expand a category; short queries retain ordinary search ranking.

A partial category query never reorders the ordinary search. Its ranked matches, including apps and
aliases, lead under Results in relevance order, so the best match keeps the row Return opens. The
category's remaining entries follow under their section headers in usage order, and meetings retain
agenda order. Those sections follow publication order, so visible rows and flat selection stay aligned;
`AppIndex.Results.matchCount` tells the view where the ranked rows end. Visibility still applies
downstream. The result limit bounds ordinary matches, while whole categories remain uncapped, as they
are for an empty query.

Category queries show headers without pinning favorites or handing out their ⌘-digit slots. Opening
a row records its visit; the query is learned only when it did not match that row's category, so
category browsing cannot teach every window command the same search term.

### Contextual commands

A **contextual** command is one the query itself supplies the target for, so it exists only while a
query resolves and never sits in the index. `CommandCatalog.contextual` names them, `all` filters
them out, and `LauncherScreen` offers the row per keystroke, ahead of the ranked matches, because
nothing the index holds answers a typed address better. There is one today: typing a web address or
a bare host puts **Open in Browser** on top, and activating it hands the URL to the system's default
handler through `AppLauncher.open`.

The shape a query has to have is `QuicklinkDestination.detect` returning `.web`, reused rather than
re-written so `github.com` and `https://…` mean the same thing here as they do in a quicklink. The
entry is an ordinary `.command`, so `VisibilityStore` still gates it (Commands off hides the row),
and its `url` carries the destination instead of the catalog's `tinycast://` placeholder. Nothing
learns from it and nothing pins it: `LauncherCoordinator.launch` records no visit for a contextual
row, since a pasted URL is not a term any row should rank under; and ⇧⌘F and ⇧⌘H are both refused,
because a favorite (or a hidden-item key) the empty query can never resolve is dead state a backup
would then carry.

The row prints `AppEntry.subtitle` beside its name: the one field for an entry whose name alone
can't say what it acts on.

### Files

With File Search on and its **Show in launcher** switch set, a query of three characters or more adds a
**Files** section of up to five hits between the ranked results and the fallbacks. Like a fallback it is
query-driven and not an `AppEntry`: `LauncherScreen.Row.file` carries the `FileSearchResult`, and
`LauncherList.FileSection` draws it. A file row adds no `Kind` or `VisibilityStore` category and has
no learned ranking, alias or Hide from Search. It can join the shared Favorites section through ⌘K or ⇧⌘F, and explicit favorites stay
searchable with shorter queries and with **Show in launcher** off. See
[file-search.md](file-search.md#in-the-launcher).

### Fallbacks

A **fallback** is the other half of the query-driven idea: a command the query is the input for,
offered under a `Use “…” with…` header **below every result**, whatever the query says. A contextual
row leads because it recognised the query; a fallback trails because nothing did.

`Fallback` (`Launcher/Model/`) is the whole vocabulary: `.builtin(Builtin)` for the four shipped
destinations and `.quicklink(UUID)` for a user's own. `Builtin` exists rather than a bare `CommandID`
so `FallbackCoordinator.run` is **exhaustive**: a fifth built-in cannot compile without saying where
its query goes. `Fallback.id` is deliberately the row's own `AppEntry.id`, which is what lets a stored
order name a live row across a rename or a reinstall.

| Fallback          | Where the query goes                                                                  | Offered when                                              |
| ----------------- | ------------------------------------------------------------------------------------- | --------------------------------------------------------- |
| Quick AI          | a fresh Quick AI chat, question already sent (`QuickAICoordinator.ask`)               | `aiEnabled`                                               |
| Search Files      | the file-search screen, already narrowed                                              | `fileSearchEnabled`                                       |
| Run Shell Command | `/bin/zsh`, streamed into the Command Output window                                   | always                                                    |
| Define Word       | the dictionary screen, already showing the entry (see [dictionary.md](dictionary.md)) | the Define Word command is visible in Settings › Commands |
| a quicklink       | its first `{argument}`                                                                | `quicklinksEnabled`, and the link has a placeholder       |

**A quicklink earns a fallback row by declaring a placeholder**, nothing else:
`QuicklinkDestination.containsPlaceholder`. `openQuicklink(id:filling:)` assigns the query to the
first declared argument and opens at once when that was the only one owed; anything still missing
sends the row to Search Quicklinks with its header fields pre-filled (see
[quicklinks.md](quicklinks.md#arguments)). The seed never fills the **selection** field: that one is
not an `{argument}` and is resolved by replacing the context, so seeding it through `userArguments`
would silently do nothing.

**Run Shell Command carries its own switch, not the custom-command library's.** Turning off Custom
Commands hides a library of saved commands; it says nothing about a shell line someone types
deliberately. The fallback's checkbox is the switch. The run is an ad-hoc `CustomCommand` that is
never stored (same streaming window, same Stop button), so `CustomCommandCoordinator` keeps
`lastShellCommand` for the window's Rerun, which has no library entry to look up. It sources the
shell config (`ll` should mean the reader's own alias) and takes the runner's default home directory.

**The order and the checkboxes are not in a settings backup.** The fallback list is where an import
could arm shell execution from the launcher, which is the line `snippetsEnabled` already draws:
a flag that grants a capability is never carried by a backup.

`FallbackStore` is a thin persistence shell over `Fallback.ordered(_:by:)`, which is pure and covered
by `FallbackTests`: stored ids first, then anything the order has never seen, and a stored id with
nothing behind it (a deleted quicklink) is skipped rather than resurrected. Settings ▸ Fallbacks
lists exactly `FallbackCoordinator.available`, so a fallback whose feature is off is absent from the
pane as well as from the launcher, and reorders through ↑/↓ buttons like a favorite rather than
introducing this codebase's first drag-reorder.

**A fallback row is not a result, and `LauncherScreen.Row` says so.** `.fallback` is its own case
with a `fallback-` prefixed id, because Quick AI can be a ranked hit _and_ a fallback in the same
list, and two rows sharing one id would collapse in `ForEach`. That is also why `LauncherList` takes
a `selectedRowID` rather than an entry id. Nothing about a fallback row is learned, pinned or
revealed: `activate` routes to `FallbackCoordinator.run` instead of `LauncherCoordinator.launch`, and
`FallbackActionsMenu` offers only running it and opening the pane.

### User aliases

`AliasStore` (`Launcher/Service/`) keeps one user-chosen alias per entry, keyed by `preferenceKey`
like favorites and learned ranking, so every entry kind (apps, commands, quicklinks, snippets)
can carry one. An alias is deliberate in a way no vendor field is, so an exact hit is rule 1 and a
prefix hit rule 6. Only a hit **from its start** earns those rules; anywhere else the alias ranks as
an alternate title by score, so `dark` finds an alias `toggle light / dark`, while `term` inside
`iterm` never beats Terminal's own prefix. `AppIndex` reads the alias at rank time, keying its
memos on the store's revision.

A launcher row shows its entry's alias as a small chip after the name, so what a badge-bearing
result will answer to is visible without opening anything.

Editing lives in Settings only: an alias is one-time configuration like a shortcut, not a
per-invocation action, so the ⌘K menu stays out of it. Visibility is the one exception, and only in
one direction: an unwanted result is noticed while searching, so ⌘K can hide a row, but putting it
back is still the pane's checkbox. Every pane built
on `LauncherItemsSection` puts an `AliasField` on each row, dressed like the `ShortcutRecorder`
beside it; edits store as typed and trim when the field loses focus, and a blank means none. That
list filters by **membership only**, keeping the index's name order; re-ranking it per keystroke
would move the row being edited out from under its own field editor. A pane with a hand-written row
hands `AliasField` the key itself: Settings ▸ Quicklinks passes `Quicklink.entryID`, Settings ▸
Commands passes `CustomCommand.entryID`, Settings ▸ Window Management passes each command, custom size, layout and room's `AppEntry`, and each
dims the field when the entry is hidden from launcher search, whose entry the ranker never sees.

Aliases ride along in a settings backup (`launcherAliases`), and deleting what an alias points at
(uninstalling an app, deleting a quicklink or custom command) removes it
with the entry's other per-entry preferences.

### Alternate names

`CFBundleAlternateNames` is how Apple names an app's other names: `iCal` for Calendar, `Address Book`
for Contacts, `System Preferences` and `Settings` for System Settings, `iBooks` for Books. They index as
alternate titles, read from the **raw** `infoDictionary`: `object(forInfoDictionaryKey:)` consults
`InfoPlist.strings`, and Calendar's replaces its `iCal` array with the string `Calendar`.
`EntryNaming.usable` (covered by `FuzzTests`) drops whatever repeats a name the entry already
carries and the untranslated `ALTERNATE_NAME_1` placeholders several ship.

**A row is labelled the way Finder labels it: the localized name if the bundle ships one, and
otherwise the file name.** `CFBundleDisplayName` is deliberately _not_ the label: LaunchServices
ignores one that disagrees with the file name, so an app cannot present itself under a name its
folder does not carry, and neither should a launcher row. Visual Studio Code is the case that shows
it: `Code.app` would be labelled `Code`, but the folder, Finder, the Dock and the user all say
`Visual Studio Code`. Over the 83 bundles in the default scopes this rule matches
`FileManager.displayName` exactly; labelling by `CFBundleDisplayName` misses on that one.

The declared name is not thrown away: it rides along as a keyword, so `code` still finds Visual
Studio Code. Leave `Bundle.installedAppName` on
`object(forInfoDictionaryKey:)` where it is still read: forcing an English name out of `infoDictionary`
looks equivalent and is not, because FindMy's raw `Info.plist` names it `FindMy` while `Find My` lives
only in the loctable.

A loctable read costs ~0.2 ms per bundle and the scan reruns on every launcher open, so
`BundleNameCache` memoizes the names per bundle path and re-reads only when the bundle's modification
date moves. Each pass is seeded from the last and keeps only what it looked at, so uninstalled apps
fall out instead of accumulating; a changed system language drops the whole table, because the names
in it are in the old one. `SettingsPaneScanner` runs the same `BundleLocalization` walk for the
`.appex` panes, and retires its cache when either the extensions folder or the language list moves.
Headphones and Battery are named junk or nothing in every table, so their `nameOverrides` entry
replaces the walk.

## Learned ranking

`LauncherRankingStore` keeps one `LauncherVisit` per entry, keyed by `preferenceKey`: a frecency anchor,
when the entry was last opened, and its three most recent distinct search terms.

```
score(t) = max(1, e^(λ·(anchor − t)))          λ = ln 2 per 10 days
a visit: anchor = t + ln(score(t) + 100) / λ   so the score rises by 100
```

The anchor is stored rather than the score because a later anchor is always the higher score, so the
order holds as time passes and nothing is rewritten on a clock tick. An entry whose anchor has passed
scores 1, exactly like one never opened, and is pruned on load. Its search terms steer the comparator
only while the score is above 1 and the entry was opened in the last 17 days, which is what lets a
stale habit stop overriding the alignment.

`LauncherCoordinator.launch` records a visit for a list click, a result, a favorite by ⌘-digit or
the ⌘K Open row. Global shortcuts, fallbacks and query-driven rows are excluded. A category listing
or an extension view command records the visit without saving the search term.

`rank` reads the store and the clock once per pass through `snapshot()`. The memos key on the
ranking, alias, visibility, favorites and shortcut revisions and the sensitivity, so a launch or
a reset invalidates them.

Learned data stays on device in `launcher-ranking.json`; a result that has learned ranking offers a
per-item reset in its Actions menu, and users can clear all learned ranking in General Settings.

## The empty list

Favorites, then Meetings, then Suggestions, then one section per kind. Meetings sit above
Suggestions because a meeting is worth opening only until it ends. They keep the agenda's start
order, including in the `Meetings` category listing, regardless of title or past usage. Each remaining
kind section is sorted by the tiebreak, so what the user opens comes first and never-used entries still
read alphabetically below it. The sort runs within each contiguous kind run of the publication order,
so the sectioned view stays 1:1 with the flat selection.

### Suggestions

`LauncherSuggestions.select` chooses at most five from every visible entry that is not a favorite, a
meeting, an AI command or Tinycast itself. AI is the lowest priority, so Quick AI and AI Chat are
never suggested, however often they are opened:

1. up to two apps installed in the last five minutes and never opened:
   `AppEntry.installedAt` is the bundle's added-to-directory date;
2. entries with a score above 1 and no bound shortcut, in empty-list order: a shortcut is already the
   faster way in;
3. while fewer than five, built-in commands with no alias or shortcut, by
   `CommandID.suggestionPriority`: Clipboard History, Search Files, My Schedule, Search Emoji &
   Symbols, then Create Quicklink and Create Snippet. A command whose feature is off is absent from the
   index, so it is never offered.

A suggested entry leaves its kind section below, so no row appears twice. `AppIndex.Results` carries
`favoriteCount`, `meetingCount`, `suggestionCount` and, for a typed query, `matchCount`, which
`LauncherScreen` hands to `LauncherList` for its leading headers. **Show suggestions** in Settings › General › Search turns the section
off (`launcherShowsSuggestions`, carried by a settings backup). `HotKeyManager.revision` is part of
`AppIndex`'s results key, because binding a shortcut takes an entry out of the section.

## System actions

`SystemActionCatalog` is a Foundation-only inventory of the macOS actions Tinycast exposes. Its
stable entry IDs, labels, symbols and confirmation policy are covered by
`SystemActionTests`; platform side effects live separately in `SystemActionRunner`.
`SystemActionCoordinator.runSystemAction(id:)` remains the one execution funnel (shared by palette activation and a
global hotkey), hiding the floating palette before any confirmation or value dialog and surfacing
permission-aware failures. With the palette closed it targets the frontmost app, so Hide Others and
Quit All act on the same window a palette launch would have.

System actions occupy their own launcher section and their own Settings pane. The empty-query publication
order is applications, System Settings, extension commands, quicklinks, snippets, system actions, window commands, custom
commands, then built-in commands; the sectioned view filters in that same order so the visible rows remain
identical to the flat selection index.
Search, favorites, visibility and learned ranking work through the normal `AppEntry` path, and every
action is bindable to a global shortcut from Settings › System Actions
(see [hotkeys.md](hotkeys.md)).

Public AppKit, CoreAudio and workspace APIs are preferred. Actions without a stable public macOS API
use fixed system tools, Apple Events, Accessibility, or dynamically resolved Bluetooth power and
screen-lock APIs. Those routes run only on explicit activation. **Lock Screen never synthesizes
⌃⌘Q**: a global hotkey fires on key-down, so its still-held modifiers would merge into the chord.
Automation, Accessibility or Bluetooth permission is requested at first use, and denial produces an
alert linking to the relevant System Settings pane.
Toggle System Appearance changes macOS; Tinycast follows it only while its own Appearance is System.

Restart and Shut Down follow macOS's "Reopen windows when logging back in" preference through
System Events' `with state saving preference`; omitting it always saves window state.

Restart, Shut Down, Log Out, Empty Trash and Quit All Applications confirm before execution: ↵ runs
the action, Escape cancels. **Empty Trash follows Finder's own "Show warning before emptying the
Trash"** (Finder ▸ Settings ▸ Advanced) rather than overriding it: with the box off it runs without a
dialog. `SystemActionRunner.finderWarnsBeforeEmptyingTrash` reads `com.apple.finder`'s
`WarnOnEmptyTrash` at call time, and an absent key counts as on, because Finder writes it only once
the box is changed. Every dialog is Tinycast's own: confirmations, failure reports and the Set
Volume slider all render through `DialogController` rather than an `NSAlert`
(see [ui.md](../ui.md#dialogs--hud)). Each confirmation carries the action's own icon (Restart shows
`arrow.clockwise`, Empty Trash `trash.slash`), so the dialog is recognizably about the row that
opened it. Output volume and mute actions also show Tinycast's transient volume HUD, since macOS only draws
its own for real media keys. Volume Up/Down walk a 5% grid (`VolumeLevel.stepped`, covered by
`VolumeTests`): each press moves one line from the level's nearest line, so from 37% up
lands on 40% and down on 30%, and repeated presses stay on round numbers. Stepping from the nearest
line matters for devices that store a level slightly off the one set (45.1% for 45%): stepping from
the read-back level alone would aim at the same line again and never move.

`SystemActionCoordinator` routes `SystemActionFeedback.audio` to the volume HUD and
`.message` to the same pill that confirms Custom Commands and Snippets. The pill shows
`.success` for a change such as `Trash Emptied` and `.neutral` when `isNoOp` is true.
Show Desktop, Hide Others, Quit All and the power actions need no additional feedback.

**Toggle Microphone Mute** reads the current default macOS input device on each activation and
toggles its native CoreAudio input mute control without changing input gain or output audio.
It is available in Settings › System Actions with the same global hotkey recorder as output mute.
CoreAudio work runs off-main. Once the device confirms the change, the volume HUD shows a
microphone and the label `Microphone Muted` or `Microphone Unmuted`. Repeated activations are
ignored while a change is pending. An absent input device, unavailable or externally controlled mute,
or an unconfirmed write reports a failure rather than claiming the microphone was muted.

**Nothing-to-do is an outcome, not a failure.** Empty Trash asks Finder for `count items of trash`
first and reports `Trash Is Already Empty`, because Finder raises an error when told to empty an empty
Trash. The count deliberately goes through Finder instead of reading `~/.Trash` directly: that folder
is TCC-protected, so an unprivileged read fails in a way indistinguishable from "empty", which would
silently skip a real empty. Eject All Disks, Dismiss Notifications and Unhide All Apps report the same
way when there is nothing to act on. Volume and mute fall back to the output's preferred stereo channels when the device exposes
no master element (common on HDMI), and Toggle Mute parks the level at zero when there is no mute
control at all. Multi-disk ejection takes every external or ejectable volume (a dock's fixed-media
HDD reports as neither ejectable nor removable, so external alone qualifies), while excluding
internal, network and root volumes, treats a sibling volume that the same physical eject already
unmounted as done, counts a volume whose eject errored but whose mount is gone as ejected, and
reports remaining failures together.
Preference-backed toggles refuse to write when the current value can't be read, and notification
dismissal matches Accessibility subroles rather than English labels.

## Window commands

`WindowCommandCatalog` supplies the 32 window actions as a static slice, published as a whole by
`AppIndex.setWindowCommandsVisible(_:)` and shown under a "Window Management" section. Like system
actions they carry dedicated global hotkeys (`AppEntry.hotKeyAction` returns `.windowCommand(id:)`),
so launcher rows render keycaps for them. Their per-command shortcut and visibility controls live in
Settings › Window Management rather than a launcher-category pane of their own, the same call already
made for snippets. The feature ships off. User-defined custom sizes join the same section as their
own slice, `AppIndex.setCustomWindowSizes(_:)`, published right after the catalog. See
[window-management.md](window-management.md#custom-sizes).

## Window layouts

`WindowLayoutStore` supplies its slice the way custom commands do, sorted by name, published
immediately **before** the window commands so the two read as one family. Their per-layout shortcut
and launcher checkbox live in Settings › Window Management beside the commands', and
`windowLayoutsShowInLauncher` takes the section and its two commands out together. See
[window-layouts.md](window-layouts.md).

## Rooms

`RoomStore` supplies the `.windowRoom` slice the same way, sorted by name and published between the
window layouts and the window commands; `LauncherList.rows` mirrors that position. ↵ on a room
enters it through `RoomCoordinator.enterRoom(id:)`, which hides the palette itself. The section and
the two room commands leave together with `windowRoomsShowInLauncher`. See
[window-rooms.md](window-rooms.md).

## Quicklinks

`QuicklinkStore` supplies its slice the same way custom commands do, sorted pinned-first then
alphabetically by `Quicklink.precedes`. Only the name is indexed (a URL is a subsequence of nearly
any query), and a per-item "show in root search" flag filters the slice before it is published. The
four Quicklinks commands are dropped from the built-in slice in the same publish while the feature is
off, so a toggle can't leave the section and its commands out of step. See
[quicklinks.md](quicklinks.md).

## Apple Shortcuts

`AppleShortcutCoordinator` reads the Shortcuts app's library through `/usr/bin/shortcuts` and supplies
it as its own slice right after Quicklinks, re-reading on every launcher open. Only the name is indexed,
and the entry id is keyed on the shortcut's UUID, so an alias or binding survives a rename in
Shortcuts. See [apple-shortcuts.md](apple-shortcuts.md).

## Extension commands

**Enable Extensions** is local to this Mac and defaults to off. For packed bundles and Live Logs,
use [Developer Mode](../development.md#developer-mode-for-extensions) in the Debug build of Tinycast.
If both builds are running, use the launcher in **Tinycast (Debug)** or a `tinycast-dev://` link
to open a local command.

`ExtensionCoordinator` scans bundles off the main thread when extensions turn on, the launcher opens
or the Extensions pane opens. It builds one `AppEntry.Kind.extensionCommand` row per command
without launching the extension. These rows appear after System Settings. In Developer Mode,
a saved shortcut can rescan for a command that was missing during the last scan.

The row uses the command title. For the subtitle, Tinycast uses the saved live subtitle when available,
then the command subtitle, then the extension name. `ExtensionBundle.icon(for:)` uses the command's
SF Symbol or monochrome SVG. If the glyph is missing or unavailable it uses the extension's
glyph and tint together. `IconTile` applies the same appearance as other launcher rows.

The entry ID is `extension-command:<id>/<command>`, spelled and read only by `ExtensionCommandID`.
Favorites, aliases, hiding and learned ranking use this ID. The shortcut is
`HotKeyAction.extensionCommand`, indexed in `boundExtensionCommandIDs`. Turning off an extension
removes its launcher entries, unregisters its shortcuts and stops its workers. Its page and saved
choices remain available. **Extension Store › Settings** controls all extensions on this Mac.

Select an extension under **Extension Store › Installed** in Settings, or press ⌘E on a launcher result to go
straight to its command. The row uses the same alias field, recorder and visibility checkbox as
Applications. **Configure Extension** in the actions menu jumps to shared preferences. If there
are none, it opens the first command with settings or the top of the page. A menu bar command
shows its refresh switch only while the item is enabled.

Only the main app writes records to `extensions.json` and secrets to the Keychain. Settings
sends changes through `ExtensionCall`. Settings waits for the main app to refresh its manifests
before listing new fields, even when ⌘E targets the pane that's already open.
A command with a missing required preference can't run.
If the user starts it, Tinycast opens the extension's page so they can fill it in.

An extension that needs app control shows the Mac's current access on its page. A grant can cover only
selected apps. The host checks the target app without prompting before pasting or reading
selected text. It returns `permissionOff` for denied access or Secure Input. An empty selection
returns no text. A file paste rechecks the target and permission after staging and before posting.

`ExtensionCoordinator.run` is the one funnel for a row, a shortcut and a link. A view command opens the
`.extensionCommand` palette screen; a second press of its shortcut closes it. A no-view command closes
the palette first, and its HUD shows only because the user started it. It opens the screen only to
say that a permission is off. A status item draws its latest snapshot. When the menu closes,
the worker finishes the selected action, including any open picker or sign-in dialog, then exits.
Leaving the extension screen sends `stop(closed)`. Hiding the palette closes a
Form or a command that has navigated immediately. Other screens follow Pop to Root Search.

[Extension links](deeplinks.md#input) and commands from the same extension can supply named
text and choice values. A foreground launch prompts for missing required values. A sibling
command can also pass private context, which stays in the draft until the user submits or
dismisses it. Tinycast rejects a sibling launch from a screen the user has left.
A background launch cannot prompt or open a view.

The main app owns power assertions declared by an installed extension. It releases them on expiry,
when the watched app's last instance quits, when Extensions is turned off, or on uninstall. Closing
or hiding the extension menu leaves its assertions active without a worker. One-shot reasons are
retired on disable. Recurring schedules are evaluated again when Extensions is enabled.
When a power window or its effective modes change automatically, the host requests a refresh
of that extension's shown menu items with background refresh enabled. A loaded, open menu
can refresh in place. The refresh uses background privileges and leaves user actions alone.

### The extension screen

`ExtensionScreenView` draws the last render's tree:

| Tree   | Drawn by              | Keys                                                                |
| ------ | --------------------- | ------------------------------------------------------------------- |
| List   | `ExtensionListView`   | ↑/↓ by row                                                          |
| Grid   | `ExtensionGridView`   | Arrows by cell, through `PaletteGridGeometry`; one to eight columns |
| Detail | `ExtensionDetailView` | None; it scrolls, and its links open only when they are `https`     |
| Form   | `ExtensionFormView`   | Tab between fields, ⌘↵ for the first action, Escape to leave        |

- **The rows and the drawing come from one tree**, `ExtensionScreenSession.ui(matching:)`. Tinycast
  filters regular collections locally and passes custom searches to the extension. A command can
  request a new query or highlight a loaded row by ID.
- **⌘P opens a collection's filter.** Options may have groups, subtitles and icons. Changing the
  selected option keeps the query. Back restores the option by ID. An empty screen shows a
  centered spinner during its first load. Cached rows stay visible during a refresh.
- **Paged Lists and Grids load their first page on entry and when the search or filter changes.**
  Reaching the end requests the next cursor once. Tinycast appends rows by stable ID and discards
  pages from older searches or screens. A new query disables actions on the previous results.
  When an action refreshes the same search, the loaded pages are replaced together to keep the
  highlight in place. On failure, Retry in the list or in ⌘K requests the same cursor. A
  failed later page keeps the loaded rows, and a failed first page clears the previous search's rows.
  Back reloads the pages needed to restore the saved selection and scroll.
- **A List can preview its selected row.** Tinycast requests the row's Markdown and labeled metadata
  as selection changes, then places the preview below the List when space is tight. Its actions
  join ⌘K and apply to the item and query that produced the preview.
- **Deferred images load when visible** in List rows, Grid cells and the Actions menu. Each command
  can load four images at a time across those surfaces. Scrolling an image out of view or closing its
  surface cancels the load. Symbols scale to fit their slot. Remote artwork requires the extension's
  `network` permission. Fresh, cacheable remote previews can be reused after scrolling or reopening a
  command. Tinycast keeps them in a bounded memory cache.
- **The first declared action runs on ↵.** The ⌘K menu and each submenu place destructive actions
  last. The display order preserves shortcut assignments. In a Form, any action sends `submit` with every
  field's value. A collection's empty state can show its own icon and offer an action through the
  same keys and footer.
- **A Form sends one submit at a time.** A successful reply resets the form to the latest defaults
  and keeps edits made during the submit. A rejected reply keeps the draft and focuses and announces
  the first applicable field error. Dropdowns submit the selected value, and date and time fields
  submit calendar components.
- **The highlight moves as the render arrives.** It follows its row by ID. With search handled by the
  extension and previews off, a highlight on the first result stays at the top.
- **Push saves the current screen and replace uses its stack position.** Escape dismisses a presented
  control, then returns one screen at a time in the same worker. At the command root a launch from
  the Store can return to the Store. Other launches close the palette.
  Back restores the query, highlighted row and scroll against the latest tree. A removed row
  falls back to the closest remaining index. An ordinary List or Grid refresh keeps the query on
  the current screen even when every result changes. Switching between a List and Grid with shared
  item IDs keeps the query and follows the highlighted item if it is still in the results.
- **An action can clear its collection query on success** while the same screen and query are still
  current. The extension hears the new search text for a List or Grid that handles search.
- **An action can return to launcher search** from any depth, including the first screen. The
  launcher stays open and focuses its search field. Tinycast restores the query from the launcher's
  own frame unless the action requests an empty search. A direct launch has no query to restore.
  The extension receives only the outcome. A new action, navigation, an edited query or form draft,
  or hiding the palette invalidates a pending return.
- **Closing a command with a back stack releases its screens and stops the worker.** A process that
  ends while its screen is visible leaves a Detail drawn by Tinycast.

## Custom commands

`CustomCommandStore` supplies user-authored entries to `AppIndex` without joining the off-main
application scan. Custom commands are their own alphabetized section ahead of the built-in Commands
section, and reuse fuzzy ranking, favorites, visibility, keycap rendering and the launcher's flat
selection.

Only the display name is indexed. Activation resolves the stable UUID through the store and dispatches
to `ShellCommandRunner`; see [custom-commands.md](custom-commands.md) for persistence, hotkeys and
execution semantics.

## Quick Actions

`AppEntry.Kind.quickAction` is one section holding both halves. `CommandID.fixGrammar`, `.rewrite`,
`.translate` and `.summarize` publish the shipped four while `quickActionsEnabled` is on, each
carrying the action's own title and glyph so the launcher row and the settings row can never drift.
`CommandID.init(_ action: BuiltInQuickAction)` is exhaustive, so a fifth cannot reach the launcher
without one. They report `CommandID.entryKind`, the one place a catalog command claims a section other
than Commands.

Custom actions arrive through `AppIndex.setCustomQuickActions` as `quick-action:<uuid>` entries,
sorted by when they were made, and bind `HotKeyAction.quickAction(id:)`.

Quick Actions are one of the panes in `SettingsTab.ownedCommands`, so `Enable Commands` does not reach
them. **There is deliberately no `Enable Quick Actions` category toggle** either: a
`LauncherItemsSection(kind: .quickAction)` would be a second switch over rows the pane already lists.

Activation hands the action to `QuickActionCoordinator.run(_:)` **without** hiding the palette first:
the coordinator reads the displaced app and then hides, because after the hide the frontmost app is
Tinycast. See [quick-actions.md](quick-actions.md).

## Notes commands

`CommandID.showNotes`, `.createNote`, and `.searchNotes` publish the three Notes entry points while the
feature is enabled. Activation hides the palette without restoring focus and calls the matching
`NotesCoordinator` action; each `HotKeyAction` reaches that same boundary and rechecks enablement.

`AppIndex` projects the three commands together from `notesEnabled`, independently of File Search and
Quicklinks. They represent collection actions rather than individual notes, so Notes adds no
`AppEntry.Kind` or launcher section; it owns them through `SettingsTab.ownedCommands` instead, which
is what keeps them out of Settings › Commands while they stay in the launcher's Commands section. See
[notes.md](notes.md).

## Pane-owned commands

`SettingsTab.ownedCommands` names, per pane, the commands that pane lists itself. `CommandID.owner`
inverts it once into a lookup, `CommandCatalog.makeEntry` stamps the answer onto `AppEntry.settingsOwner`,
and three places read it: `FeatureCommandsSection` draws the pane's rows from it,
`LauncherItemsSection` filters an owned row out of Settings › Commands, and `VisibilityStore` skips the
category gate for it in both `isVisible` and `allowsHotKey`. Stamping the entry rather than sniffing its
id is what keeps "which pane owns this" out of the entry-ID namespace.

Eleven panes own commands today: AI, Quick Actions, File Search, Notes, Snippets, Navigation,
Window Management, Clipboard, Emoji, Calendar and Quicklinks. What is left in Settings › Commands is
the set no feature switch governs: Calculator History, Open Camera, the three backup commands, Check
for Updates, Tinycast Settings, About, Support and Quit.

A pane's list is also its display order, so `CommandID`'s declaration order is grouped by owner.
Nothing keys on that order (`CommandCatalog.all` sorts by name and every preference keys on the raw
value), so a command may be moved between owners without migrating anything.

## Navigation commands

`CommandID.switchWindows` opens every running app's windows as a palette screen,
`CommandID.switchWindowsBackwards` opens the same screen and steps it the other way, and
`CommandID.searchMenuItems` does the same for the front app's menu bar. All three are plain command
entries (no new `AppEntry.Kind` and no `VisibilityStore` category), owned by Settings › Navigation
through `SettingsTab.ownedCommands`, so `navigationEnabled` is their switch. Their invariants and
internals live in [navigation.md](navigation.md) and [menu-search.md](menu-search.md).

`RankingTests` covers the frecency curve, search-term retention and its 17-day gate, pruning,
persistence and both reset paths. See [testing.md](../testing.md#the-test-suite) for the test command.

Launcher rows ask for the point size they actually draw at, scaled by the
view's `displayScale`: 24/26/29pt becomes 48/52/58px at 2×. `IconCache` still rasterizes through its
96px canvas first (AppKit picks the representation and the drop shadow from that size), and then
keeps only the row-sized bitmap, in an 8 MB cost-capped row cache separate from the 32 MB one.

That cache holds **one size per path and stamp**: switching interface size replaces each entry
rather than accumulating all three. A lookup carrying a different size is a miss, so a row can never
paint a bitmap meant for another layout. Everything else (settings, symbols, artwork) keeps the
96px path and the persistent 32 MB cache. Fitted file-row icons keep their own transient 8 MB cache,
purged when its palette list disappears.

A file-icon key carries a `FileIconStamp` as well as the path (the bundle's own modification and
attribute dates plus its `Icon\r`) because pasting a custom icon in Finder leaves the bundle's
contents alone, so a path-only key served the bitmap decoded first for the rest of the session.
`AppIndex.scan` reads the stamp off-main into `AppEntry.iconStamp`, `EntryIcon.file` carries it, and
because it is part of `iconKey` the re-scan on the next palette open re-decodes exactly the apps
whose icon moved.

## Favorites

`FavoritesStore.keys` is the shared order for launcher entries, files and folders. The existing
`favoriteApps` preference and settings-backup field hold the whole list. App and command keys keep
their current spelling; file keys are absolute `file:///` URLs, with a trailing slash identifying a
folder. Resolving a saved file reads no filesystem metadata and needs no loaded index. Favorites keep
the saved path: renaming or moving a file requires adding its new location, and an unavailable path
stays removable and reports the ordinary open failure.

An empty query pins the section. `AppIndex.orderedResults` resolves the visible launcher entries;
`LauncherScreen` merges those with saved files in key order through `FavoritesStore.orderedItems`.
Its `pinnedFavorites` array feeds rendering, reordering and ⌘-digit slots. File favorites are hidden
while File Search is disabled, with their keys retained. **Show in launcher** controls indexed search
hits, so turning it off keeps explicit file favorites available.

The ⌘K menu carries **Add / Remove from Favorites** (⇧⌘F) on launcher entries and file results in both
root search and Search Files, plus **Move Favorite Up / Down** (⌥⌘↑ / ⌥⌘↓) in the launcher Favorites
section. A move row is only built in a direction that exists. `FavoriteActions` builds the shared
menu rows; the launcher supplies the same calls its chords use so selection and scrolling agree.

`FavoritesStore.exchange` swaps two stored positions rather than removing and re-inserting. Hidden
or unindexed launcher entries keep their keys and slots, so exchanging two visible keys leaves those
entries untouched.

Both actions resolve the current order after mutation. A move follows its entry; a toggle stays in
Favorites, selecting the top on add or the neighbour above the removed row. A typed query pins no
favorites and keeps its selection when one is toggled.

### Widgets and the start of the results

[Launcher widgets](widgets.md) occupy one selectable row before the Join Meeting card when Search
is empty. `LauncherScreen` records the prefix length as `entryStart` when it constructs the rows.
Use that offset for favorites, including files, their actions and reselection after edits.
`WidgetNavigation` compensates for a join card or widget row appearing or disappearing. The
normal landing row remains the first result after the widgets. A nonempty query removes the row.

### ⌘-digit slots

`FavoriteSlots` (`Launcher/Model/FavoriteSlots.swift`) defines ten local palette slots: **⌘1…⌘9 then
⌘0**. They match the physical number row, not the character produced by the current keyboard layout,
so the same positions work on QWERTY and AZERTY. The same slots address pinned Clipboard entries in
that screen; the eleventh favorite is still listed and reorderable, and simply has no slot.

Both palette sizes serve the chords from the same prefix, because `paletteIsCollapsed` already
requires an empty query: **compact implies empty implies `pinnedFavorites` is the visible section**. That
is why `LauncherScreen.pinnedFavorites` feeds the chords and the numbered rows alike, rather than
the compact bar re-deriving an empty-query order of its own. The compact bar draws no favorites, yet
every slot still launches one.

Holding ⌘ swaps each numbered row's kind label for its chord. `PalettePanel` publishes the modifier
into `PaletteState.commandHeld` from `.flagsChanged` and clears it in `resignKey`, not in `prepare`,
which a re-show that preserves state skips entirely. The flag flips **400 ms after** the press, not
on it: every ⌘ chord in the palette starts as a ⌘ press, so revealing on the down edge flashed the
numbering under ⌘↵ and ⌘K. `noteCommandHeld` schedules the reveal and any release cancels it, so a
chord's own tap never outlives its keystroke while a deliberate hold still lights every row. A key
pressed under ⌘ calls `noteCommandChord`, which cancels the reveal and hides any shown numbering until
⌘ is released: a chord whose work outlasts the delay, such as ⌘, starting Settings, would otherwise
light the rows before the palette leaves. **`SlotChordReveal` observes that flag itself**, in the
launcher, file and clipboard rows alike: reading it any higher would attach it to `RootPaletteView`'s
body and rebuild the whole palette on every ⌘ press, where this read re-runs only the trailing label
of each numbered row the `LazyVStack` has realized. Each chord slides in from the trailing edge as the
label under it fades, over `SlotChordMotion.reveal`; Reduce Motion keeps only the fade. Clearing is
never animated, so a release or a chord leaves nothing behind. The digit each row shows is carried on
its `Row` case from the section build, so no row searches for its own position.

## Hiding one result

**Hide from Search** in a result's ⌘K menu (⇧⌘H) clears the item's visibility checkbox in
Settings. Both call `VisibilityStore.setItemVisible(false,…)` with the entry's `preferenceKey`.
The title and icon stay legible. The alias field is disabled until the item returns to search.
A hidden command with a shortcut explains that its shortcut still works. If the modifier-key
listener needs access, the row names the missing permission instead. Favorites, aliases and
ranking survive the round trip.

Turning off the whole feature pauses its shortcuts and preserves their bindings. `allowsHotKey`
checks the category switch. Feature-owned commands use their own feature switch. For example,
hiding Search Emoji & Symbols still lets its shortcut open the picker. Turning off **Enable Emoji
Search** pauses the shortcut until the feature is turned back on.

The row is offered only where Settings can undo it, and `KindDescriptor.canHideFromSearch` is that
rule: per kind, and a new `Kind` case has to answer it to compile. Applications, System Settings,
Commands, Quick Actions, System Actions, Window Commands, Window Layouts and Rooms each draw a per-row
checkbox in their pane, so they carry it. Snippets do not: their pane lists a record
with its own switches, not a launcher checkbox; a hide nothing in Settings can visibly undo is a
trap, not a shortcut. Quicklinks and custom commands differ: each editor has its own **Show in root
search** switch, so the row offers **Hide from Root Search** and `hideFromSearch(at:)` clears that
`showsInRootSearch` flag instead of writing `VisibilityStore`.
`AppActionsMenu` adds the query-driven guard the favorites row already uses: a typed URL lives only
for its query and has no preference to write.

Hiding shrinks the list under the action that ran it, so `LauncherScreen.hideFromSearch(at:)`
re-reads the order and drops the highlight into the index the row vacated, clamped to what is left,
the move `selectFavorite` already makes. The palette stays open on the same query, with focus
untouched. One function answers both the menu row and the chord, and it re-tests eligibility rather
than trusting the caller, so ⇧⌘H falls through to whatever else wants the press on a row that offers
no such menu item.

## Reveal in Finder

Application and System Settings results expose **Show in Finder** in their ⌘K Actions menu and on
**⌘↵**. Synthetic command results have no filesystem location, so neither the menu row nor the
shortcut is available for them. `AppEntry.canRevealInFinder` is the one rule both the menu row and
the key handler read, so the advertised chord can't drift from the behavior.

`AppLauncher.showInFinder` is every feature's reveal. `activateFileViewerSelecting` leaves the file
viewer to bring itself forward, and macOS refuses that request while Tinycast is `.regular` (an open
Settings or About window) yet inactive, which the non-activating palette makes common. Only in that
state does the reveal also open the viewer named by the global `NSFileViewer` default, Finder when it
is unset, so every other reveal is exactly the one system call.

## Dragging an application out

An application row drags its bundle onto the Dock, into a System Settings privacy list, or anywhere
else that takes an app. `AppEntry.canDragOut` (`KindDescriptor.canDragOut`, true for `.application`
alone) is the one rule: a Settings pane or a shortcut dropped on another app opens nothing there,
and every new kind has to say so to build.

The row uses `onRowTap(drag:)` from `DesignSystem/Interaction/RowClick.swift`, the tap-shaped sibling
of the clipboard's and File Search's `onRowClick(drag:)`. A launcher click launches rather than
selects, so the press **activates on the release**, the one moment a press is known not to have
become a drag. A row that cannot drag gets plain `onTapGesture`, so every other kind, the fallbacks
and the lead card keep SwiftUI's own gesture. The operation is **copy only**, as
[clipboard.md](clipboard.md#dragging-out) explains: on the boot volume a file-URL drag would default
to a move, and moving an app out of `/Applications` is never what a launcher should do. The image is
the shared icon bitmap when it is warm and `NSWorkspace`'s otherwise, never a decode, and a landed
drop hides the palette through `PaletteCoordinator.dragLanded()`.

## Quitting and restarting apps

`RunningAppsMonitor` (live from a KVO observation of `NSWorkspace.runningApplications`) drives both the
row's running dot and the availability of the running-only actions. It observes the list rather than
`didTerminateApplicationNotification`, which arrives while the list still holds the quitting app, so
reading the list there left the dot on until some later launch or quit:

- **Quit Application**: a row of an app's ⌘K Actions menu, shown only while that app is
  running, also bound to **⌃⇧Q** on the selected row. The chord guard mirrors the menu row's
  condition (an `.application` entry that `RunningAppsMonitor` reports running) so the key never
  swallows a press it won't act on, and it's skipped in the compact bar, which shows no selection.
  `AppLauncher.quit(bundleID:url:)` terminates instances at the selected path and reports whether
  anything was running; the palette only dismisses when something was, and it restores focus unless
  the app it just quit _was_ `previousApp`.
- **Force Quit Application**: the row below it and **⌃⌥⇧Q**, on the same guard and
  the same dismissal. `AppLauncher.quit(bundleID:url:force:)` sends `forceTerminate()` instead, so the
  app gets no chance to save or refuse.
- **Restart Application**: the row above Quit and **⌘R**, on the same guard: all three chords resolve
  their target through `LauncherScreen.runningApplication(at:)`, the single place that condition
  lives. `AppLauncher.restart(bundleID:url:)` snapshots instances at the selected path, subscribes to
  `NSWorkspace.DidTerminateApplicationMessage` _before_ terminating so an instance that exits at
  once can't outrun the wait, then reopens the bundle once every snapshotted PID has gone. The wait
  is bounded by a five-second grace: a quit an app refuses, or one sitting behind a save sheet the
  user leaves standing, relaunches nothing and leaves that app running. The palette dismisses the
  moment the quit is asked for and never restores focus: either the relaunch takes it, or the app
  that refused the quit is the one asking for it.
- **Quit All Applications** a system action. `AppLauncher.quitAllTargets()` is the
  policy (every `.regular` app except Finder (`terminate()` only relaunches it) and Tinycast,
  excluded by PID because About/Settings temporarily flips it to `.regular`). `SystemActionCoordinator.quitAllApps()`
  resolves that list **once**, confirms it with an `NSAlert`, then terminates exactly what was
  confirmed. The palette hides before the alert: it is a floating panel and would sit above it.

Every quit but Force Quit is a graceful `NSRunningApplication.terminate()`, so an app with unsaved
work still puts up its own save sheet.

The ⌘K menu samples `isRunning` **once, when it opens** (`RootPaletteView.openActions()`), so an app
launching or quitting elsewhere can't add or drop those rows while the menu is up, the same freeze
the rest of the menu already has ([palette.md](palette.md)). Only `LauncherList` observes
`RunningAppsMonitor` live, for the running dot.
