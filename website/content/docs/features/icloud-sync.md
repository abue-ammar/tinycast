---
title: iCloud Sync
description: Keep your settings, notes, snippets, shortcuts and more the same on every Mac you use.
---

iCloud Sync keeps your settings and content the same on every Mac signed in to your iCloud account.

Turn it on in **Settings → iCloud Sync** with **Sync with iCloud**. It's **off** by default, and
each Mac has its own switch, so turn it on on every Mac you want in sync. Choose what syncs first:
the lists in the pane can be changed before the switch is on.

You need to be signed in to iCloud in **System Settings**. Tinycast keeps its data in your private
iCloud storage, so there's no Tinycast account to make.

**The stable and beta versions don't sync with each other.** Each one has its own data in iCloud.

## The first sync on a Mac

When you turn sync on, Tinycast downloads what's already in iCloud before it uploads anything from
this Mac. Then:

- **Settings already in iCloud win.** A new Mac takes on the setup of your other Macs. Turn sync on
  first on the Mac whose settings you want to keep.
- **A note or snippet with the same name but different text is kept twice.** This Mac's copy is
  renamed: a note becomes **Groceries (This Mac)**, and a snippet becomes `greeting-2.md`.
- **An item that's the same on both Macs is kept once.**

The same happens when you turn sync or one of its items back on, choose a different Notes or
Snippets folder, or sign in to a different iCloud account.

## What syncs

The pane lists what syncs in three groups. Items under **Content** and **General Settings** each
have a checkbox, and what you check applies to this Mac only.

While sync is on, a row that holds items shows how many are on this Mac and how many are in iCloud.
A warning icon next to the numbers means some items haven't synced yet.

### Content

| Item                  | What syncs                                                                                |
| --------------------- | ----------------------------------------------------------------------------------------- |
| AI Commands & Presets | Chat presets, your own Quick Actions and the system prompt                                |
| AI Chat History       | Your chats and how long they're kept. Attachments stay on the Mac they're on              |
| Dictation             | Dictation settings. The model and microphone stay on each Mac                             |
| MCP Servers           | The list of servers. Each Mac keeps its own credentials and asks before a new server runs |
| Quicklinks            | Your quicklinks                                                                           |
| Notes                 | Your notes, matched by file name                                                          |
| Snippets              | Your snippets, matched by file name                                                       |
| Clipboard Text        | Text you copied. **Off** until you turn it on                                             |
| Clipboard Images      | Images you copied. **Off** until you turn it on. They use your iCloud storage             |
| Window Layouts        | Custom sizes, layouts and rooms                                                           |
| Extensions            | Extensions from the store, and their text, checkbox and dropdown preferences              |

An extension installs only on a Mac where **Extensions** is turned on, because that switch is your
agreement to run its code. Passwords and file paths in its preferences stay on each Mac.

### General Settings

**Open at Login**, **Show in Menu Bar**, **Appearance**, **Interface Size** and **Window Mode**.
Each one has its own checkbox. **Window Mode** also syncs your [widget layout](/docs/launcher/widgets)
and world clocks. You choose a weather city and flight number separately on each Mac.

### Always Synced

These have no checkbox. They always sync while sync is on:

- **Hotkeys & Aliases.** A shortcut for an app or item that isn't on a Mac yet waits until it is. A
  shortcut that's already used for something else on a Mac keeps that Mac's choice.
- **Favorites & Fallback Order.** A synced fallback list can turn **Run Shell Command** off on
  another Mac, but never on.
- **Other Settings.** Everything else in Settings, except what's listed under
  [What never syncs](#what-never-syncs).

### Feature switches stay on each Mac

Turning on Notes, Snippets, AI or any other feature on one Mac doesn't turn it on anywhere else.
What arrives for a feature that's off waits on that Mac, and appears when you turn the feature on.

## What never syncs

| Not synced             | Why                                                                                  |
| ---------------------- | ------------------------------------------------------------------------------------ |
| Copied files           | The history keeps where a file is on this Mac, not the file                          |
| Custom commands        | They run code, so each Mac keeps its own                                             |
| Search ranking         | Tinycast learns what you pick on each Mac                                            |
| Passwords and API keys | API keys, server credentials, extension passwords and sign-ins stay on each Mac      |
| Mac-specific settings  | Feature switches, permissions, folders, language, search scopes and palette position |

Text that Tinycast reads from images and PDFs also stays on each Mac.

## How changes arrive

**A change usually reaches your other Macs within a few seconds.** Tinycast also checks for changes
every 15 minutes, when your Mac wakes, and when you open the iCloud Sync pane.

- **The latest change wins.** If you change the same item on two Macs, the one changed last is kept.
  If one Mac deletes an item while another edits it, the edit is kept.
- **A note or snippet deleted on another Mac goes to the Trash** on this one, so you can get it back.
- **The note you're editing keeps your unsaved changes**, even if another Mac changes it.
- **The same text copied on two Macs is one entry.** Text that Universal Clipboard brings over isn't
  added twice either.
- **With Clipboard Text or Images syncing, clearing the history clears your other Macs too.**
  **Clear history** and **Delete All Entries** both say so before they do it. Pinned entries are
  kept, as they always are.

## Status

The line under the switch shows what sync is doing.

| Message                                                           | What to do                                                    |
| ----------------------------------------------------------------- | ------------------------------------------------------------- |
| Up to date · last synced …                                        | Nothing. Everything is in sync                                |
| Can't reach iCloud                                                | Sync starts again when you're back online, or click **Retry** |
| iCloud is busy                                                    | Nothing. Sync tries again soon                                |
| Your iCloud storage is full                                       | Free up iCloud storage                                        |
| Your iCloud account needs attention                               | Open **System Settings** and check your Apple Account         |
| Another Mac uses a newer Tinycast                                 | [Update Tinycast](/docs/reference/updates) on this Mac        |
| This Mac was removed from iCloud Sync on another Mac              | Turn sync on again on this Mac to rejoin                      |
| iCloud Sync was turned off because its data in iCloud was deleted | Turn sync on again to start fresh                             |
| iCloud Sync was turned off because the iCloud account changed     | Turn sync on again to sync with the new account               |

## Your Macs

While sync is on, the **Macs** section lists every Mac that syncs, with its Tinycast version and when
it last synced.

- To rename this Mac, type a new name and press <kbd>return</kbd>.
- **Remove…** next to another Mac stops sync there until it's turned on again on that Mac. Its data
  stays on it.

## Turning it off

Turning **Sync with iCloud** off stops sync on this Mac. Its data and the copy in iCloud stay as they
are, and your other Macs keep syncing.

**Delete iCloud Data** removes everything Tinycast stored in iCloud and turns sync off on every Mac.
Each Mac keeps its own data. You can't undo it.

## Privacy

- Your synced content is encrypted in iCloud. With
  [Advanced Data Protection](https://support.apple.com/en-us/102651) on, it's end-to-end encrypted.
- Passwords, API keys and anything in the Keychain never leave your Mac.
- A [backup](/docs/reference/backup) or the settings file can't turn sync on. Only the switch in
  **Settings → iCloud Sync** can, on each Mac.
