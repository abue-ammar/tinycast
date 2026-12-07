import type { ReactNode } from "react";
import { cn } from "../../lib/cn";
import { reveal } from "../../lib/reveal";
import { RevealWords } from "./reveal-words";

// One vertical rhythm for the whole landing page, so every gap between sections is the same.
export const sectionPaddingY = "py-12 sm:py-16";

type SectionProps = {
  id: string;
  /** Position on the page, shown as "01". Sections are read top to bottom. */
  index: number;
  label: string;
  title: string;
  intro?: ReactNode;
  className?: string;
  children: ReactNode;
};

export function SectionLabel({
  index,
  label,
}: {
  index: number;
  label: string;
}) {
  return (
    <p
      className="flex items-baseline gap-2.5 font-mono text-eyebrow uppercase"
      {...reveal("text")}
    >
      <span className="text-violet-bright">
        {String(index).padStart(2, "0")}
      </span>
      <span className="text-fg-muted">{label}</span>
    </p>
  );
}

export function Section({
  id,
  index,
  label,
  title,
  intro,
  className,
  children,
}: SectionProps) {
  const header = (
    <div className="max-w-2xl">
      <SectionLabel index={index} label={label} />
      <h2 className="mt-4 text-heading" {...reveal("words", 1)}>
        <RevealWords text={title} />
      </h2>
      {intro && (
        <p
          className="mt-4 max-w-xl text-pretty text-body-lg text-fg-muted"
          {...reveal("text", 2)}
        >
          {intro}
        </p>
      )}
    </div>
  );

  return (
    <section
      id={id}
      className={cn("relative px-4 sm:px-10", sectionPaddingY, className)}
    >
      {header}
      <div className="mt-12" {...reveal("content", 3)}>
        {children}
      </div>
    </section>
  );
}
