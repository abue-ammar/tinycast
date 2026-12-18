# Search Files

Search Files is a palette screen for opening any file or folder on the disk. It searches Tinycast's own
filename index, built by crawling the search scopes and kept current from FSEvents. Spotlight is not
involved. Turn on File Search in Settings to use the Search Files command or its global shortcut.
**Include file results in the launcher** adds the top hits to root search. The
design follows [fsearch](https://github.com/noahdunnagan/fsearch).

`Sources/FileIndexing/` owns the crawler, snapshot format, search policy and ranking.
`Helpers/FileIndexHelper/` runs the initial crawl. `Tinycast/Features/FileSearch/` owns
the file watcher, index lifecycle, previews and search UI.

## Invariants

- **The crawl runs in `FileIndexHelper`, never in the app.** On macOS 27 malloc keeps freed small blocks
  dirty, so a crawl inside the app would leave its peak behind for good. The helper writes the index and
  exits; the app only maps the file, whose clean pages never count toward its footprint.
- **Scopes are the crawl roots.** Only what lies under a scope appears in indexed results. A scope inside
  another stays listed but folds into it at crawl time, and a cleared list indexes nothing. The default
  is home (`~`): the rest of the disk is the system's, and apps are the launcher's.
- **A matching ignore pattern skips a folder and everything in it at crawl time.** Changing either list
  rebuilds the index after a one-second debounce. Changing the crawl roots withdraws old results,
  including Recent, at once. Changes to ignore patterns can keep the index until the new one maps.
- **Hidden files are indexed only with Include hidden files on, and it is off by default.** The crawl
  skips a name that starts with a dot in `FileIndexCrawler.append`, the one place a listing is made, so a
  rebuild, a live diff and the walk of a new folder always agree. Bundle contents are always indexed and
  rank last (see Searching). Mount points are never entered, which keeps firmlinked files from appearing
  twice through `/System/Volumes/Data` and keeps other volumes out.
- **A crawl never downloads.** Every listing runs with `IOPOL_MATERIALIZE_DATALESS_FILES_OFF` on its own
  thread, so dataless iCloud and File Provider items are listed as they are.
- **A live update is idempotent.** Every FSEvents event relists one folder and diffs it, so a replay, a
  duplicate or an event that races a rebuild changes nothing twice.
- **File Search is off by default, and off means no index on disk.** Disabling stops the watcher, cancels
  any build and deletes `Application Support/<bundle id>/FileIndex/`.
- **The shipped ignore rules are compiled in and never persisted.** `fileSearchIgnorePatterns` stores
  only what the user added and `fileSearchRemovedDefaultPatterns` only the shipped rules they removed,
  so changing `FileSearchIgnoreList.defaults` reaches installs that already ran. Every row can be
  removed, and **Restore Defaults** clears both lists. Scopes are one stored list that `defaultScopes`
  only seeds.
- **Indexed hits in the launcher are off by default.** When excluded, a keystroke never reaches
  the index or observes the session. Explicit file favorites still answer by filename from saved
  paths. Disabling File Search hides those too.
- **A superseded query never publishes.** The session runs one search at a time, keeps only the newest
  pending request, and checks its revision before publishing.
- **Share is the one system popover, and the palette stays up under it.** `AGENTS.md` keeps Tinycast's
  own dialogs because a question or a report is Tinycast's to word. A share sheet is neither: it is
  AirDrop, Mail and Messages, and re-drawing it would mean re-implementing the transports and losing
  whatever the system adds. So this row hands off, and the two rules it does keep are that the palette
  is never hidden and that the row stays visible beside the sheet, which is what anchoring to
  `PaletteWindowController.anchorView` buys. The picker is retained on the coordinator, because it
  dies with its last reference, and `NSItemProvider(contentsOf:)` failing (a file that vanished between
  the query and the keystroke) leaves the palette exactly as it was, which is the only failure this row
  can have.

## Building the index

The current implementation checks `Permissions.hasFullDiskAccess()` before indexing. It tries to
open a protected file without prompting. If that check fails, the pane and the palette explain how
to grant Full Disk Access. On macOS 27.3 and later the button opens Privacy & Security, where the
user selects Full Disk Access. Older systems open the pane directly. This check cannot tell which
individual folders Tinycast can read. Choosing an existing scope again retries the build. Returning
to Settings refreshes the main app's access check. Neither action grants access from a saved path.

The helper builds a fresh snapshot from the roots it can list, including empty folders. If no
root can be listed, the app withdraws the previous snapshot and reports a failed build. A missing
scope alongside a usable root stays marked as missing in Settings. The helper skips inaccessible
descendants of readable roots. Losing Full Disk Access clears the live index and removes its cache.
After a new grant, automatic refresh and manual retry both require a fresh scan.

`FileIndexer` (main actor) owns the lifecycle. With the feature on and access granted it maps
`FileIndex/index.bin` if its fingerprint matches the current `FileSearchPolicy`, and otherwise launches
`Contents/Helpers/FileIndexHelper` with the output path and the policy's `Request` as JSON. The helper
prints its running entry count every 100 ms, which the Settings pane and the palette show.

`FileIndexCrawler.Crawl` lists folders with `getattrlistbulk`: one call returns hundreds of entries with
their type and mtime, so nothing is stat'd. Up to eight workers share one folder stack behind an
`NSCondition` and stop once it is empty and none is busy. The FSEvents id is read before the crawl starts
and stored in the index, so the first replay covers everything that changed while it ran.

`FileIndexSnapshot` writes the result in **block order**: the roots first, then each folder's children as
one run sorted by name bytes, blocks depth first. A lookup is a binary search per path component, and a
folder's whole subtree is the single range `childStart..<subtreeEnd`.

The layout follows fsearch's to stay small, about 9 bytes per entry plus each distinct name once:

- **Interned names.** An entry holds a name id; each distinct name is stored once with its 64-bit
  character mask. Shared names (`index.js`, `Info.plist`) cost 4 bytes per extra entry.
- **Folder-only fields.** A bitset marks directories, and a rank per 64 entries turns an entry into its
  folder number, so the child range and subtree end exist only for folders.
- **No parent column.** Children are contiguous, so a parent is the owner of the block holding the entry:
  a binary search over the block starts, needed only to build the ~200 paths a search shows.

Per entry that leaves the name id, mtime and prior. The sections are 8-byte aligned, the header bounds
every count before the layout is computed, and the file is written beside its final name and renamed
into place.

## Searching

`FileSearchQuery.prepare` folds the query (lowercase, no diacritics) into terms and ORs their character
masks. `FileIndex.search` runs in two passes, each split across the cores with `concurrentPerform`. The
first scores every **distinct name** once: it skips a name whose mask lacks a query character, then
requires every term as a case-insensitive substring. ASCII names are compared as bytes; a name with
non-ASCII bytes is folded through Foundation first. The second walks the entries and keeps those whose
name matched, adding the entry's prior and applying the type filter. Each chunk keeps its best 200, only
the overall best 200 have their paths built, and the overlay of live additions is scored the same way.

One score orders the results: exact name +4000, name starts with the first term +2000, first term at a
word or camel-case boundary +1000, terms typed in order +1500, first term ending a word +500, the prior
× 1500, minus 4 per name byte. Ties go to the shorter path.

A query of two to eight terms that leaves room under 200 also matches **through folders**, so
`claude surge skill` finds `~/.claude/skills/surge/SKILL.md`. An entry qualifies when its name holds at
least one term and the folders between its scope root and itself start a word with every other term.
These hits list after every name hit, so they never reorder one, and a single term or a list the name
pass already filled does no extra work. Each term is one bit of a `UInt8`: the pass works out every
distinct name's held and word-starting terms across the cores, gives each folder its own set in
parallel, ORs each parent's set into its children in one forward pass (folders are numbered in entry
order, so a parent always comes first), and then walks only the children of folders whose set is not
empty. A hit is scored on the first term its name holds, with the bonuses above; the overlay of live
additions takes its folders from its path.

