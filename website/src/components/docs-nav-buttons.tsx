"use client";

import { useSidebar } from "fumadocs-ui/components/sidebar/base";
import { useSearchContext } from "fumadocs-ui/contexts/search";
import { HugeiconsIcon } from "@hugeicons/react";
import {
  Search01Icon,
  SidebarLeft01Icon,
  SidebarRight01Icon,
} from "@hugeicons/core-free-icons";
import { iconButtonClass } from "./ui/icon-button";

export function DocsSearchButton() {
  const { enabled, setOpenSearch } = useSearchContext();
  if (!enabled) return null;

  return (
    <button
      type="button"
      onClick={() => setOpenSearch(true)}
      aria-label="Search the docs"
      title="Search the docs"
      className={iconButtonClass}
    >
      <HugeiconsIcon icon={Search01Icon} size={18} />
    </button>
  );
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
      className={iconButtonClass}
    >
      <HugeiconsIcon
        icon={open ? SidebarRight01Icon : SidebarLeft01Icon}
        size={18}
      />
    </button>
  );
}
