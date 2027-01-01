/** Browser tests: Chromium only, on the built page, served with its security headers. */
import { defineConfig, devices } from "@playwright/test";

const PAGE_URL = "http://localhost:8787";

export default defineConfig({
  testDir: "test/e2e",
  forbidOnly: Boolean(process.env.CI),
  use: {
    baseURL: PAGE_URL,
    trace: "retain-on-failure",
  },
  projects: [
    {
      name: "chromium",
      // The sample stations are at known points of a window of this size.
      use: { ...devices["Desktop Chrome"], viewport: { width: 1280, height: 720 } },
    },
  ],
  webServer: {
    command: "npx wrangler dev --port 8787",
    url: PAGE_URL,
    env: { WRANGLER_HIDE_BANNER: "true" },
    // A server left running could serve another build, such as the preview.
    reuseExistingServer: false,
  },
});
