import { ArrowUpRight01Icon, Download02Icon } from "@hugeicons/core-free-icons";
import { HugeiconsIcon } from "@hugeicons/react";
import { brewInstallCommand, hero, site } from "../data/site";
import { dmgUrl, latestVersion } from "../lib/version";
import { Badges } from "./badges";
import { Button } from "./ui/button";
import { CommandLine } from "./ui/command-line";
import { SupportIcon } from "./ui/icon";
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
          <Link
            href={site.changelog}
            title="View changelog"
            className="blur-in inline-flex items-center gap-2 rounded-full border border-border bg-surface px-3 py-1 font-mono text-micro uppercase text-fg-muted transition-colors hover:bg-tint/5 hover:text-fg"
          >
            <span
              aria-hidden="true"
              className="size-1.5 rounded-full bg-violet"
            />
            {version} · {site.platform} · Apple silicon
            <span className="sr-only">View changelog</span>
          </Link>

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
            <p className="pl-1 text-small text-fg-subtle">
              Intel Mac?{" "}
              <a
                href={site.intelRelease}
                target="_blank"
                rel="noreferrer"
                className="inline-flex items-center gap-1 text-fg-muted transition-colors hover:text-fg"
              >
                View release
                <HugeiconsIcon
                  icon={ArrowUpRight01Icon}
                  size={13}
                  aria-hidden="true"
                />
              </a>
            </p>
          </div>

          <div
            className="blur-in mt-6 flex flex-wrap items-center gap-3 max-[22rem]:gap-2 max-[22rem]:[&>a]:px-2.5"
            style={{ animationDelay: "240ms" }}
          >
            <Button
              href={dmgUrl(version)}
              target="_self"
              variant="action"
              size="md"
              className="rounded-xl"
            >
              <HugeiconsIcon
                icon={Download02Icon}
                size={15}
                strokeWidth={2}
                aria-hidden="true"
              />
              Download for Mac
            </Button>
            <Button
              href={site.support}
              variant="outline"
              size="md"
              className="rounded-xl"
            >
              <SupportIcon size={15} className="text-violet-bright" />
              Support
            </Button>
          </div>

          <ul
            className="blur-in mt-8 flex flex-wrap gap-x-5 gap-y-2 font-mono text-eyebrow uppercase text-fg-subtle"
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
