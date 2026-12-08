import { fileURLToPath } from "node:url";

import remarkDocLinks, { REPOSITORY } from "./lib/links";

/**
 * The AnoShell documentation site.
 *
 * One build per version: main and dev are each deployed from their own branch
 * with DOCS_VERSION naming it. The header's switcher moves between the
 * deployments; NUXT_PUBLIC_DOCS_VERSIONS (JSON) replaces the list at runtime.
 *
 * DOCS_VERSION is read at build time, because links from a page into the
 * repository are resolved then and point at that branch's files.
 */
const version = process.env.DOCS_VERSION || "dev";

const versions = [
  { version: "main", label: "Stable", url: "https://anoshell.anorebel.net" },
  { version: "dev", label: "Development", url: "https://anoshell-dev.anorebel.net" },
];

export default defineNuxtConfig({
  extends: ["docus"],

  compatibilityDate: "2026-10-01",

  // Our server files import explicitly (nuxt/server, nitropack/runtime). experimental.nitroAutoImports
  // stays on: Docus is a layer, and its server/plugins/agent-discovery.ts (5.15.1) relies on it.

  site: {
    name: "AnoShell",
    url: versions.find((entry) => entry.version === version)?.url,
  },

  runtimeConfig: {
    public: {
      docs: { version, versions, repository: REPOSITORY },
    },
  },

  content: {
    build: {
      markdown: {
        remarkPlugins: {
          "anoshell-doc-links": { instance: remarkDocLinks, options: { branch: version } },
        },
      },
    },
  },

  // The clips' Video.js player (app/components/content/DocVideo.vue) is custom elements, not Vue components.
  vue: { compilerOptions: { isCustomElement: (tag) => tag === "video-player" || tag === "video-skin" } },

  // Icons named only in app.config strings aren't found by the scan; bundle them.
  icon: { clientBundle: { icons: ["lucide:book-open", "lucide:cpu", "lucide:files"] } },

  // Social images are drawn only while prerendering, which this site doesn't do.
  ogImage: { enabled: false },

  routeRules: {
    "/images/**": { headers: { "cache-control": "public, max-age=300, must-revalidate" } },
  },

  nitro: {
    /*
     * Rendered on request, not prerendered: a prerendered page would carry the
     * runtime config it was built with, and the versions list is given to the
     * container when it starts.
     */
    prerender: { crawlLinks: false, ignore: ["/"] },
    // The pages' screenshots and clips live in docs/images (so GitHub shows
    // them too); a page's `images/x.webp` resolves to /images/x.webp here.
    // The installer scripts, served by server/routes/{install.sh,i,uninstall.sh,u}.
    serverAssets: [{ baseName: "installer", dir: fileURLToPath(new URL("../anod/installer", import.meta.url)) }],
    publicAssets: [
      // Their names don't change when they're retaken, so no long-lived
      // "immutable" caching (a week-old copy hid a retaken clip): maxAge 0
      // and the routeRules header below, which revalidates after 5 minutes.
      { dir: fileURLToPath(new URL("../docs/images", import.meta.url)), baseURL: "/images", maxAge: 0 },
    ],
  },
});
