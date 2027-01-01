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

const STATIONS_FILE = "**/latest-station-count.json";

/** Holds a file back until the returned function is called. */
async function hold(page: Page, file: string): Promise<() => void> {
  let deliver = () => {};
  const delivery = new Promise<void>((resolve) => {
    deliver = resolve;
  });
  await page.route(file, async (route) => {
    await delivery;
    await route.fallback();
  });
  return deliver;
}

/** Delivers a file that was held back, and waits until the page has used it. */
async function deliverAndUse(page: Page, file: string, deliver: () => void): Promise<void> {
  const response = page.waitForResponse(file);
  deliver();
  await (await response).finished();
  // One more turn of the page, so that it has used the file.
  await page.evaluate(() => new Promise((resolve) => setTimeout(resolve)));
}

/** Takes the graphics memory of the map away, as a phone can do, until the returned function is called. */
async function loseGraphicsMemory(page: Page): Promise<() => Promise<void>> {
  const memory = await page.locator("canvas").evaluateHandle((canvas: HTMLCanvasElement) => {
    const extension = canvas.getContext("webgl2")?.getExtension("WEBGL_lose_context");
    if (!extension) throw new Error("The browser cannot simulate the loss");
    return extension;
  });
  await memory.evaluate((extension) => extension.loseContext());
  return () => memory.evaluate((extension) => extension.restoreContext());
}

// Journey 1. Verifies d018 R45, R48
test("the page opens and the stations appear once their file arrives", async ({ page, tileRequests }) => {
  const deliver = await hold(page, STATIONS_FILE);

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
  const deliver = await hold(page, STATIONS_FILE);
  await page.goto("/", { waitUntil: "domcontentloaded" });
  await expect.poll(() => tileRequests.length).toBeGreaterThan(0);

  const recover = await loseGraphicsMemory(page);
  await deliverAndUse(page, STATIONS_FILE, deliver);
  const requestsBefore = tileRequests.length;
  await recover();

  await expectStationsVisible(page);
  // The base map comes back too, so it asks for its tiles again.
  await expect.poll(() => tileRequests.length).toBeGreaterThan(requestsBefore);
});

for (const [name, file] of [
  ["the typeface of the rings", "**/*.woff2"],
  ["a logo", "**/logos/fgc.png"],
] as const) {
  test(`the map recovers when ${name} arrives while it has no graphics memory`, async ({ page, tileRequests }) => {
    const deliver = await hold(page, file);
    const request = page.waitForRequest(file);
    await page.goto("/", { waitUntil: "domcontentloaded" });
    await expectStationsVisible(page);
    await request;

    const recover = await loseGraphicsMemory(page);
    await deliverAndUse(page, file, deliver);
    const requestsBefore = tileRequests.length;
    await recover();

    // The map that comes back asks for its tiles again; a blank one asks for none.
    await expect.poll(() => tileRequests.length).toBeGreaterThan(requestsBefore);
  });
}

test("the numbers of the stations appear when the typeface of the rings never arrives", async ({ page }) => {
  await hold(page, "**/*.woff2");
  let isNumberDrawn = false;
  // Only the numbers use these letters, since the sample tiles of the base map are empty.
  page.on("request", (request) => {
    if (decodeURIComponent(request.url()).includes("/glyphs/Inter Bold/")) isNumberDrawn = true;
  });
  await page.goto("/", { waitUntil: "domcontentloaded" });
  await expectStationsVisible(page);

  // On bicing-1, which stays under the pointer while the map comes closer.
  await page.mouse.move(640, 360);
  await expect
    .poll(
      async () => {
        await page.mouse.wheel(0, -200);
        return isNumberDrawn;
      },
      // Longer than the page waits for the typeface.
      { timeout: 10_000 },
    )
    .toBe(true);
});

// Journey 6. Verifies d018 R38
test("the stations appear when the base map does not load", async ({ page }) => {
  await page.route(`${BASE_MAP_ORIGIN}/**`, (route) => route.abort());

  await page.goto("/");

  await expectStationsVisible(page);
});
