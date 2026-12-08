import { HugeiconsIcon, type IconSvgElement } from "@hugeicons/react";
import type { CSSProperties } from "react";
import { iconTints, type IconTint } from "../../data/icon-tints";
import { cn } from "../../lib/cn";

// A feature's icon as the app draws it: a white glyph on its colour's tile. Sized by the caller.
export function IconTile({
  icon,
  tint,
  className,
}: {
  icon: IconSvgElement;
  tint: IconTint;
  className?: string;
}) {
  const [top, bottom] = iconTints[tint];
  return (
    <span
      aria-hidden="true"
      className={cn("icon-tile", className)}
      style={{ "--tile-top": top, "--tile-bottom": bottom } as CSSProperties}
    >
      <HugeiconsIcon icon={icon} strokeWidth={2} />
    </span>
  );
}
