// Integration tests of the smoke test: `runSmokeTest` and `main` run whole, request signing
// included, against a `fetch` stand-in that answers from R2's recorded responses, with no
// network and on a fake clock.
import { readFileSync } from "node:fs";
import { gzipSync } from "node:zlib";
import { describe, expect, it } from "vitest";

import { main, runSmokeTest } from "../../../scripts/smoke-test.js";
import { SOURCES } from "../../../src/sources.js";
import { rawKey } from "../../../src/storage.js";

const FIXTURES = new URL("../../fixtures/", import.meta.url);
const fixture = (path) => readFileSync(new URL(path, FIXTURES), "utf8");

const PASS_LOG = fixture("r2/pass-log.jsonl");
const NOT_FOUND = fixture("r2/not-found.xml");
/** The keys of the recorded listing, in the order listed. */
const LISTED = [...fixture("r2/list-logs.xml").matchAll(/<Key>([^<]*)<\/Key>/g)].map((match) => match[1]);
/** The key of the recorded pass's log. */
const LOG_KEY = LISTED[0];

const EVENTS = PASS_LOG.trim()
  .split("\n")
  .map((line) => JSON.parse(line));
/** The deployed version and the run ID of its pass, as the recorded log has them. */
const { version: VERSION, run_id: RUN_ID } = EVENTS[0];
const PREVIOUS_VERSION = "00000000-0000-0000-0000-000000000000";

/** One second after the key the recorded listing starts after. */
const T0 = new Date("2026-12-08T23:57:00Z");
/** `wrangler deploy` returning, late enough for the deadline to fall past midnight UTC. */
const T1 = new Date("2026-12-08T23:58:20Z");
/** The second cron minute after `T1`, plus `graceMs`. */
const DEADLINE = new Date("2026-12-09T00:00:05Z");
const LIMITS = Object.freeze({ pollMs: 30_000, graceMs: 5_000, readTimeoutMs: 20 });

const ENV = Object.freeze({
  CLOUDFLARE_ACCOUNT_ID: "test-account",
  CAPTURE_SMOKE_R2_ACCESS_KEY_ID: "test-key-id",
  CAPTURE_SMOKE_R2_SECRET_ACCESS_KEY: "test-secret",
});

const INPUT = Object.freeze({
  version: VERSION,
  t0: T0,
  t1: T1,
  accountId: ENV.CLOUDFLARE_ACCOUNT_ID,
  accessKeyId: ENV.CAPTURE_SMOKE_R2_ACCESS_KEY_ID,
  secretAccessKey: ENV.CAPTURE_SMOKE_R2_SECRET_ACCESS_KEY,
});

const ARGV = Object.freeze(["--version", VERSION, "--t0", T0.toISOString(), "--t1", T1.toISOString()]);

/** Every dynamic feed of every source, as `{ system, feed }`. */
const DYNAMIC = SOURCES.flatMap((s) => s.dynamic.map((feed) => ({ system: s.id, feed })));
/** Raw key of each dynamic feed in the recorded pass → its fixture, gzipped. */
const OBJECTS = new Map(
  DYNAMIC.map(({ system, feed }) => [rawKey(system, feed, RUN_ID), gzipSync(fixture(`${system}/${feed}.json`))]),
);
const RAW_KEY = rawKey("ambici", "station_status", RUN_ID);

/** The recorded pass's log with each event changed by `edit`. */
const logWith = (edit) => EVENTS.map((event) => `${JSON.stringify(edit(event))}\n`).join("");

const PREVIOUS_LOG = logWith((event) => ({ ...event, version: PREVIOUS_VERSION }));

const isFreeBikes = (event) => event.system === "ambici" && event.feed === "free_bike_status";
const ONE_FEED_FAILED_LOG = logWith((event) => (isFreeBikes(event) ? { ...event, event: "feed_failed" } : event));

/**
 * A `fetch` stand-in for the bronze bucket that records every request. The first listed key
 * holds `log`, and the other listed keys a pass of the previous version.
 * @param {object} [bucket]
 * @param {string} [bucket.log]                  The first listed key's log
 * @param {Map<string, Uint8Array>} [bucket.objects] Raw objects by key
 * @param {() => string[]} [bucket.listed]       The log keys written so far
 * @param {Record<string, (init: RequestInit) => Promise<Response>>} [bucket.failing]
 *   Keys whose GET is answered by the function instead
 */
