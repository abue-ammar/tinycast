"use client";

import { ArrowDown01Icon } from "@hugeicons/core-free-icons";
import { HugeiconsIcon } from "@hugeicons/react";
import { useActiveAnchor, useTOCItems } from "fumadocs-ui/components/toc";
import { useRef, useState } from "react";

const ringSize = 16;
const ringStroke = 1.5;
const ringRadius = ringSize / 2 - ringStroke;
const ringLength = 2 * Math.PI * ringRadius;

function ProgressRing({ value }: { value: number }) {
  const circle = {
    cx: ringSize / 2,
    cy: ringSize / 2,
    r: ringRadius,
    fill: "none",
    strokeWidth: ringStroke,
  };

  return (
    <svg
      role="progressbar"
      aria-label="Reading progress"
      aria-valuenow={Math.round(value * 100)}
      aria-valuemin={0}
      aria-valuemax={100}
      viewBox={`0 0 ${ringSize} ${ringSize}`}
      className="size-4 shrink-0 -rotate-90"
    >
      <circle {...circle} className="stroke-current opacity-25" />
      <circle
        {...circle}
        stroke="currentColor"
        strokeLinecap="round"
        strokeDasharray={ringLength}
        strokeDashoffset={ringLength * (1 - value)}
        className="transition-[stroke-dashoffset] duration-300"
      />
    </svg>
  );
}

// The phone's stand-in for the sidebar's heading list: where you are, and how far through the page.
export function DocsPageOutline({ title }: { title: string }) {
  const toc = useTOCItems();
  const active = useActiveAnchor();
  const list = useRef<HTMLDivElement>(null);
  const [open, setOpen] = useState(false);

  if (!toc.length) return null;

  const index = toc.findIndex(({ url }) => url === `#${active}`);

  return (
    <div className="header-veil sticky top-12 z-20 border-b border-border md:hidden">
      <button
        type="button"
        popoverTarget="page-outline"
        className="flex h-10 w-full items-center gap-2.5 px-4 text-small text-fg-muted sm:px-10"
      >
        <ProgressRing value={(index + 1) / toc.length} />
        <span className={`truncate ${open ? "text-fg" : ""}`}>
          {index === -1 || open ? title : toc[index].title}
        </span>
        <HugeiconsIcon
          icon={ArrowDown01Icon}
          size={16}
          aria-hidden="true"
          className={`ml-auto shrink-0 transition-transform ${open ? "rotate-180" : ""}`}
        />
      </button>
      <div
        ref={list}
        id="page-outline"
        popover="auto"
        onToggle={(event) => setOpen(event.newState === "open")}
        className="inset-x-0 top-22 m-0 max-h-[50dvh] w-full overflow-y-auto overscroll-contain border-b border-border bg-canvas px-4 py-2 text-small text-fg sm:px-10"
      >
        {toc.map(({ url, title, depth }) => (
          <a
            key={url}
            href={url}
            aria-current={url === `#${active}` ? "location" : undefined}
            onClick={() => list.current?.hidePopover()}
            className={`block py-2 text-fg-muted transition-colors hover:text-fg aria-[current]:text-fg ${depth > 2 ? "pl-4" : ""}`}
          >
            {title}
          </a>
        ))}
      </div>
    </div>
  );
}
