// Smoke test of a capture deployment: finds the first pass of a given version in bronze and
// checks it, reporting the result; it deploys and rolls back nothing (d013, Smoke test).
// A functional core of pure functions, each tested on values, and `runSmokeTest` and `main`,
// which receive `fetch`, the clock and the wait, so they are tested with no network.
import { realpathSync } from "node:fs";
import { setTimeout as sleep } from "node:timers/promises";
import { fileURLToPath } from "node:url";
import { parseArgs } from "node:util";
import { gunzipSync } from "node:zlib";
import { AwsClient } from "aws4fetch";

import { SOURCES } from "../src/sources.js";
import { logKey, rawKey, runIdOf } from "../src/storage.js";

/** @typedef {{ system: string, feed: string }} FeedRef */
/** @typedef {{ pollMs: number, graceMs: number, readTimeoutMs: number }} Limits */
/** @typedef {{ ok: true, runId: string, unchecked: FeedRef[] } | { ok: false, check: string }} SmokeResult */
/**
 * @typedef {{ version: string, t0: Date, t1: Date, accountId: string,
 *             accessKeyId: string, secretAccessKey: string }} SmokeInput
 */
/**
 * @typedef {{ fetch: typeof fetch, now: () => Date, sleep: (ms: number) => Promise<void>,
 *             limits: Limits }} Deps
 */

/** Production limits: poll every 10 s, deadline 90 s after the second cron minute, 10 s per read. */
export const LIMITS = Object.freeze({ pollMs: 10_000, graceMs: 90_000, readTimeoutMs: 10_000 });

const MINUTE_MS = 60_000;
const BUCKET = "bikesharing-bronze";
const ARGUMENTS = ["version", "t0", "t1"];
const VARIABLES = ["CLOUDFLARE_ACCOUNT_ID", "CAPTURE_SMOKE_R2_ACCESS_KEY_ID", "CAPTURE_SMOKE_R2_SECRET_ACCESS_KEY"];

/**
 * Key the listings start after: the log key of a pass started one second before `t0`, so a
 * pass started in `t0`'s own second is listed.
 * @param {Date} t0 UTC time taken just before `wrangler deploy` ran
 * @returns {string}
 */
export function startAfter(t0) {
  return logKey(runIdOf(new Date(t0.getTime() - 1_000)));
}

/**
 * Prefixes to list: the day of `t0`, and the next day once `now` has crossed midnight UTC.
 * @param {Date} t0
 * @param {Date} now
 * @returns {string[]} e.g. `["logs/date=2026-12-09/"]`
 */
export function logPrefixes(t0, now) {
  const day = (date) => date.toISOString().slice(0, 10);
  const prefixes = [`logs/date=${day(t0)}/`];
  if (day(now) > day(t0)) prefixes.push(`logs/date=${day(now)}/`);
  return prefixes;
}

/**
 * End of the wait: the second cron minute after `t1`, plus `graceMs`. The first minute after
 * `t1` may still run the previous version while the new one reaches Cloudflare's network.
 * @param {Date} t1 UTC time `wrangler deploy` returned
 * @param {number} graceMs
 * @returns {Date}
 */
export function deadline(t1, graceMs) {
  const minuteStart = Math.floor(t1.getTime() / MINUTE_MS) * MINUTE_MS;
  return new Date(minuteStart + 2 * MINUTE_MS + graceMs);
}

/**
 * Keys from a ListObjectsV2 response body, in the order listed.
 * @param {string} xml
 * @returns {string[]}
 */
export function listedKeys(xml) {
  const unescape = (text) =>
    text.replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, '"').replace(/&apos;/g, "'").replace(/&amp;/g, "&");
  return [...xml.matchAll(/<Key>([^<]*)<\/Key>/g)].map((match) => unescape(match[1]));
}

/**
 * Events of a pass log, one per JSON line.
 * @param {string} text
 * @returns {object[]}
 */
export function parseLog(text) {
  return text
    .split("\n")
    .filter((line) => line.trim() !== "")
    .map((line) => JSON.parse(line));
}

/**
 * Whether a log's events were written by `version`: a log with no events is no pass's.
 * @param {object[]} events
 * @param {string} version
 * @returns {boolean}
 */
export function isPassOf(events, version) {
  return events.length > 0 && events.every((event) => event.version === version);
}

/**
 * Splits the dynamic feeds of `SOURCES` by the pass's events: a feed with a `feed_captured`
 * event is checked; any other is unchecked (its fetch failed, or its source had no valid
 * index). A checked feed with `recompressed` not `false` fails the log's check.
 * @param {object[]} events
 * @returns {{ checked: FeedRef[], unchecked: FeedRef[], failed: string | null }}
 */
