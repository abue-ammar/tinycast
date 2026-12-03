export function formatStarCount(stars: number): string {
  return stars < 1000 ? String(stars) : `${(stars / 1000).toFixed(1)}k`;
}
