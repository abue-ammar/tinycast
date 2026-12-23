# Backup

Export and import of Tinycast's own data as a single `.tinycast` file, plus the entry point for
importing a Raycast export. The feature lives in `Features/Backup/`.

A backup carries one independently selectable category per feature with data of its own, ticked on
export and again on import: **Settings & Shortcuts**, **Clipboard History**, **Snippets**, **Notes**,
**Quicklinks**, **Custom Commands**, **Window Management** and **Launcher Learning**. What never
travels is listed below them under **Not Included**, each with its reason, so no feature looks
forgotten.

## Invariants

- **`SettingsBackup`'s mirror is hand-written, and reflection is never the fix.** `AppSettingsKey` owns
  every key `AppSettings` persists; `SettingsBackupCoverage` says which of them `SettingsData` carries,
  which are sourced from somewhere other than `UserDefaults`, and which are excluded **with a reason**.
  `SettingsBackupTests` fails when a key is none of those. Adding a setting means editing
  `SettingsBackupCoverage` in the same commit.
- **`snippetsEnabled` is excluded, and that is a security control.** It doubles as consent to keystroke
  listening, so an imported file must not be able to grant it. A `Mirror` or a macro is the wrong
  answer: neither can be read to check what is covered.
- **A backup cannot grant a capability.** `SettingsBackupCoverage` excludes `snippetsEnabled` and
  `extensionsEnabled`. `FallbackStore` keeps its order and checkboxes on separate `UserDefaults`
  keys outside `AppSettings`, so an import cannot enable **Run Shell Command** in the launcher.
- **A ticked category applies only its own fields.** Import reads every JSON file back through
  `slice(for:)`, so a crafted `settings.json` that also names custom commands cannot restore them
  unless **Custom Commands** is ticked and `confirmExecutableImport` is answered. `BackupArchiveTests`
  writes one file holding every field under each category's name and checks what each reads back.