export function checkLog(events) {
  /** @type {FeedRef[]} */
  const checked = [];
  /** @type {FeedRef[]} */
  const unchecked = [];
  let failed = null;
  for (const source of SOURCES) {
    for (const feed of source.dynamic) {
      const event = events.find((e) => e.event === "feed_captured" && e.system === source.id && e.feed === feed);
      if (!event) {
        unchecked.push({ system: source.id, feed });
        continue;
      }
      checked.push({ system: source.id, feed });
      failed ??= event.recompressed === false ? null : `recompressed not false on ${source.id}/${feed}`;
    }
  }
  return { checked, unchecked, failed };
}

/**
 * Whether the bytes are a complete gzip stream, as `gunzip -t` checks. Not the header-only
 * check of `src/fetch.js`: the whole stream is decompressed.
 * @param {Uint8Array} bytes
 * @returns {boolean}
 */
export function isGzip(bytes) {
  try {
    gunzipSync(bytes);
    return true;
  } catch {
    return false;
  }
}

/** A check of the smoke test that did not pass; its message names it. */
class FailedCheck extends Error {}

/**
 * Reads of the bronze bucket through R2's S3-compatible API: signed GETs, each aborted
 * after `readTimeoutMs`. A read that does not succeed throws a {@link FailedCheck}.
 * @param {SmokeInput} input
 * @param {Deps} deps
 */
function bronzeReader({ accountId, accessKeyId, secretAccessKey }, { fetch, limits }) {
  const client = new AwsClient({ accessKeyId, secretAccessKey, service: "s3", region: "auto" });
  const bucketUrl = `https://${accountId}.r2.cloudflarestorage.com/${BUCKET}`;

  /**
   * @param {string} path      What follows the bucket's URL
   * @param {string} key       Names the read if it fails
   * @param {string} [missing] The failed check when the answer is 404
   * @returns {Promise<Uint8Array>}
   */
  async function get(path, key, missing) {
    let response;
    let body;
    try {
      // Signed here and sent by the injected fetch, since the client's own uses the global one.
      const request = await client.sign(`${bucketUrl}${path}`);
      response = await fetch(request, { signal: AbortSignal.timeout(limits.readTimeoutMs) });
      body = new Uint8Array(await response.arrayBuffer());
    } catch (error) {
      // Only the error's code or name: its message may quote a request header, and so a credential.
      const reason = error.name === "TimeoutError" ? "timed out" : (error.cause?.code ?? error.name);
      throw new FailedCheck(`read of ${key} failed: ${reason}`);
    }
    if (response.status === 404 && missing) throw new FailedCheck(missing);
    if (!response.ok) throw new FailedCheck(`read of ${key} failed: HTTP ${response.status}`);
    return body;
  }

  return {
    /**
     * Keys under `prefix` that sort after `after`.
     * @param {string} prefix
     * @param {string} after
     * @returns {Promise<string[]>}
     */
    async list(prefix, after) {
      const query = new URLSearchParams({ "list-type": "2", prefix, "start-after": after });
      return listedKeys(new TextDecoder().decode(await get(`?${query}`, prefix)));
    },
    /**
     * Events of the pass log at `key`.
     * @param {string} key
     * @returns {Promise<object[]>}
     */
    async log(key) {
      const text = new TextDecoder().decode(await get(`/${key}`, key));
      try {
        return parseLog(text);
      } catch {
        throw new FailedCheck(`read of ${key} failed: invalid log`);
      }
    },
    /**
     * Bytes of the raw object at `key`.
     * @param {string} key
     * @returns {Promise<Uint8Array>}
     */
    object: (key) => get(`/${key}`, key, `object missing: ${key}`),
  };
}

/**
 * Polls bronze until a log of `version` written after `t0` appears.
 * @param {ReturnType<typeof bronzeReader>} bronze
 * @param {SmokeInput} input
 * @param {Deps} deps
 * @returns {Promise<object[] | null>} the pass's events, or null at the deadline
 */
async function findPass(bronze, { version, t0, t1 }, { now, sleep, limits }) {
  const end = deadline(t1, limits.graceMs);
  const after = startAfter(t0);
  const read = new Set();
  for (;;) {
    // Taken before listing, so the last poll starts at the deadline or later.
    const polledAt = now();
    for (const prefix of logPrefixes(t0, polledAt)) {
      // Every poll lists from the same key, since a log's key is its pass's start and a
      // slow pass may write its log after a later pass has written its own.
      for (const key of await bronze.list(prefix, after)) {
        if (read.has(key)) continue;
        read.add(key);
        const events = await bronze.log(key);
        if (isPassOf(events, version)) return events;
      }
    }
    if (polledAt >= end) return null;
    await sleep(limits.pollMs);
  }
}

