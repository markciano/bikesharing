/** When the page asks for the stations' file, and what it reports of each request. */
import { readFileSync } from "node:fs";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { createClock } from "../../../src/data/age.ts";
import { type RequestTimes, startRequests } from "../../../src/data/request.ts";

const TIMES: RequestTimes = { pollMs: 100, retryMs: 30, timeoutMs: 20 };
const URL_OF_FILE = "/stations.json";
const FILE = readFileSync(new URL("../../fixtures/stations.json", import.meta.url), "utf8");
const SERVER_DATE = "Sun, 18 Oct 2026 12:00:00 GMT";
const SERVER_NOW = Date.UTC(2026, 9, 18, 12);

const goodFile = () => new Response(FILE);
const errorStatus = () => new Response(FILE, { status: 503 });
const damagedFile = () => new Response("{");

/** Lets the time pass, and the code run with what arrived meanwhile. */
const pass = (ms: number) => vi.advanceTimersByTimeAsync(ms);

/** Starts the requests with a tab and a server that the test controls. */
function start({ visible = true } = {}) {
  const sent: {
    url: string;
    signal: AbortSignal | null | undefined;
    resolve: (response: Response) => void;
    reject: (error: Error) => void;
  }[] = [];
  let changed = () => {};
  const clock = createClock(() => Date.now());
  const onArrived = vi.fn();
  const onFailed = vi.fn();

  startRequests({
    url: URL_OF_FILE,
    times: TIMES,
    clock,
    tab: {
      isVisible: () => visible,
      onChange: (listener) => {
        changed = listener;
      },
    },
    send: (url, { signal }) =>
      new Promise((resolve, reject) => {
        signal?.addEventListener("abort", () => reject(new Error("aborted")));
        sent.push({ url, signal, resolve, reject });
      }),
    onArrived,
    onFailed,
  });

  const setVisible = (value: boolean) => {
    visible = value;
    changed();
  };
  return {
    sent,
    clock,
    onArrived,
    onFailed,
    hide: () => setVisible(false),
    show: () => setVisible(true),
    /** Answers the latest request. */
    answer: async (response: Response) => {
      sent.at(-1)?.resolve(response);
      await pass(0);
    },
    /** Breaks the connection of the latest request. */
    disconnect: async () => {
      sent.at(-1)?.reject(new TypeError("Failed to fetch"));
      await pass(0);
    },
  };
}

beforeEach(() => {
  vi.useFakeTimers();
});

afterEach(() => {
  vi.useRealTimers();
});

describe("startRequests, with the tab visible", () => {
  // Verifies d018 R25
  it("asks at once, and again each pollMs after the previous request ends", async () => {
    const page = start();
    expect(page.sent.map((request) => request.url)).toEqual([URL_OF_FILE]);

    await pass(10);
    await page.answer(goodFile());
    await pass(TIMES.pollMs - 1);
    expect(page.sent).toHaveLength(1);

    await pass(1);
    expect(page.sent).toHaveLength(2);
    expect(page.onArrived).toHaveBeenCalledTimes(1);
    expect(page.onArrived.mock.calls[0]?.[0].size).toBeGreaterThan(0);
    expect(page.onFailed).not.toHaveBeenCalled();
  });

  // Verifies d018 R36
  it("tries again each retryMs until the first file arrives", async () => {
    const page = start();

    await page.answer(errorStatus());
    await pass(TIMES.retryMs - 1);
    expect(page.sent).toHaveLength(1);
    await pass(1);
    expect(page.sent).toHaveLength(2);

    await page.answer(errorStatus());
    await pass(TIMES.retryMs);
    expect(page.sent).toHaveLength(3);
  });

  it("waits pollMs after a failure once the page has data", async () => {
    const page = start();
    await page.answer(goodFile());
    await pass(TIMES.pollMs);

    await page.answer(errorStatus());
    await pass(TIMES.pollMs - 1);
    expect(page.sent).toHaveLength(2);

    await pass(1);
    expect(page.sent).toHaveLength(3);
  });
});

describe("startRequests, with the tab hidden", () => {
  // Verifies d018 R25
  it("does not ask while the tab is hidden, and asks at once when it returns", async () => {
    const page = start();
    await page.answer(goodFile());

    page.hide();
    await pass(TIMES.pollMs * 3);
    expect(page.sent).toHaveLength(1);

    page.show();
    expect(page.sent).toHaveLength(2);
  });

  // Verifies d018 R36
  it("does not try again while the tab is hidden, with no data yet", async () => {
    const page = start();
    await page.answer(errorStatus());

    page.hide();
    await pass(TIMES.retryMs * 3);

    expect(page.sent).toHaveLength(1);
  });

  it("asks once in a tab opened in the background, and again when it is shown", async () => {
    const page = start({ visible: false });
    expect(page.sent).toHaveLength(1);

    await page.answer(goodFile());
    await pass(TIMES.pollMs * 3);
    expect(page.onArrived).toHaveBeenCalledTimes(1);
    expect(page.sent).toHaveLength(1);

    page.show();
    expect(page.sent).toHaveLength(2);
  });

  it("uses the result of a request that ends with the tab hidden", async () => {
    const page = start();

    page.hide();
    await page.answer(goodFile());
    await pass(TIMES.pollMs * 3);

    expect(page.onArrived).toHaveBeenCalledTimes(1);
    expect(page.sent).toHaveLength(1);
  });
});

