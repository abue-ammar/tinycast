import { SidebarTrigger } from "fumadocs-ui/components/sidebar/base";
import { HugeiconsIcon } from "@hugeicons/react";
import { Cancel01Icon } from "@hugeicons/core-free-icons";
import { barMenuButtonClass } from "./ui/icon-button";
import { SiteBrand } from "./ui/site-brand";

// Restates the phone bar so the logo and button hold still on open; -m cancels the drawer padding.
export function DocsDrawerHeader() {
  return (
    <div className="-mx-4 -mt-4 -mb-2 flex h-12 items-center justify-between border-b border-border px-4 md:hidden">
      <SiteBrand />
      <SidebarTrigger
        aria-label="Close the menu"
        className={barMenuButtonClass}
      >
        <HugeiconsIcon icon={Cancel01Icon} size={21} aria-hidden="true" />
      </SidebarTrigger>
    </div>
  );
}
