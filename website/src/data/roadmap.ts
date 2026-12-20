export const roadmap = {
  title: "Roadmap",
  description: "What we’re building for Tinycast and what you can use today.",
  suggest: "Suggest a feature",
  upcoming: [
    {
      title: "Next release",
      items: ["End support for Raycast extensions"],
      note: {
        text: "To keep using Raycast extensions, stay on",
        version: "0.22.0",
      },
    },
    {
      title: "In progress",
      items: [
        "Tinycast native extensions",
        "A built-in store with 50 native extensions at launch",
        "TinycastKit, the Swift SDK for building extensions",
        "A command-line tool to check and package extensions",
        "A guide to writing your first extension, with Swift examples",
        "API reference for TinycastKit",
      ],
    },
  ],
  shipped: {
    title: "Already in Tinycast",
    categories: [
      {
        doc: "launcher",
        items: [
          "Fuzzy app search and learned ranking",
          "Favorites and aliases",
          "Search Scopes for applications",
          "Fallbacks for sending a search to another command",
          "System Settings and System Actions",
          "Uninstall Application",
        ],
      },
      {
        doc: "reference/hotkeys",
        items: [
          "Global shortcuts for apps and commands",
          "Single and double taps on modifier keys",
          "Hyper Key",
          "Quick Press for Caps Lock or Escape",
        ],
      },
      {
        doc: "palette",
        items: [
          "Compact and Expanded modes",
          "Compact Shortcuts",
          "Auto-switch input source",
          "Follow the cursor across displays",
        ],
      },
      {
        doc: "launcher/widgets",
        items: [
          "Widget Gallery with up to four widgets",
          "Flight Tracker, Weather and World Clocks",
          "Agenda, Notes and Now Playing",
          "AI Usage and AI Chat Sessions",
          "CPU Usage, Memory Usage and Network",
        ],
      },
      {
        doc: "launcher/commands",
        items: [
          "Custom Commands with shell scripts and arguments",
          "Import Raycast script commands",
          "Run Shell Command",
        ],
      },
      {
        doc: "launcher/quicklinks",
        items: [
          "Search Quicklinks",
          "Placeholders for selected text and arguments",
          "Import Quicklinks and Export Quicklinks",
        ],
      },
      {
        doc: "features/apple-shortcuts",
        items: ["Run Apple Shortcuts by name or with a global shortcut"],
      },
      {
        doc: "features/clipboard",
        items: [
          "Search copied text, images, files and colors",
          "Search text in images and PDFs",
          "Paste Sequentially",
          "Paste as Plain Text",
          "Pin and edit entries",
        ],
      },
      {
        doc: "features/calculator",
        items: [
          "Calculator History",
          "Unit, currency and crypto conversions",
          "Dates, time zones and workdays",
          "Color previews and conversions",
        ],
      },
      {
        doc: "features/dictionary",
        items: ["Look up words in macOS dictionaries", "Copy Definition"],
      },
      {
        doc: "features/snippets",
        items: [
          "Create Snippet and Search Snippets",
          "Keyword expansion",
          "Placeholders, arguments and modifiers",
        ],
      },
      {
        doc: "features/notes",
        items: [
          "Floating Markdown notes with checklists",
          "Search Notes",
          "Formatting bar and menu bar access",
        ],
      },
      {
        doc: "features/dictation",
        items: [
          "On-device transcription with Parakeet or Qwen",
          "Hold to talk",
          "Insert while recording",
        ],
      },
      {
        doc: "features/file-search",
        items: [
          "Search Files with a local index",
          "Search Scopes and Ignore Patterns",
          "File type filters and Quick Look",
        ],
      },
      {
        doc: "features/calendar",
        items: [
          "My Schedule and Create Event",
          "Join Next Meeting",
          "Auto Join Meetings",
          "Camera Preview",
          "Calendar in Menu Bar",
        ],
      },
      {
        doc: "features/camera",
        items: ["Open Camera with mirroring", "Copy a photo to the clipboard"],
      },
      {
        doc: "features/navigation",
        items: [
          "Switch Windows",
          "Switch Windows Backwards",
          "Search Menu Bar Items",
        ],
      },
      {
        doc: "features/window-management",
        items: [
          "Move and resize windows with keyboard shortcuts",
          "Custom Sizes",
          "Cycle window sizes and displays",
          "Switch between Spaces",
        ],
      },
      {
        doc: "features/window-layouts",
        items: [
          "Create Layout from Current Windows",
          "Restore a layout across displays with one shortcut",
        ],
      },
      {
        doc: "features/rooms",
        items: ["Create Room", "Switch Room", "Remember Arrangement"],
      },
      {
        doc: "features/emoji",
        items: [
          "Search Emoji & Symbols",
          "Pinned and frequently used emoji",
          "Emoji Skin Tone",
        ],
      },
      {
        doc: "ai",
        items: [
          "Quick AI",
          "Chat History",
          "Apple Intelligence and API connections",
          "Codex, Claude, Grok, OpenCode and Cursor",
          "Web Search and file attachments",
          "Tools from MCP servers",
        ],
      },
      {
        doc: "ai/quick-actions",
        items: [
          "Fix Grammar, Rewrite, Translate and Summarize",
          "Custom Quick Actions",
          "Replace or Preview selected text",
        ],
      },
      {
        doc: "reference/deeplinks",
        items: [
          "Copy Deeplink for commands, notes and chats",
          "Pass text and arguments through tinycast:// links",
        ],
      },
      {
        doc: "features/icloud-sync",
        items: [
          "Sync hotkeys, aliases and favorites across Macs",
          "Choose which settings and content to sync",
          "Optional clipboard sync for text and images",
        ],
      },
      {
        doc: "reference/backup",
        items: [
          "Export Backup and Import Backup",
          "Import from Raycast",
          "Sync settings file",
        ],
      },
      {
        doc: "install",
        items: [
          "Developer ID signing and Apple notarization",
          "Homebrew installation for stable and beta releases",
          "Automatic update checks and in-app updates",
        ],
      },
    ],
  },
} as const;
