import { TreeContextProvider } from "fumadocs-ui/contexts/tree";
import type { ReactNode } from "react";
import { source } from "../../lib/source";

export default function DocsLayout({ children }: { children: ReactNode }) {
  return (
    <TreeContextProvider tree={source.pageTree}>{children}</TreeContextProvider>
  );
}
