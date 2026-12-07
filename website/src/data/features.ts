import type { IconName } from "../components/ui/feature-icons";

export type FeatureShot = {
  /** Root-absolute path under `public/`. */
  src: string;
  alt: string;
  width: number;
  height: number;
};

export type ScreenFeature = {
  icon: IconName;
  /** The dock key's label. */
  title: string;
  shot: FeatureShot;
};

export type MinorFeature = {
  icon: IconName;
  title: string;
  /** Deep link into the docs page that covers this feature. */
  href: string;
};

// The features shown on the Mac screen, as real screenshots of the app. Order
// is the dock's order.
export const screenFeatures: ScreenFeature[] = [
  {
    icon: "launch",
    title: "Launcher",
    shot: {
      src: "/shots/launcher.png",
      alt: "The Tinycast palette with favorite apps and suggested commands",
      width: 1500,
      height: 950,
    },
  },
  {
    icon: "calculator",
    title: "Calculator",
    shot: {
      src: "/shots/calculator.png",
      alt: "Tinycast converting 250 US dollars to euros inline",
      width: 1500,
      height: 950,
    },
  },
  {
    icon: "clipboard",
    title: "Clipboard History",
    shot: {
      src: "/shots/clipboard.png",
      alt: "Tinycast clipboard history with text, a color and an image",
      width: 1500,
      height: 950,
    },
  },
  {
    icon: "emoji",
    title: "Emoji",
    shot: {
      src: "/shots/emoji.png",
      alt: "The Tinycast emoji picker",
      width: 1500,
      height: 950,
    },
  },
  {
    icon: "notes",
    title: "Notes",
    shot: {
      src: "/shots/notes.png",
      alt: "A floating Tinycast note with a checklist",
      width: 1450,
      height: 916,
    },
  },
];

// Everything else, named and linked. Kept true to what the app actually ships.
export const moreFeatures: MinorFeature[] = [
  { icon: "aiChat", title: "AI Chat", href: "/docs/ai" },
  {
    icon: "quickActions",
    title: "Quick Actions",
    href: "/docs/ai/quick-actions",
  },
  {
    icon: "windows",
    title: "Window management",
    href: "/docs/features/window-management",
  },
  { icon: "extensions", title: "Raycast extensions", href: "/docs/extensions" },
  { icon: "snippets", title: "Snippets", href: "/docs/features/snippets" },
  { icon: "sync", title: "iCloud Sync", href: "/docs/features/icloud-sync" },
  {
    icon: "fileSearch",
    title: "File search",
    href: "/docs/features/file-search",
  },
  {
    icon: "calendar",
    title: "Calendar & meetings",
    href: "/docs/features/calendar",
  },
  {
    icon: "navigation",
    title: "Window & menu search",
    href: "/docs/features/navigation",
  },
  {
    icon: "quicklinks",
    title: "Quicklinks",
    href: "/docs/launcher/quicklinks",
  },
  {
    icon: "keyboard",
    title: "Custom commands",
    href: "/docs/launcher/commands",
  },
  {
    icon: "bolt",
    title: "32 system actions",
    href: "/docs/launcher/system-actions",
  },
  { icon: "hyper", title: "Hyper key", href: "/docs/reference/hotkeys" },
  { icon: "alias", title: "Aliases", href: "/docs/launcher/aliases" },
  {
    icon: "uninstall",
    title: "App uninstaller",
    href: "/docs/launcher/uninstall",
  },
  {
    icon: "inputSource",
    title: "Input source switching",
    href: "/docs/palette#input-source",
  },
  {
    icon: "appearance",
    title: "Light, Dark and glass",
    href: "/docs/palette#appearance",
  },
  { icon: "backup", title: "Backup & restore", href: "/docs/reference/backup" },
];
