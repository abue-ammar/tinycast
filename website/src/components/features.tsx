import { HugeiconsIcon } from "@hugeicons/react";
import { ArrowUpRight01Icon } from "@hugeicons/core-free-icons";
import Link from "next/link";
import { moreFeatures, screenFeatures } from "../data/features";
import { FeatureScreen } from "./feature-screen";
import { featureIcons } from "./ui/feature-icons";
import { IconTile } from "./ui/icon-tile";
import { Section } from "./ui/section";

function MoreFeatures() {
  return (
    <div className="mt-16">
      <div className="mb-5 flex flex-wrap items-baseline justify-between gap-4">
        <h3 className="text-title font-semibold text-fg">Also in Tinycast</h3>
        <Link
          href="/docs"
          className="inline-flex items-center gap-1 text-small font-medium text-violet-bright transition-colors hover:text-fg"
        >
          Browse the docs
          <HugeiconsIcon
            icon={ArrowUpRight01Icon}
            size={14}
            aria-hidden="true"
          />
        </Link>
      </div>
      <ul className="grid grid-cols-2 gap-x-4 gap-y-0.5 sm:gap-x-8 lg:grid-cols-3">
        {moreFeatures.map(({ icon, tint, title, href }) => (
          <li key={title}>
            <Link
              href={href}
              className="-mx-2 flex items-center gap-2.5 rounded-lg px-2 py-1.5 text-label leading-tight text-fg transition-colors hover:bg-tint/5 sm:gap-3 sm:text-body"
            >
              <IconTile
                icon={featureIcons[icon]}
                tint={tint}
                className="size-6 sm:size-7"
              />
              {title}
            </Link>
          </li>
        ))}
      </ul>
    </div>
  );
}

export function Features() {
  return (
    <Section
      id="features"
      index={1}
      label="Features"
      title="One palette for the things you do all day."
      intro="Most features are off until you turn them on, so Tinycast only runs what you use."
    >
      <FeatureScreen features={screenFeatures} />
      <MoreFeatures />
    </Section>
  );
}
