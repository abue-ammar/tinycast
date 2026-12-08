import { SidebarTrigger } from "fumadocs-ui/components/sidebar/base";
import { HugeiconsIcon } from "@hugeicons/react";
import { SidebarRight01Icon, StarIcon } from "@hugeicons/core-free-icons";
import { site } from "../data/site";
import { cn } from "../lib/cn";
import { starCount } from "../lib/version";
import { DiscordLogo, GitHubLogo, SupportIcon } from "./ui/icon";
import { iconButtonClass } from "./ui/icon-button";
import { Link } from "./ui/link";
import { StarCount } from "./ui/star-count";
import { SiteBrand } from "./ui/site-brand";
import { ThemeToggle } from "./ui/theme-toggle";

const tileClass =
  "flex h-8 items-center justify-center gap-1.5 rounded-lg text-small text-fg-muted shadow-line transition-[color,background-color,box-shadow] hover:bg-tint/5 hover:text-fg hover:shadow-line-hover";

export async function DocsSidebarLinks() {
  const stars = await starCount();

  return (
    <div className="-mb-2 flex flex-col gap-4">
      <DrawerHeader />
      <div className="grid grid-cols-[1fr_1fr_auto] gap-2">
        <Link href={site.support} className={tileClass}>
          <SupportIcon size={15} className="text-violet-bright" />
          Support
        </Link>
        <a
          href={site.repo}
          target="_blank"
          rel="noreferrer"
          aria-label={stars ? undefined : "View source on GitHub"}
          className={tileClass}
        >
          <GitHubLogo size={15} />
          {stars ? (
            <span className="inline-flex items-center gap-1 font-mono text-caption">
              <HugeiconsIcon icon={StarIcon} size={12} aria-hidden="true" />
              <StarCount initial={stars} />
            </span>
          ) : (
            "GitHub"
          )}
        </a>
        <a
          href={site.community.discord}
          target="_blank"
          rel="noreferrer"
          aria-label="Join the Discord"
          className={cn(tileClass, "w-8")}
        >
          <DiscordLogo size={16} />
        </a>
      </div>
    </div>
  );
}

// Fumadocs renders the sidebar footer at the foot of both the desktop sidebar and the phone drawer.
export function DocsSidebarFooter() {
  return (
    <div className="flex items-center justify-between">
      <span className="text-small text-fg-muted">Appearance</span>
      <ThemeToggle className="-mr-1.5" />
    </div>
  );
}

// The phone drawer's header restates the nav bar, so the logo and toggle hold still on open.
// It cancels the drawer's 16px padding to sit flush; the desktop sidebar has its own title.
function DrawerHeader() {
  return (
    <div className="-mx-4 -mt-4 flex h-12 items-center justify-between border-b border-border px-4 md:hidden">
      <SiteBrand />
      <SidebarTrigger
        aria-label="Close the menu"
        className={cn(iconButtonClass, "-mr-2")}
      >
        <HugeiconsIcon icon={SidebarRight01Icon} size={18} />
      </SidebarTrigger>
    </div>
  );
}
