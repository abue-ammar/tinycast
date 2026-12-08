import { cn } from "../../lib/cn";

// The ring every pickable option on the support card wears, so a choice reads the same everywhere.
export function choiceStyle(isSelected: boolean) {
  return cn(
    "transition-[box-shadow,color,background-color]",
    isSelected
      ? "bg-violet/12 text-fg shadow-[inset_0_0_0_1.5px_var(--color-violet)]"
      : "text-fg-muted shadow-line hover:text-fg hover:shadow-line-hover",
  );
}

export const focusRing =
  "has-focus-visible:outline-2 has-focus-visible:outline-offset-2 has-focus-visible:outline-violet-bright";
