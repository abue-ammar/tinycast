---
title: Permissions
description: What Tinycast asks for, why it needs it, and when it asks.
---

Tinycast asks for a permission **only when you use a feature that needs it**, never at launch. The
launcher, calculator, emoji picker and search all work without any permissions.

**Settings → Permissions** shows your current access and opens System Settings.

## Accessibility

Tinycast uses the macOS accessibility API to work with the window you were using before opening
the palette. The permission has a different name depending on your macOS version.

| macOS             | Name in System Settings → Privacy & Security |
| ----------------- | -------------------------------------------- |
| 26                | Accessibility                                |
| 27.0 through 27.2 | Device Control and Data Access               |
| 27.3 and later    | System & App Protection Override             |

Search for any of these names in Tinycast Settings. Open the permission and allow Tinycast to
work with the apps you use. On macOS 27.3 and later, **Selected apps** means access is limited.
If a particular app doesn't respond, check that app in System Settings. **Review access** means
this build can't verify which apps you've allowed.

### What needs it

| Feature                                                                       | Why                                                    |
| ----------------------------------------------------------------------------- | ------------------------------------------------------ |
| [Clipboard](/docs/features/clipboard) and [emoji](/docs/features/emoji) paste | Puts the item into the app you were using              |
| [Snippets](/docs/features/snippets)                                           | Detects the keyword you type, then inserts the text    |
| [Quick Actions](/docs/ai/quick-actions)                                       | Reads your selected text and replaces it               |
| [Quicklinks](/docs/launcher/quicklinks) that use your selected text           | Reads the selection from the app you were using        |
| [Dictation](/docs/features/dictation), when it pastes                         | Puts what you said into the app you were using         |
| [Window management](/docs/features/window-management) and layouts             | Reads and sets other apps' window frames               |
| [Navigation](/docs/features/navigation)                                       | Lists open windows and clicks menu bar items           |
| Play / Pause, Next Track, Previous Track and Dismiss Notifications            | Sends media keys and closes notifications              |
| [Hyper key](/docs/reference/hotkeys#hyper-key)                                | Turns one physical key into a modifier chord           |
| Double-tap modifier shortcuts, and holding one modifier to dictate            | Detects the tap or hold                                |
| <kbd>⌘</kbd><kbd>esc</kbd> back to the root search                            | macOS uses this shortcut unless Tinycast intercepts it |
| `getSelectedText` in [extensions](/docs/extensions)                           | Reads the selection from the frontmost app             |

### Snippets and keystroke matching

Snippet keyword expansion is the only feature that reads what you type, so these are the rules it
follows:

- Snippets are **off** by default. Turning them on shows an explanation first, and turning on the
  switch counts as your consent. There's no separate prompt.
- Matching happens **only on your Mac**. Keystrokes are never stored or sent anywhere.
- The typing buffer holds at most 256 characters. It resets when you switch apps, press a shortcut
  with a modifier, turn on Secure Event Input, or stop typing for 15 seconds.
- Tinycast uses a **listen-only** event tap under the Accessibility permission. It doesn't use Input
  Monitoring.
- **Restoring a settings backup can't turn snippets on**, so importing a file someone sent you can
  never enable keystroke listening.

## Calendars

The [Calendar](/docs/features/calendar) feature reads your events to find meeting links.

When you turn it on, Tinycast shows its own explanation first, then the macOS prompt. The feature is
only on once macOS grants access. If you declined earlier, **Settings → Permissions** opens the
System Settings pane where you can change it.

Events are read on your Mac and never leave it.

## Camera

**Open Camera** and the optional camera preview before a meeting ask for camera access the first
time you use them. The camera isn't used before then, and it turns off as soon as the preview closes.

## Microphone

[Dictation](/docs/features/dictation) records from your microphone. When you turn on
**Enable Dictation**, Tinycast explains what it needs first, then shows the macOS prompt. If you
decline, Dictation stays off. If access is missing later, **Settings → Dictation** shows a warning
with a button to fix it, and **Settings → Permissions** opens the System Settings pane where you can
change it.

The microphone is only on while you dictate. Audio stays in memory on your Mac. It's never written
to disk or sent anywhere.

To paste the text into another app, Dictation also needs Accessibility.

## Automation and Bluetooth

A few actions show their own macOS prompt the first time you run them:

- **Show Info in Finder** in the [uninstaller](/docs/launcher/uninstall), and some
  [system actions](/docs/launcher/system-actions), control other apps through Apple Events, which
  shows the standard Automation prompt.
- If the [Now Playing widget](/docs/launcher/widgets) shows **Connect**, clicking it asks for
  Automation access to Music or Spotify.
- **Toggle Bluetooth** shows the Bluetooth prompt.

If you decline, Tinycast tells you and links to the right System Settings pane, so the action never
fails silently.

## Full Disk Access

Tinycast **checks** whether it has Full Disk Access but **never asks** for it automatically.
Choose **Settings → Permissions** or **Settings → File Search** to see its status and open System
Settings. On macOS 27.3 and later, select **Full Disk Access** in **Privacy & Security**.
Earlier versions open Full Disk Access directly. Allow Tinycast there. If Tinycast isn't listed,
click **+** and choose it from **Applications**.

[File Search](/docs/features/file-search#full-disk-access) requires this access to build its private
index on your Mac. For uninstalling apps, it is optional.

The [uninstaller](/docs/launcher/uninstall) checks in the background to work out which files it can
move. Without Full Disk Access, protected folders like `~/Library/Containers`,
`~/Library/Group Containers` and `~/Library/Cookies` appear as locked rows. At worst, you remove
those by hand.

## What Tinycast never needs

- **Screen Recording.** The window switcher reads window titles through Accessibility.
- **Location.** The calculator picks your currency from your Mac's region setting.
- **Input Monitoring.** Snippets listen through Accessibility, as described above.
- **Speech Recognition.** Dictation runs its own model on your Mac.
