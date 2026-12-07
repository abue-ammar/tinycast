import { site } from "../data/site";
import { latestVersion } from "../lib/version";
import { Logo } from "./ui/icon";
import { Link } from "./ui/link";
import { ThemeToggle } from "./ui/theme-toggle";

const links = [
  { label: "Docs", href: "/docs" },
  { label: "Changelog", href: "/changelog" },
  { label: "GitHub", href: site.repo },
  { label: "Discord", href: site.community.discord },
  { label: "Support", href: site.support },
];

// One rule and one row. Everything a three-column sitemap held is a scroll or a
// nav click away on a page this short, and the height it cost was the price.
export async function Footer() {
  const version = await latestVersion();

  return (
    <footer className="border-t border-border">
      <div className="mx-auto flex max-w-7xl flex-wrap items-center gap-x-5 gap-y-4 px-4 py-8 sm:px-10">
        <div className="order-2 flex w-full items-center gap-2.5 md:order-1 md:w-auto">
          <Logo size={20} />
          <p className="text-caption text-fg-subtle">
            © {new Date().getFullYear()} {site.name} · {version} ·{" "}
            <a
              href={site.licenseUrl}
              target="_blank"
              rel="noreferrer"
              className="transition-colors hover:text-fg"
            >
              {site.license}
            </a>
          </p>
        </div>

        <nav
          aria-label="Footer"
          className="order-1 flex w-full flex-wrap items-center justify-between gap-x-1.5 gap-y-2 md:order-3 md:w-auto md:justify-start md:gap-x-5"
        >
          {links.map((link) => (
            <Link
              key={link.label}
              href={link.href}
              className="text-small text-fg-muted transition-colors hover:text-fg"
            >
              {link.label}
            </Link>
          ))}
        </nav>

        <ThemeToggle className="order-3 md:order-2 md:mr-auto" />
      </div>
    </footer>
  );
}
