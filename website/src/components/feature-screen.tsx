"use client";

import { HugeiconsIcon } from "@hugeicons/react";
import { BatteryFullIcon, WifiIcon } from "@hugeicons/core-free-icons";
import Image from "next/image";
import {
  useEffect,
  useId,
  useRef,
  useState,
  useSyncExternalStore,
  type CSSProperties,
  type KeyboardEvent,
} from "react";
import type { ScreenFeature } from "../data/features";
import { featureIcons } from "./ui/feature-icons";
import { MenuBarMark } from "./ui/icon";

const keyMoves: Record<string, (index: number, count: number) => number> = {
  ArrowRight: (i, n) => (i + 1) % n,
  ArrowLeft: (i, n) => (i - 1 + n) % n,
  Home: () => 0,
  End: (_, n) => n - 1,
};

const rotateMs = 4200;
const clockTickMs = 30_000;
const menus = ["File", "Edit", "View", "Go", "Window", "Help"];

function subscribeToClock(onTick: () => void) {
  const timer = setInterval(onTick, clockTickMs);
  return () => clearInterval(timer);
}

function currentDay() {
  return new Date().toLocaleDateString(undefined, {
    weekday: "short",
    month: "short",
    day: "numeric",
  });
}

function currentTime() {
  return new Date().toLocaleTimeString(undefined, {
    hour: "numeric",
    minute: "2-digit",
  });
}

// The server cannot know the visitor's clock, so the bar starts empty.
function noClock() {
  return "";
}

function MenuBar() {
  const day = useSyncExternalStore(subscribeToClock, currentDay, noClock);
  const time = useSyncExternalStore(subscribeToClock, currentTime, noClock);
  return (
    <div className="feature-menubar" aria-hidden="true">
      <b className="font-semibold">Finder</b>
      <span className="feature-menubar-menus">
        {menus.map((menu) => (
          <span key={menu}>{menu}</span>
        ))}
      </span>
      <span className="feature-menubar-status">
        <MenuBarMark className="feature-menubar-mark" />
        <HugeiconsIcon icon={WifiIcon} strokeWidth={2.25} />
        <HugeiconsIcon
          icon={BatteryFullIcon}
          className="feature-menubar-battery"
          strokeWidth={1.75}
        />
        <span className="feature-menubar-day">{day}</span>
        <span>{time}</span>
      </span>
    </div>
  );
}

// A Mac display with real screenshots on it, switched from a dock. It advances
// on its own while in view, until the visitor picks a feature themselves.
export function FeatureScreen({ features }: { features: ScreenFeature[] }) {
  const [active, setActive] = useState(0);
  const [isAutoRotating, setIsAutoRotating] = useState(true);
  const [isInView, setIsInView] = useState(false);
  const screen = useRef<HTMLDivElement>(null);
  const tabs = useRef<(HTMLButtonElement | null)[]>([]);
  const id = useId();

  useEffect(() => {
    const element = screen.current;
    if (!element) return;
    const observer = new IntersectionObserver(
      ([entry]) => setIsInView(entry.isIntersecting),
      { threshold: 0.4 },
    );
    observer.observe(element);
    return () => observer.disconnect();
  }, []);

  useEffect(() => {
    if (!isAutoRotating || !isInView) return;
    if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    const timer = setInterval(() => {
      if (document.hidden) return;
      setActive((current) => (current + 1) % features.length);
    }, rotateMs);
    return () => clearInterval(timer);
  }, [isAutoRotating, isInView, features.length]);

  function pick(index: number) {
    setIsAutoRotating(false);
    setActive(index);
  }

  function onKeyDown(event: KeyboardEvent<HTMLDivElement>) {
    const move = keyMoves[event.key];
    if (!move) return;
    event.preventDefault();
    const next = move(active, features.length);
    pick(next);
    tabs.current[next]?.focus();
  }

  const feature = features[active];

  return (
    <div className="feature-mac">
      <div ref={screen} className="feature-screen">
        <MenuBar />
        <div
          role="tabpanel"
          id={`${id}-panel`}
          aria-labelledby={`${id}-tab-${active}`}
          className="feature-shots"
        >
          {features.map(({ title, shot }, index) => (
            <Image
              key={title}
              src={shot.src}
              alt={shot.alt}
              width={shot.width}
              height={shot.height}
              sizes="(min-width: 700px) 68vw, 92vw"
              className="feature-shot"
              data-active={index === active || undefined}
              aria-hidden={index !== active}
            />
          ))}
        </div>
        <div
          className="feature-dock-anchor"
          style={{ "--active": active } as CSSProperties}
        >
          <div className="feature-dock-tip" aria-hidden="true">
            {feature.title}
          </div>
          <div
            role="tablist"
            aria-label="Features"
            onKeyDown={onKeyDown}
            className="feature-dock"
          >
            {features.map(({ icon, title }, index) => {
              const isActive = index === active;
              return (
                <button
                  key={title}
                  ref={(element) => {
                    tabs.current[index] = element;
                  }}
                  type="button"
                  role="tab"
                  id={`${id}-tab-${index}`}
                  aria-label={title}
                  aria-selected={isActive}
                  aria-controls={`${id}-panel`}
                  tabIndex={isActive ? 0 : -1}
                  onClick={() => pick(index)}
                  className="cursor-pointer"
                >
                  <HugeiconsIcon icon={featureIcons[icon]} aria-hidden="true" />
                </button>
              );
            })}
          </div>
        </div>
      </div>
    </div>
  );
}
