import { HugeiconsIcon } from "@hugeicons/react";
import { ArrowUpRight01Icon } from "@hugeicons/core-free-icons";
import type { CSSProperties } from "react";
import { moreOnX, testimonials, type Testimonial } from "../data/testimonials";
import { TestimonialCard } from "./testimonial-card";
import {
  TestimonialsBoard,
  type BoardLayout,
  type PlacedPost,
} from "./testimonials-board";
import { TestimonialsFold } from "./testimonials-fold";
import { XLogo } from "./ui/icon";
import { Section } from "./ui/section";

// Alternating, so the wall reads as pinned up rather than knocked over; phones get half.
const tilts = [-1.6, 1.1, -0.7, 1.4, -1.1, 0.8, -1.8, 0.6, -1, 1.6, -0.6];

// Measured off the rendered card, so the columns balance without the DOM.
const cardChrome = 107;
const cardPadding = 32;
const lineHeight = 22.4;
const characterWidth = 6.6;

function estimatedHeight({ text, link }: Testimonial, cardWidth: number) {
  const perLine = (cardWidth - cardPadding) / characterWidth;
  const lines = `${text} ${link ?? ""}`
    .trimEnd()
    .split("\n")
    .reduce(
      (sum, line) => sum + Math.max(1, Math.ceil(line.length / perLine)),
      0,
    );
  return cardChrome + lines * lineHeight;
}

// Each card joins the shortest column so far, which also keeps the first few on the top row.
function toColumns(posts: PlacedPost[], count: number, cardWidth: number) {
  const columns: PlacedPost[][] = Array.from({ length: count }, () => []);
  const heights: number[] = Array(count).fill(0);
  for (const item of posts) {
    const shortest = heights.indexOf(Math.min(...heights));
    columns[shortest].push(item);
    heights[shortest] += estimatedHeight(item.post, cardWidth);
  }
  return columns;
}

const placed: PlacedPost[] = testimonials.map((post, index) => ({
  post,
  tilt: tilts[index % tilts.length],
}));

// CSS cannot reflow a masonry, so each width gets its own; a typical card width balances each.
const layouts: BoardLayout[] = [
  { className: "hidden sm:flex lg:hidden", columns: toColumns(placed, 2, 340) },
  { className: "hidden lg:flex", columns: toColumns(placed, 3, 387) },
];

export function Testimonials() {
  return (
    <Section
      id="testimonials"
      index={2}
      label="Community"
      title="What people are saying."
      intro="A few words from people who use Tinycast."
    >
      <div className="sm:hidden">
        <TestimonialsFold count={testimonials.length}>
          <ul className="flex flex-col gap-4">
            {placed.map(({ post, tilt }) => (
              <li key={post.id}>
                <TestimonialCard
                  post={post}
                  style={{ "--tilt": `${tilt / 2}deg` } as CSSProperties}
                />
              </li>
            ))}
          </ul>
        </TestimonialsFold>
      </div>
      <TestimonialsBoard layouts={layouts} />
      <p className="mt-10 flex items-center justify-center gap-1.5 text-small text-fg-muted">
        {moreOnX.lead}
        <XLogo size={13} />
        <span className="-ml-1.5">
          <span className="sr-only">X</span>:
        </span>
        <a
          href={moreOnX.href}
          target="_blank"
          rel="noreferrer"
          className="inline-flex items-center gap-1 font-medium text-violet-bright transition-colors hover:text-fg"
        >
          {moreOnX.label}
          <HugeiconsIcon
            icon={ArrowUpRight01Icon}
            size={14}
            aria-hidden="true"
          />
        </a>
      </p>
    </Section>
  );
}
