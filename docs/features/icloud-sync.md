# iCloud Sync

Tinycast syncs selected content, shortcuts and preferences through CloudKit's private database
and `CKSyncEngine`. Feature switches and permissions stay on each Mac. Sync is off by default.
Turn it on in **Settings → iCloud Sync**. Each feature owns the source that reads and writes
its data. `Features/CloudSync/` owns the session.

## Setup on a new Mac

The iCloud pane offers **Finish setup on this Mac** for synced libraries, shortcuts and layouts.
It opens on joining and can be collapsed or revisited without changing any preferences. Empty
shortcut tables and visibility-only edits do not request setup. Enabling a feature here affects
only this Mac. The same review appears after a backup or Raycast import.

The settings and launcher shortcut sources identify relevant values as they take snapshots.
Only settled records contribute shortcut setup suggestions. Modifier-only shortcuts share one
access request while the listener needs permission. A single pass over the ledger counts items
and identifies libraries in iCloud. A relaunch can rebuild the review without another download.

**Waiting on this Mac** means the session has deferred arrivals, including remote deletions.
The category names come from that queue. A count mismatch alone cannot say why records differ.
Retry fetches changes and retries waiting sources. When Notes is enabled and the ledger has no
locally held notes, the first snapshot may create the default folder. A missing custom folder
or a missing folder with known local notes stays unavailable, so it cannot signal mass deletion.

Sync remembers the Notes and Snippets folder identities in the local ledger. Replacing either
folder at the same path pauses that library, including queued saves and incoming deletions.
Restore the original folder or turn the category off and on again to merge the replacement.
Choosing another folder in Settings starts a fresh merge once the store changes folders.
On the first scan after upgrading from a ledger without folder identities, sync
requires at least one previously held file to recognize a nonempty library. Once identified,
an intact folder can sync the deletion of its last file.

## Invariants

- **A Mac never uploads before its first full fetch.** Every category joins through a fetch from
  the start, and an item this Mac holds that it has never synced is merged rather than pushed:
  - the server wins for preferences that `SyncSettingScope` includes,
  - a note or snippet with the same file name but different content is renamed aside, so both
    survive. When two incoming names differ only in case on a case-insensitive volume, one
    waits for its destination to become free. An arrival also waits if the local file cannot
    be preserved under a unique name.
  - a duplicate of an arriving item is removed ("Removing duplicates"); a duplicate MCP server
    first hands its credentials and trust to the arriving one.

  The same merge runs when sync or a category is turned back on, a notes or snippets folder
  moves, the account switches, or iCloud resets its encrypted data. Turning sync off forgets the
  ledger and keeps every Mac's data and the copy in iCloud. A join whose fetch fails runs again at
  the next fetch, so this Mac's own items still upload.

- **An unavailable source is paused, never empty.** A source answers `nil` while it can't speak
  for its data (AI off, Snippets off, a folder missing, a store or table unreadable, a clipboard
  category off) and `nil` never produces a deletion. What arrives meanwhile is deferred to disk and
  applied once it can be. Deferred records are skipped by upload scans. A newer arrival replaces the
  deferred one, and turning a category off discards its deferred records.
- **Applying never echoes.** After an apply, the ledger records the source's own re-read, not the
  incoming payload, so what a Mac couldn't take (a clashing chord, a missing app) stays local and
  isn't sent back. Identical content is never rewritten, so a note's date doesn't move, and a
  re-fetch skips every version this Mac already holds by its change tag.
- **Last write wins per item.** `modifiedAt` is stamped when a change is detected, and ties go to
  the server. An edit beats a remote delete and is uploaded again. The open note with unsaved
  edits keeps them.
- **No executable and no grant crosses.** Custom commands never sync. An MCP server's trust is
  each Mac's own. A synced fallback list can turn Run Shell Command off, never on. Every feature
  switch (`*.enabled`) stays per Mac.
- **Secrets never sync.** AI keys, MCP credentials, OAuth tokens and anything
  in the Keychain stay where they are. User content travels in `encryptedValues`.
- **A delegate callback never awaits `fetchChanges` or `sendChanges`.** CKSyncEngine traps on it.
  Every `stateUpdate` is persisted, and the ledger, not the engine, is the record of what still
  has to upload, so a hard failure is re-queued on the next pass.
- **Shortcut sync covers only the row types in `SyncEntryKey.isContentShortcut`.** An absent
  shortcut of an unknown type does not queue a deletion. The same rule protects local aliases
  when another Mac removes an unrecognized shortcut.
- **A retired source or category costs only its own entries.** `SyncLedger` drops an entry or a
  joined category it no longer knows when `state.json` loads. The device identity and unrelated
  entries survive. A permanent removal needs an explicit migration to delete cloud records.
- **A newer format pauses sync.** A record with a higher `schemaVersion` stops this Mac with
  "update Tinycast" and is never rewritten.
