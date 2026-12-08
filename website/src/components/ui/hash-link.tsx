"use client";

import NextLink from "next/link";
import type { ComponentProps, MouseEvent } from "react";

type Props = Omit<ComponentProps<typeof NextLink>, "href"> & { href: string };

// Next drops a click whose URL already matches the page, so a repeat "/#features" did nothing.
export function HashLink({ href, onClick, ...props }: Props) {
  function scrollWhenAlreadyThere(event: MouseEvent<HTMLAnchorElement>) {
    onClick?.(event);
    const target = new URL(href, window.location.href);
    const isPlainClick =
      event.button === 0 &&
      !event.metaKey &&
      !event.ctrlKey &&
      !event.shiftKey &&
      !event.altKey;
    if (event.defaultPrevented || !isPlainClick) return;
    if (target.href !== window.location.href) return;
    const section = document.getElementById(
      decodeURIComponent(target.hash.slice(1)),
    );
    if (!section) return;
    event.preventDefault();
    // No options, so the page's CSS decides smooth or instant and the scroll margin.
    section.scrollIntoView();
  }

  return <NextLink href={href} onClick={scrollWhenAlreadyThere} {...props} />;
}
