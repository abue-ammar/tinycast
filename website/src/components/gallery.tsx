"use client";

import { HugeiconsIcon } from "@hugeicons/react";
import { PlayIcon } from "@hugeicons/core-free-icons";
import dynamic from "next/dynamic";
import Image from "next/image";
import { useEffect, useState } from "react";
import type { Slide } from "yet-another-react-lightbox";
import { galleryItems, type GalleryItem } from "../data/gallery";
import { Section } from "./ui/section";

// The lightbox is ~30 KB gzipped and does nothing until a tile is clicked.
const GalleryLightbox = dynamic(() => import("./gallery-lightbox"));

// The grid thumbnail: an explicit thumb, else a video's poster, else the image.
const tileImage = (item: GalleryItem) =>
  item.thumb ?? (item.type === "video" ? (item.poster ?? item.src) : item.src);

// One gallery item → one lightbox slide. Images carry title/description for the
// Captions plugin; videos use the Video plugin's `sources` shape.
function toSlide(item: GalleryItem): Slide {
  if (item.type === "video") {
    return {
      type: "video",
      poster: item.poster,
      width: item.width,
      height: item.height,
      title: item.title,
      description: item.caption,
      sources: [{ src: item.src, type: "video/mp4" }],
    };
  }
  return {
    src: item.src,
    title: item.title,
    description: item.caption,
    width: item.width,
    height: item.height,
  };
}

export function Gallery() {
  const [index, setIndex] = useState(-1);
  // Once opened, keep it mounted so closing and reopening costs no fetch.
  const [everOpened, setEverOpened] = useState(false);

  function open(i: number) {
    setEverOpened(true);
    setIndex(i);
  }

  // Lock scroll ourselves instead of via the lightbox's own module: it pads the
  // scrollbar width onto <body> and every fixed element (the scroll-top button
  // included, shifting its arrow). `scrollbar-gutter: stable` already reserves
  // that space, so a plain overflow:hidden lock changes no widths — no shift.
  useEffect(() => {
    if (index < 0) return;
    const html = document.documentElement;
    const previous = html.style.overflow;
    html.style.overflow = "hidden";
    return () => {
      html.style.overflow = previous;
    };
  }, [index]);

  return (
    <Section
      id="gallery"
      index={3}
      label="In action"
      title="Straight from the app."
      intro="These screenshots and videos come from Tinycast itself. Click to enlarge an image or play a video."
    >
      <div className="overflow-hidden rounded-xl border border-border/70 bg-surface shadow-xs">
        <div className="flex min-h-11 items-center gap-3 border-b border-border/60 px-4 py-1.5 font-mono text-micro uppercase text-fg-muted">
          <span
            aria-hidden="true"
            className="size-1.5 rounded-full bg-violet"
          />
          Captured in Tinycast
          <span className="ml-auto hidden sm:inline">
            Click to view or play
          </span>
        </div>
        <div className="grid gap-3 p-3 sm:grid-cols-2 lg:grid-cols-4">
          {galleryItems.map((item, i) => {
            return (
              <button
                key={`${item.title}-${i}`}
                type="button"
                onClick={() => open(i)}
                className="group flex flex-col gap-2 text-left"
              >
                <figure className="relative aspect-video w-full overflow-hidden rounded-lg ring-1 ring-border/60 transition-shadow duration-200 group-hover:ring-border-strong">
                  <Image
                    src={tileImage(item)}
                    alt={item.title}
                    fill
                    sizes="(min-width: 1024px) 25vw, (min-width: 640px) 45vw, 90vw"
                    className="object-cover transition-transform duration-300 group-hover:scale-[1.02]"
                  />
                  {item.type === "video" && (
                    <span className="absolute inset-0 flex items-center justify-center">
                      <span className="flex size-16 items-center justify-center rounded-full bg-fg text-canvas transition-transform duration-200 group-hover:scale-105">
                        <HugeiconsIcon
                          icon={PlayIcon}
                          size={24}
                          fill="currentColor"
                        />
                      </span>
                    </span>
                  )}
                </figure>
                <div>
                  <h3 className="font-rounded text-subheading font-semibold text-fg">
                    {item.title}
                  </h3>
                  <p className="mt-1 font-rounded text-body text-fg-muted">
                    {item.caption}
                  </p>
                </div>
              </button>
            );
          })}
        </div>
      </div>

      {everOpened && (
        <GalleryLightbox
          index={index}
          slides={galleryItems.map(toSlide)}
          close={() => setIndex(-1)}
        />
      )}
    </Section>
  );
}
