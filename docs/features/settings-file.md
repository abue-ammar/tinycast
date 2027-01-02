# Settings file

An opt-in mirror of Tinycast's preferences, the launcher's items and all of window management in
`~/.config/tinycast/settings.json`, switched on in **Settings → Backup → Settings File**. `UserDefaults`
stays the store; the file follows it, and an edit made to the file applies at once. The machinery lives
in `Features/Settings/` (`Model/`, `Service/`, `SettingsFileSchema.swift`), the launcher's part in
`Features/Launcher/`, and window management's in `Features/WindowManagement/`.

## Invariants

- **`UserDefaults` owns the settings.** The mirror reads and writes the same properties
  as the app. Turning the mirror off or deleting it keeps all current preferences intact.
- **Off by default, and only the pane turns it on.** `settingsFileEnabled` has no key in the file and is
  excluded from backups: a file or an import must never switch on something that reads a file.
- **A capability grant never has a key.** Snippets, Calendar access, Auto Join, Camera Preview,
  Quick Actions, extensions, MCP and clipboard text recognition can only be enabled in the app.
  `SettingsFileTests` checks those paths stay absent.
- **`SettingsFileSchema`'s switch is exhaustive.** A new `SettingsFileKey` case fails to build until it
  is bound to a property.
- **A bad edit never costs a setting.** A key the file leaves out keeps its value; a value Tinycast
  can't use keeps the current one and is reported; an unknown key is reported and ignored; invalid JSON
  applies nothing. An invalid record in a list is skipped and reported, and the rest still apply. A
  record's field left out or of the wrong type keeps its value, and `null` clears it.
- **Imports preserve hand formatting.** Tinycast reads the file without rewriting it.
- **Content and machine state never enter it.** Notes, snippets, custom commands, quicklinks, MCP
  servers and AI connections stay where they are (the file can say which folder notes and snippets
  live in, never what is in them), as do the palette's position, the shortcuts and aliases of
  content and Apple Shortcuts, and what a room learns by being entered.

## Layout

The `extensions.automaticUpdates` preference defaults to `true`. It updates installed Store extensions
while Extensions is enabled. A pinned extension only updates on individual request. Changing this
preference leaves the Extensions switch untouched.

`appearance.showWidgetsInCompactMode` defaults to `false`. Set it to `true` to show the
configured row below Search in Compact mode. The shortcut list stays saved.

`appearance.widgets` holds the [launcher widget row](widgets.md). The example places Agenda
between Weather and World Clocks. A valid object includes all four fields. Cards have unique
identifiers and widths in twelfths. Use an empty array to clear the row or set `hidden` to keep
the placement. One to twelve distinct time zone identifiers are required. Choose the weather
city locally in Settings.

```json
{
  "cards": [
    { "id": "weather", "span": 3 },
    { "id": "agenda", "span": 6 },
    { "id": "worldClocks", "span": 3 }
  ],
  "hidden": false,
  "hideTitles": false,
  "zones": ["Europe/London", "Asia/Tokyo", "America/New_York"]
}
```

