/** Build of the page, its local server and the run of its unit and contract tests. */
import { fileURLToPath } from "node:url";
import { loadEnv } from "vite";
import { defineConfig } from "vitest/config";

const REPOSITORY_ROOT = fileURLToPath(new URL("..", import.meta.url));

// The only names read from the environment and from .env, so that no secret of
// that file can reach the page.
const PAGE_VALUES = [
  "PAGE_BASE_URL",
  "PAGE_AUTHOR_NAME",
  "PAGE_LINKEDIN_URL",
  "PAGE_GITHUB_URL",
  "PAGE_VISITS_TOKEN",
];

export default defineConfig(({ command, mode }) => {
  const values = loadEnv(mode, REPOSITORY_ROOT, PAGE_VALUES);
  // Vitest loads this file as a server too, and needs no data.
  const isLocalServer = command === "serve" && mode !== "test";

  if (isLocalServer && !values.PAGE_BASE_URL) {
    throw new Error(
      "PAGE_BASE_URL is missing: set it in the .env of the repository's root, " +
        "as .env.example explains. The local server takes the data from there.",
    );
  }

  return {
    build: {
      outDir: "dist",
      // A file inlined as a data: address is forbidden by the security policy.
      assetsInlineLimit: 0,
    },
    server: isLocalServer
      ? {
          proxy: {
            "/latest-station-count.json": {
              target: values.PAGE_BASE_URL,
              changeOrigin: true,
            },
          },
        }
      : undefined,
    test: {
      include: ["test/unit/**/*.test.ts", "test/contract/**/*.test.ts"],
      environment: "node",
    },
  };
});
