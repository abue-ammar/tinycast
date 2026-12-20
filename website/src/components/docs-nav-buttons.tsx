"use client";

import { useSidebar } from "fumadocs-ui/components/sidebar/base";
import { useSearchContext } from "fumadocs-ui/contexts/search";
import { HugeiconsIcon, type HugeiconsIconProps } from "@hugeicons/react";
import {
  Menu09Icon,
  Search01Icon,
  SidebarLeft01Icon,
  SidebarRight01Icon,
} from "@hugeicons/core-free-icons";
import { barMenuButtonClass, barSearchButtonClass } from "./ui/icon-button";

export function DocsSearchButton() {
  const { enabled, setOpenSearch } = useSearchContext();
  if (!enabled) return null;

  return (
    <button
      type="button"
      onClick={() => setOpenSearch(true)}
      aria-label="Search docs"
      aria-haspopup="dialog"
      className={barSearchButtonClass}
    >
      <HugeiconsIcon icon={Search01Icon} size={18} aria-hidden="true" />
    </button>
  );
}

// The desktop sidebar's collapse toggle: the chevron points where the sidebar will move.
export function DocsSidebarCollapseIcon(
  props: Omit<HugeiconsIconProps, "icon">,
) {
  const { collapsed } = useSidebar();

  return (
    <HugeiconsIcon
      icon={collapsed ? SidebarRight01Icon : SidebarLeft01Icon}
      aria-hidden="true"
      {...props}
    />
  );
}

// The site header carries the logo above the docs, so the sidebar shows none.
export function NoSidebarTitle() {
  return null;
}

export function DocsSidebarButton() {
  const { open, setOpen } = useSidebar();

  return (
    <button
      type="button"
      onClick={() => setOpen((isOpen) => !isOpen)}
      aria-label={open ? "Close the menu" : "Open the menu"}
      aria-expanded={open}
      aria-controls="nd-sidebar-mobile"
      className={barMenuButtonClass}
    >
      <HugeiconsIcon
        icon={Menu09Icon}
        size={24}
        strokeWidth={1.8}
        aria-hidden="true"
      />
    </button>
  );
}
