import { site } from "../data/site";
import { latestVersion } from "../lib/version";
import { Logo } from "./ui/icon";
import { Link } from "./ui/link";
import { ThemeToggle } from "./ui/theme-toggle";

const links = [
  { label: "Docs", href: site.docs },
  { label: "Changelog", href: site.changelog },
  { label: "GitHub", href: site.repo },
  { label: "Discord", href: site.community.discord },
  { label: "Support", href: site.support },
];

// One row on a wide screen; a phone puts the links on their own line above it.
export async function Footer() {
  const version = await latestVersion();

  return (
    <footer className="border-t border-border">
      <div className="mx-auto flex max-w-7xl flex-wrap items-center gap-x-6 gap-y-3 px-4 py-5 sm:px-10">
        <nav
          aria-label="Footer"
          className="flex w-full items-center justify-between sm:order-2 sm:ml-auto sm:w-auto sm:gap-x-5"
        >
          {links.map((link) => (
            <Link
              key={link.label}
              href={link.href}
              className="text-label text-fg-muted transition-colors hover:text-fg"
            >
              {link.label}
            </Link>
          ))}
        </nav>
        <p className="flex items-center gap-2 text-caption text-fg-subtle sm:order-1">
          <Logo size={14} aria-hidden="true" />
          <span>
            © {new Date().getFullYear()} {site.name} · {version} ·{" "}
            <a
              href={site.licenseUrl}
              target="_blank"
              rel="noreferrer"
              className="transition-colors hover:text-fg"
            >
              {site.license}
            </a>
          </span>
        </p>
        <ThemeToggle className="-mr-1.5 ml-auto sm:order-3 sm:ml-0" />
      </div>
    </footer>
  );
}
