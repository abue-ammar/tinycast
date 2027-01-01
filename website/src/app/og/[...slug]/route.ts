import { notFound } from "next/navigation";
import { guideCaptions, siteCards } from "../../../data/social";
import { cardFile } from "../../../lib/metadata";
import { source } from "../../../lib/source";
import { socialImage } from "../../../og/image";

export const dynamic = "force-static";

const cards = [
  ...siteCards,
  ...source.getPages().map(({ url, data }) => ({
    path: url,
    title: data.title,
    description: guideCaptions[url] ?? data.description,
  })),
];

export function generateStaticParams() {
  return cards.map(({ path }) => ({ slug: cardFile(path).split("/") }));
}

export async function GET(
  _request: Request,
  { params }: RouteContext<"/og/[...slug]">,
) {
  const { slug } = await params;
  const file = slug.join("/");
  const card = cards.find(({ path }) => cardFile(path) === file);
  if (!card) notFound();
  return socialImage(card);
}
