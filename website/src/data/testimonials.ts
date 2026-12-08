// Posts from X: English as written, others in our translation; avatars are copies, not hotlinks.

export type Testimonial = {
  // The post's status id; the card links to it.
  id: string;
  name: string;
  handle: string;
  avatar: string;
  // The UTC date of the post, as X reports it.
  postedAt: string;
  // A cut is marked with "…"; a link in the post moves to `link`.
  text: string;
  // The post's own link, shown as X shows it: its display text, truncated.
  link?: string;
  // Set when `text` is our English translation of the post.
  translatedFrom?: "Chinese" | "Spanish";
};

// Order is placement: each card joins the shortest column, so the first few lead the top row.
export const testimonials: Testimonial[] = [
  {
    id: "2099619102453067917",
    name: "Sindre Sorhus",
    handle: "sindresorhus",
    avatar: "/testimonials/sindresorhus.webp",
    postedAt: "2026-09-14",
    text: "I moved from Raycast since they made it non-native and bad. Tinycast is a great native replacement:",
    link: "github.com/abue-ammar/tin…",
  },
  {
    id: "2099875007383867433",
    name: "Daniel Lockyer",
    handle: "DanielLockyer",
    avatar: "/testimonials/daniellockyer.webp",
    postedAt: "2026-09-15",
    text: "I just switched from Raycast to Tinycast! 🚀",
  },
  {
    id: "2126452832622518455",
    name: "Max Katz",
    handle: "maxktz",
    avatar: "/testimonials/maxktz.webp",
    postedAt: "2026-11-27",
    text: "asked an agent to migrate my Raycast config to Tinycast\n\nused it all day, lowkey can't even spot the difference, except that it's faster and open source\n\ngreat work @abue_ammar <3",
  },
  {
    id: "2100053423710486631",
    name: "Ales Martan",
    handle: "alesmartan",
    avatar: "/testimonials/alesmartan.webp",
    postedAt: "2026-09-16",
    text: "I left Raycast for Tinycast even with a prepaid subscription till June 2027.\n\nObviously, the $10 is not a problem. It’s just annoying. There are more reasons to switch.\n\nBattery life, fast, native, opensource.",
  },
  {
    id: "2119909778293956795",
    name: "Jorge",
    handle: "tebayoso",
    avatar: "/testimonials/tebayoso.webp",
    postedAt: "2026-11-09",
    text: "I quit @raycast, churned, and now I use Tinycast, which does everything I need, and the AI runs on my own subscription. Also, it's been months since I've seen them ship anything worth a wow.",
    translatedFrom: "Spanish",
  },
  {
    id: "2119821827468153333",
    name: "Leo - 15 y/o founder",
    handle: "leodev",
    avatar: "/testimonials/leodev.webp",
    postedAt: "2026-11-09",
    text: "I've switched to Tinycast from @raycast, it's 100% worth it\n\nRaycast ships a bunch of bloat\n\nTinycast is under 100mb (raycast would go up to 800mb sometimes)\n\nIt has feature parity and you don't have to pay to bring your own subs :)",
  },
  {
    id: "2109290927479201953",
    name: "老鬼",
    handle: "laogui",
    avatar: "/testimonials/laogui.webp",
    postedAt: "2026-10-11",
    text: "I've recently replaced Raycast with Tinycast. This thing is practically out to kill Raycast.\n\n… It's written natively in Swift and SwiftUI, with no Electron and no data reporting. AI works with your own key, no subscription needed.",
    translatedFrom: "Chinese",
  },
  {
    id: "2099664144203133238",
    name: "Lex Tang",
    handle: "lexrus",
    avatar: "/testimonials/lexrus.webp",
    postedAt: "2026-09-15",
    text: "Tinycast: 120MB\nRaycast: 291+280+195+25+10+... 🧐\n\nI'm not that worried about the memory usage. But if the free, open-source Tinycast already has 90% of the features I need, and it requires less memory, why would I pay for Raycast?",
    link: "github.com/abue-ammar/tin…",
  },
  {
    id: "2099993075628097573",
    name: "Freddy Montes",
    handle: "fmontes",
    avatar: "/testimonials/fmontes.webp",
    postedAt: "2026-09-15",
    text: "I'm moving from:\n\n… Raycast > Tinycast: because I can use the local models in macOS for AI quick actions, and everything else works the same.",
    translatedFrom: "Spanish",
  },
  {
    id: "2081868754930282862",
    name: "AlternativeTo",
    handle: "AlternativeTo",
    avatar: "/testimonials/alternativeto.webp",
    postedAt: "2026-07-27",
    text: "There’s a new completely free and open-source Raycast alternative in town! Swift-native and lightweight, with unlimited clipboard history and per-app hotkeys. No Electron, no telemetry, no background CPU churn",
  },
  {
    id: "2082616664043274687",
    name: "Ding",
    handle: "dingyi",
    avatar: "/testimonials/dingyi.webp",
    postedAt: "2026-07-29",
    text: "A free, open source Raycast alternative. It can import all of your settings from Raycast.",
    translatedFrom: "Chinese",
  },
];

export function postUrl({ handle, id }: Testimonial) {
  return `https://x.com/${handle}/status/${id}`;
}

// The wall's last line: a live X search, so it keeps finding new posts without a release.
export const moreOnX = {
  lead: "More on",
  label: "Tinycast",
  href: `https://x.com/search?q=${encodeURIComponent("tinycast")}`,
} as const;
