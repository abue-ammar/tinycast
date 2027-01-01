import { site } from "./site";

export const siteCards = [
  {
    path: site.changelog,
    title: "Changelog",
    description: "See what changed in each version of Tinycast.",
  },
  {
    path: site.roadmap,
    title: "Roadmap",
    description: "See what’s in progress and what’s planned for Tinycast.",
  },
  {
    path: site.support,
    title: "Support Tinycast",
    description: "Help keep Tinycast free and open source.",
  },
];

// Short captions for sharing. A new guide uses its own description until it needs a shorter one.
export const guideCaptions: Record<string, string> = {
  "/docs": "Set a shortcut, open the launcher and try your first command.",
  "/docs/install": "Install Tinycast with Homebrew or download it directly.",
  "/docs/permissions": "See which features need access to your Mac and why.",
  "/docs/palette":
    "Choose how the launcher looks, where it opens and how it behaves.",
  "/docs/launcher": "Search for apps, files and commands in the same place.",
  "/docs/launcher/widgets":
    "Keep up to four widgets above your search results.",
  "/docs/launcher/favorites":
    "Pin the things you open most and launch them by number.",
  "/docs/launcher/aliases":
    "Give an app or command a short name, like “ps” for Photoshop.",
  "/docs/launcher/fallbacks":
    "Choose where to send a search when nothing matches.",
  "/docs/launcher/system-settings":
    "Open Bluetooth, Displays or any other pane by name.",
  "/docs/launcher/system-actions":
    "Lock your Mac, mute your mic or empty the Trash from the launcher.",
  "/docs/launcher/commands":
    "Run a built-in command or write your own shell script.",
  "/docs/launcher/quicklinks":
    "Turn a URL into a command that searches your favorite site.",
  "/docs/launcher/uninstall":
    "Remove an app along with its preferences and caches.",
  "/docs/features/clipboard":
    "Find and paste text, images and files you copied earlier.",
  "/docs/features/calculator":
    "Type a calculation and press Return to copy the answer.",
  "/docs/features/dictionary":
    "Look up a word in your Mac’s dictionaries and copy its definition.",
  "/docs/features/snippets": "Turn short keywords into text you use every day.",
  "/docs/features/notes": "Write and edit Markdown files in a floating window.",
  "/docs/features/dictation":
    "Dictate text straight into the app you’re using.",
  "/docs/features/file-search":
    "Find files and folders by name in a private index on your Mac.",
  "/docs/features/calendar":
    "See today’s events and join your next meeting with one key.",
  "/docs/features/camera":
    "Check your camera before a call or copy a photo to the clipboard.",
  "/docs/features/apple-shortcuts":
    "Run your shortcuts from the launcher or assign a hotkey.",
  "/docs/features/navigation":
    "Switch to an open window or find a menu item by name.",
  "/docs/features/window-management":
    "Tile windows side by side or move them between displays.",
  "/docs/features/window-layouts":
    "Save a window layout and restore it with one shortcut.",
  "/docs/features/rooms":
    "Bring a project’s windows forward and move the rest aside.",
  "/docs/features/emoji": "Search by name and pin the characters you use most.",
  "/docs/features/icloud-sync":
    "Keep your notes, snippets and settings in sync across Macs.",
  "/docs/ai":
    "Chat in the launcher or open the conversation in its own window.",
  "/docs/ai/quick-actions":
    "Rewrite, translate or summarize selected text in any app.",
  "/docs/ai/mcp": "Use local and remote tools in your Tinycast chats.",
  "/docs/extensions":
    "Tinycast 0.22.0 was the last version to support Raycast extensions.",
  "/docs/reference/shortcuts":
    "Find the keys for the launcher and each of its screens.",
  "/docs/reference/hotkeys":
    "Assign shortcuts to commands or use a modifier key on its own.",
  "/docs/reference/deeplinks":
    "Open a note, start a chat or run a command from a link.",
  "/docs/reference/settings":
    "Find a setting, see what it does and check its default value.",
  "/docs/reference/backup":
    "Save your setup to a file and choose what to bring back.",
  "/docs/reference/import-from-raycast":
    "Bring your favorites, shortcuts and snippets over from Raycast.",
  "/docs/reference/updates":
    "How Tinycast finds, verifies and installs new versions.",
};
