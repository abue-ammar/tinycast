import { HugeiconsIcon } from "@hugeicons/react";
import {
  BookOpen01Icon,
  HistoryIcon,
  Route01Icon,
  StarIcon,
} from "@hugeicons/core-free-icons";
import { site } from "../data/site";
import { starCount } from "../lib/version";
import { DocsNavigation, DocsSearchButton } from "./docs-navigation";
import { ThemeToggle } from "./ui/theme-toggle";
import { SiteMenu } from "./site-menu";
import { DiscordLogo, GitHubLogo } from "./ui/icon";
import { iconButtonClass } from "./ui/icon-button";
import { Link } from "./ui/link";
import { SiteBrand } from "./ui/site-brand";
import { StarCount } from "./ui/star-count";

const navLinkClass =
  "hidden h-8 items-center gap-1.5 rounded-full px-2.5 text-small text-fg-muted transition-colors hover:bg-tint/5 hover:text-fg md:flex";

export function Nav({ docs = false }: { docs?: boolean }) {
  return (
    <header className="header-veil sticky top-0 z-30 border-b border-border">
      <div className="mx-auto flex h-12 max-w-7xl items-center px-4 sm:px-10">
        <SiteBrand />
        <nav
          aria-label="Main"
          className="ml-auto flex items-center max-md:[&>a]:h-11 md:-mr-2 md:gap-0.5"
        >
          <Link href={site.docs} className={navLinkClass}>
            <HugeiconsIcon icon={BookOpen01Icon} size={18} aria-hidden="true" />
            Docs
          </Link>
          <Link href={site.roadmap} className={navLinkClass}>
            <HugeiconsIcon icon={Route01Icon} size={18} aria-hidden="true" />
            Roadmap
          </Link>
          <Link href={site.changelog} className={navLinkClass}>
            <HugeiconsIcon icon={HistoryIcon} size={18} aria-hidden="true" />
            Changelog
          </Link>
          <GitHubLink />
          <DiscordLink className="max-md:hidden" />
        </nav>
        <SiteMenu docsMenu={docs && <MobileDocsMenu />} />
      </div>
    </header>
  );
}

const menuFooterLink = "transition-colors hover:text-fg";

function MobileDocsMenu() {
  return (
    <>
      <div className="px-6 sm:px-10">
        <DocsSearchButton />
      </div>
      <DocsNavigation />
      <div className="flex shrink-0 items-center gap-6 px-6 pt-2 pb-[max(0.75rem,env(safe-area-inset-bottom))] text-small text-fg-muted sm:px-10">
        <a
          href={site.repo}
          target="_blank"
          rel="noreferrer"
          className={menuFooterLink}
        >
          GitHub
        </a>
        <a
          href={site.community.discord}
          target="_blank"
          rel="noreferrer"
          className={menuFooterLink}
        >
          Discord
        </a>
        <ThemeToggle className="-mr-2 ml-auto [&>button]:size-10" />
      </div>
    </>
  );
}

async function GitHubLink() {
  const stars = await starCount();

  return (
    <a
      href={site.repo}
      target="_blank"
      rel="noreferrer"
      aria-label="View source on GitHub"
      title="View source on GitHub"
      className={
        stars
          ? "flex h-8 items-center justify-center gap-1 rounded-full px-2 text-fg-muted transition-colors hover:bg-tint/5 hover:text-fg max-[22rem]:px-1 sm:gap-1.5 sm:px-2.5"
          : iconButtonClass
      }
    >
      <GitHubLogo size={18} />
      {stars && (
        <span className="inline-flex items-center gap-1 font-mono text-caption">
          <HugeiconsIcon icon={StarIcon} size={12} aria-hidden="true" />
          <StarCount initial={stars} />
        </span>
      )}
    </a>
  );
}

function DiscordLink({ className = "" }: { className?: string }) {
  return (
    <a
      href={site.community.discord}
      target="_blank"
      rel="noreferrer"
      aria-label="Join the Discord"
      title="Join the Discord"
      className={`${iconButtonClass} ${className}`}
    >
      <DiscordLogo size={18} />
    </a>
  );
}
