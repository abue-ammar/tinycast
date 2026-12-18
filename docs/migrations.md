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
- With iCloud Sync on, a catalog change requests a full fetch. Delete `extensions.*` records,
  the hashed `settings` record for `extensions.showInLauncher` and verified `launcherShortcuts`
  records for `extension:` entries. Drop stale uploads and deferred payloads. Save cleaned
  `launcherLists` favorites in order, including an empty list if necessary. Keep deletes in the
  ledger until acknowledged. Repeat on late arrivals and when sync is enabled again. This is
  account-wide. An older Mac may uninstall an extension when it receives the deletion.

**Safe to remove when**

After the cleanup build ships and its upgrade and sync checks pass, review retirement before
enabling native Store installation. A Mac skipping all cleanup builds can retain local leftovers.
Cloud cleanup requires a participating Mac to sync. Old clients can publish retired data again
after retirement.

**Remove**

- [ ] Delete `Tinycast/Migrations/LegacyExtensionMigration.swift`, `LegacyExtensionFiles.swift` and
  `LegacyExtensionSync.swift`, plus the corresponding three suites in `Tests/TinycastTests/Migrations/`.
  Delete `MigrationsSuite.swift` if no other migration tests use it.
  Remove the `removePreferences` call and file task from `Tinycast/App/TinycastApp.swift`.
- [ ] Under `Tinycast/Features/` remove the ranking rewrite from `Launcher/Model/LauncherRankingStore.swift`,
  the import filters from `Backup/Service/SettingsBackup+Stores.swift` and `Backup/Service/BackupApplier.swift`,
  and the cleanup write from `Settings/Service/SettingsFileRepository.swift`. Restore ordinary parse-only
  imports. Remove the `extensions.showInLauncher` test input in
  `Tests/TinycastTests/Features/Settings/SettingsFileTests.swift`.
- [ ] Under `Tinycast/Features/CloudSync/` remove `LegacyExtensionSync.clearDeferred` in
  `UI/CloudSyncCoordinator.swift`, the catalog marker, retired record branches in `receive`,
  favorites republish in `merge` and retired delete failure handling in `Service/CloudSyncSession.swift`.
  Review the deferred upsert selection and inline `key(of:)` in `Service/CloudSyncRecordCodec.swift`
  when only `item(from:)` uses it.
- [ ] In `CloudSync/Model/SyncLedger.swift` remove `legacyExtensionDeletes` and its decoding,
  `isEmpty`, `pendingChanges` and `didDelete` contributions, the retired entry filter,
  `deleteLegacyExtension` and `republishFavorites`. Verify the saved ledger still decodes.
- [ ] Remove the three migration suite rows in `docs/testing.md` and the temporary paragraphs in
  `docs/features/{launcher,settings-file,icloud-sync,backup}.md`. Remove empty migration directories
  and move this entry to the history table with the removal SHA.

**Keep**

Keep the `extensionsEnabled` preference, `extension-command:` entries, native records and secrets, `.tcext`
bundles, `DeveloperExtensions/`, `ExtensionData/`, native schedules, snapshots, normal sync retry
and unknown-source handling. Keep capability grants out of backups and the settings file.
Keep the standalone importer, custom commands and widgets. The native preferences move above
has its own retirement decision.

**Verify**

Search for `LegacyExtension`, `legacyExtensionDeletes`, `republishFavorites`,
`remove-legacy-extensions`, `raycastBackupNoticeAcknowledged`,
`extension-commands.json`, `extensions.showInLauncher` and `extension:`. Review every hit.
Run the full scheme and lint, then build Release. Check a fresh launch, an upgrade, a relaunch,
backup restore, sync off and on, and two test Macs including an older client rejoining.
Confirm unrelated projects and native bundles survive. Retry with a previously locked asset
and check a deferred payload missing from the index. In both builds, verify that
`extensionsEnabled` stays on, off or absent across cleanup. In Tinycast Dev, change the switch
and check it again after relaunch. Release and public beta show only **Coming Soon** in the
Extensions pane. Settings search lists the pane in all builds and its controls only in Debug.

## Removed migrations

| Migration | Added (date and commit) | Removed (date and commit) |
| --- | --- | --- |
