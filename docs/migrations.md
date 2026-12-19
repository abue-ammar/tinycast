# Migrations

Give each temporary migration one entry under **Active migrations**. Add it with the code and
update it whenever the implementation changes. Someone removing it should be able to work from
the entry alone.

| Field | What to record |
| --- | --- |
| Added | Date (`YYYY-MM-DD`) and commit SHA that introduced the migration. |
| Purpose | Which old state it repairs, when it runs and which files, keys or records it touches. |
| Safe to remove when | What makes the migration unnecessary, including what happens if someone skips the update. |
| Remove | Exact paths and symbols for the implementation, every call site and any helpers, flags, tests, fixtures, strings or docs used only by this migration. |
| Keep | Shared code, data and behavior that must survive removal. |
| Verify | Search terms and tests that prove the cleanup is complete and the retained behavior still works. |

When removing a migration, work through its checklist. Search the repository for the listed symbols
and keys, inspect every remaining match and run the [affected checks](testing.md#definition-of-done).
Replace the active entry with a single history row below. Fill in commit SHAs once they are known,
using the squash commit if the change was squashed.

## Active migrations

### Developer extension preferences

- **Added** on 2026-12-19, commit `7a4d6d198455`.
- **Purpose** — When the store opens, move a regular `installed-extensions.json` in the
  current channel's Application Support folder to `extensions.json`. An existing destination
  wins and both files stay intact. A failed move retries on the next open.
- **Safe to remove when** active developers have opened this build. A developer who skips it
  can move the old file manually with Tinycast closed if the destination is absent.
- **Remove** the move and its logging from `InstalledExtensionStore.recordsURL(in:)` in
  `Tinycast/Features/Extensions/Service/InstalledExtensionStore.swift` and the tests
  `movesExistingDeveloperRecordsOnFirstOpen` and `existingDestinationWinsWithoutOverwritingEitherFile`
  in `Tests/TinycastTests/Features/Extensions/Installation/InstalledExtensionStoreTests.swift`.
- **Keep** the new filename, record format, file selections, Keychain and normal store tests.
- **Verify** by searching for `installed-extensions.json`, reviewing protection fixtures separately,
  and running `InstalledExtensionStoreTests` including a fresh save and reopen.

### Legacy extension removal

**Added** on 2026-12-19, commit `7a4d6d198455`.

**Purpose**

On the first launch of this build and every relaunch, the main app removes the earlier extension
runtime's data for its own channel. This includes users upgrading from a build older than 0.22.0.
The test host, Settings process and color sampler do not initiate the sweep. The file sweep logs
deletion errors and runs again at the next launch.

A stable or beta build first asks whether to keep the old extensions when `extensions/` still
holds an install the sweep recognizes. `LegacyExtensionChoiceSession` runs in place of
`TinycastApp`, so no store, sync or cleanup touches the data before the answer. It is the one dialog
presented outside `DialogController`. `LegacyExtensionChoiceView` builds a wide dialog from
`DialogPanel`, `DialogSymbol` and the modal action buttons: the installs with their icons, one line
per choice, and Quit leading the actions. It stays up when another app is active.

- **Keep Extensions** installs the channel's last release that runs them (0.22.0 or
  0.22.0-beta.157) through `UpdateInstaller`, with the release signature and code-signing checks of
  any update. It leaves automatic update checks as the user set them, but rewrites the update-check
  record with `UpdateCheckStore.postponeChecks` as last checked on
  `LegacyExtensionChoice.updateChecksResume` (February 1, 2027). The older release then offers no
  update until that date passes, and Settings → About reads "Last checked in N days" until then.
  The rewrite also drops the record naming this build as installed, which the older release would
  report as a failed update. A Check for Updates ends the pause, and a later upgrade asks again. A
  failure offers Try Again, the release's disk image or a return to the question.
- **Remove Extensions** saves the choice in `legacyExtensionRemovalConfirmed` before relaunch.
  With iCloud Sync on, the dialog mentions iCloud and saves `localAndICloud`. Otherwise it saves
  `local`, even if the user turns sync on later. Both choices survive a retry.
- **Quit** changes nothing, and the next launch asks again. Development builds never ask.

- Leave the local `extensionsEnabled` preference untouched. If the key is absent, the switch
  stays off by default.
