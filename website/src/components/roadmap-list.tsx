"use client";

import { useEffect, useRef } from "react";
import styles from "./roadmap-list.module.css";

const ticks = [
  { d: "M5 13 Q7.5 17 10 18 Q16 10 18 2.5", strokeWidth: 2 },
  { d: "M4 12 Q6 17 8.5 18.5 Q13 9 19 1 Q20 0 21 1.5", strokeWidth: 1.9 },
  { d: "M6 12.5 Q7 16 10.5 17 Q18 10 21.5 3", strokeWidth: 2.1 },
  { d: "M5.5 13 Q7 16 10 17.5 Q17 8 19 0", strokeWidth: 1.9 },
  { d: "M6 11 C8 13 9 16 11 17 Q16 9 17 3 Q18 2 19 4", strokeWidth: 2.1 },
  { d: "M4 11 Q6 15 8 17 Q15 10 18.5 1 Q19 0 20 2", strokeWidth: 2.2 },
  { d: "M5 14 Q7 17 10 19 Q16 12 20 4.5", strokeWidth: 2.1 },
  { d: "M6 11 Q8 15 10.5 17 Q15 9 20 3.5 Q21 3 22 4.5", strokeWidth: 1.9 },
  { d: "M4 12 C6 15 6 18 8 19 Q9 11 15 3 Q16 2 17 3.5", strokeWidth: 2 },
];

type RoadmapListProps = {
  items: readonly string[];
  done?: boolean;
};

export function RoadmapList({ items, done = false }: RoadmapListProps) {
  const list = useRef<HTMLUListElement>(null);

  useEffect(() => {
    if (!done || !list.current) return;

    let nextTick = performance.now() + 300;
    const observer = new IntersectionObserver(
      (entries) => {
        const now = performance.now();
        for (const entry of entries) {
          if (!entry.isIntersecting) continue;
          const row = entry.target as HTMLLIElement;
          observer.unobserve(row);
          nextTick = Math.max(now, nextTick);
          row.style.setProperty("--delay", `${nextTick - now}ms`);
          row.dataset.drawn = "";
          nextTick += 440;
        }
      },
      { threshold: 0.4 },
    );
    for (const row of list.current.children) observer.observe(row);
    return () => observer.disconnect();
  }, [done, items]);

  return (
    <ul ref={list}>
      {items.map((item, index) => (
        <li
          key={item}
          className="flex items-start gap-3.5 border-b border-border py-3.5 text-body text-fg"
        >
          <span
            aria-hidden="true"
            className="relative mt-0.5 size-5 shrink-0 rounded-md bg-surface shadow-line"
          >
            {done && (
              <svg
                viewBox="0 0 24 24"
                fill="none"
                stroke="currentColor"
                strokeLinecap="round"
                strokeLinejoin="round"
                className="absolute -left-0.5 -top-2 size-6 overflow-visible text-fg"
              >
                <path
                  className={styles.tick}
                  {...ticks[index % ticks.length]}
                  pathLength={1}
                  strokeDasharray="1 2"
                />
              </svg>
            )}
          </span>
          <span>
            <span className={done ? styles.crossed : undefined}>{item}</span>
          </span>
        </li>
      ))}
    </ul>
  );
}