function fakeR2({ log = PASS_LOG, objects = OBJECTS, listed = () => LISTED, failing = {} } = {}) {
  const requests = [];
  async function fetch(input, init) {
    const request = new Request(input, init);
    const url = new URL(request.url);
    const key = decodeURIComponent(url.pathname.slice("/bikesharing-bronze/".length));
    requests.push({ method: request.method, key, prefix: url.searchParams.get("prefix") });

    if (url.searchParams.get("list-type") === "2") {
      const prefix = url.searchParams.get("prefix");
      const after = url.searchParams.get("start-after");
      const keys = listed().filter((k) => k.startsWith(prefix) && k > after);
      const contents = keys.map((k) => `<Contents><Key>${k}</Key></Contents>`).join("");
      return new Response(`<ListBucketResult>${contents}</ListBucketResult>`);
    }
    if (failing[key]) return failing[key](init);
    if (LISTED.includes(key)) return new Response(key === LOG_KEY ? log : PREVIOUS_LOG);
    const object = objects.get(key);
    return object ? new Response(object) : new Response(NOT_FOUND, { status: 404 });
  }
  return { fetch, requests };
}

/** A clock that only moves when the code under test sleeps. */
function fakeClock() {
  let time = T1.getTime();
  return {
    now: () => new Date(time),
    sleep: async (ms) => {
      time += ms;
    },
  };
}

const run = (r2 = fakeR2(), clock = fakeClock()) => runSmokeTest(INPUT, { fetch: r2.fetch, ...clock, limits: LIMITS });

/** Runs the command line, returning its exit status and the lines it wrote. */
async function runMain({ argv = ARGV, env = ENV, r2 = fakeR2() } = {}) {
  const out = [];
  const err = [];
  const io = { argv: [...argv], env, stdout: (line) => out.push(line), stderr: (line) => err.push(line) };
  const status = await main(io, { fetch: r2.fetch, ...fakeClock(), limits: LIMITS });
  return { status, out, err };
}

describe("runSmokeTest", () => {
  // Verifies d013 R24
  it("passes with no unchecked feed when every dynamic feed is captured and its object is sound", async () => {
    expect(await run()).toEqual({ ok: true, runId: RUN_ID, unchecked: [] });
  });

  // Verifies d013 R10
  it("passes with the failed feed unchecked when one dynamic feed was not captured", async () => {
    expect(await run(fakeR2({ log: ONE_FEED_FAILED_LOG }))).toEqual({
      ok: true,
      runId: RUN_ID,
      unchecked: [{ system: "ambici", feed: "free_bike_status" }],
    });
  });

  // Verifies d013 R7
  it("finds a pass whose log is written after a later pass's, reading each log once", async () => {
    let listings = 0;
    const r2 = fakeR2({ listed: () => (++listings === 1 ? LISTED.slice(1) : LISTED) });

    expect(await run(r2)).toMatchObject({ ok: true, runId: RUN_ID });
    expect(r2.requests.filter((request) => LISTED.includes(request.key)).map((request) => request.key)).toEqual([
      LISTED[1],
      LISTED[2],
      LISTED[0],
    ]);
  });

  // Verifies d013 R7
  // Verifies d013 R11
  it("fails at the deadline when no log of the version appears, listing the next day once past midnight", async () => {
    const r2 = fakeR2({ log: PREVIOUS_LOG });
    const clock = fakeClock();

    expect(await run(r2, clock)).toEqual({ ok: false, check: `no pass of version ${VERSION} by the deadline` });
    expect(clock.now() >= DEADLINE).toBe(true);
    expect(clock.now().getTime()).toBeLessThan(DEADLINE.getTime() + LIMITS.pollMs);
    expect(r2.requests.map((request) => request.prefix)).toContain("logs/date=2026-12-09/");
  });

  // Verifies d013 R11
  it("fails when the pass captured no dynamic feed", async () => {
    const log = logWith((event) => ({ ...event, event: "feed_failed" }));

    expect(await run(fakeR2({ log }))).toEqual({ ok: false, check: "no feed captured" });
  });

  // Verifies d013 R11
  it("fails when a captured feed was recompressed", async () => {
    const log = logWith((event) => (isFreeBikes(event) ? { ...event, recompressed: true } : event));

    expect(await run(fakeR2({ log }))).toEqual({
      ok: false,
      check: "recompressed not false on ambici/free_bike_status",
    });
  });

  // Verifies d013 R8
  // Verifies d013 R11
  it("fails when a captured feed has no object under raw/", async () => {
    const objects = new Map(OBJECTS);
    objects.delete(RAW_KEY);

    expect(await run(fakeR2({ objects }))).toEqual({ ok: false, check: `object missing: ${RAW_KEY}` });
  });

  // Verifies d013 R8
  // Verifies d013 R11
  it("fails when a captured feed's object is not gzip", async () => {
    const objects = new Map(OBJECTS).set(RAW_KEY, new TextEncoder().encode("{}"));

    expect(await run(fakeR2({ objects }))).toEqual({ ok: false, check: `object fails the gzip check: ${RAW_KEY}` });
  });

  // Verifies d013 R11
  it("fails naming the key when a read throws", async () => {
    const failing = {
      [RAW_KEY]: async () => {
        throw new TypeError("fetch failed");
      },
    };

    expect(await run(fakeR2({ failing }))).toEqual({ ok: false, check: `read of ${RAW_KEY} failed: TypeError` });
  });

  // Verifies d013 R11
  it("fails naming the key when a read is not answered within the timeout", async () => {
    const failing = {
      [LOG_KEY]: ({ signal }) =>
        new Promise((_, reject) => signal.addEventListener("abort", () => reject(signal.reason))),
    };

    expect(await run(fakeR2({ failing }))).toEqual({ ok: false, check: `read of ${LOG_KEY} failed: timed out` });
  });

  // Verifies d013 R11
  it("fails naming the key when a read is answered with an error status", async () => {
    const failing = { [LOG_KEY]: async () => new Response("denied", { status: 403 }) };

    expect(await run(fakeR2({ failing }))).toEqual({ ok: false, check: `read of ${LOG_KEY} failed: HTTP 403` });
  });

  // Verifies d013 R11
  it("fails naming the key when a log is not JSON Lines", async () => {
    expect(await run(fakeR2({ log: "<html>\n" }))).toEqual({
      ok: false,
      check: `read of ${LOG_KEY} failed: invalid log`,
    });
  });

  // Verifies d013 R15
  it("sends only GET requests", async () => {
    const r2 = fakeR2();

    await run(r2);

    // A listing, the pass's log and one object per dynamic feed.
    expect(r2.requests.map((request) => request.method)).toEqual(Array(2 + DYNAMIC.length).fill("GET"));
  });
});