- Before any stores load, remove `extensionsShowInLauncher`,
  `extensionPackageManager`, `extensionCustomSearchPaths`, `extensionAppearances`,
  `boundExtensionCommandEntryIDs`, `raycastBackupNoticeAcknowledged`,
  `hotkey.extensionCommand.extension:*` and the old commands' `NSStatusItem` keys.
- Strip `extension:` keys from `favoriteApps`, `hiddenLauncherItems`, `launcherAliases` and
  launcher ranking, including expired visits. Remove `extensionCommand` from `hiddenLauncherKinds`
  and `extensions` from `iCloudSyncDisabledCategories` and `iCloudSyncOptedInCategories`.
  Filter the same launcher data on backup restore. Leave exported backup archives alone.
- When the user has enabled the settings mirror, remove `extensions.showInLauncher` and
  `extensions.enabled` on import and reload. Preserve unrelated fields and report invalid JSON.
  Leave a disabled mirror alone until the user imports or replaces it.
- Off the main thread, remove old packages under Application Support's `extensions/`. The install
  root can alias `Extensions/`. Skip native bundles, unlink symlinks without following them and
  remove the root only if empty. Match the install folder to the manifest name with `/` replaced
  by `-`. Require macOS support and a command with a name and title. Keep one matching compiled
  command and `package.json` until the other files are gone so a retry can recognize the install.
  Remove a lone valid manifest last. Leave unrecognized projects alone.
- Remove `extension-data/`, `extension-support/`, `extension-commands.json`,
  `extension-versions.json` and temporary `tinycast-install-<UUID>` workspaces. Sweep retired
  sync files in Caches' `CloudSync/` and Application Support's `CloudSync/Deferred/`. A payload
  can reach disk before `CloudSync/state.json` records it. A shortcut hash alone cannot identify
  a retired command, so only remove shortcuts with a matching key.
- Drop stale local uploads and deferred payloads. Without iCloud confirmation, including on a Mac
  with no installs, discard pending migration deletes and ignore retired records. Keep the old
  commands out of local favorites. Save their keys and positions in the sync state so subsequent
  edits to other favorites preserve them in iCloud.
- With iCloud confirmation, the catalog marker requests a full fetch. Delete `extensions.*`
  records, the hashed `settings` record for `extensions.showInLauncher` and verified
  `launcherShortcuts` records for `extension:` entries. Save cleaned `launcherLists` favorites in
  order, including an empty list if necessary. Retry deletes until acknowledged and repeat for
  late arrivals. An older Mac may uninstall an extension when it receives the deletion.

**Safe to remove when**

Remove the choice and the sweep together, with the release that enables native Store installation
(planned for late January or early February 2027). After that, a Mac still on 0.22.0 that upgrades
is not asked: its old extensions stop working and their files stay unused. A Mac skipping all cleanup
builds can retain local leftovers. Cloud cleanup requires a Mac that confirmed removal from iCloud
to sync. Old clients can publish retired data again after retirement.

**Remove**

- [ ] Delete `Tinycast/Migrations/LegacyExtensionMigration.swift`, `LegacyExtensionFiles.swift`,
  `LegacyExtensionSync.swift`, `LegacyExtensionChoice.swift`, `LegacyExtensionChoiceSession.swift` and
  `LegacyExtensionChoiceView.swift`, plus the corresponding four suites in
  `Tests/TinycastTests/Migrations/`. Make `DialogSymbol` in `DialogView.swift` private again.
  Remove `UpdateCheckStore.postponeChecks` and its test
  `aPostponedRecordSkipsChecksAndForgetsTheInstallUntilItsDate` in `UpdateCheckTests.swift`.
  Delete `MigrationsSuite.swift` if no other migration tests use it.
  Remove the `LegacyExtensionChoice` branch, the `removePreferences` call and the file task from
  `Tinycast/App/TinycastApp.swift`. The `legacyExtensionRemovalConfirmed` key stays in user
  defaults, unread.
- [ ] Remove the keys only the choice uses from `Tinycast/Resources/Localizable.xcstrings`, after a
  search shows no other use: "Keep your Raycast extensions?", "Sorry, this version of %@ can’t run
  them. I’m building native Tinycast extensions that are more secure and use less memory.", "Keep
  Extensions", "Remove Extensions", "Quit", "Keep them to stay on version %@ until native Tinycast
  extensions arrive.", "Remove them to delete them and their data from this Mac and iCloud.",
  "Remove them to delete them and their data from this Mac.", "Going back to %@ %@…", "Couldn’t go
  back to version %@" and "Download %@ %@". Keep "Try Again" and "Back", which other screens use.
