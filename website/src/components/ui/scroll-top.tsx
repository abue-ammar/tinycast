"use client";

import { HugeiconsIcon } from "@hugeicons/react";
import { ArrowUp02Icon } from "@hugeicons/core-free-icons";
import { useEffect, useState } from "react";
import { cn } from "../../lib/cn";

// A floating "back to top" control that fades and rises into view once you've
// scrolled past the first screen. One flat ring and no keycap shadow, because a
// border plus the key's own ring drew two outlines. Motion respects reduced motion.
export function ScrollTop() {
  const [shown, setShown] = useState(false);
  const [footerOverlap, setFooterOverlap] = useState(0);

  useEffect(() => {
    const footer = document.querySelector("footer");
    const onScroll = () => {
      setShown(window.scrollY > 600);
      const footerTop = footer?.getBoundingClientRect().top ?? Infinity;
      setFooterOverlap(Math.max(0, window.innerHeight - footerTop));
    };
    onScroll();
    window.addEventListener("scroll", onScroll, { passive: true });
    window.addEventListener("resize", onScroll);
    return () => {
      window.removeEventListener("scroll", onScroll);
      window.removeEventListener("resize", onScroll);
    };
  }, []);

  function toTop() {
    const reduce = window.matchMedia(
      "(prefers-reduced-motion: reduce)",
    ).matches;
    window.scrollTo({ top: 0, behavior: reduce ? "auto" : "smooth" });
  }

  return (
    <button
      type="button"
      onClick={toTop}
      aria-label="Back to top"
      aria-hidden={!shown}
      tabIndex={shown ? 0 : -1}
      // Rides above the footer once it scrolls in, so it never covers a footer link.
      style={{ bottom: `calc(1.5rem + ${footerOverlap}px)` }}
      className={cn(
        "group fixed right-6 z-40 flex size-11 items-center justify-center rounded-full bg-surface text-fg-muted shadow-line transition-[opacity,scale,translate,background-color,color,box-shadow] duration-300 ease-out hover:bg-well hover:text-fg hover:shadow-line-hover",
        shown
          ? "translate-y-0 scale-100 opacity-100"
          : "pointer-events-none translate-y-4 scale-90 opacity-0",
      )}
    >
      <HugeiconsIcon
        icon={ArrowUp02Icon}
        size={19}
        strokeWidth={2}
        className="transition-transform duration-200 group-hover:-translate-y-0.5"
      />
    </button>
  );
}
