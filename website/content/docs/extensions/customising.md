---
title: Configuring an extension
description: Preferences, launcher icons, aliases and background refresh for an extension.
---

Open **Settings → Extensions**, find the extension in the **Installed** list, and click its row to
show its settings. In the launcher, <kbd>⌘</kbd><kbd>K</kbd> → **Configure Extension** on any of its
commands opens the same settings.

## Preferences

Any settings the extension defines appear as native controls: checkbox, dropdown, text field,
password field, file picker, folder picker or app picker.

They're saved separately for each extension in Tinycast's own folder and removed when you uninstall
the extension.

Preferences the extension needs say **Required**. If one is empty when you run a command,
Tinycast names the missing preferences and offers **Configure Extension**, which opens these
settings.

## Launcher icon

The developer chooses the icon for each command. By default, extension icons follow the
Mac’s **Icon & widget style** just like built-in commands. Changing the style in
**System Settings → Appearance** updates them automatically.

If you’ve selected **Colorful** in Tinycast, choose **Settings → General → Appearance →
Icon style → System** to follow macOS again. Menu bar icons are separate.

## Command alias

Each command has an alias field next to its shortcut recorder. If you enter `si`, that command comes
first when you search for `si`, the same as an [app alias](/docs/launcher/aliases).

The field is dimmed when the command is hidden from launcher search.

## Background refresh

A `no-view` command that defines an `interval`, like `1m` or `12h`, can run in the background on that
schedule. Any subtitle it sets appears next to its name in the launcher. For example, Coffee's
**Caffeinate Status** updates every minute.

Background refresh is **off** for each command until you run the command yourself once, or turn it on
in the command's settings. The settings also show when it last refreshed and any error.

In the launcher, a small dot on the row means refresh is on, and a warning appears if the last run
failed. <kbd>⌘</kbd><kbd>K</kbd> offers **Enable Background Refresh** or
**Disable Background Refresh**, and **Refresh Now**.

To keep background refresh light:

- The shortest interval is one minute. After a failure, the wait gets longer each time, up to a day.
- A background run never interrupts a command you're using.
- A background run never shows toasts, dialogs or windows.

## Uninstalling

Click the trash button on the extension's row in **Settings → Extensions** to uninstall it. This
removes the extension, its storage, cache, preferences, sign-ins, support folder, command shortcuts,
favorites, hidden items, aliases and learned ranking.

<kbd>⌘</kbd><kbd>K</kbd> → **Uninstall Extension** in the launcher does the same.
