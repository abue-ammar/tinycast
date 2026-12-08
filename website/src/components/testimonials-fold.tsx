"use client";

import { HugeiconsIcon } from "@hugeicons/react";
import { ArrowDown01Icon } from "@hugeicons/core-free-icons";
import { useState, type ReactNode } from "react";
import { cn } from "../lib/cn";

// Folded to keep the page short; focus inside unfolds it, so tabbing never meets a hidden card.
export function TestimonialsFold({
  count,
  children,
}: {
  count: number;
  children: ReactNode;
}) {
  const [isOpen, setIsOpen] = useState(false);

  return (
    <div className="relative">
      {/* The padding gives a tilted card's corners room inside the clip. */}
      <div
        onFocus={() => setIsOpen(true)}
        className={cn(
          "-m-3 p-3",
          !isOpen && "max-h-144 overflow-hidden mask-b-from-35% lg:max-h-160",
        )}
      >
        {children}
      </div>
      {!isOpen && (
        <div className="absolute inset-x-0 bottom-0 flex justify-center">
          <button
            type="button"
            onClick={() => setIsOpen(true)}
            className="inline-flex h-9 items-center gap-2 rounded-full bg-tint/6 px-3.5 text-small font-medium text-fg shadow-line transition-[background-color,box-shadow,scale] duration-200 ease-(--ease-quart) hover:bg-tint/10 hover:shadow-line-hover active:scale-97"
          >
            Show all {count} posts
            <HugeiconsIcon
              icon={ArrowDown01Icon}
              size={14}
              aria-hidden="true"
            />
          </button>
        </div>
      )}
    </div>
  );
}
