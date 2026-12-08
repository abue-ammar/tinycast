import { createMDX } from "fumadocs-mdx/next";

const withMDX = createMDX();

/** @type {import('next').NextConfig} */
const config = {
  // Cloudflare serves the exported files directly — there is no Node process behind this site.
  output: "export",
  // The Image Optimization API needs a server, which an export does not have.
  images: { unoptimized: true },
  // Emits /docs/palette/index.html, the only shape a static host can serve.
  trailingSlash: true,
  reactCompiler: true,
  turbopack: {
    // Fumadocs' own icons, drawn from the site's icon pack instead of lucide.
    resolveAlias: { "lucide-react": "./src/components/ui/fumadocs-icons.tsx" },
  },
};

export default withMDX(config);
