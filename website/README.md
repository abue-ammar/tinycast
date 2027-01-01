# Tinycast website

The marketing page and documentation for Tinycast, at <https://tinycast.dev>.

Next.js (App Router) with a static export, Tailwind v4 for styling, and
[Fumadocs](https://fumadocs.dev) for the documentation section. Cloudflare serves the exported files.

## Develop

```sh
npm install
npm run dev      # http://localhost:4871
```

`npm install` runs `fumadocs-mdx`, which generates `.source/` from `content/docs/`. That directory is
generated and not committed.

## Link previews

The homepage uses `public/og.png`. The build generates a PNG for each other page under
`out/og/` using the launcher capture in `src/og/`. New guides use their title and description.
For a shorter caption, add the guide's path to `guideCaptions` in `src/data/social.ts`.

After `npm run build`, run `node --test test/social-images.test.mjs` to check the preview links
and PNG dimensions for every page in the sitemap.

## Scripts

| Script            | Does                                          |
| ----------------- | --------------------------------------------- |
| `npm run dev`     | Dev server                                    |
| `npm run build`   | Type-check and export to `out/`               |
| `npm run preview` | Build and serve the static site with Wrangler |
| `npm run lint`    | ESLint, with Next's recommended rules         |
| `npm run format`  | Prettier                                      |

## Structure

| Path               | Holds                                                                  |
| ------------------ | ---------------------------------------------------------------------- |
| `src/app/`         | Routes. `page.tsx` is the marketing page; `docs/` is the documentation |
| `src/lib/`         | Build-time GitHub reads: the version, stars and the stable changelog   |
| `src/components/`  | Page sections, with shared primitives in `ui/`                         |
| `src/data/`        | All copy and content, so components stay free of prose                 |
| `src/index.css`    | **The only design-token source.** Colors, type scale, shadows          |
| `content/docs/`    | The documentation, as plain Markdown                                   |
| `source.config.ts` | Fumadocs and Shiki configuration                                       |

## Design tokens

`src/index.css` is the single source of truth, and Tailwind's default text and shadow scales are
**disabled** there so an off-scale value cannot slip in. Use the named roles (`text-body`,
`shadow-key`) rather than raw sizes.

Token names are semantic: `canvas` is near-black in Dark and near-white in Light. Dark is the frozen
baseline and Light restates it with the ink inverted, the same rule the app itself follows.

**Any new token must also be registered in `src/lib/cn.ts`.** Its `extendTailwindMerge` call teaches
tailwind-merge about the custom groups; an unregistered `shadow-*` is misclassified as a color and
silently dropped when merged.

## Documentation

One Markdown file per page under `content/docs/`, with a `meta.json` per folder controlling sidebar
order. Adding a page means adding a file and a line.

Shiki highlighting is limited to `bash`, `json` and `markdown` in `source.config.ts`. Keep it that
way: highlighting a keyboard shortcut or a placeholder buys nothing and costs bytes. Keyboard keys
use `<kbd>`, which renders through the same keycap component as the marketing page.

## Support page

The support page posts to `/api/checkout` on `tinycast.dev`. Local previews render the page
without a payment service.

The crypto addresses live in `src/data/support.ts`. Each one has a mark and a QR code in
`public/wallets/`, and the root README shows the same codes. A code encodes its address verbatim,
so changing an address means replacing its codes and scanning them before you commit.

## Media

Videos and files over 25 MiB never enter git. Put them in `media/` (gitignored), run
`npm run upload-media` to copy them to the R2 bucket behind `cdn.tinycast.dev`, and reference them
as `` `${site.cdn}/<name>` ``. The bucket is the only copy, and the upload needs Cloudflare
credentials (`wrangler login`). A new file extension also needs its content type added to
`Scripts/upload-website-media.sh`.

## Deploy

Open **Actions** → **Publish tinycast.dev** → **Run workflow** on `main`. Choose a runner to build
and publish the site to Cloudflare. Each stable Tinycast release also starts this workflow with
the same runner choice. Merging a website change alone does not deploy it.

The build reads the latest version, changelog and GitHub star count using CI’s `GITHUB_TOKEN`,
so they refresh with each deployment.

Run `npm run preview` to check the exported site at <http://localhost:8787>.
