"use client";

import {
  useEffect,
  useState,
  useRef,
  type CSSProperties,
  type MouseEvent,
  type PointerEvent,
} from "react";
import type { Testimonial } from "../data/testimonials";
import { cn } from "../lib/cn";
import { TestimonialCard } from "./testimonial-card";

export type PlacedPost = { post: Testimonial; tilt: number };

export type BoardLayout = { className: string; columns: PlacedPost[][] };

type Offset = { x: number; y: number };

type Drag = {
  id: string;
  pointerId: number;
  startX: number;
  startY: number;
  base: Offset;
  min: Offset;
  max: Offset;
  isMoving: boolean;
};

// A press that travels less than this is a click, so the card still opens its post.
const dragThreshold = 4;
// Room inside the section's edge for a card's tilted corners, at rest and while dragged.
const sectionEdge = 8;
const layoutQueries = ["(width >= 40rem)", "(width >= 64rem)"];

function clamp(value: number, min: number, max: number) {
  return Math.min(Math.max(value, min), max);
}

// Laid out as a tidy masonry; any card can then be dragged anywhere in the section, for fun.
export function TestimonialsBoard({ layouts }: { layouts: BoardLayout[] }) {
  const drag = useRef<Drag | null>(null);
  const draggedId = useRef<string | null>(null);
  const [offsets, setOffsets] = useState<Record<string, Offset>>({});
  const [raised, setRaised] = useState<string[]>([]);
  const [movingId, setMovingId] = useState<string | null>(null);

  // Each width arranges its own columns, so an offset dragged at one means nothing at another.
  useEffect(() => {
    const lists = layoutQueries.map((query) => window.matchMedia(query));
    let current = lists.map((list) => list.matches).join();
    const reset = () => {
      const next = lists.map((list) => list.matches).join();
      if (next === current) return;
      current = next;
      setOffsets({});
    };
    for (const list of lists) list.addEventListener("change", reset);
    return () => {
      for (const list of lists) list.removeEventListener("change", reset);
    };
  }, []);

  function bringToFront(id: string) {
    setRaised((ids) =>
      ids.at(-1) === id ? ids : [...ids.filter((other) => other !== id), id],
    );
  }

  function startDrag(id: string, event: PointerEvent<HTMLAnchorElement>) {
    const section = event.currentTarget.closest("section");
    if (event.button !== 0 || !section) return;
    const area = section.getBoundingClientRect();
    const card = event.currentTarget.getBoundingClientRect();
    const base = offsets[id] ?? { x: 0, y: 0 };
    drag.current = {
      id,
      pointerId: event.pointerId,
      startX: event.clientX,
      startY: event.clientY,
      base,
      min: {
        x: base.x + area.left + sectionEdge - card.left,
        y: base.y + area.top + sectionEdge - card.top,
      },
      max: {
        x: base.x + area.right - sectionEdge - card.right,
        y: base.y + area.bottom - sectionEdge - card.bottom,
      },
      isMoving: false,
    };
    draggedId.current = null;
    event.currentTarget.setPointerCapture(event.pointerId);
    bringToFront(id);
  }

  function moveDrag(event: PointerEvent<HTMLAnchorElement>) {
    const current = drag.current;
    if (!current || current.pointerId !== event.pointerId) return;
    const dx = event.clientX - current.startX;
    const dy = event.clientY - current.startY;
    if (!current.isMoving) {
      if (Math.hypot(dx, dy) < dragThreshold) return;
      current.isMoving = true;
      setMovingId(current.id);
    }
    setOffsets((all) => ({
      ...all,
      [current.id]: {
        x: clamp(current.base.x + dx, current.min.x, current.max.x),
        y: clamp(current.base.y + dy, current.min.y, current.max.y),
      },
    }));
  }

  function endDrag(event: PointerEvent<HTMLAnchorElement>) {
    const current = drag.current;
    if (!current || current.pointerId !== event.pointerId) return;
    if (current.isMoving) draggedId.current = current.id;
    drag.current = null;
    setMovingId(null);
  }

  function blockClickAfterDrag(
    id: string,
    event: MouseEvent<HTMLAnchorElement>,
  ) {
    if (draggedId.current !== id) return;
    event.preventDefault();
    draggedId.current = null;
  }

  return layouts.map((layout) => (
    <div
      key={layout.className}
      className={cn("isolate items-start gap-5", layout.className)}
    >
      {layout.columns.map((column) => (
        <ul
          key={column[0].post.id}
          className="flex min-w-0 flex-1 flex-col gap-5"
        >
          {column.map(({ post, tilt }) => {
            const offset = offsets[post.id];
            const layer = raised.indexOf(post.id) + 1;
            return (
              <li
                key={post.id}
                className="relative"
                style={{
                  zIndex: layer || undefined,
                  translate: offset && `${offset.x}px ${offset.y}px`,
                }}
              >
                <TestimonialCard
                  post={post}
                  style={{ "--tilt": `${tilt}deg` } as CSSProperties}
                  onPointerDown={(event) => startDrag(post.id, event)}
                  onPointerMove={moveDrag}
                  onPointerUp={endDrag}
                  onPointerCancel={endDrag}
                  onClick={(event) => blockClickAfterDrag(post.id, event)}
                  onFocus={() => bringToFront(post.id)}
                  className={cn(
                    "cursor-grab touch-pan-y select-none [-webkit-touch-callout:none]",
                    movingId === post.id &&
                      "cursor-grabbing rotate-0 scale-[1.03]",
                  )}
                />
              </li>
            );
          })}
        </ul>
      ))}
    </div>
  ));
}
