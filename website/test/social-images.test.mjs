import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";

const out = new URL("../out/", import.meta.url);

test("every page shares its own 1200 × 630 PNG on Open Graph and Twitter", () => {
  const sitemap = readFileSync(new URL("sitemap.xml", out), "utf8");
  const urls = [...sitemap.matchAll(/<loc>([^<]+)<\/loc>/g)];
  assert.ok(urls.length > 0);

  for (const [, url] of urls) {
    const { origin, pathname } = new URL(url);
    const html = readFileSync(new URL(`.${pathname}index.html`, out), "utf8");
    const image =
      pathname === "/" ? "/og.png" : `/og${pathname.slice(0, -1)}.png`;
    for (const tag of ["og:image", "twitter:image"]) {
      const matches = html.match(new RegExp(`"${tag}" content="([^"]+)"`, "g"));
      assert.deepEqual(matches, [`"${tag}" content="${origin}${image}"`], url);
    }
    assert.ok(
      html.includes('name="twitter:card" content="summary_large_image"'),
      url,
    );

    const png = readFileSync(new URL(`.${image}`, out));
    assert.equal(png.toString("hex", 0, 8), "89504e470d0a1a0a", image);
    assert.equal(png.readUInt32BE(16), 1200, image);
    assert.equal(png.readUInt32BE(20), 630, image);
  }
});
