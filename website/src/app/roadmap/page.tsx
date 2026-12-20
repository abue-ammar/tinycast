import type { Metadata } from "next";
import {
  ArrowRight01Icon,
  ArrowUpRight01Icon,
} from "@hugeicons/core-free-icons";
import { HugeiconsIcon } from "@hugeicons/react";
import { Footer } from "../../components/footer";
import { Nav } from "../../components/nav";
import { RoadmapList } from "../../components/roadmap-list";
import { Link } from "../../components/ui/link";
import { ScrollTop } from "../../components/ui/scroll-top";
import { roadmap } from "../../data/roadmap";
import { ogImage, site } from "../../data/site";
import { source } from "../../lib/source";
import { latestVersion } from "../../lib/version";

const url = `${site.roadmap}/`;

export const metadata: Metadata = {
  title: roadmap.title,
  description: roadmap.description,
  alternates: { canonical: url },
  openGraph: {
    title: "Tinycast Roadmap",
    description: roadmap.description,
    url,
    images: [ogImage],
  },
};

export default async function RoadmapPage() {
  const version = await latestVersion();

  return (
    <>
      <Nav />
      <main className="relative">
        <div
          aria-hidden="true"
          className="bg-grid pointer-events-none absolute inset-x-0 top-0 h-96"
        />
        <div className="relative mx-auto max-w-3xl px-5 pb-20 pt-12 sm:px-8 sm:pt-20">
          <header>
            <h1 className="blur-in text-display">{roadmap.title}</h1>
            <p
              className="blur-in mt-3 text-pretty text-body-lg"
              style={{ animationDelay: "60ms" }}
            >
              {roadmap.description}
            </p>
          </header>
          {roadmap.upcoming.map((section) => (
            <section key={section.title} className="mt-10 sm:mt-12">
              <h2 className="border-b border-border pb-2 font-sans text-small font-medium text-fg-muted">
                {section.title}
              </h2>
              <RoadmapList items={section.items} />
              {"note" in section && (
                <p className="mt-3 text-pretty text-small">
                  {section.note.text}{" "}
                  <Link
                    href={`${site.repo}/releases/tag/v${section.note.version}`}
                    className="whitespace-nowrap text-fg underline decoration-border-strong underline-offset-4 transition-colors hover:decoration-fg"
                  >
                    Tinycast {section.note.version}
                  </Link>
                  .
                </p>
              )}
            </section>
          ))}
          <section className="mt-10 sm:mt-12">
            <div className="flex items-baseline justify-between gap-3 border-b border-border pb-2">
              <h2 className="font-sans text-small font-medium text-fg-muted">
                {roadmap.shipped.title}
              </h2>
              <Link
                href={site.changelog}
                title="View changelog"
                className="font-mono text-caption text-fg-muted transition-colors hover:text-fg"
              >
                {version.replace(/^v/, "")}
              </Link>
            </div>
            {roadmap.shipped.categories.map(({ doc, items }) => {
              const page = source.getPage(doc.split("/"));
              if (!page)
                throw new Error(`Missing roadmap documentation: ${doc}`);

              return (
                <div key={doc} className="mt-8">
                  <h3 className="mb-1 font-sans text-body font-medium">
                    <Link
                      href={page.url}
                      prefetch={false}
                      className="inline-flex items-center gap-1 transition-colors hover:text-violet-bright"
                    >
                      {page.data.title}
                      <HugeiconsIcon
                        icon={ArrowRight01Icon}
                        size={14}
                        aria-hidden="true"
                        className="text-fg-muted"
                      />
                    </Link>
                  </h3>
                  <RoadmapList items={items} done />
                </div>
              );
            })}
          </section>
          <Link
            href={`${site.repo}/discussions/new?category=feature-requests-ideas`}
            className="mt-10 inline-flex items-center gap-1 text-small font-medium text-fg transition-colors hover:text-violet-bright"
          >
            {roadmap.suggest}
            <HugeiconsIcon
              icon={ArrowUpRight01Icon}
              size={16}
              aria-hidden="true"
            />
          </Link>
        </div>
      </main>
      <Footer />
      <ScrollTop />
    </>
  );
}
