import { defineConfig, type HeadConfig } from "vitepress";
import { fileURLToPath, URL } from "node:url";

const SITE_ORIGIN = "https://www.fontist.org";
const BASE_PATH = "/fontist/";
const DEFAULT_DESCRIPTION =
  "Fontist brings cross-platform font management to the command line for Windows, Linux, and macOS. Free and open source.";
const DEFAULT_OG_IMAGE = `${SITE_ORIGIN}/og-image.png`;

// Map a page's source path to its canonical public URL (origin + base + clean path).
function pathToUrl(relativePath: string): string {
  const bare = relativePath.replace(/\.md$/, "").replace(/\\/g, "/");
  if (bare === "index") return `${SITE_ORIGIN}${BASE_PATH}`;
  if (bare.endsWith("/index"))
    return `${SITE_ORIGIN}${BASE_PATH}${bare.slice(0, -6)}/`;
  return `${SITE_ORIGIN}${BASE_PATH}${bare}`;
}

// https://vitepress.dev/reference/site-config
export default defineConfig({
  lang: "en-US",

  // https://vitepress.dev/guide/routing#generating-clean-url
  cleanUrls: true,

  title: "Fontist",
  description:
    "Fontist brings cross-platform font management to the command line for Windows, Linux, and macOS. Free and open source.",

  lastUpdated: true,

  // https://vitepress.dev/reference/site-config#sitemap
  sitemap: {
    hostname: SITE_ORIGIN,
  },

  // Base path for deployment (e.g., /fontist/ for fontist.org/fontist/)
  base: process.env.BASE_PATH || "/fontist/",

  head: [
    [
      "link",
      { rel: "icon", type: "image/png", href: "/favicon-96x96.png", sizes: "96x96" },
    ],
    ["link", { rel: "icon", type: "image/svg+xml", href: "/favicon.svg" }],
    ["link", { rel: "shortcut icon", href: "/favicon.ico" }],
    [
      "link",
      { rel: "apple-touch-icon", sizes: "180x180", href: "/apple-touch-icon.png" },
    ],
    ["link", { rel: "manifest", href: "/site.webmanifest" }],
    ["meta", { property: "og:type", content: "website" }],
    ["link", { rel: "preconnect", href: "https://fonts.googleapis.com" }],
    ["link", { rel: "preconnect", href: "https://fonts.gstatic.com", crossorigin: "" }],
    [
      "link",
      {
        rel: "stylesheet",
        href: "https://fonts.googleapis.com/css2?family=Spectral:ital,opsz,wght@0,7..72,200..800;1,7..72,200..800&family=IBM+Plex+Mono:wght@400;500&family=IBM+Plex+Sans:wght@300;400;500;600&display=swap",
      },
    ],
  ],

  // Per-page og:* and twitter:* tags are derived from each page's frontmatter.
  // https://vitepress.dev/reference/site-config#transformhead
  transformHead(ctx) {
    const { pageData } = ctx;
    const url = pathToUrl(pageData.relativePath);
    const title = pageData.title || "Fontist";
    const description = pageData.description || DEFAULT_DESCRIPTION;
    const image = pageData.frontmatter.image || DEFAULT_OG_IMAGE;

    const tags: HeadConfig[] = [
      ["meta", { property: "og:title", content: title }],
      ["meta", { property: "og:description", content: description }],
      ["meta", { property: "og:url", content: url }],
      ["meta", { property: "og:image", content: image }],
      ["meta", { name: "twitter:card", content: "summary_large_image" }],
      ["meta", { name: "twitter:title", content: title }],
      ["meta", { name: "twitter:description", content: description }],
      ["meta", { name: "twitter:image", content: image }],
    ];

    return tags;
  },

  // https://vitepress.dev/reference/default-theme-config
  themeConfig: {
    logo: "/logo-full.svg",
    siteTitle: false,

    // Local search with MiniSearch
    search: {
      provider: "local",
      options: {
        detailedView: true,
        miniSearch: {
          searchOptions: {
            fuzzy: 0.2,
            prefix: true,
            boost: { title: 4, text: 2, titles: 1 },
          },
        },
      },
    },

    nav: [
      { text: "← Fontist.org", link: "https://www.fontist.org" },
      { text: "Guide", link: "/guide/" },
      { text: "CLI", link: "/cli/" },
      { text: "API", link: "/api/" },
      { text: "Formulas", link: "https://www.fontist.org/formulas/", target: "_self" },
      { text: "Fontisan", link: "https://www.fontist.org/fontisan/", target: "_self" },
    ],

    sidebar: {
      "/guide/": [
        {
          text: "Getting Started",
          items: [
            { text: "Introduction", link: "/guide/" },
            { text: "Installation", link: "/guide/installation" },
            { text: "Quick Start", link: "/guide/quick-start" },
          ],
        },
        {
          text: "Concepts",
          items: [
            { text: "Overview", link: "/guide/concepts/" },
            { text: "Fonts & Styles", link: "/guide/concepts/fonts" },
            { text: "Variable Fonts", link: "/guide/concepts/variable-fonts" },
            { text: "Formats & Containers", link: "/guide/concepts/formats" },
            { text: "Licenses", link: "/guide/concepts/licenses" },
            { text: "Requirements", link: "/guide/concepts/requirements" },
          ],
        },
        {
          text: "Learn More",
          collapsed: true,
          items: [
            { text: "How Fontist Works", link: "/guide/how-it-works" },
            { text: "Why Fontist?", link: "/guide/why" },
            { text: "Manifests", link: "/guide/manifests" },
            { text: "Formulas", link: "/guide/formulas" },
          ],
        },
        {
          text: "Guides",
          collapsed: true,
          items: [
            { text: "CI/CD Integration", link: "/guide/ci" },
            { text: "Compliance, Lockfiles & SBOMs", link: "/guide/compliance" },
            { text: "Font Archives", link: "/guide/archive" },
            { text: "Foundry Packages", link: "/guide/foundry" },
            { text: "Release Provenance", link: "/guide/provenance" },
            { text: "Fontconfig", link: "/guide/fontconfig" },
            { text: "Proxy Setup", link: "/guide/proxy" },
            {
              text: "Create a Formula",
              link: "https://www.fontist.org/formulas/guide/create-formula",
              target: "_self",
            },
          ],
        },
        {
          text: "Platforms",
          collapsed: true,
          items: [
            { text: "Overview", link: "/guide/platforms/" },
            { text: "macOS", link: "/guide/platforms/macos" },
            { text: "Windows", link: "/guide/platforms/windows" },
          ],
        },
        {
          text: "Maintainer Docs",
          collapsed: true,
          items: [
            { text: "Overview", link: "/guide/maintainer/" },
            { text: "Importing Fonts", link: "/guide/maintainer/import" },
          ],
        },
      ],
      "/cli/": [
        {
          text: "CLI Reference",
          items: [
            { text: "Overview", link: "/cli/" },
          ],
        },
        {
          text: "Core Commands",
          items: [
            { text: "install", link: "/cli/install" },
            { text: "uninstall", link: "/cli/uninstall" },
            { text: "list", link: "/cli/list" },
            { text: "status", link: "/cli/status" },
            { text: "update", link: "/cli/update" },
            { text: "version", link: "/cli/version" },
          ],
        },
        {
          text: "Subcommands",
          collapsed: true,
          items: [
            { text: "manifest", link: "/cli/manifest" },
            { text: "cache", link: "/cli/cache" },
            { text: "config", link: "/cli/config" },
            { text: "repo", link: "/cli/repo" },
            { text: "fontconfig", link: "/cli/fontconfig" },
            { text: "import", link: "/cli/import" },
            { text: "convert", link: "/cli/convert" },
            { text: "css", link: "/cli/css" },
            { text: "mcp", link: "/cli/mcp" },
            { text: "index", link: "/cli/index-cmd" },
            { text: "create-formula", link: "/cli/create-formula" },
            { text: "foundry", link: "/cli/foundry" },
            { text: "provenance", link: "/cli/provenance" },
            { text: "lock", link: "/cli/lock" },
            { text: "sbom", link: "/cli/sbom" },
            { text: "policy", link: "/cli/policy" },
          ],
        },
        {
          text: "Reference",
          collapsed: true,
          items: [
            { text: "Exit Codes", link: "/cli/exit-codes" },
          ],
        },
      ],
      "/api/": [
        {
          text: "API Reference",
          items: [
            { text: "Overview", link: "/api/" },
          ],
        },
        {
          text: "Classes",
          items: [
            { text: "Fontist::Font", link: "/api/font" },
            { text: "Fontist::Formula", link: "/api/formula" },
            { text: "Fontist::Manifest", link: "/api/manifest" },
            { text: "Fontist::ScopedFonts", link: "/api/scoped-fonts" },
            { text: "Fontist::Discovery", link: "/api/discovery" },
            { text: "Fontist::Fontconfig", link: "/api/fontconfig" },
            { text: "Compliance", link: "/api/compliance" },
          ],
        },
        {
          text: "Errors",
          collapsed: true,
          items: [
            { text: "Fontist::Errors", link: "/api/errors" },
          ],
        },
      ],
    },

    socialLinks: [
      { icon: "github", link: "https://github.com/fontist/fontist" },
    ],

    footer: {
      message: `Fontist is <a href="https://www.ribose.com/">riboseopen</a>`,
      copyright: `Copyright &copy; 2026 Ribose Group Inc. All rights reserved.`,
    },
  },
});
