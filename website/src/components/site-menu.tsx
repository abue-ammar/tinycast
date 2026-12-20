"use client";

import {
  BookOpen01Icon,
  Cancel01Icon,
  HistoryIcon,
  Menu09Icon,
  Route01Icon,
  Search01Icon,
} from "@hugeicons/core-free-icons";
import { HugeiconsIcon } from "@hugeicons/react";
import { useSearchContext } from "fumadocs-ui/contexts/search";
import { usePathname } from "next/navigation";
import { type ReactNode, useEffect, useRef, useState } from "react";
import { sidebarNav, site } from "../data/site";
import { SupportIcon } from "./ui/icon";
import { Link } from "./ui/link";
import { SiteBrand } from "./ui/site-brand";

const menuLinks = [
  ...sidebarNav,
  { label: "Support", href: site.support },
] as const;
const sectionIcons = {
  Docs: BookOpen01Icon,
  Roadmap: Route01Icon,
  Changelog: HistoryIcon,
};

const menuButton =
  "-mr-2.5 flex size-11 items-center justify-center text-fg-muted transition-colors hover:text-fg";

export function SiteMenu({ docsMenu }: { docsMenu?: ReactNode }) {
  const linkClass = docsMenu
    ? "relative flex flex-col items-center gap-1 py-2 text-fg-muted transition-colors hover:text-fg aria-[current]:text-violet-bright aria-[current]:after:absolute aria-[current]:after:bottom-0 aria-[current]:after:h-0.5 aria-[current]:after:w-6 aria-[current]:after:rounded-full aria-[current]:after:bg-current"
    : "py-4 transition-colors hover:text-fg aria-[current]:text-fg";
  const dialog = useRef<HTMLDialogElement>(null);
  const [open, setOpen] = useState(false);
  const { open: searching, setOpenSearch } = useSearchContext();
  const pathname = usePathname().replace(/\/$/, "");

  function close() {
    dialog.current?.close();
  }

  useEffect(() => {
    if (!open) return;
    const desktop = window.matchMedia("(min-width: 48rem)");
    desktop.addEventListener("change", close);
    return () => desktop.removeEventListener("change", close);
  }, [open]);

  useEffect(() => {
    if (searching) close();
  }, [searching]);

  return (
    <div className="flex items-center md:hidden">
      <button
        type="button"
        aria-label="Search docs"
        aria-haspopup="dialog"
        className="flex h-11 w-9 items-center justify-center text-fg-muted transition-colors hover:text-fg max-[22rem]:w-8"
        onClick={() => setOpenSearch(true)}
      >
        <HugeiconsIcon icon={Search01Icon} size={18} aria-hidden="true" />
      </button>
      <button
        type="button"
        aria-label="Open the menu"
        aria-controls="site-menu"
        aria-haspopup="dialog"
        aria-expanded={open}
        className={menuButton}
        onClick={() => {
          dialog.current?.showModal();
          setOpen(true);
        }}
      >
        <HugeiconsIcon
          icon={Menu09Icon}
          size={24}
          strokeWidth={1.8}
          aria-hidden="true"
        />
      </button>
      <dialog
        ref={dialog}
        id="site-menu"
        aria-label="Menu"
        onClose={() => setOpen(false)}
        onClick={(event) => {
          if (event.target instanceof Element && event.target.closest("a"))
            close();
        }}
        className="fixed inset-0 m-0 h-dvh max-h-none w-full max-w-none flex-col overflow-hidden bg-canvas text-fg open:flex backdrop:bg-canvas"
      >
        <div className="flex h-12 shrink-0 items-center justify-between border-b border-border px-4 sm:px-10">
          <SiteBrand />
          <button
            type="button"
            aria-label="Close the menu"
            className={menuButton}
            onClick={close}
          >
            <HugeiconsIcon icon={Cancel01Icon} size={21} />
          </button>
        </div>
        {open && (
          <>
            <nav
              aria-label="Sections"
              className={
                docsMenu
                  ? "grid grid-cols-4 px-4 pt-2 pb-4 text-label max-[23rem]:px-2 max-[23rem]:text-caption sm:px-10"
                  : "flex flex-col overflow-y-auto px-5 py-5 text-[1.375rem] leading-8 tracking-tight text-fg-muted sm:px-10"
              }
            >
              {menuLinks.map(({ label, href }) => (
                <Link
                  key={href}
                  href={href}
                  aria-current={
                    pathname === href
                      ? "page"
                      : pathname.startsWith(href + "/")
                        ? "location"
                        : undefined
                  }
                  className={linkClass}
                >
                  {docsMenu &&
                    (label === "Support" ? (
                      <SupportIcon size={20} />
                    ) : (
                      <HugeiconsIcon
                        icon={sectionIcons[label]}
                        size={20}
                        strokeWidth={1.8}
                        aria-hidden="true"
                      />
                    ))}
                  {label}
                </Link>
              ))}
            </nav>
            {docsMenu}
          </>
        )}
      </dialog>
    </div>
  );
}
