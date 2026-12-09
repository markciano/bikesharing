// Smoke test of a capture deployment: finds the first pass of a given version in bronze and
// checks it, reporting the result; it deploys and rolls back nothing (d013, Smoke test).
// This part holds the functional core: pure functions, with no I/O, so each one is tested
// on values.
import { gunzipSync } from "node:zlib";

import { SOURCES } from "../src/sources.js";
import { logKey, runIdOf } from "../src/storage.js";

/** @typedef {{ system: string, feed: string }} FeedRef */
/** @typedef {{ pollMs: number, graceMs: number, readTimeoutMs: number }} Limits */
/** @typedef {{ ok: true, runId: string, unchecked: FeedRef[] } | { ok: false, check: string }} SmokeResult */

/** Production limits: poll every 10 s, deadline 90 s after the second cron minute, 10 s per read. */
export const LIMITS = Object.freeze({ pollMs: 10_000, graceMs: 90_000, readTimeoutMs: 10_000 });

const MINUTE_MS = 60_000;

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