/**
 * Waits for the first pass of `version` started after `t0` and checks it: every checked feed's
 * object exists under `raw/` and passes `isGzip`, and at least one feed is checked.
 * A read that fails or exceeds `readTimeoutMs` fails the result, naming the key.
 * @param {SmokeInput} input
 * @param {Deps} deps
 * @returns {Promise<SmokeResult>}
 */
export async function runSmokeTest(input, deps) {
  try {
    const bronze = bronzeReader(input, deps);
    const events = await findPass(bronze, input, deps);
    if (!events) throw new FailedCheck(`no pass of version ${input.version} by the deadline`);

    const { checked, unchecked, failed } = checkLog(events);
    if (checked.length === 0) throw new FailedCheck("no feed captured");
    if (failed) throw new FailedCheck(failed);

    const runId = events[0].run_id;
    for (const { system, feed } of checked) {
      const key = rawKey(system, feed, runId);
      if (!isGzip(await bronze.object(key))) throw new FailedCheck(`object fails the gzip check: ${key}`);
    }
    return { ok: true, runId, unchecked };
  } catch (error) {
    if (error instanceof FailedCheck) return { ok: false, check: error.message };
    throw error;
  }
}

/**
 * The command line: parses `argv`, reads the credentials and the account's ID from `env`,
 * runs `runSmokeTest` and writes its result. Exit status: 0 when every check passes, with a
 * warning if some feeds were not checked; 1 when a check fails or bronze cannot be read;
 * 2 when an argument or a variable is missing, or `--t0` or `--t1` is not an ISO 8601 UTC time.
 * @param {{ argv: string[], env: Record<string, string | undefined>,
 *           stdout: (line: string) => void, stderr: (line: string) => void }} io
 * @param {Deps} deps
 * @returns {Promise<0 | 1 | 2>} the exit status
 */
export async function main({ argv, env, stdout, stderr }, deps) {
  /** @param {string} message @returns {2} */
  const usageError = (message) => {
    stderr(`error: ${message}`);
    return 2;
  };

  let values;
  try {
    const options = Object.fromEntries(ARGUMENTS.map((name) => [name, { type: /** @type {const} */ ("string") }]));
    ({ values } = parseArgs({ args: argv, options }));
  } catch (error) {
    return usageError(error.message);
  }
  const missing = [
    ...ARGUMENTS.filter((name) => !values[name]).map((name) => `--${name}`),
    ...VARIABLES.filter((name) => !env[name]),
  ];
  if (missing.length > 0) return usageError(`missing ${missing.join(", ")}`);

  // The `Z` is required: a time with no zone would be read as local time.
  const notUtc = ["t0", "t1"].find((name) => !values[name].endsWith("Z") || Number.isNaN(Date.parse(values[name])));
  if (notUtc) return usageError(`--${notUtc} is not an ISO 8601 UTC time`);
  const t0 = new Date(values.t0);
  const t1 = new Date(values.t1);

  const [accountId, accessKeyId, secretAccessKey] = VARIABLES.map((name) => env[name]);
  const result = await runSmokeTest({ version: values.version, t0, t1, accountId, accessKeyId, secretAccessKey }, deps);
  if (!result.ok) {
    stderr(`error: smoke test failed: ${result.check}`);
    return 1;
  }
  stdout(`ok: pass ${result.runId} of version ${values.version} checked`);
  if (result.unchecked.length > 0) {
    const feeds = result.unchecked.map(({ system, feed }) => `${system}/${feed}`).join(", ");
    stderr(`warning: feeds not checked: ${feeds}`);
  }
  return 0;
}

// Run only as a script, not when imported. Node resolves symlinks in `import.meta.url` but
// not in `argv[1]`, and a mismatch would exit with 0 having checked nothing.
if (process.argv[1] && realpathSync(process.argv[1]) === fileURLToPath(import.meta.url)) {
  process.exitCode = await main(
    {
      argv: process.argv.slice(2),
      env: process.env,
      stdout: (line) => console.log(line),
      stderr: (line) => console.error(line),
    },
    { fetch, now: () => new Date(), sleep: (ms) => sleep(ms), limits: LIMITS },
  );
}
