"use client";

import { Search01Icon } from "@hugeicons/core-free-icons";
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
      className="-ml-3 flex h-11 w-[calc(100%+0.75rem)] shrink-0 items-center gap-2.5 rounded-full pr-4 pl-2.5 text-subheading text-fg-muted shadow-line transition-[color,box-shadow] hover:text-fg hover:shadow-line-hover md:h-8 md:gap-2 md:pr-3 md:text-small"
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

// The branch lines are sized in em so one set of rules fits the phone menu and the sidebar.
const branch =
  "relative block py-[0.3em] text-fg-muted transition-colors hover:text-fg aria-[current]:text-fg before:absolute before:inset-y-0 before:left-[0.3em] before:border-l before:border-tint/25 last:before:bottom-auto last:before:h-[calc(0.3em+0.5lh)] after:absolute after:top-[calc(0.3em+0.5lh)] after:left-[0.3em] after:w-[0.6em] after:border-t after:border-tint/25";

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
    <div
      ref={headings}
      className="pb-1 text-title md:text-label md:leading-tight"
    >
      {toc.map(({ url, title, depth }) => (
        <a
          key={url}
          href={url}
          aria-current={url === `#${active}` ? "location" : undefined}
          className={`${branch} ${depth > 2 ? "pl-[2.5em]" : "pl-[1.5em]"}`}
        >
          {title}
        </a>
      ))}
    </div>
  );
}

function NavigationItem({ node }: { node: Node }) {
  const path = useTreePath();

  if (node.type === "folder") {
    return (
      <div className="mt-9 md:mt-7">
        <h2 className="pb-3 font-sans text-fg-subtle">{node.name}</h2>
        {node.index && <NavigationItem node={node.index} />}
        {node.children.map((child) => (
          <NavigationItem key={child.$id} node={child} />
        ))}
      </div>
    );
  }
  if (node.type === "separator") return <p>{node.name}</p>;

  const active = path.includes(node);

  return (
    <>
      <Link
        href={node.url}
        prefetch={false}
        aria-current={active ? "page" : undefined}
        className="block py-1 text-fg-muted transition-colors hover:text-fg aria-[current]:text-fg"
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
      const section =
        active.parentElement?.querySelector<HTMLElement>(":scope > h2");
      const start =
        section &&
        active.offsetTop - section.offsetTop > container.clientHeight / 3
          ? active.previousElementSibling
          : section;
      const inset = parseFloat(getComputedStyle(container).paddingTop);
      container.scrollTop =
        start instanceof HTMLElement ? start.offsetTop - inset : 0;
      revealHeading(container);
    });
    observer.observe(container);
    return () => observer.disconnect();
  }, [path]);

  return (
    <nav
      ref={nav}
      aria-label="Documentation"
      className="relative min-h-0 flex-1 overflow-y-auto overscroll-contain px-6 pt-8 pb-10 text-menu [scrollbar-width:none] mask-y-from-[calc(100%-1rem)] sm:px-10 md:-mx-1 md:px-1 md:pt-7 md:pb-8 md:text-small md:leading-tight"
    >
      {root.children.map((node) => (
        <NavigationItem key={node.$id} node={node} />
      ))}
    </nav>
  );
}