A `/` separates terms as a space does, since no name holds one, and a leading `~/` or a bare `~` is
dropped, so `tinycast/Tinycast/App` or `~/.claude/skills` matches through folders like the same words
with spaces.
A query that reads as a local path (`/`, `/…`, `~`, `~/…` or a local `file://` URL) is also checked on disk.
With Full Disk Access this works during the first crawl or with an empty scope list. When the type filter
admits it, the entry lists first, even if it is hidden, ignored or outside every scope. The filesystem
resolves parent components and supplies the canonical spelling used to deduplicate indexed hits. A path
that names a symbolic link directly keeps that link as the target of row actions.

`prior` is set per folder at crawl time and inherited by its files: 2 under home and the cloud drives,
1 elsewhere in plain sight (`/Applications`, `/Users/Shared`) and for hidden paths, 0 for system
folders, `~/Library` and anything inside a bundle. A hidden path at 1 stays out of Recent and out of
the live diff's date comparison, so a tool that writes under `~/.claude` all day costs nothing.

An empty query lists **Recent**: the 20 newest files with prior 2, by modification date. The session
keeps those rows across closes and recomputes them in the background whenever the index is swapped in
or a live update reaches a file Recent can list, so the screen opens on current rows at once. That
recompute updates the kept rows while the published list holds still. When an index swap also re-runs
the visible query, Recent reloads beside it, so neither waits for the other or holds back a typed query.
A newer recents request supersedes an older one, even if the older one finishes last.

