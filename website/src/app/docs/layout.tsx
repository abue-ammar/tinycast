import { DocsLayout } from "fumadocs-ui/layouts/docs";
import type { ReactNode } from "react";
import { DocsDrawerHeader } from "../../components/docs-sidebar";
import { Footer } from "../../components/footer";
import { NoSidebarTitle } from "../../components/docs-nav-buttons";
import { DocsNav, Nav } from "../../components/nav";
import { source } from "../../lib/source";

export default function Layout({ children }: { children: ReactNode }) {
  return (
    <>
      <Nav className="max-md:hidden" />
      <DocsLayout
        tree={source.pageTree}
        // Sidebar and TOC pad 16px inside; 24px gutters and 77rem put their content on the header's frame.
        containerProps={{
          className: "md:px-6",
          style: { "--fd-layout-width": "77rem" } as never,
        }}
        slots={{ navTitle: NoSidebarTitle }}
        sidebar={{
          collapsible: false,
          // No rules and no card: the sidebar sits on the page itself.
          className: "border-e-0 border-s-0 bg-fd-background",
          banner: <DocsDrawerHeader />,
        }}
        themeSwitch={{ enabled: false }}
        nav={{
          component: <DocsNav className="[grid-area:header] md:hidden" />,
        }}
      >
        {children}
      </DocsLayout>
      <Footer />
    </>
  );
}
