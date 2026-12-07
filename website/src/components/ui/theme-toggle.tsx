"use client";

import { HugeiconsIcon } from "@hugeicons/react";
import {
  ComputerIcon,
  Moon02Icon,
  Sun03Icon,
} from "@hugeicons/core-free-icons";
import { useTheme } from "next-themes";
import { useSyncExternalStore } from "react";
import { cn } from "../../lib/cn";

const noop = () => () => {};

// The server can't know the stored choice, so anything that depends on it has
// to wait for hydration — otherwise it renders the wrong state and flips.
function useHasMounted() {
  return useSyncExternalStore(
    noop,
    () => true,
    () => false,
  );
}

// Three explicit targets, never a cycling button: landing on Light at night blinds the reader.
const options = [
  { value: "light", label: "Light", icon: Sun03Icon },
  { value: "system", label: "System", icon: ComputerIcon },
  { value: "dark", label: "Dark", icon: Moon02Icon },
] as const;

export function ThemeToggle({ className }: { className?: string }) {
  const { theme, setTheme } = useTheme();
  const mounted = useHasMounted();

  return (
    <div
      className={cn(
        "inline-flex items-center gap-1 rounded-full border border-border p-1",
        className,
      )}
      role="radiogroup"
      aria-label="Appearance"
    >
      {options.map(({ value, label, icon }) => {
        const active = mounted && theme === value;
        return (
          <button
            key={value}
            type="button"
            role="radio"
            aria-checked={active}
            aria-label={label}
            title={label}
            onClick={() => setTheme(value)}
            className={cn(
              "flex size-8 items-center justify-center rounded-full transition-colors",
              active
                ? "bg-tint/10 text-fg"
                : "text-fg-subtle hover:bg-tint/5 hover:text-fg",
            )}
          >
            <HugeiconsIcon icon={icon} size={16} strokeWidth={1.9} />
          </button>
        );
      })}
    </div>
  );
}