Search results follow **Pop to Root Search**: closing with **Immediately** clears the session at once.
With a delay, results stay with the preserved query until the reset fires; reopening before it fires
keeps them. Live updates never re-run a published query, so a file removed meanwhile still lists and
reports the failure when opened. Icons and previews are still purged on close.

The 2026-10-13 measurement (`/System /Applications /Library /usr`, 844,911 entries) crawled in 5.2 s
with a 103 MB helper peak and wrote a 16.6 MB index, down from 40 MB before names were interned and
the per-entry folder and parent columns dropped. With whole-module optimization, queries took
0.3–2.7 ms and single letters 3.4 ms. On 2026-11-18 (857,059 entries)
single-term and name-filled queries were unchanged by folder matching, and queries completed through
folders (`lproj localizable`, `appkit resources`, `xcode plist`) took 2.2–3.5 ms: about 1–1.5 ms for
the folder pass, the rest for building the rows it adds.

## Live updates

`FileSystemWatcher` streams folder-level FSEvents for the roots from the snapshot's event id on a utility
queue, with a one-second latency and `NoDefer`: a lone change lands at once, and a folder that keeps
changing is relisted about once a second instead of once per event. fsearch's 10 ms latency relisted a
5,000-entry folder written 100 times a second about 58 times a second, a sixth of a core (#1599). A batch
that changes the item count, or adds, removes or re-dates a file Recent can list, asks the main actor to
redraw the count and recompute Recent at most once a second; any other batch never leaves the events
queue. `FileIndex.recentRevision` is how a batch tells: it moves only for those files. For each
event `FileIndex.apply(folder:)` acts only if the path is an indexed folder; any other event is in an
ignored subtree, or it belongs to a new folder that its parent's event will find. The folder is relisted
through one reused `FileIndexCrawler.Lister` and merged against its block: both sides are sorted by name
bytes, so an unchanged row costs a `memcmp` and allocates nothing. Only a real difference builds a
String: a removed entry is marked dead (a folder's whole subtree range at once), a new one joins the
overlay (a new folder is walked whole), and a new mtime replaces the base row from the overlay. Dates
are compared only for files Recent can list, so cache and log churn elsewhere costs nothing. This
matters on macOS 27, where malloc keeps freed small blocks dirty: replaying a launch's backlog through
per-row Strings left about 30 MB behind, and the merge keeps a cold start level with Spotlight's.
The diff reads a copy of the state that is released before its result is written, so writing never
copies the overlay: holding that copy across the write cost 1.7 ms per change at 30,000 overlay entries.
`MustScanSubDirs` rescans a folder recursively. History loss at or above a root, a moved root or more
than 100,000 changes since the snapshot trigger a background rebuild.

## Type filter

`FileSearchFilter` is the header's **All Types** pop-up: All Types, Folders, Documents, Images, Audio,
Videos, Archives. Each case names the `UTType`s it admits. The index records no type, so
`contentType(extension:isDirectory:)` derives one from the extension: a folder whose extension is a
declared package (`.rtfd`, `.pages`) is that document, and any other folder is a folder.

The filter lives on `PaletteState` beside the clipboard's, is reset on every summon, and is never
persisted. ⌘P and the header button open it through `PaletteFilterAction` and the one `PopoverMenu` path
`RootPaletteView` uses for every in-window menu; changing it resets the selection, snaps the scroll and
re-runs the query.

## Scopes and ignore patterns

Scopes are stored tilde-abbreviated in `fileSearchScopes` so a backup taken on one machine still points
somewhere on another; `/` is shown as the startup volume's name. The helper resolves each root with
`realpath`, since FSEvents reports real paths.

`FileSearchIgnoreList` compiles each pattern once into one of three buckets:

| Pattern shape                     | Matched against                        | Example                      |
| --------------------------------- | -------------------------------------- | ---------------------------- |
| no `/`, no metacharacters         | the entry name, case-insensitively     | `node_modules`               |
| no `/`, has `*` `?` `[`           | the entry name, via `fnmatch`          | `*.tmp`                      |
| contains `/`, or starts with `~/` | the whole absolute path, via `fnmatch` | `~/Movies`, `**/[Cc]ache/**` |

The defaults skip what a search for one's own files never wants: build output and dependency
folders (`node_modules`, `.git`, `build`, `DerivedData`, `.venv`, …), the worktrees AI coding agents
keep (`**/.claude/worktrees`, `**/.codex/worktrees`, `**/conductor/workspaces`, …), each a full copy of
a repository, the Photos library, the Trash,
the `~/.cache` and `~/.npm` caches, and the noisy parts of `~/Library`: `Application Support`,
`Caches`, `Containers`, `Developer`, `Group Containers` and `Mail`. Together they hold most of a home
folder's entries and most of its churn: one browser's cache alone rewrites tens of thousands of files
on every page load. `Preferences`, `LaunchAgents` and the cloud drives stay indexed. `/Library/Caches`
and `/private/var/folders` cover a scope added outside home.

The pane lists `FileSearchIgnoreList.patterns(added:removedDefaults:)`: the defaults the user kept,
then what they added. Adding a removed default takes it off the removed list rather than storing it
twice, and a default repeated in `fileSearchIgnorePatterns` is ignored, so a shipped rule has one
switch.

`fnmatch` runs with `FNM_CASEFOLD` and without `FNM_PATHNAME`, so `*` spans `/`. Name patterns read the
NUL-terminated name straight out of the `getattrlistbulk` buffer. A path pattern whose last component
is literal (no `*` or `?` there, and no `[` or `\` anywhere, so every `/` is a real slash) first
compares that component with the entry name by length and `strcasecmp`, so an unrelated entry builds no
path and `**/.claude/worktrees` costs a crawl no more than `~/Movies`. Other wildcard and escaped paths
keep the full-path match.
**Add Folder…** stores the chosen folder as a `~`-relative path pattern.

## Palette and actions

`FileSearchScreen.rows` is the exact flat selection order rendered by `FileSearchList`. Results sit in a
290pt column beside a preview pane, split by the same `Theme.Colors.separator` hairline the clipboard
draws. The list uses the shared Results header, row metrics, edge dissolve, thin scrollbar and scroll
intent; its header reads **Recent** on the blank screen and **Results** under a query. A row shows
a fitted native file icon and the full filename: a folder prefixed by its parent's name, dimmed, since
half the folder hits on a developer machine are some `src` or `Tinycast`. The path itself is the preview's
`Where` row rather than a second column the narrow list has no width for. A click selects and a double
click opens, both through `onRowClick`, which answers on the press: `.onTapGesture(count: 2)` makes the
single tap wait out the system's double-click interval first, and that wait _is_ the second a click used
to take before the preview moved.

Fitted row icons use a separate 8 MB transient cache. Leaving the list or hiding the palette purges it
and invalidates in-flight decodes, so scrolling stays warm within one result set without retaining its
icons after File Search closes. Persistent launcher icons remain in their own cache.

The preview pane is the file itself over an Information block: Name, Where, Type, Size, Created,
Modified. The stage is **16:9 and sized before the block beneath it**, which then scrolls in whatever is
left; without that layout priority the aspect ratio shrinks to the leftover height instead of claiming
it. `FileSearchPreviewKind` picks what draws the file, and `FileSearchSurface` mounts it:

| Kind                            | Surface                         | Why not QuickLook                                                                        |
| ------------------------------- | ------------------------------- | ---------------------------------------------------------------------------------------- |
| movies, audio                   | `FileSearchMediaPlayer`         | it draws a movie's first frame but never plays one inside a non-activating panel         |
| PDF                             | `PDFSurface`, PDFKit in process | it draws a PDF in an out-of-process `NSRemoteView` that never scrolls inside the palette |
| text QuickLook shows as an icon | `PlainTextSurface`              | it draws many declared text types (`.yml`, `.css`) and every undeclared one as an icon   |
| everything else                 | `QuickLookSurface`              | -                                                                                        |

The extension decides without touching the disk, except where it cannot: an undeclared extension
(`.jsx`, `.vue`) or `.ts`, which the system declares as MPEG-TS video. Those read their first 256 KB
off the main actor once per selection: no NUL and valid UTF-8 is text, anything else falls back to
what the extension declares. `PlainTextSurface` copies QuickLook's own text preview (fixed-pitch 11pt,
3pt inset, unselectable), so a `.jsx` reads like a `.swift`.
**Nothing autoplays**: arrow-keying a list must not start a movie.
The player view is `KeyboardFocusRefusing`, so clicking its transport leaves the caret in
the search field; see [palette.md](palette.md#the-keyboard-belongs-to-the-search-field).
The player is File Search's own, deliberately: the clipboard's preview is a separate surface with its own
sizing, and copying forty lines of `AVPlayerView` teardown is the cheaper trade.

**The surface outlives the selection**, and there is no timer in front of it. A move hands the same
`QLPreviewView` another item rather than closing one and building the next, which is the whole cost:
measured against the real machinery inside a panel shaped like the palette's (borderless, floating,
non-activating), a swap paints in about 8 ms, and the first load in a process in about 130 ms. Nothing
about that is worth debouncing, and the debounce that was there only made a click feel slow. The surface
is torn down by not being mounted: when the palette is ordered out, or on
a folder, whose preview is its icon. Information rows are the compact variant; their disk reads happen once per selection
in a detached task, never in `body`, and a folder shows no Size: its own record is a few bytes, which is
never what the row means.

| Row                         | Chord | What it does                                                                                                                                                                                                                                                                                                                                      |
| --------------------------- | ----- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Open File / Open Folder     | ↵     | `NSWorkspace`'s asynchronous configuration API; hides the palette without restoring focus, and reports a failure through the dialog controller                                                                                                                                                                                                    |
| Show in Finder              | ⌘↵    | reveals and dismisses                                                                                                                                                                                                                                                                                                                             |
| Quick Look                  | ⌘Y    | see [Quick Look](#quick-look); only on a file the system previews                                                                                                                                                                                                                                                                                 |
| Share…                      | None  | `NSSharingServicePicker`, anchored to the palette's trailing edge so the row it was opened from stays visible beside it. Escape or a click elsewhere dismisses it, and the palette is never hidden, so the flow returns to the same row. There is no chord: the destinations are the system's, and it is the only place a system popover is right |
| Copy File                   | ⇧⌘C   | the file itself on the pasteboard through `PasteboardFiles.write`, which declares `.fileURL` and the path as `.string`                                                                                                                                                                                                                            |
| Copy Name                   | ⌥⌘C   | through `Paster`, palette stays open                                                                                                                                                                                                                                                                                                              |
| Copy Path                   | ⌃⌘C   | the standardized path, palette stays open                                                                                                                                                                                                                                                                                                         |
| Paste File to …             | ⇧⌘V   | `Paster.pasteFile` into the recorded Tinycast editor or external app                                                                                                                                                                                                                                                                              |
| Add / Remove from Favorites | ⇧⌘F   | saves the file or folder in the launcher’s shared Favorites order                                                                                                                                                                                                                                                                                 |
| Move to Trash               | ⌃X    | `FileManager.trashItem` off the main actor, then the row leaves the session                                                                                                                                                                                                                                                                       |

None of the copies is marked with `ClipboardManager.internalType`, so a copied file enters clipboard
history like any other copy. Move to Trash rides the clipboard's own ⌃X, asks nothing first (trashing is
undoable, as it is for Uninstall and for an extension's `trash`) and has no ⌃⇧X counterpart, since there
is no "all" to trash. The three ⌘C chords differ only by their second modifier, which
`PaletteShortcut` reads in order: ⇧, then ⌥, then ⌃; bare ⌘C stays with the search field.

The first in-flight query says nothing (the rows it is about to replace would only flash a message); an
empty completed query says what the active filter admits ("No files found", "No images found"), and a
blank screen with no recents says "Type to search files and folders". Without Full Disk Access the screen
says so and ↵ opens the Privacy & Security pane; during the first build it shows the running item count.

### Quick Look

⌘Y opens the selected file in the system's `QLPreviewPanel`, driven by `PaletteQuickLookController`, which
[Clipboard History](clipboard.md#quick-look) shares. `PaletteWindowController`, the palette's window delegate,
owns it and answers Apple's `…PreviewPanelControl` methods.
The panel is made non-activating, so it takes key as the palette does: `NSApp.activate()` is only a request,
and when macOS refuses it the keys go to the app behind. It sits at `.dialog` level, above the palette.

The palette stays up behind it. Escape, Space, ⌘Y and the close button close the panel, and ending control
makes the palette key again. Hiding the palette closes the panel. When key leaves both windows, so
`NSApp.keyWindow` is nil, both close; a share menu opened from the panel keeps it open.

**Only a file the system previews offers the row and answers the chord.** macOS has no public query for
that, so `Platform/Files/QuickLookPolicy.swift` follows the types the system's own plug-ins declare, from the
extension and without touching the disk. Off-screen `QLPreviewView` runs set the limits of the list:

- Media must also be in `AVURLAsset.audiovisualContentTypes`, which leaves out `.mkv` and `.webm`.
- `.ts` and `.mts` are refused, because they are as likely to be TypeScript as video.
- XML matches exactly: an `.rss`, `.xib` or `.mobileconfig` conforms to it and draws as an icon.
- Contact cards are left out, because their preview needs access to Contacts.
- 3D models are an exact list, because a `.gltf` conforms to JSON and draws as an icon.
- Folders, packages, undeclared extensions and types only another app's plug-in previews are left out.

### Dragging out

A row drags its file or folder straight into another app (a Finder window, a browser's upload field,
a mail being written) through the same `onRowClick(drag:)` the clipboard uses, so the press, the
**copy-only** operation and the fly-back are the ones [clipboard.md](clipboard.md#dragging-out)
explains. Copy matters more here than there: every result is the user's own file, and on the boot
volume a plain file-URL drag would default to moving it. The image is the row's fitted tile, already
warm by the time a pointer can reach it; a landed drop hides the palette through
`PaletteCoordinator.dragLanded()`. There is no stat first: a result is at most the Pop to Root Search
delay old, since the reset clears its session.

## In the launcher

**Include file results in the launcher** (`fileSearchShowInLauncher`) adds a **Files** section
between ranked results and the `Use "…" with` fallbacks, so ↵ on a typed app name never
opens a file. It lists the top five hits (`FileSearchQuery.launcherLimit`) once the trimmed query has
three characters (`launcherMinimumLength`), the threshold category search uses. Shorter queries
cancel the search and release its rows, except a path with no words (`/`, `~`, `~/`), which lists only
its own row.

The launcher borrows this screen's `FileSearchSession` rather than keeping its own. Only one palette
mode shows at a time, so nothing is held twice. An index swap or a trashed row updates both. And the
Search Files fallback opens on the request the launcher just answered, with its rows already listed.
`FileSearchCoordinator.searchFromLauncher` is the one entry point: `RootPaletteView` calls it per
keystroke and when the launcher becomes the mode, and `applyLauncherFiles` re-runs it when the switch
changes. `cancel()` returns early on an idle session, so with the section off a keystroke publishes
nothing.

A Files row is not an `AppEntry`: no `Kind`, ranking, alias or Hide from Search. Files and folders
can be favorited through ⌘K or ⇧⌘F in either screen; their saved paths join the launcher’s Favorites
section, share its reordering and ⌘-digit slots, and survive relaunch and settings backups. Explicit
favorites remain searchable by filename at any query length with indexed results off. Matching
favorites lead indexed file hits in the Files section, with repeated paths removed and the same
five-row cap. Disabling File Search hides file favorites without deleting them. It is
`LauncherScreen.Row.file`, id-prefixed `file-` because an application's entry id is its bundle path. It
draws `FileSearchRow` with its location (name, dimmed parent path, then File or Folder) and answers
the screen's own row actions: ↵ opens, ⌘↵ reveals, the Quick Look, copy, paste and trash chords run
`FileSearchActionsMenu.perform`, and a row drags out as a copy. Row icons come from the same transient
fitted cache, purged when the palette hides.

## Invocation

Settings ▸ File Search owns three independent choices.

- **Enable File Search** (`fileSearchEnabled`) starts the feature and makes its shortcut available.
- **Include file results in the launcher** controls indexed hits in root search.
- The checkbox beside Search Files controls visibility of the command itself.

The pane also shows Full Disk Access, index status, **Rebuild Index**, scopes, **Include hidden
files** (`fileSearchIncludesHiddenFiles`) and ignore patterns. A backup can restore the lists.
Full Disk Access requires approval on this Mac.

`AppCore` observes the switch and asks `FileSearchCoordinator` to project `CommandID.searchFiles` into
the launcher and to start or stop `FileIndexer`; a second observation hands it the new policy when either
list changes. The coordinator also
guards entry into `.fileSearch`, so neither a stale selected command nor the global shortcut can open
the screen after the feature is disabled. Disabling cancels the session and returns an open File Search
screen to the launcher without changing palette visibility.

Search Files is bindable like every other built-in command: `AppEntry.hotKeyAction` answers
`.command(.searchFiles)`, so its launcher row prints a bound chord as a keycap.

This pane is the command's only one: `SettingsTab.ownedCommands` names it, so Settings ▸ Commands
neither lists it nor gates it behind `Enable Commands`. Launcher visibility is `VisibilityStore`'s,
keyed on the entry's `preferenceKey`. The entry behind it comes from
`CommandCatalog.entry(for:)` rather than `AppIndex`, because the index drops the command entirely while
the feature switch is off, exactly when the pane still has to draw the row. Hiding the command leaves
the shortcut working, as it does for every other feature.