describe("startRequests, when the tab returns with a request open", () => {
  // Verifies d018 R25
  it("waits for that request, and then asks each pollMs", async () => {
    const page = start();

    page.hide();
    page.show();
    expect(page.sent).toHaveLength(1);

    await page.answer(goodFile());
    await pass(TIMES.pollMs - 1);
    expect(page.sent).toHaveLength(1);
    await pass(1);
    expect(page.sent).toHaveLength(2);
  });

  // Verifies d018 R25
  it("repeats the request at once if it fails, only once", async () => {
    const page = start();
    await page.answer(goodFile());
    await pass(TIMES.pollMs);
    page.hide();
    page.show();

    await page.disconnect();
    expect(page.sent).toHaveLength(3);

    await page.disconnect();
    await pass(TIMES.pollMs - 1);
    expect(page.sent).toHaveLength(3);
    expect(page.onFailed).toHaveBeenCalledTimes(2);
  });

  it("does not repeat it if the tab is hidden again when it fails", async () => {
    const page = start();
    page.hide();
    page.show();
    page.hide();

    await page.disconnect();

    expect(page.sent).toHaveLength(1);
  });
});

describe("startRequests, when a request fails", () => {
  // Verifies d018 R36
  it.each([
    ["an error status", errorStatus],
    ["a damaged file", damagedFile],
  ])("reports %s once", async (_case, response) => {
    const page = start();

    await page.answer(response());

    expect(page.onFailed).toHaveBeenCalledTimes(1);
    expect(page.onArrived).not.toHaveBeenCalled();
  });

  // Verifies d018 R36
  it("reports a lost connection once", async () => {
    const page = start();

    await page.disconnect();

    expect(page.onFailed).toHaveBeenCalledTimes(1);
  });

  // Verifies d018 R36
  it("cancels and reports a request with no response in timeoutMs", async () => {
    const page = start();

    await pass(TIMES.timeoutMs - 1);
    expect(page.onFailed).not.toHaveBeenCalled();

    await pass(1);
    expect(page.sent[0]?.signal?.aborted).toBe(true);
    expect(page.onFailed).toHaveBeenCalledTimes(1);
  });

  // Verifies d018 R36
  it("cancels and reports a response that starts but is not complete in timeoutMs", async () => {
    const page = start();
    const signal = page.sent[0]?.signal;
    const body = new ReadableStream({
      start: (stream) => signal?.addEventListener("abort", () => stream.error(signal.reason)),
    });

    await page.answer(new Response(body));
    await pass(TIMES.timeoutMs - 1);
    expect(page.onFailed).not.toHaveBeenCalled();

    await pass(1);
    expect(page.onFailed).toHaveBeenCalledTimes(1);
  });
});

describe("startRequests, when the page fails to handle a result", () => {
  // Vitest fails the run on an unhandled error, and here that error is the expected result.
  const vitestListeners = process.listeners("unhandledRejection");
  const onUnhandled = vi.fn();

  beforeEach(() => {
    onUnhandled.mockClear();
    process.removeAllListeners("unhandledRejection");
    process.on("unhandledRejection", onUnhandled);
  });

  afterEach(() => {
    process.removeAllListeners("unhandledRejection");
    for (const listener of vitestListeners) process.on("unhandledRejection", listener);
  });

  // Verifies d018 R25
  it("asks again after pollMs, and lets the error reach the console", async () => {
    const page = start();
    const error = new Error("the map cannot redraw");
    page.onArrived.mockImplementation(() => {
      throw error;
    });

    await page.answer(goodFile());
    await pass(TIMES.pollMs);

    expect(page.sent).toHaveLength(2);
    expect(onUnhandled.mock.calls[0]?.[0]).toBe(error);
  });

  // Verifies d018 R36
  it("tries again after retryMs when reporting the failure fails", async () => {
    const page = start();
    page.onFailed.mockImplementation(() => {
      throw new Error("the title box cannot redraw");
    });

    await page.answer(errorStatus());
    await pass(TIMES.retryMs);

    expect(page.sent).toHaveLength(2);
  });
});

describe("startRequests and the clock", () => {
  // Verifies d018 R27
  it.each([
    ["a good response", 200],
    ["a response with an error status", 503],
  ])("corrects the clock with the Date of %s", async (_case, status) => {
    const page = start();

    await page.answer(new Response(FILE, { status, headers: { Date: SERVER_DATE } }));

    expect(page.clock.now()).toBe(SERVER_NOW);
  });

  // Verifies d018 R27
  it("discards a response read late, after the phone froze the page, and asks again", async () => {
    vi.setSystemTime(SERVER_NOW);
    const page = start();
    page.hide();
    // The device's time advances, but no timer runs while the page is frozen.
    vi.setSystemTime(SERVER_NOW + 3_600_000);
    page.show();

    await page.answer(new Response(FILE, { headers: { Date: SERVER_DATE } }));

    expect(page.clock.now()).toBe(SERVER_NOW + 3_600_000);
    expect(page.onArrived).not.toHaveBeenCalled();
    expect(page.onFailed).toHaveBeenCalledTimes(1);
    expect(page.sent).toHaveLength(2);
  });

  it("has corrected the clock when it reports the stations", async () => {
    const page = start();
    let nowAtArrival = 0;
    page.onArrived.mockImplementation(() => {
      nowAtArrival = page.clock.now();
    });

    await page.answer(new Response(FILE, { headers: { Date: SERVER_DATE } }));

    expect(nowAtArrival).toBe(SERVER_NOW);
  });
});
