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

- **Added** on 2026-12-19, commit pending.
- **Purpose** — When the Debug store opens, move a regular `installed-extensions.json` in the
  current channel's Application Support folder to `extensions.json`. An existing destination
  wins and both files stay intact. A failed move retries on the next open.
- **Safe to remove when** active developers have opened this build. A developer who skips it
  can move the old file manually with Tinycast closed if the destination is absent.
- **Remove** the Debug move and its logging from `InstalledExtensionStore.recordsURL(in:)` in
  `Tinycast/Features/Extensions/Service/InstalledExtensionStore.swift` and the tests
  `movesExistingDeveloperRecordsOnFirstOpen` and `existingDestinationWinsWithoutOverwritingEitherFile`
  in `Tests/TinycastTests/Extensions/InstalledExtensionStoreTests.swift`.
- **Keep** the new filename, record format, file selections, Keychain and normal store tests.
- **Verify** by searching for `installed-extensions.json`, reviewing protection fixtures separately,
  and running `InstalledExtensionStoreTests` including a fresh save and reopen.

## Removed migrations

| Migration | Added (date and commit) | Removed (date and commit) |
| --- | --- | --- |
