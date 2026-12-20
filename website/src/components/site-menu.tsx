"use client";

import {
  Cancel01Icon,
  Menu09Icon,
  Search01Icon,
} from "@hugeicons/core-free-icons";
import { HugeiconsIcon } from "@hugeicons/react";
import { useSearchContext } from "fumadocs-ui/contexts/search";
import { usePathname } from "next/navigation";
import { useEffect, useRef, useState } from "react";
import { sidebarNav, site } from "../data/site";
import { barMenuButtonClass, barSearchButtonClass } from "./ui/icon-button";
import { Link } from "./ui/link";
import { SiteBrand } from "./ui/site-brand";

const menuLinks = [
  ...sidebarNav,
  { label: "Support", href: site.support },
] as const;

export function SiteMenu() {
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
        className={barSearchButtonClass}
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
        className={barMenuButtonClass}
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
            className={barMenuButtonClass}
            onClick={close}
          >
            <HugeiconsIcon icon={Cancel01Icon} size={21} />
          </button>
        </div>
        {open && (
          <div className="relative flex min-h-0 flex-1 flex-col overflow-y-auto overscroll-contain [scrollbar-width:none]">
            <nav
              aria-label="Sections"
              className="flex flex-col px-5 py-5 text-menu leading-8 tracking-tight text-fg-muted sm:px-10"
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
                  className="py-4 transition-colors hover:text-fg aria-[current]:text-fg"
                >
                  {label}
                </Link>
              ))}
            </nav>
          </div>
        )}
      </dialog>
    </div>
  );
}