- [ ] Under `Tinycast/Features/` remove the ranking rewrite from `Launcher/Model/LauncherRankingStore.swift`,
  the import filters from `Backup/Service/SettingsBackup+Stores.swift` and `Backup/Service/BackupApplier.swift`,
  and the cleanup write from `Settings/Service/SettingsFileRepository.swift`. Restore ordinary parse-only
  imports. Remove the `extensions.showInLauncher` test input in
  `Tests/TinycastTests/Features/Settings/SettingsFileTests.swift`.
- [ ] Under `Tinycast/Features/CloudSync/` remove the confirmation lookup and
  `LegacyExtensionSync.clearDeferred` in `UI/CloudSyncCoordinator.swift`.
- [ ] In `Service/CloudSyncSession.swift` remove the `legacyExtensionRemoval` init argument,
  `removeLegacyExtensions`, the catalog marker and the `LegacyExtensionSync.prepare` call, and
  restore a fixed `static let catalog` built from the sources and synced setting keys. Remove the
  retired record branches in `receive`, the `legacyExtensionFavorites` reset when the favorites
  record is deleted, favorites handling in `merge` and retired delete failure handling. Remove
  `payload(for:)` and let the record builder call `sources[entry.source]?.payload(for:)` again.
- [ ] Remove `legacyExtensionFavorites` in `Service/CloudSyncStateStore.swift`. A saved
  `CloudSync/state.json` that still holds it must keep decoding.
  Review the deferred upsert selection and inline `key(of:)` in `Service/CloudSyncRecordCodec.swift`
  when only `item(from:)` uses it.
- [ ] In `CloudSync/Model/SyncLedger.swift` remove `legacyExtensionDeletes` and its decoding,
  `isEmpty`, `pendingChanges` and `didDelete` contributions, the retired entry filter,
  `deleteLegacyExtension` and `republishFavorites`. Verify the saved ledger still decodes.
- [ ] Remove the four migration suite rows in `docs/testing.md` and "a postponed record" from its
  `UpdateCheckTests` row. Remove the dialog exception in `docs/ui.md`
  and the temporary paragraphs in `docs/features/{launcher,settings-file,icloud-sync,backup}.md`.
  Remove empty migration directories and move this entry to the history table with the removal SHA.

**Keep**

Keep the `extensionsEnabled` preference, `extension-command:` entries, native records and secrets, `.tcext`
bundles, `DeveloperExtensions/`, `ExtensionData/`, native schedules, snapshots, normal sync retry
and unknown-source handling. Keep capability grants out of backups and the settings file.
Keep the standalone importer, custom commands and widgets. Keep `DialogPanel.placeOnCursorScreen`,
which `DialogController` uses too, and `UpdateCheckStore.cacheURL`, the store's default path. The native preferences move above has its own retirement decision.

**Verify**

Search without case sensitivity for `LegacyExtension`, `republishFavorites`, `postponeChecks`,
`updateChecksResume`, `remove-legacy-extensions`, `raycastBackupNoticeAcknowledged`,
`extension-commands.json`, `extensions.showInLauncher`, `extension:` and `Raycast`. The first term
also finds `legacyExtensionDeletes`, `legacyExtensionFavorites`, `legacyExtensionRemoval` and
`legacyExtensionRemovalConfirmed`. Review every hit; the Raycast import feature keeps its own.
Relaunch with a saved `CloudSync/state.json` that still holds `legacyExtensionFavorites` and
confirm sync resumes.
Run the full scheme and lint, then build Release. Check a fresh launch, an upgrade, a relaunch,
backup restore, sync off and on, and two test Macs including an older client rejoining.
Choose **Keep Extensions** on one Mac and upgrade another with no local installs. Verify the
first Mac keeps its synced extensions, shortcuts and favorites after the second edits its favorites.
Repeat with **Remove Extensions** while sync is off, then turn it on. Only removal confirmed
with sync on should delete the extensions on the first Mac.
Confirm unrelated projects and native bundles survive. Retry with a previously locked asset
and check a deferred payload missing from the index. In both builds, verify that
`extensionsEnabled` stays on, off or absent across cleanup. In Tinycast Dev, change the switch
and check it again after relaunch. Release and public beta show only **Coming Soon** in the
Extensions pane. Settings search lists the pane in all builds and its controls only in Debug.

## Removed migrations

| Migration | Added (date and commit) | Removed (date and commit) |
| --- | --- | --- |
