"use client";

import { RootProvider } from "fumadocs-ui/provider/next";
import dynamic from "next/dynamic";
import { ThemeProvider } from "next-themes";
import type { ReactNode } from "react";

const SearchDialog = dynamic(() => import("./search-dialog"));

export function Providers({ children }: { children: ReactNode }) {
  return (
    <ThemeProvider
      attribute="class"
      defaultTheme="system"
      enableSystem
      disableTransitionOnChange
    >
      <RootProvider
        search={{ SearchDialog, preload: false }}
        theme={{ enabled: false }}
      >
        {children}
      </RootProvider>
    </ThemeProvider>
  );
}