- **Deletions from another Mac go to the Trash** for notes and snippets.
- **Each Mac installs extensions from the Store.** The `installedExtensions` source waits while
  Extensions is off or the first scan is pending. A missing extension waits for a compatible,
  listed, non-revoked release and goes through the usual download and verification checks.
  Joining keeps local installs. Only an explicit uninstall deletes a record, so a missing folder
  or unreadable manifest cannot remove working copies on other Macs.
  A synced uninstall moves the bundle and data folder to the Trash
  on each Mac. Versions, developer bundles, secrets, file selections and per-Mac enablement stay
  local. The auto-update preference rides Other Settings and command shortcuts ride Hotkeys & Aliases.
- **The clipboard is opt-in, and only what it captured itself travels.** `isOptIn` categories
  start off and live in `iCloudSyncOptedInCategories`. Text is keyed by a hash of its content, so a
  repeat or a Universal Clipboard echo is one entry; an image is keyed by its owned blob's name.
  A copied file is a path and stays home, and recognized text is each Mac's own. When
  `ClipboardStore` rebuilds an unreadable database it sets `wasRebuilt`, and both categories join
  again rather than reading the empty file as deletions.
- **`iCloudSyncEnabled` and the category choices never ride a backup or `settings.json`.** Sync
  sends this Mac's data off it, so only the pane may turn it on.

## What syncs

| Group   | Category                                                                     | Data                                                                  |
| ------- | ---------------------------------------------------------------------------- | --------------------------------------------------------------------- |
| Content | AI Commands & Presets                                                        | chat presets, custom quick actions, the system prompt                 |
| Content | AI Chat History                                                              | chats without attachments, and the retention setting                  |
| Content | Dictation                                                                    | `dictation.*` but the model and microphone                            |
| Content | MCP Servers                                                                  | the server list, without credentials or trust                         |
| Content | Extensions                                                                   | Store IDs, pins, menu bar and background switches, public preferences |
| Content | Quicklinks · Notes · Snippets                                                | the items; notes and snippets by file name                            |
| Content | Clipboard Text · Clipboard Images                                            | text by its content, owned images; off until a Mac opts in            |
| Content | Window Layouts                                                               | custom sizes, layouts and rooms                                       |
| General | Open at Login · Show in Menu Bar · Appearance · Interface Size · Window Mode | one setting each                                                      |
| Always  | Hotkeys & Aliases                                                            | every `*.commands`, app, pane and action record, plus content rows'   |
| Always  | Favorites & Fallback Order                                                   | both lists                                                            |
| Always  | Other Settings                                                               | every other `settings.json` key `SyncSettingScope` doesn't keep local |

Never: copied files, custom commands, search ranking and frecency, credentials, and
Mac-specific settings (feature switches, folders, language, search scopes, palette position).

## Layout

| File                                              | Role                                                                   |
| ------------------------------------------------- | ---------------------------------------------------------------------- |
| `Model/SyncCategory.swift`, `SyncExclusion.swift` | What the pane lists, and why                                           |
| `Model/SyncSourceID.swift`                        | Each kind of item, its category, and its hashed record name            |
| `Model/SyncLedger.swift`                          | Per-item versions, server metadata and pending uploads; LWW lives here |
| `Model/SyncSettingScope.swift`                    | Every `SettingsFileKey` to a category or local (exhaustive)            |
| `Model/SyncEntryKey.swift`                        | Launcher keys that name a path, spelled the same on every Mac          |
| `Service/SyncSource.swift`                        | The protocol each feature's source implements                          |
| `Service/CloudSyncSession.swift`                  | One `CKSyncEngine` and its delegate: events to sources and back        |
| `Service/CloudSyncRecordCodec.swift`              | Item ⇄ `CKRecord`; payloads over 512 KB travel as assets               |
| `Service/CloudSyncStateStore.swift`               | Engine checkpoint, ledger, deferred arrivals, this Mac's identity      |
| `Service/CloudSyncAvailability.swift`             | Entitlement and account checks, push registration                      |
| `UI/CloudSyncCoordinator.swift`                   | Lifecycle, change watching, the pane's state and actions               |
| `Settings/`                                       | The pane                                                               |

The sources sit with their features: `SettingsSyncSource` (through the shared `SettingsBindingSet`),
`EntryShortcutSyncSource` and `LauncherListSyncSource`, `SnippetSyncSource`, `NoteSyncSource`,
`QuicklinkSyncSource`, `ChatSyncSource`, `InstalledExtensionSyncSource`, `ClipboardSyncSource` (once for
text, once for images), and `RecordSyncSource` factories for chat presets, quick actions and MCP
servers.

## CloudKit

One zone, `Tinycast`, and one record type, `SyncItem`, for everything, so a new kind of data never
changes `Config/CloudKit/schema.ckdb`. A record's name is its source plus a hash of its key; the key
and payload are encrypted fields. Each channel has its own container, `iCloud.<bundle id>`, so
stable, beta and Debug builds never share data.

Pushes deliver changes within seconds. A 15-minute poll, waking from sleep and opening the pane
fetch as well, because pushes on macOS can be late.

Production takes a schema only through the CloudKit Console's **Deploy Schema Changes**, and a field
it lacks fails every save there, so the release workflow checks it before it builds. See
[release.md](../release.md) and [signing.md](../signing.md).
