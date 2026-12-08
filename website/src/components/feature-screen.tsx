"use client";

import { HugeiconsIcon } from "@hugeicons/react";
import {
  AppleIcon,
  BatteryFullIcon,
  Search01Icon,
  WifiIcon,
} from "@hugeicons/core-free-icons";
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

const clockTickMs = 30_000;
const menus = ["File", "Edit", "View", "Go", "Window", "Help"];

function subscribeToClock(onTick: () => void) {
  const timer = setInterval(onTick, clockTickMs);
  return () => clearInterval(timer);
}

const dayFormat = new Intl.DateTimeFormat(undefined, {
  weekday: "short",
  month: "short",
  day: "numeric",
});

// macOS spaces the date's parts and drops the punctuation: "Tue Dec 8", not "Tue, Dec 8".
function currentDay() {
  return dayFormat
    .formatToParts(new Date())
    .filter((part) => part.type !== "literal")
    .map((part) => part.value)
    .join(" ");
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

const reducedMotion = "(prefers-reduced-motion: reduce)";

function subscribeToMotionPreference(onChange: () => void) {
  const query = window.matchMedia(reducedMotion);
  query.addEventListener("change", onChange);
  return () => query.removeEventListener("change", onChange);
}

function prefersReducedMotion() {
  return window.matchMedia(reducedMotion).matches;
}

function motionUnknown() {
  return false;
}

// SF Symbols' switch.2, the Control Center item every Mac's menu bar ends its icons with.
function ControlCenterGlyph() {
  return (
    <svg
      viewBox="0 0 16 16"
      fill="none"
      stroke="currentColor"
      strokeWidth={1.3}
    >
      <rect x="1.5" y="2.25" width="13" height="5" rx="2.5" />
      <circle cx="11.9" cy="4.75" r="1.35" fill="currentColor" stroke="none" />
      <rect x="1.5" y="8.75" width="13" height="5" rx="2.5" />
      <circle cx="4.1" cy="11.25" r="1.35" fill="currentColor" stroke="none" />
    </svg>
  );
}

function MenuBar() {
  const day = useSyncExternalStore(subscribeToClock, currentDay, noClock);
  const time = useSyncExternalStore(subscribeToClock, currentTime, noClock);
  return (
    <div className="feature-menubar" aria-hidden="true">
      <span className="feature-menubar-app">
        <HugeiconsIcon
          icon={AppleIcon}
          viewBox="3.5 1.25 17 21.5"
          fill="currentColor"
          strokeWidth={1}
          className="feature-menubar-apple"
        />
        <b>Finder</b>
      </span>
      <span className="feature-menubar-menus">
        {menus.map((menu) => (
          <span key={menu}>{menu}</span>
        ))}
      </span>
      <span className="feature-menubar-status">
        <MenuBarMark className="feature-menubar-mark" />
        <HugeiconsIcon
          icon={BatteryFullIcon}
          className="feature-menubar-battery"
          strokeWidth={1.75}
        />
        <HugeiconsIcon icon={WifiIcon} strokeWidth={2.25} />
        <HugeiconsIcon icon={Search01Icon} strokeWidth={2.25} />
        <ControlCenterGlyph />
        <span className="feature-menubar-clock">
          <span className="feature-menubar-day">{day}</span>
          <span>{time}</span>
        </span>
      </span>
    </div>
  );
}

// A Mac display playing clips of the app, switched from a dock. Each clip hands
// over to the next while in view, until the visitor picks one, which then loops.
export function FeatureScreen({ features }: { features: ScreenFeature[] }) {
  const [active, setActive] = useState(0);
  const [isAutoRotating, setIsAutoRotating] = useState(true);
  const [isInView, setIsInView] = useState(false);
  const isStill = useSyncExternalStore(
    subscribeToMotionPreference,
    prefersReducedMotion,
    motionUnknown,
  );
  const screen = useRef<HTMLDivElement>(null);
  const clip = useRef<HTMLVideoElement>(null);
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
    const video = clip.current;
    if (!video || isStill) return;
    if (!isInView) return video.pause();
    // A blocked autoplay leaves the clip on the bare desktop, which is its first frame anyway.
    video.play().catch(() => {});
  }, [active, isInView, isStill]);

  function advance() {
    setActive((current) => (current + 1) % features.length);
  }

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
        <div
          role="tabpanel"
          id={`${id}-panel`}
          aria-labelledby={`${id}-tab-${active}`}
          className="feature-demo"
        >
          {/* Every clip opens on the wallpaper behind it, so swapping one in never flashes. */}
          <video
            key={feature.demo.video}
            ref={clip}
            src={feature.demo.video}
            poster={isStill ? feature.demo.poster : undefined}
            preload={isStill ? "none" : "auto"}
            muted
            playsInline
            loop={!isAutoRotating}
            onEnded={advance}
            aria-label={feature.demo.alt}
          />
        </div>
        <MenuBar />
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
