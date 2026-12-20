// Single source of truth for links, install commands, and metadata used across
// the site. Update these in one place rather than hunting through components.

// The page title and meta description, shared by the layout and /llms.txt. Google truncates a
// description near 160 characters, so `summary` is written to land under it rather than be cut.
export const pageTitle = "Tinycast: a native, open source launcher for macOS";
export const summary =
  "A lightweight, open source macOS launcher with app search, clipboard history, snippets, window management, your own AI keys and Raycast extensions.";

// A page that sets its own `openGraph` replaces the layout's whole object, so it names this too.
export const ogImage = {
  url: "/og.jpg",
  width: 1200,
  height: 630,
  alt: "The Tinycast logo and tagline beside its command palette, showing fuzzy app search.",
};

export const site = {
  name: "Tinycast",
  repo: "https://github.com/abue-ammar/tinycast",
  intelRelease: "https://github.com/abue-ammar/tinycast/releases/tag/v0.19.1",
  url: "https://tinycast.dev",
  // The R2 bucket behind cdn.tinycast.dev. Anything over Workers' 25 MiB
  // per-asset cap lives here instead of `public/` — see website/README.md.
  cdn: "https://cdn.tinycast.dev",
  // Keep the last known stable release when GitHub is unavailable or returns stale data.
  fallbackVersion: "v0.22.0",
  platform: "macOS 26+",
  license: "AGPL-3.0",
  licenseUrl: "https://github.com/abue-ammar/tinycast/blob/main/LICENSE",
  community: {
    discord: "https://discord.gg/v2Eeb4QQy3",
  },
  docs: "/docs",
  roadmap: "/roadmap",
  changelog: "/changelog",
  support: "/support",
} as const;

// The hero, in as few words as possible — headline plus one punchy line.
export const hero = {
  // The second line ends bare, because the hero draws a caret after it.
  headline: {
    first: "Everything on your Mac.",
    second: "One keystroke away",
  },
  sub: "A native, open source launcher for your Mac. It needs no account and sends no telemetry.",
  // The mono line under the buttons. Each fact is stated in the docs.
  facts: ["Under 100 MB RAM usage", "Zero dependencies", "Free & open source"],
} as const;

export const sidebarNav = [
  { label: "Docs", href: site.docs },
  { label: "Roadmap", href: site.roadmap },
  { label: "Changelog", href: site.changelog },
] as const;

// The hero's line. Every other channel lives in docs/install.md, which is
// where both install CTAs point.
export const brewInstallCommand = "brew install --cask tinycast";

export type Badge = {
  href: string;
  alt: string;
  src: string;
  darkSrc?: string;
  width: number;
  height: number;
  isInvertedInDark?: boolean;
};

// The images are copies in public/badges, never hotlinks, so the page still
// makes no request to a third party.
export const badges: Badge[] = [
  {
    href: "https://www.star-history.com/abue-ammar/tinycast",
    alt: "GitHub Trending Repository of the Day",
    src: "/badges/trending-light.svg",
    darkSrc: "/badges/trending-dark.svg",
    width: 270,
    height: 64,
  },
  {
    href: "https://usefulshelf.co/apps/tinycast?utm_source=tinycast.dev&utm_medium=referral&utm_campaign=badge&utm_content=light",
    alt: "Featured on UsefulShelf",
    src: "/badges/usefulshelf.svg",
    darkSrc: "/badges/usefulshelf-lime.svg",
    width: 248,
    height: 66,
  },
  {
    href: "https://www.trymacapps.com/app/tinycast",
    alt: "Featured on TryMacApps",
    src: "/badges/trymacapps.png",
    width: 200,
    height: 67,
    // Dark ink on a transparent ground, so it would vanish on the dark canvas.
    isInvertedInDark: true,
  },
];
