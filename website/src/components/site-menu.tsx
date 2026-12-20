"use client";

import {
  Cancel01Icon,
  Menu09Icon,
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

const menuButton =
  "-mr-2.5 flex size-11 items-center justify-center text-fg-muted transition-colors hover:text-fg";

export function SiteMenu({ docsMenu }: { docsMenu?: ReactNode }) {
  const linkClass = docsMenu
    ? "-my-2 flex items-center gap-1.5 py-2 transition-colors hover:text-fg-muted"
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
          <div className="relative flex min-h-0 flex-1 flex-col overflow-y-auto overscroll-contain [scrollbar-width:none]">
            <nav
              aria-label="Sections"
              className={
                docsMenu
                  ? "flex shrink-0 justify-between px-6 py-4 text-small sm:px-10"
                  : "flex flex-col px-5 py-5 text-menu leading-8 tracking-tight text-fg-muted sm:px-10"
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
                  {docsMenu && href === site.support && (
                    <SupportIcon size={14} className="text-violet-bright" />
                  )}
                  {label}
                </Link>
              ))}
            </nav>
            {docsMenu}
          </div>
        )}
      </dialog>
    </div>
  );
}
