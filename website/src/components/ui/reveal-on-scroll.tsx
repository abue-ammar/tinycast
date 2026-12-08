"use client";

import { useEffect } from "react";

function revealTargets(node: Node): Element[] {
  if (!(node instanceof Element)) return [];
  const nested = [...node.querySelectorAll("[data-reveal]")];
  return node.matches("[data-reveal]") ? [node, ...nested] : nested;
}

/**
 * Plays each `[data-reveal]` element once, as it scrolls into view. Nothing is
 * hidden until this runs, so the page reads in full without JavaScript.
 */
export function RevealOnScroll() {
  useEffect(() => {
    const root = document.documentElement;
    const observer = new IntersectionObserver(
      (entries) => {
        for (const entry of entries) {
          if (!entry.isIntersecting) continue;
          entry.target.setAttribute("data-revealed", "");
          observer.unobserve(entry.target);
        }
      },
      { rootMargin: "0px 0px -10% 0px" },
    );
    for (const element of revealTargets(document.body)) {
      observer.observe(element);
    }
    // An element mounted later (a hot reload, a client re-render) would stay hidden forever.
    const mutations = new MutationObserver((records) => {
      for (const record of records) {
        for (const node of record.addedNodes) {
          for (const element of revealTargets(node)) observer.observe(element);
        }
      }
    });
    mutations.observe(document.body, { childList: true, subtree: true });
    root.setAttribute("data-reveal-ready", "");

    return () => {
      mutations.disconnect();
      observer.disconnect();
      root.removeAttribute("data-reveal-ready");
    };
  }, []);

  return null;
}
