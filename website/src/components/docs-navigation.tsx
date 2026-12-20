"use client";

import { ArrowDown01Icon, Search01Icon } from "@hugeicons/core-free-icons";
import { HugeiconsIcon } from "@hugeicons/react";
import type { Node } from "fumadocs-core/page-tree";
import { useActiveAnchor, useTOCItems } from "fumadocs-ui/components/toc";
import { useSearchContext } from "fumadocs-ui/contexts/search";
import { useTreeContext, useTreePath } from "fumadocs-ui/contexts/tree";
import { useLayoutEffect, useRef } from "react";
import { Link } from "./ui/link";

export function DocsSearchButton() {
  const { hotKey, setOpenSearch } = useSearchContext();

  return (
    <button
      type="button"
      onClick={() => setOpenSearch(true)}
      className="flex h-11 w-full items-center gap-2 rounded-full px-4 text-body text-fg-muted shadow-line transition-[color,box-shadow] hover:text-fg hover:shadow-line-hover md:h-9 md:px-3 md:text-small"
    >
      <HugeiconsIcon icon={Search01Icon} size={16} aria-hidden="true" />
      Search docs
      <span
        aria-hidden="true"
        className="ml-auto hidden gap-1 text-caption md:flex"
      >
        {hotKey.map(({ display }, index) => (
          <kbd key={index} className="font-sans">
            {display}
          </kbd>
        ))}
      </span>
    </button>
  );
}

function revealHeading(nav: HTMLElement) {
  const heading = nav.querySelector<HTMLElement>('[aria-current="location"]');
  if (!heading || !heading.offsetHeight) return;
  const top = heading.offsetTop - nav.scrollTop;
  if (top < 0 || top + heading.offsetHeight > nav.clientHeight - 16) {
    nav.scrollTop = heading.offsetTop - nav.clientHeight / 2;
  }
}

function ArticleHeadings() {
  const toc = useTOCItems();
  const active = useActiveAnchor();
  const headings = useRef<HTMLDivElement>(null);

  useLayoutEffect(() => {
    const nav = headings.current?.closest("nav");
    if (nav) revealHeading(nav);
  }, [active]);

  if (!toc.length) return null;

  return (
    <div ref={headings} className="mb-2 ml-1.5">
      {toc.map(({ url, title, depth }) => (
        <a
          key={url}
          href={url}
          aria-current={url === `#${active}` ? "location" : undefined}
          className="relative block py-1.5 pl-5 text-body text-fg-muted transition-colors before:absolute before:top-1/2 before:left-0 before:w-3 before:border-t before:border-tint/25 after:absolute after:inset-y-0 after:left-0 after:border-l after:border-tint/25 last:after:bottom-1/2 hover:text-fg aria-[current]:text-violet-bright md:py-1 md:pl-4 md:text-label md:before:w-2"
          style={depth > 2 ? { paddingLeft: "2rem" } : undefined}
        >
          {title}
        </a>
      ))}
    </div>
  );
}

function NavigationItem({ node }: { node: Node }) {
  const path = useTreePath();
  const active = path.includes(node);

  if (node.type === "folder") {
    return (
      <details className="group mt-6 md:mt-5" open={active || node.defaultOpen}>
        <summary className="flex cursor-pointer list-none items-center gap-2 py-2 text-body font-semibold text-fg md:gap-1.5 md:py-1.5 md:text-small [&::-webkit-details-marker]:hidden">
          <HugeiconsIcon
            icon={ArrowDown01Icon}
            aria-hidden="true"
            size={16}
            strokeWidth={2}
            className="-rotate-90 text-fg-muted transition-transform group-open:rotate-0"
          />
          {node.name}
        </summary>
        <div className="pl-6 md:pl-5.5">
          {node.index && <NavigationItem node={node.index} />}
          {node.children.map((child) => (
            <NavigationItem key={child.$id} node={child} />
          ))}
        </div>
      </details>
    );
  }
  if (node.type === "separator") return <p>{node.name}</p>;

  return (
    <>
      <Link
        href={node.url}
        prefetch={false}
        aria-current={active ? "page" : undefined}
        className="block py-2 text-subheading text-fg-muted transition-colors hover:text-fg aria-[current]:font-medium aria-[current]:text-fg md:py-1 md:text-small"
      >
        {node.name}
      </Link>
      {active && <ArticleHeadings />}
    </>
  );
}

export function DocsNavigation() {
  const { root } = useTreeContext();
  const nav = useRef<HTMLElement>(null);
  const path = useTreePath();

  useLayoutEffect(() => {
    const container = nav.current;
    const active = container?.querySelector<HTMLElement>(
      '[aria-current="page"]',
    );
    if (!container || !active) return;
    const observer = new ResizeObserver(() => {
      if (!container.clientHeight) return;
      const section = active.closest("details")?.querySelector("summary");
      const start =
        section &&
        active.offsetTop - section.offsetTop > container.clientHeight / 3
          ? active.previousElementSibling
          : section;
      container.scrollTop = start instanceof HTMLElement ? start.offsetTop : 0;
      revealHeading(container);
    });
    observer.observe(container);
    return () => observer.disconnect();
  }, [path]);

  return (
    <nav
      ref={nav}
      aria-label="Documentation"
      className="relative min-h-0 flex-1 overflow-y-auto overscroll-contain px-5 pt-1 pb-8 [scrollbar-width:none] mask-b-from-[calc(100%-1rem)] sm:px-10 md:-mx-1 md:px-1 md:pt-0"
    >
      {root.children.map((node) => (
        <NavigationItem key={node.$id} node={node} />
      ))}
    </nav>
  );
}