- **Clipboard file references can reveal absolute paths.** A [referenced file](clipboard.md#referenced-files)
  travels as its full path without its contents. An image clip carries only a bundle-relative
  `imageName` and the image itself. Its private storage path stays on this Mac. Export counts missing
  files and images together as unavailable clipboard items.
- **A selected library must be readable.** Export fails if Quicklinks is unavailable, the clipboard
  query fails or a chosen document folder cannot be listed. An unused default Notes or Snippets
  folder counts as empty. An available, empty Quicklinks library still exports an empty replacement.
- **The file carries a format version and a reader accepts only its own.** That is a guard, not a
  migration: the comparison is `==`, so an older and a newer file fail identically and by the same
  statement. Writing it any other way is the first line of a backup-format migration, and there is none.
- **Custom quick actions, chat presets, AI chat history, MCP servers, dictation, Keychain material
  and anything in `Caches` never travel.** A custom action and a preset follow their own features'
  invariants ([quick-actions.md](quick-actions.md), [ai.md](ai.md)); chat history and API keys stay
  on the Mac that had them; a cache regenerates on its own. `BackupExclusion` lists each in the
  pane, so the rule is visible rather than a silent gap.
- **`BackupCategory` names every category, and its `descriptor` switch is exhaustive.** A new case
  fails to build until it names a label, a symbol, a tint, a bundle subpath (its JSON file or its
  directory) and a count noun, the same bargain `AppEntry.Kind` makes, and why the bundle layout is
  never spelled out twice.

## Layout

| File                                                      | Role                                                                                   |
| --------------------------------------------------------- | -------------------------------------------------------------------------------------- |
| `Model/BackupCategory.swift`                              | The categories and the descriptor every one of them must name                          |
| `Model/BackupExclusion.swift`                             | What never travels, with the reason the pane shows under Not Included                  |
| `Model/BackupManifest.swift`                              | The table of contents, the format constant and its guard                               |
| `Model/BackupBundle.swift`                                | The payload directory's layout and part-by-part encode/decode                          |
| `Model/BackupArchive.swift`                               | Directory ⇄ `.tinycast`; the only file importing `AppleArchive`                        |
| `Model/BackupClipboardItem.swift`                         | The portable clip, with bundle-relative image names                                    |
| `Model/SettingsBackup.swift`                              | The settings, hotkey payloads, one slice per JSON category, and their `Codable` shape  |
| `Model/SettingsBackupCoverage.swift`                      | The coverage declaration checked by `SettingsBackupTests`                                            |
| `Model/RaycastImport.swift`                               | The importable categories, the `Result` and its per-category trim                      |
| `Model/RaycastImportError.swift`                          | The three failures an import reports                                                   |
| `Service/BackupStaging.swift`                             | One scratch tree, created on init and removed on discard                               |
| `Service/BackupComposer.swift`                            | Stores → staging; `plan` on main, `write` off it                                       |
| `Service/BackupApplier.swift`                             | Staging → stores, returning a per-category summary                                     |
| `Service/SettingsBackup+Stores.swift`                     | Live stores ⇄ `SettingsBackup`: `gather` and the field-by-field `apply`                |
| `Service/BackupActions.swift`                             | The effectful half: file pickers, the archive calls, dialogs, the settings-file switch |
| `Service/RaycastDecoder.swift`                            | Container recognition, decrypt and decode                                              |
| `Service/RaycastImportReader.swift`                       | Raycast → Tinycast field mapping                                                       |
| `Service/Scrypt.swift`, `Platform/Compression/Zlib.swift` | The crypto and decompression primitives                                                |
| `Settings/BackupCategorySelection.swift`                  | The category checkboxes, on both halves of the pane                                    |
| `Settings/BackupSettingsView.swift`                       | The pane, which also holds the [settings file](settings-file.md) switch                |

## Inside the file

```
manifest.json              format, app version, createdAt, per-category counts
settings.json              settings, shortcuts, favorites, hidden items, aliases, pinned emoji
quicklinks.json            quicklinks and their shortcuts
custom-commands.json       custom commands and their shortcuts
window-management.json     layouts, rooms, custom sizes and their shortcuts
clipboard/items.jsonl      one clip per line
clipboard/images/<uuid>.png
snippets/<name>.md         copied verbatim
notes/<name>.md            copied verbatim
learning/{ranking,emoji,calculator}.json
```

A category the user didn't tick has no key in `counts` and no files in the archive, which is how the
import picker greys a row out instead of importing nothing and saying nothing.

**Each JSON file is a slice of one `SettingsBackup`.** Export gathers it once and writes
`slice(for:)` per ticked category; an item's shortcuts sit in the slice that holds the item, so
quicklinks travel with their bindings and Settings & Shortcuts carries only bindings that need no
item. Import reads each ticked file back through `slice(for:)` and applies it through the same
field-by-field merge, adding into one summary.

**Clipboard history is JSONL, everything else is JSON.** A single JSON array of 200,000 clips has to be
built in memory to encode and again to decode; a line per clip is one small encode through an open
`FileHandle` on the way out and one mapped read on the way back. Splitting on `\n` is legal precisely
because a newline inside a clip is escaped as `\n` by the encoder and can never appear raw;
`BackupArchiveTests` asserts the line count equals the clip count for exactly that reason.

**AppleArchive, LZFSE, and a deliberately narrow keyset.** `"TYP,PAT,DAT,MOD,MTM"` rather than
`.defaultForArchive`: no `UID`/`GID`, which would restore another Mac's numeric owner, and no `IDX`,
whose hardlink dedup would record a link to a blob outside the staged tree. `MTM` stays because the
note list sorts on modification date. LZFSE rather than LZMA because clipboard PNGs dominate the
payload and are already compressed.

**Markdown selection.** Export includes visible regular files with a case-insensitive `.md`
extension at the top level of each folder. A linked Markdown file travels under the link's name
with the target's contents. A directory ending in `.md` contributes nothing. Import accepts the same
extension variants and reads the documents off the main actor.

**Extraction is filtered, not trusted.** `BackupArchive.open` passes an `ArchiveHeader.EntryFilter`
that returns `.skip` for any entry whose path is absolute or contains `..`, and then refuses an extract
holding a symbolic link: a link entry names no `..` at all, so the path filter passes it, and reading
through one would leave the tree the caller chose. `BackupArchiveTests` builds both hostile archives
header-by-header and asserts nothing escapes.

**Staging lives in `Caches`, not `temporaryDirectory`.** It has to sit on the same volume as
Application Support for a clipboard PNG to cross into the bundle as a hardlink rather than a copy.
The main app stages, reads and applies a backup against its live stores. Settings picks the file and
categories, confirms executable imports, and displays the result. Leaving the pane or closing
Settings discards an unused preview. Once the main app starts an import, it keeps the staging tree
until the import finishes. `BackupStaging` sweeps trees left by crashes after a day.

## Coverage, and why it is spelled out

`SettingsBackupCoverage` holds three tables:

- `mirrored`: each `SettingsData` field paired with the `AppSettings` key it carries.
- `externallySourced`: fields no `AppSettings` key stands behind, each saying what it reads instead.
  `launchAtLogin` comes from `LaunchAtLogin`, which owns the login item.
- `deliberatelyExcluded`: keys kept out on purpose, each with its reason as a string.

`SettingsBackupTests` asserts that every `AppSettingsKey` appears in exactly one table, that no field
claims a key twice, that every exclusion names a real key and carries a non-empty reason, and that each
capability-granting key (`snippetsEnabled`, `calendarEnabled`,
`autoJoinMeetings`, `cameraPreview`, `quickActionsEnabled`) is named individually as excluded. The
duplication between `AppSettings` and this file is the point: it forces a decision about every new
setting rather than defaulting it into a backup.

## Importing

Applying an import writes through `AppSettings` like any other change, so feature switches reproject into
the launcher through the normal observation path. A `BackupReport` carries applied counts, skipped
items and setup candidates across the Settings process boundary. Only shortcuts that were saved
contribute a setup candidate. A conflict keeps the existing owner and names both actions. Settings
keeps the latest review for this window until Done, so visiting a feature and going back works.
The launcher opens the same review when setup is needed or items were skipped. When an import
finishes while another pane is open, the review waits in Backup without switching panes.

The review checks the current feature switches and local access. Notes, Window Management and
File Search can be turned on directly. File results in the launcher are a separate choice.
Snippets uses its existing confirmation. Saved modifier-only shortcuts, including the launcher
shortcut, share one **Grant Access** row while the shortcut listener needs permission. Nothing
in the report grants permission.

Per category:

- **Settings & Shortcuts** merge field by field.
- **Quicklinks**, **Custom Commands** and **Window Management** replace their libraries, then bind the
  shortcuts their slice carries. Importing custom commands hits `confirmExecutableImport` first.
- **Clipboard** streams through `ClipboardStore.importStoredItems`, off the main actor and on its own
  connection: a restored history runs past the memory window and must never sit in memory or freeze the
  UI. A row is deduped on its text, or on the path its image takes; the blob keeps the name the bundle
  gave it, so importing one file twice lands on the same path and adds nothing. A database rebuild
  can leave an image without a row. Restore reuses it if the bytes match, or picks a fresh filename
  if they differ. Only a file inside `imagesDir` is one retention can ever reclaim.
  The import reports only committed rows. If an insert or commit fails, the clipboard batch rolls
  back, newly adopted images are removed and the review reports the failure. Other categories continue.
- **Snippets** merge by name, body and keyword. The repository reads disk under the batch write
  lock, so duplicates within one batch and repeat imports are skipped even with Snippets off.
  Importing snippets leaves the switch alone.
- **Notes** land as new files through `NotesRepository.importNotes`, which suffixes a title that is
  already taken rather than overwriting it.
- **Learning** replaces. Merging two Macs' frecency tables produces a table describing neither.

An `id` never travels with a clip: `items.id` is `UNIQUE`, so a re-import minting fresh identities is
what keeps a second pass from silently failing its inserts. Same reasoning as `QuicklinkArchive.merge`.

The old flat `Tinycast-Settings-*.json` export is gone rather than deprecated, and nothing reads it.

Raycast import is documented separately in [raycast-import.md](raycast-import.md).
