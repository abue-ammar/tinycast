import type { Metadata } from "next";
import { Changelog } from "../../components/changelog";
import { Footer } from "../../components/footer";
import { Nav } from "../../components/nav";
import { ScrollTop } from "../../components/ui/scroll-top";
import { changelogCopy } from "../../data/changelog";
import { site } from "../../data/site";
import { stableReleases } from "../../lib/changelog";
import { pageMetadata } from "../../lib/metadata";

export const metadata: Metadata = pageMetadata(
  site.changelog,
  "Changelog",
  changelogCopy.description,
  "Tinycast Changelog",
);

export default async function ChangelogPage() {
  const releases = await stableReleases();

  return (
    <>
      <Nav />
      <main className="relative">
        <div
          aria-hidden="true"
          className="bg-grid pointer-events-none absolute inset-x-0 top-0 h-96"
        />
        <div className="relative mx-auto max-w-7xl px-4 pb-24 pt-12 sm:px-10 sm:pt-20">
          <Changelog releases={releases} />
        </div>
      </main>
      <Footer />
      <ScrollTop />
    </>
  );
}
