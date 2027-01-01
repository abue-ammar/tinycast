import type { Metadata } from "next";
import { site } from "../data/site";

export const imageSize = { width: 1200, height: 630 };
export const homeImage = "/og.png";

// Preserve the full path so guides in different sections can share a slug.
export function cardFile(path: string) {
  return `${path.slice(1)}.png`;
}

export function pageMetadata(
  path: string,
  title: string,
  description?: string,
  shareTitle = title,
): Metadata {
  const home = path === "/";
  const canonical = home ? path : `${path}/`;
  const image = {
    url: home ? homeImage : `/og/${cardFile(path)}`,
    ...imageSize,
    type: "image/png",
    alt: home
      ? "Tinycast, a native macOS launcher, showing favorite apps and suggested commands."
      : `${title} · Tinycast`,
  };

  return {
    title,
    description,
    alternates: { canonical },
    openGraph: {
      type: "website",
      siteName: site.name,
      url: canonical,
      locale: "en_US",
      title: shareTitle,
      description,
      images: [image],
    },
    twitter: {
      card: "summary_large_image",
      title: shareTitle,
      description,
      images: [image],
    },
  };
}