The other identifiers are `flightTracker`, `notes`, `aiUsage`, `chatSessions`, `nowPlaying`, `network`, `memory` and
`cpu`. A widget supplied by a view command uses `extension-command:<extension-id>/<command-name>`.
To test [Hello’s sample list](widgets.md#extension-lists), enable the settings file in the Debug
build of Tinycast and use `extension-command:hello/browse-tasks` in
`~/.config/tinycast-dev/settings.json`. The layout cannot enable Extensions.
Invalid or incomplete arrangements leave the existing layout intact.

`appearance.widgetFlight` holds a flight number such as `"BA282"`. Use `null` to clear it.
The number stays out of backups and iCloud Sync. Only a visible Flight Tracker requests data.

`appearance.compactBarCommands` is an ordered array of zero to four unique command identifiers.
For example, `["command:clipboard-history", "command:search-emoji", "command:ai-chat"]` shows
Clipboard History, Emoji & Symbols and Quick AI in that order. Only the eight commands offered by
Compact Shortcuts are accepted; unknown, duplicate, unsupported or excess entries reject the whole
value. `[]` removes every shortcut, and omitting the key leaves the current selection unchanged.

| File                                                          | Role                                                                        |
| ------------------------------------------------------------- | --------------------------------------------------------------------------- |
| `Settings/Model/SettingsFileKey.swift`                        | Every key, in file order; the raw value is its `section.name` path          |
| `Settings/Model/SettingsFileJSON.swift`                       | An ordered JSON tree, so records print in a readable key order              |
| `Settings/Model/SettingsFileValue.swift`                      | Value conversions; `SettingsFileRawValue` and `SettingsFileToken` for enums |
| `Settings/Model/SettingsFileBinding.swift`                    | One key bound to wherever its value lives                                   |
| `Settings/Model/SettingsFileFormat.swift`                     | The printer and the parser                                                  |
| `Settings/Model/SettingsFileIssue.swift`                      | Every problem the file can have, and the HUD's line for them                |
| `Settings/Model/SettingsFileIdentity.swift`                   | A stable UUID from a string, for records written without an `id`            |
| `Settings/Service/SettingsFileRepository.swift`               | The sync: import or replace, save, reload                                   |
| `Settings/Service/SettingsFileMonitor.swift`                  | Watches the folder and the file, a save-by-rename included                  |
| `Settings/SettingsFileSchema.swift`                           | Each key's binding, and the enum conformances                               |
| `HotKeys/Model/HotKeySpelling.swift`                          | A binding as typed text                                                     |
| `HotKeys/Service/HotKeySettingsFile.swift`                    | Applies chords through `HotKeyManager`, conflicts reported                  |
| `Launcher/Model/LauncherFileFormat.swift`                     | A launcher item's shortcut, alias and visibility as JSON                    |
| `Launcher/Service/LauncherSettingsFile.swift`                 | Apps, panes, system actions and built-in commands                           |
| `WindowManagement/Model/WindowManagementFileFormat.swift`     | Command shortcuts and aliases, custom sizes, layouts and rooms as JSON      |
| `WindowManagement/Service/WindowManagementSettingsFile.swift` | Their five bindings, shortcuts and aliases included                         |

## Location

The release build uses `~/.config/tinycast/settings.json`. The Debug build uses
`~/.config/tinycast-dev/settings.json`. A fork uses its bundle ID as the folder name.
Apps opened from Finder do not inherit the shell environment, so Tinycast ignores
`$XDG_CONFIG_HOME`. If the file is a symlink, Tinycast writes to the target and keeps the link.

## Sync

`AppCore` owns the repository while the switch is on, and nothing while it is off. The Backup pane asks
its questions in Settings' own process and hands the answer to the main app, which runs the repository.

- **Turning it on** with no file writes one from the current settings. Over an existing file, a dialog
  asks: **Import** applies the file, **Replace** overwrites it.
- **At launch**, while on, the file is applied after `AppIndex`'s first scan: every sink is wired by
  then, and the file's apps and panes have entries to match. A missing file is written again; an
  unreadable one is reported and left alone.
- **App → file.** Every bound value is read inside `withObservationTracking`; a change saves 300 ms
  later, and the save writes only when the whole render differs from the one the two sides last agreed
  on. Writes are atomic. Quitting or turning the switch off flushes a pending save.
- **File → app.** Two watchers, on the folder and the file, reload 150 ms after the last event. A
  reload skips its own write by comparing bytes. Problems go to a HUD, first one and a count:
  `settings.json: unknown setting “clipboard.enabeld” (+1 more)`.
- **Turning it off** stops both directions and leaves the file on disk.

`SettingsFileTests` exercises both directions with the real file monitor in a scratch directory.

The bindings are built once, as `AppCore.settingsBindings`, and shared with [iCloud
Sync](icloud-sync.md), which syncs one key at a time through the same `read` and `write`. An app or
pane record waiting for its app to be installed is kept in `launcherWaitingRecords`, so a relaunch
never drops another Mac's apps from the next render.

A side effect of a setting runs from an `AppCore` `track` sink, never from a pane's `.onChange`: the file
can change a setting while no pane is open. Clipboard retention and AI retention are the two that
moved for this.

## The format

Settings are grouped by pane. Changing the sidebar order leaves the file layout intact.
The app writes strict JSON with two spaces of indent, every list item on its own line and a
trailing newline. The app rewrites the file, so it does not accept comments.

```json
{
  "general": {
    "language": "en",
    "showInMenuBar": true,
    "automaticallyCheckForUpdates": true,
    "popToRootSeconds": 0,
    "escapeKeyBehavior": "navigateBackOrClose",
    "autoSwitchInputSource": null,
    "supportReminders": true
  },
  "clipboard": {
    "enabled": true,
    "retentionDays": 90,
    "defaultAction": "paste",
    "disabledApps": ["com.apple.keychainaccess", "com.apple.Passwords"]
  }
}
```

An enum is its raw value, an unset optional is `null`, and a number with a unit names it in the key.
Where a number has a special case, the case is a word:

| Key                                     | Values                                                                      |
| --------------------------------------- | --------------------------------------------------------------------------- |
| `general.language`                      | `"en"`, `"de"`, `"es"`, `"fr"`, `"ja"`, `"ko"`, `"pt"`, `"ru"`, `"zh-Hans"` |
| `clipboard.retentionDays`               | 1, 7, 30, 90, 180, 365, `"forever"`                                         |
| `ai.retentionDays`                      | 7, 30, 90, `"forever"`                                                      |
| `ai.newChatAfterMinutes`                | 2, 5, 10, 30, `"never"`                                                     |
| `ai.toolRounds`                         | 10, 25, 50, 100, `"unlimited"`                                              |
| `ai.opensTo`                            | `"recent"`, `"newConversation"`                                             |
| `calendar.launcherLimit`                | 1, 3, 5, `"all"`                                                            |
| `calendar.span`                         | `"today"`, `"todayAndTomorrow"`, `"nextSevenDays"`                          |
| `calendar.menuBar`                      | `"disabled"`, `"meetingIcon"`, `"meetingTitle"`                             |
| `calendar.menuBarUpcomingEvents`        | `"today"`, or 2, 5, 10, 30 minutes before                                   |
| `calendar.hideCurrentEventAfterMinutes` | `"never"`, 0 (as it starts), 5, 10, 30                                      |
| `windowManagement.gap`                  | 0 to 64                                                                     |
| `snippets.folder`, `notes.folder`       | an absolute or `~/` path, or `null` for Application Support                 |

On first launch, `general.language` is set to the primary system language if supported, otherwise
`"en"`. That explicit choice is saved; later system-language changes do not change it.

## Shortcut chords

`[fn+][ctrl+][option+][shift+][cmd+]key`, written in that order and read in any; `control`, `opt`,
`alt` and `command` also read. While a Hyper key is set, its chord is written `hyper+key`, as the app
shows ✦. The key is the lowercase character this Mac's keyboard types, or a name: `space`, `return`,
`enter`, `tab`, `delete`, `forward-delete`, `escape`, `left`, `right`, `up`, `down`, `home`, `end`,
`page-up`, `page-down`, `help`, `f1`–`f20`, `keypad-0`…; any other key is `key-<code>`. `cmd++` is the
plus key. Keyless bindings are `left|right ctrl|option|shift|cmd`, their `double-tap` forms,
`double-tap ctrl|option|shift|cmd`, `globe` and `double-tap globe`. The
recorder's rule holds: a chord needs ⌘, ⌥, ⌃ or fn unless its key is an F-key.

Every key clears the bindings it changes before any is set, and `HotKeySettingsFile.commit` sets them
once all keys have applied, so a chord the file moves, even between sections, never collides with
where it was. A chord another action still holds is reported, and the old binding stays.

## Launcher items

Each pane that lists items writes the ones with something set, as records keyed by ID:
`applications.apps` and `systemSettings.panes` by bundle ID, `systemActions.actions` by action ID, and
built-in commands under the pane that lists them (`clipboard.commands`, `emoji.commands`, and the rest
in `commands.builtIn`) by their ID after `command:`. App Launcher and Dictation are
`general.launcherShortcut` and `dictation.shortcut`.

```json
"clipboard-history": { "shortcut": "cmd+shift+v", "alias": "ch", "showInLauncher": true }
```

- **A record left out has no shortcut, no alias, and is shown.**
- **An invalid launcher record keeps its current values** and is reported; it is never a deletion.
- **An app or pane Settings doesn't list waits**: not installed here, or outside the search scopes.
  Its record is not applied, is written back as read so a dotfile shared between Macs keeps it, and
  applies after the scan that finds it.
- Partial edits to a waiting record keep its other fields. An applied record stays in the mirror
  after its last shortcut is cleared, even outside the search scopes.
- `applications.enabled`, `systemSettings.enabled`, `systemActions.enabled` and
  `commands.builtInEnabled` are each pane's category switch; `commands.enabled` stays custom commands'.

## Window management

- **`shortcuts`** lists all 39 commands by ID, `null` when unbound; one left out is unbound too.
- **`aliases`** lists only the commands that have one.
- **`customSizes`, `layouts` and `rooms`** each carry their record's `shortcut` and `alias`. A record
  keeps its `id`, because favorites, aliases, ranking and visibility key on it; one written without an
  `id` gets a stable one derived from its name.
- A custom size's `width` and `height` accept percentages such as `"33.3333%"` or points such as
  `"900pt"`. A bare number means points. A layout app's `width` and `height` are fractions of its
  display, in full precision.
- A room's window numbers and when it was last entered stay out of the file, and survive an edit to
  the room: `Room.keepingRuntime(of:)` returns a number only to a window of the same app.

## Adding a setting

First decide whether the setting belongs in the file. Keep consent flags, content and
machine-specific state out of the mirror. For a new `AppSettingsKey`, record the separate
[backup decision](backup.md#invariants) in `SettingsBackupCoverage`. For instance, the flight
number can appear in the file but stays out of backups.

For a setting the file should carry, follow these steps.

1. Add a `SettingsFileKey` case in pane order with the `section.name` path as its raw value.
2. Bind it in `SettingsFileSchema`. Use `SettingsFileRawValue` for an enum or `SettingsFileToken`
   when its file spelling differs from its raw value.
3. If the setting triggers an effect, observe it through `AppCore.track` so a file edit works
   even when the pane is closed.
