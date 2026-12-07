import type { IconName } from "../components/ui/feature-icons";
import { site } from "./site";

export type FeatureDemo = {
  /** A clip of the real app on the Mac screen. It opens and closes on the bare desktop. */
  video: string;
  /** The clip's settled state, shown in its place under reduced motion. */
  poster: string;
  /** What the clip shows, for anyone who cannot see it. */
  alt: string;
};

export type ScreenFeature = {
  icon: IconName;
  /** The dock key's label. */
  title: string;
  demo: FeatureDemo;
};

export type MinorFeature = {
  icon: IconName;
  title: string;
  /** Deep link into the docs page that covers this feature. */
  href: string;
};

const demo = (name: string, alt: string): FeatureDemo => ({
  video: `${site.cdn}/demo-${name}.mp4`,
  poster: `${site.cdn}/demo-${name}.jpg`,
  alt,
});

// The features shown on the Mac screen, as clips of the app itself. Order is the dock's order.
export const screenFeatures: ScreenFeature[] = [
  {
    icon: "launch",
    title: "Launcher",
    demo: demo(
      "launcher",
      "Typing “photos” in the Tinycast palette narrows the apps down to Photos",
    ),
  },
  {
    icon: "calculator",
    title: "Calculator",
    demo: demo(
      "calculator",
      "Tinycast converting 250 US dollars to euros as the sum is typed",
    ),
  },
  {
    icon: "clipboard",
    title: "Clipboard History",
    demo: demo(
      "clipboard",
      "Stepping through Tinycast's clipboard history, then filtering it for “brew”",
    ),
  },
  {
    icon: "emoji",
    title: "Emoji",
    demo: demo("emoji", "Searching “heart” in the Tinycast emoji picker"),
  },
  {
    icon: "notes",
    title: "Notes",
    demo: demo("notes", "Ticking off a checklist in a floating Tinycast note"),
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
