import { site } from "../../data/site";
import { Logo } from "./icon";
import { Link } from "./link";

export const menuHeaderClass =
  "flex box-content h-12 shrink-0 items-center justify-between border-b border-border px-4 sm:px-10";

export function SiteBrand() {
  return (
    <Link href="/" className="flex items-center gap-2">
      <Logo size={24} />
      <span className="font-rounded text-title font-semibold text-fg">
        {site.name}
      </span>
    </Link>
  );
}
