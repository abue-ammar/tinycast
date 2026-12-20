import {
  Alert02Icon,
  ArrowDown01Icon,
  ArrowLeft01Icon,
  ArrowRight01Icon,
  ArrowUpRight01Icon,
  BulbIcon,
  CancelCircleIcon,
  CheckmarkCircle02Icon,
  ComputerIcon,
  Copy01Icon,
  HashtagIcon,
  InformationCircleIcon,
  LeftToRightListBulletIcon,
  Link02Icon,
  Moon02Icon,
  PencilEdit02Icon,
  Search01Icon,
  Sun03Icon,
  Tick02Icon,
  TranslateIcon,
  UnfoldMoreIcon,
} from "@hugeicons/core-free-icons";
import { HugeiconsIcon, type HugeiconsIconProps } from "@hugeicons/react";

// Fumadocs draws with lucide-react, which next.config.mjs resolves to this file so the docs use
// the site's icon pack. A lucide name a Fumadocs update starts importing fails the build until mapped.
type IconProps = Omit<HugeiconsIconProps, "icon">;

function hugeicon(icon: HugeiconsIconProps["icon"]) {
  return function Icon(props: IconProps) {
    return <HugeiconsIcon icon={icon} aria-hidden="true" {...props} />;
  };
}

export const Airplay = hugeicon(ComputerIcon);
export const Check = hugeicon(Tick02Icon);
export const ChevronDown = hugeicon(ArrowDown01Icon);
export const ChevronLeft = hugeicon(ArrowLeft01Icon);
export const ChevronRight = hugeicon(ArrowRight01Icon);
export const ChevronsUpDown = hugeicon(UnfoldMoreIcon);
export const CircleCheck = hugeicon(CheckmarkCircle02Icon);
export const CircleX = hugeicon(CancelCircleIcon);
export const Clipboard = hugeicon(Copy01Icon);
export const Copy = hugeicon(Copy01Icon);
export const CopyCheckIcon = hugeicon(Tick02Icon);
export const Edit = hugeicon(PencilEdit02Icon);
export const ExternalLink = hugeicon(ArrowUpRight01Icon);
export const ExternalLinkIcon = ExternalLink;
export const Hash = hugeicon(HashtagIcon);
export const Info = hugeicon(InformationCircleIcon);
export const Languages = hugeicon(TranslateIcon);
export const Lightbulb = hugeicon(BulbIcon);
export const LinkIcon = hugeicon(Link02Icon);
export const Moon = hugeicon(Moon02Icon);
export const Search = hugeicon(Search01Icon);
export const SearchIcon = Search;
export { DocsSidebarCollapseIcon as SidebarIcon } from "../docs-nav-buttons";
export const Sun = hugeicon(Sun03Icon);
export const Text = hugeicon(LeftToRightListBulletIcon);
export const TextIcon = Text;
export const TriangleAlert = hugeicon(Alert02Icon);
