import Image from "next/image";
import type { AnchorHTMLAttributes } from "react";
import { postUrl, type Testimonial } from "../data/testimonials";
import { cn } from "../lib/cn";
import { XLogo } from "./ui/icon";

// UTC, so the static export and the visitor's clock never disagree about the day.
const postDate = new Intl.DateTimeFormat("en", {
  month: "short",
  day: "numeric",
  year: "numeric",
  timeZone: "UTC",
});

type Props = {
  post: Testimonial;
} & Omit<AnchorHTMLAttributes<HTMLAnchorElement>, "href" | "children">;

// Tilted by the caller's --tilt; it straightens under the pointer or keyboard focus.
export function TestimonialCard({ post, className, ...rest }: Props) {
  return (
    <a
      href={postUrl(post)}
      target="_blank"
      rel="noreferrer"
      draggable={false}
      className={cn(
        "group flex flex-col gap-3 rounded-2xl bg-surface p-4 shadow-key rotate-(--tilt) transition-[rotate,scale,box-shadow] duration-300 ease-(--ease-settle) hover:rotate-0 hover:shadow-key-hover focus-visible:rotate-0",
        className,
      )}
      {...rest}
    >
      <span className="flex items-center gap-3">
        <Image
          src={post.avatar}
          alt=""
          width={36}
          height={36}
          draggable={false}
          className="size-9 shrink-0 rounded-full ring-1 ring-border"
        />
        <span className="flex min-w-0 flex-1 flex-col">
          <span className="truncate text-small font-semibold leading-snug text-fg">
            {post.name}
          </span>
          <span className="truncate font-mono text-caption leading-snug text-fg-subtle">
            @{post.handle}
          </span>
        </span>
        <XLogo
          size={14}
          className="shrink-0 self-start text-fg-subtle transition-colors group-hover:text-fg"
        />
      </span>

      <span className="whitespace-pre-line text-pretty text-small text-fg">
        {post.text}
        {post.link && (
          <>
            {" "}
            <span className="text-violet-bright">{post.link}</span>
          </>
        )}
      </span>

      <span className="flex flex-wrap gap-x-2 font-mono text-micro uppercase text-fg-subtle">
        <time dateTime={post.postedAt}>
          {postDate.format(new Date(post.postedAt))}
        </time>
        {post.translatedFrom && (
          <>
            <span aria-hidden="true">·</span>
            <span>Translated from {post.translatedFrom}</span>
          </>
        )}
      </span>
    </a>
  );
}
