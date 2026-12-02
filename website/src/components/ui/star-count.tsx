"use client";

import { useEffect, useState } from "react";
import { repoApiUrl } from "../../lib/github";
import { formatStarCount } from "../../lib/stars";

const cacheKey = "tinycast:stars";
const cacheLifetimeMs = 60 * 60 * 1000;
const requestTimeoutMs = 5000;

type CachedCount = { count: number; fetchedAt: number };

function readCachedCount(): number | null {
  try {
    const raw = sessionStorage.getItem(cacheKey);
    if (!raw) return null;
    const cached = JSON.parse(raw) as CachedCount;
    const isFresh = Date.now() - cached.fetchedAt < cacheLifetimeMs;
    return isFresh && Number.isFinite(cached.count) ? cached.count : null;
  } catch {
    // Storage can be blocked or hold junk; either way the live fetch decides.
    return null;
  }
}

function writeCachedCount(count: number): void {
  try {
    const cached: CachedCount = { count, fetchedAt: Date.now() };
    sessionStorage.setItem(cacheKey, JSON.stringify(cached));
  } catch {
    // The cache only saves quota; losing it costs one extra request.
  }
}

async function fetchLiveCount(signal: AbortSignal): Promise<number | null> {
  if (!repoApiUrl) return null;
  const res = await fetch(repoApiUrl, {
    headers: { Accept: "application/vnd.github+json" },
    signal,
  });
  if (!res.ok) return null;
  const data: unknown = await res.json();
  const count =
    data && typeof data === "object" && "stargazers_count" in data
      ? Number(data.stargazers_count)
      : NaN;
  return Number.isInteger(count) && count >= 0 ? count : null;
}

async function loadCount(signal: AbortSignal): Promise<number | null> {
  const cached = readCachedCount();
  if (cached !== null) return cached;
  const live = await fetchLiveCount(signal);
  if (live !== null) writeCachedCount(live);
  return live;
}

/**
 * The badge starts on the number baked in at build time, so first paint never
 * waits on the network, then swaps to the live count from GitHub. An anonymous
 * browser gets 60 requests an hour per IP, so a shared IP can be refused;
 * every failure leaves the baked number in place.
 */
export function StarCount({ initial }: { initial: string }) {
  const [label, setLabel] = useState(initial);

  useEffect(() => {
    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), requestTimeoutMs);
    loadCount(controller.signal)
      .then((count) => {
        if (count !== null) setLabel(formatStarCount(count));
      })
      .catch(() => {
        // Offline, blocked or timed out: the baked number stays.
      })
      .finally(() => clearTimeout(timeout));

    return () => {
      clearTimeout(timeout);
      controller.abort();
    };
  }, []);

  return (
    <>
      {label}
      <span className="sr-only"> stars on GitHub</span>
    </>
  );
}
