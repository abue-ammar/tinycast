import { HugeiconsIcon } from "@hugeicons/react";
import {
  ArrowDown02Icon,
  ArrowUpRight01Icon,
  Download02Icon,
} from "@hugeicons/core-free-icons";
import { brewInstallCommand, hero, site } from "../data/site";
import { latestVersion } from "../lib/version";
import { Badges } from "./badges";
import { Button } from "./ui/button";
import { CommandLine } from "./ui/command-line";
import { Link } from "./ui/link";

export async function Hero() {
  const version = await latestVersion();

  return (
    <section id="top" className="relative overflow-hidden">
      <div
        aria-hidden="true"
        className="bg-grid pointer-events-none absolute inset-0"
      />

      <div className="relative mx-auto max-w-7xl px-4 pb-12 pt-14 sm:px-10 sm:pb-16 lg:pt-20">
        <div className="min-w-0">
          <p className="blur-in inline-flex items-center gap-2 rounded-full border border-border bg-surface px-3 py-1 font-mono text-micro uppercase text-fg-muted">
            <span
              aria-hidden="true"
              className="size-1.5 rounded-full bg-violet"
            />
            {version} · {site.platform} · Apple silicon
          </p>

          <h1
            className="blur-in mt-6 text-hero"
            style={{ animationDelay: "60ms" }}
          >
            <span className="block">{hero.headline.first}</span>
            <span className="block">
              {hero.headline.second}
              <span aria-hidden="true" className="text-violet">
                _
              </span>
            </span>
          </h1>

          <p
            className="blur-in mt-6 max-w-2xl text-pretty text-body-lg text-fg-muted sm:text-subheading"
            style={{ animationDelay: "120ms" }}
          >
            {hero.sub}
          </p>

          <div
            className="blur-in mt-8 max-w-2xl space-y-2"
            style={{ animationDelay: "180ms" }}
          >
            <CommandLine command={brewInstallCommand} />
            <a
              href={site.intelTap}
              target="_blank"
              rel="noreferrer"
              className="flex w-fit items-center gap-1 pl-1 text-small text-fg-subtle transition-colors hover:text-fg"
            >
              Intel Mac? Install from our Homebrew tap
              <HugeiconsIcon
                icon={ArrowUpRight01Icon}
                size={13}
                aria-hidden="true"
              />
            </a>
          </div>

          <div
            className="blur-in mt-6 flex flex-wrap items-center gap-3"
            style={{ animationDelay: "240ms" }}
          >
            <Button
              href={`${site.repo}/releases/latest`}
              variant="action"
              size="md"
              className="rounded-xl"
            >
              <HugeiconsIcon icon={Download02Icon} size={15} />
              Download for Mac
            </Button>
            <Link
              href="/#gallery"
              className="inline-flex items-center gap-1.5 text-small text-fg-muted transition-colors hover:text-fg"
            >
              See it in action
              <HugeiconsIcon icon={ArrowDown02Icon} size={14} />
            </Link>
          </div>

          <ul
            className="blur-in mt-8 flex flex-wrap gap-x-5 gap-y-2 font-mono text-micro uppercase text-fg-subtle"
            style={{ animationDelay: "300ms" }}
          >
            {hero.facts.map((fact) => (
              <li key={fact}>{fact}</li>
            ))}
          </ul>

          {/* Kept in the markup but hidden so the hero stays uncluttered. */}
          <div
            className="blur-in mt-8 hidden"
            style={{ animationDelay: "360ms" }}
          >
            <Badges />
          </div>
        </div>
      </div>
    </section>
  );
}