describe("main", () => {
  // Verifies d013 R24
  it("writes the checked pass and nothing to standard error, exiting with 0", async () => {
    expect(await runMain()).toEqual({
      status: 0,
      out: [`ok: pass ${RUN_ID} of version ${VERSION} checked`],
      err: [],
    });
  });

  // Verifies d013 R10
  it("warns naming the unchecked feeds, exiting with 0", async () => {
    expect(await runMain({ r2: fakeR2({ log: ONE_FEED_FAILED_LOG }) })).toEqual({
      status: 0,
      out: [`ok: pass ${RUN_ID} of version ${VERSION} checked`],
      err: ["warning: feeds not checked: ambici/free_bike_status"],
    });
  });

  // Verifies d013 R11
  it("names the failed check on standard error, exiting with 1", async () => {
    expect(await runMain({ r2: fakeR2({ objects: new Map() }) })).toEqual({
      status: 1,
      out: [],
      err: [`error: smoke test failed: object missing: ${RAW_KEY}`],
    });
  });

  it.each(["--version", "--t0", "--t1"])("exits with 2 naming the argument when %s is missing", async (name) => {
    const argv = ARGV.toSpliced(ARGV.indexOf(name), 2);

    expect(await runMain({ argv })).toEqual({ status: 2, out: [], err: [`error: missing ${name}`] });
  });

  it.each(Object.keys(ENV))("exits with 2 naming the variable when %s is empty", async (name) => {
    const env = { ...ENV, [name]: "" };

    expect(await runMain({ env })).toEqual({ status: 2, out: [], err: [`error: missing ${name}`] });
  });

  // A time with no zone would be read as local time, shifting the listings and the deadline.
  it.each([
    ["--t0", "yesterday"],
    ["--t1", "yesterday"],
    ["--t0", "2026-12-08T23:57:00"],
    ["--t1", "2026-12-08T23:58:20"],
  ])("exits with 2 naming the argument when %s is %s, not a UTC time", async (name, value) => {
    const argv = ARGV.with(ARGV.indexOf(name) + 1, value);

    expect(await runMain({ argv })).toEqual({
      status: 2,
      out: [],
      err: [`error: ${name} is not an ISO 8601 UTC time`],
    });
  });
});
