import { TOCProvider } from "fumadocs-ui/components/toc";
import {
  DocsBody,
  DocsDescription,
  DocsPage,
  DocsTitle,
  MarkdownCopyButton,
  ViewOptionsPopover,
} from "fumadocs-ui/layouts/docs/page";
import { notFound } from "next/navigation";
import {
  DocsNavigation,
  DocsSearchButton,
} from "../../../components/docs-navigation";
import {
  DocsPageOutline,
  DocsPageToc,
} from "../../../components/docs-page-outline";
import { Footer } from "../../../components/footer";
import { Nav } from "../../../components/nav";
import { ThemeToggle } from "../../../components/ui/theme-toggle";
import { ogImage, site } from "../../../data/site";
import { markdownUrl } from "../../../lib/markdown-url";
import { source } from "../../../lib/source";
import { getMDXComponents } from "../../../mdx-components";

export default async function Page(props: PageProps<"/docs/[[...slug]]">) {
  const params = await props.params;
  const page = source.getPage(params.slug);
  if (!page) notFound();

  const MDX = page.data.body;
  const markdown = markdownUrl(page.url);

  return (
    <TOCProvider toc={page.data.toc} single>
      <Nav docs />
      <DocsPageOutline title={page.data.title} />
      {/* The side columns share what's left, so the article sits centred once the sidebar fits. */}
      <div className="mx-auto max-w-7xl md:grid md:grid-cols-[minmax(14.5rem,1fr)_minmax(0,48rem)_minmax(0,1fr)] md:items-start md:px-10 md:[grid-template-areas:'sidebar_main_toc'] xl:grid-cols-[minmax(14.5rem,1fr)_minmax(0,48rem)_minmax(14.5rem,1fr)]">
        <aside className="sticky top-12 hidden h-[calc(100dvh-3rem)] w-50 flex-col pt-10 pb-4 md:flex">
          <DocsSearchButton />
          <DocsNavigation />
          <div className="flex items-center justify-between pt-3 text-small text-fg-muted">
            Appearance
            <ThemeToggle />
          </div>
        </aside>
        <DocsPage
          full={page.data.full}
          tableOfContent={{ enabled: false }}
          tableOfContentPopover={{ enabled: false }}
          className="min-w-0 text-fg md:mx-0 md:px-0 md:pt-10 xl:px-0 xl:pt-10"
        >
          <DocsTitle>{page.data.title}</DocsTitle>
          <DocsDescription className="mb-4">
            {page.data.description}
          </DocsDescription>
          <div className="flex flex-row items-center gap-2 border-b pb-4">
            <MarkdownCopyButton markdownUrl={markdown} />
            <ViewOptionsPopover
              markdownUrl={markdown}
              githubUrl={`${site.repo}/blob/main/website/content/docs/${page.path}`}
            />
          </div>
          <DocsBody className="[&_li>code]:wrap-anywhere [&_p>code]:wrap-anywhere">
            <MDX components={getMDXComponents()} />
          </DocsBody>
        </DocsPage>
        <DocsPageToc />
      </div>
      <Footer />
    </TOCProvider>
  );
}

export function generateStaticParams() {
  return source.generateParams();
}

export async function generateMetadata(props: PageProps<"/docs/[[...slug]]">) {
  const params = await props.params;
  const page = source.getPage(params.slug);
  if (!page) notFound();

  // `trailingSlash` is what the host actually serves, so the canonical has to carry it too.
  const canonical = `${page.url}/`;

  return {
    title: page.data.title,
    description: page.data.description,
    alternates: { canonical },
    openGraph: {
      url: canonical,
      title: page.data.title,
      description: page.data.description,
      images: [ogImage],
    },
  };
}
