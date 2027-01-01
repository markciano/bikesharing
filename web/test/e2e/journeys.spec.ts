/**
 * The main journeys of the visitor, on the built page. Every request to the data
 * and to the base map is answered with a sample file; a request to any other
 * server, or a violation of the security policy, fails the test.
 *
 * Points of the sample stations (`fixtures/stations.json`), in pixels of the
 * window of 1280 × 720. None is under a panel, the open card included.
 *
 * On the opening map, at zoom 12 and centred on 2.130, 41.395:
 *
 * | Point      | Station                                         |
 * |------------|-------------------------------------------------|
 * | 640, 360   | bicing-1, the centre of the map                 |
 * | 440, 260   | ambici-2                                        |
 * | 790, 510   | bicing-3                                        |
 * | 490, 560   | bicing-5, absent from the latest capture        |
 * | 300, 380   | bicing-11, ambici-12 and bicing-13, the group   |
 * | 840, 260   | none within 100 px                              |
 *
 * On the map of a link to bicing-11, at zoom 15.5 and centred in the part that
 * the card leaves free:
 *
 * | Point      | Station   |
 * |------------|-----------|
 * | 465, 360   | bicing-11 |
 * | 665, 360   | ambici-12 |
 * | 565, 533   | bicing-13 |
 *
 * ambici-4 has no position, so it is at no point.
 */
import { fileURLToPath } from "node:url";
import { test as base, expect, type Page, type Route } from "@playwright/test";

const BASE_MAP_ORIGIN = "https://tiles.openfreemap.org";

function fixturePath(name: string): string {
  return fileURLToPath(new URL(`../fixtures/${name}`, import.meta.url));
}

async function answerBaseMap(route: Route, path: string): Promise<void> {
  const headers = { "access-control-allow-origin": "*" };
  if (path === "/planet") {
    await route.fulfill({ path: fixturePath("base-map-tiles.json"), headers });
  } else {
    await route.fulfill({ status: 204, headers });
  }
}

/** The rules shared by every journey; `tileRequests` lists the tiles that the map asked for. */
const test = base.extend<{ tileRequests: string[] }>({
  tileRequests: [
    async ({ context, baseURL }, use) => {
      const tileRequests: string[] = [];
      const problems: string[] = [];

      await context.exposeFunction("reportViolation", (violation: string) => {
        problems.push(`Security policy violation: ${violation}`);
      });
      await context.addInitScript(() => {
        document.addEventListener("securitypolicyviolation", (event) => {
          const { reportViolation } = window as unknown as {
            reportViolation: (violation: string) => void;
          };
          reportViolation(`${event.effectiveDirective} ${event.blockedURI}`);
        });
      });

      await context.route("**/*", async (route) => {
        const url = new URL(route.request().url());
        if (url.origin === BASE_MAP_ORIGIN) {
          if (url.pathname.endsWith(".pbf")) tileRequests.push(url.pathname);
          await answerBaseMap(route, url.pathname);
        } else if (url.origin !== baseURL) {
          problems.push(`Request to another server: ${url.href}`);
          await route.abort();
        } else if (url.pathname === "/latest-station-count.json") {
          await route.fulfill({ path: fixturePath("stations.json") });
        } else {
          await route.continue();
        }
      });

      await use(tileRequests);

      expect(problems).toEqual([]);
    },
    { auto: true },
  ],
});

function countVisibleMarks(page: Page): Promise<number> {
  return page.evaluate(() => performance.getEntriesByName("stations-visible").length);
}

async function expectStationsVisible(page: Page): Promise<void> {
  // Asked from here, since a wait inside the page needs the `eval` that the policy forbids.
  await expect.poll(() => countVisibleMarks(page)).toBe(1);
}

/** Holds the stations' file back until the returned function is called. */
async function holdStations(page: Page): Promise<() => void> {
  let deliver = () => {};
  const delivery = new Promise<void>((resolve) => {
    deliver = resolve;
  });
  await page.route("**/latest-station-count.json", async (route) => {
    await delivery;
    await route.fallback();
  });
  return deliver;
}

// Journey 1. Verifies d018 R45, R48
test("the page opens and the stations appear once their file arrives", async ({ page, tileRequests }) => {
  const deliver = await holdStations(page);

  // The page does not finish loading while the file, which it announces, is held back.
  await page.goto("/", { waitUntil: "domcontentloaded" });
  // The worker of the map asks for the tiles, so it runs under the policy.
  await expect.poll(() => tileRequests.length).toBeGreaterThan(0);
  expect(await countVisibleMarks(page)).toBe(0);

  deliver();
  await expectStationsVisible(page);
});

// A phone can take the graphics memory of the map away while the page is in the background.
test("the stations that arrive while the map has no graphics memory appear on it when it recovers", async ({
  page,
  tileRequests,
}) => {
  const deliver = await holdStations(page);
  await page.goto("/", { waitUntil: "domcontentloaded" });
  await expect.poll(() => tileRequests.length).toBeGreaterThan(0);

  const memory = await page.locator("canvas").evaluateHandle((canvas: HTMLCanvasElement) => {
    const extension = canvas.getContext("webgl2")?.getExtension("WEBGL_lose_context");
    if (!extension) throw new Error("The browser cannot simulate the loss");
    return extension;
  });
  await memory.evaluate((extension) => extension.loseContext());
  const response = page.waitForResponse("**/latest-station-count.json");
  deliver();
  await (await response).finished();
  // One more turn of the page, so that it has used the file.
  await page.evaluate(() => new Promise((resolve) => setTimeout(resolve)));
  const requestsBefore = tileRequests.length;
  await memory.evaluate((extension) => extension.restoreContext());

  await expectStationsVisible(page);
  // The base map comes back too, so it asks for its tiles again.
  await expect.poll(() => tileRequests.length).toBeGreaterThan(requestsBefore);
});

// Journey 6. Verifies d018 R38
test("the stations appear when the base map does not load", async ({ page }) => {
  await page.route(`${BASE_MAP_ORIGIN}/**`, (route) => route.abort());

  await page.goto("/");

  await expectStationsVisible(page);
});
