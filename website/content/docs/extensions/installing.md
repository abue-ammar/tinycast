---
title: Running a local extension
description: Load a trusted .tcext bundle and check its logs in Tinycast Dev.
---

You need **Tinycast Dev** and a packed `.tcext` bundle. Developer Mode skips signature checks.
Use it only with code you trust.

1. Open **Settings → Manage Extensions** and turn on **Enable Extensions**.
2. Select **Developer Mode** in the sidebar. Turn on **Run bundles from the developer folder**.
3. Click **Show in Finder**. Put the bundle or a symbolic link to it in that folder.
4. Open the launcher and search for a command by name.

To check what the command prints, select the extension under **Developer Mode → Live Logs**
while the command is running. The log clears when the command exits.

If you linked the bundle, you can rebuild and pack it at the same path. Open the launcher again
to pick up the changes.
