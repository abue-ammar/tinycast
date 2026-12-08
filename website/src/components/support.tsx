import { site } from "../data/site";
import { supportHero } from "../data/support";
import { cn } from "../lib/cn";
import { reveal } from "../lib/reveal";
import { Button } from "./ui/button";
import { sectionPaddingY } from "./ui/section";
import { GitHubLogo, Logo, SupportIcon } from "./ui/icon";

// Large from sm up; on a phone the large size crowds the two buttons onto their own lines.
const buttonClass = "rounded-xl max-sm:h-10 max-sm:px-4 max-sm:text-small";

export function Support() {
  return (
    <section
      id="support"
      className={cn(
        "flex flex-col items-center px-4 text-center sm:px-10",
        sectionPaddingY,
        // The last section has no neighbour below to add its own padding, so it doubles its own.
        "pb-24 sm:pb-32",
      )}
      {...reveal("content")}
    >
      <Logo size={72} className="max-sm:h-auto max-sm:w-14" />
      <h2 className="mt-5 font-rounded sm:mt-6 text-display text-fg">
        {supportHero.title}
      </h2>
      <p className="mt-4 max-w-2xl text-pretty text-body-lg text-fg-muted sm:text-subheading">
        {supportHero.intro}
      </p>
      <div className="mt-6 flex flex-wrap justify-center gap-2 sm:mt-8 sm:gap-3">
        <Button href={site.support} size="lg" className={buttonClass}>
          <SupportIcon size={18} />
          Support Tinycast
        </Button>
        <Button
          href={site.repo}
          variant="outline"
          size="lg"
          className={buttonClass}
        >
          <GitHubLogo size={17} />
          Star on GitHub
        </Button>
      </div>
    </section>
  );
}
