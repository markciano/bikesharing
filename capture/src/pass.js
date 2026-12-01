// Runs one capture pass: each source's dynamic feeds and the extra fetch of the
// minute, the heartbeat, and the pass's log object, written whatever happened before
// (d004, Architecture).

import * as gbfs from "./adapters/gbfs.js";
import { LIMITS, fetchFeed, gunzipText } from "./fetch.js";
import { sendHeartbeat } from "./heartbeat.js";
import { readIndex, writeIndex } from "./index-state.js";
import { buildEvent, toLines, writeLog } from "./log.js";
import { sendLogs } from "./otlp.js";
import { extraFetch } from "./schedule.js";
import { SOURCES, requiredFeeds } from "./sources.js";
import { putOnce, rawKey, runIdOf } from "./storage.js";

/**
 * Each source `kind` → the adapter that validates its index, and the feed name its
 * index is stored under in `raw/`.
 * @type {Readonly<Record<string, { parseIndex: typeof gbfs.parseIndex, indexFeed: string }>>}
 */
const ADAPTERS = Object.freeze({
  gbfs: { parseIndex: gbfs.parseIndex, indexFeed: "gbfs" },
});

/**
 * @typedef {object} PassDeps
 * @property {R2Bucket} bucket
 * @property {string} heartbeatUrl
 * @property {string} otlpEndpoint `OTLP_ENDPOINT` variable
 * @property {string} otlpToken `OTLP_TOKEN` secret, never logged
 * @property {(promise: Promise<unknown>) => void} waitUntil `ctx.waitUntil`: keeps the copy running after the pass returns
 * @property {string} version
 * @property {readonly import("./sources.js").Source[]} [sources] Default `SOURCES`
 * @property {typeof LIMITS} [limits]      Default `LIMITS`
 * @property {() => Date} [now]            Default `() => new Date()`
 */

/**
 * The state one pass shares across its sources.
 * @typedef {object} Pass
 * @property {R2Bucket} bucket
 * @property {typeof LIMITS} limits
 * @property {string} runId
 * @property {Date} start
 * @property {(level: 'info' | 'warn' | 'error', event: string, fields: Record<string, unknown>) => void} log
 */

/**
 * `runId` comes from `now()` at the start; the extra fetch from `scheduledTime`.
 * An index refresh adopts a valid index only once stored under `raw/` and `state/`.
 * Sources run in parallel, and so do the fetches within a source. The log is written in
 * `finally`. Never throws.
 * @param {number} scheduledTime
 * @param {PassDeps} deps
 * @returns {Promise<void>}
 */
export async function runPass(scheduledTime, deps) {
  const { bucket, heartbeatUrl, otlpEndpoint, otlpToken, waitUntil, version, sources = SOURCES, limits = LIMITS, now = () => new Date() } = deps;
  const start = now();
  const runId = runIdOf(start);
  /** @type {Record<string, unknown>[]} */
  const events = [];
  const ctx = { runId, version };
  /** @type {Pass} */
  const pass = {
    bucket,
    limits,
    runId,
    start,
    log: (level, event, fields) => events.push(buildEvent(ctx, now(), level, event, fields)),
  };

  try {
    const extra = extraFetch(scheduledTime);
    const stored = await Promise.all(sources.map((source) => runSource(pass, source, extra)));
    if (extra?.type === "heartbeat") {
      // The signal means data is being stored, not only that the Worker ran, so it
      // is sent only when every dynamic feed of every source was stored
      // (d004 D10, Capture heartbeat).
      if (stored.every(Boolean)) await heartbeat(pass, heartbeatUrl);
    }
  } catch (err) {
    // Every step logs its own failures; this only keeps an unexpected error from
    // losing the pass's log (d004 D8, Capture failure behaviour).
    console.error(err);
  } finally {
    // Serialized once: the R2 log and the copy hold the same lines (d009, Sending the copy).
    const lines = toLines(events);
    await writeLog(bucket, runId, lines, limits);
    // After the log and the heartbeat, so the copy can never change either; the Worker
    // lives until it ends, but the pass does not wait for it (d009 D2, The copy to Grafana
    // never affects a run).
    try {
      waitUntil(copyToGrafana({ endpoint: otlpEndpoint, token: otlpToken }, lines, limits, ctx, now));
    } catch (err) {
      // The log is already written: a failure to hand over the copy must not fail the pass.
      console.error(err);
    }
  }
}

/**
 * Sends the pass's lines to Grafana. A failure goes to Workers Logs only, as the event
 * `otlp_send_failed` at `warn`, since the R2 log is already written. Never throws.
 * @param {import("./otlp.js").OtlpTarget} target
 * @param {string[]} lines
 * @param {typeof LIMITS} limits
 * @param {import("./log.js").LogContext} ctx
 * @param {() => Date} now
 * @returns {Promise<void>}
 */
async function copyToGrafana(target, lines, limits, ctx, now) {
  const failed = await sendLogs(target, lines, limits);
  if (failed) {
    const event = buildEvent(ctx, now(), "warn", "otlp_send_failed", { error_type: failed.errorType });
    console.log(JSON.stringify(event));
  }
}

/**
 * One source's part of the pass. A source with no valid index fetches only its index,
 * since its feed URLs are unknown (d004 D8, Capture failure behaviour).
 * @param {Pass} pass
 * @param {import("./sources.js").Source} source
 * @param {import("./schedule.js").ExtraFetch | null} extra
 * @returns {Promise<boolean>} Whether every dynamic feed of the source was stored
 */
async function runSource(pass, source, extra) {
  const index = await readIndex(pass.bucket, source.id);
  if (!index) {
    await refreshIndex(pass, source);
    return false;
  }

  const ownExtra = extra && extra.type !== "heartbeat" && extra.source === source.id ? extra : null;
  const [dynamic] = await Promise.all([
    Promise.all(source.dynamic.map((feed) => captureFeed(pass, source, feed, index.feeds[feed]))),
    ownExtra?.type === "index" ? refreshIndex(pass, source) : null,
    ownExtra?.type === "feed" ? captureFeed(pass, source, ownExtra.feed, index.feeds[ownExtra.feed]) : null,
  ]);
  return dynamic.every(Boolean);
}

/**
 * Fetches one feed and stores its response under `raw/`.
 * @param {Pass} pass
 * @param {import("./sources.js").Source} source
 * @param {string} feed
 * @param {string} url From the source's index in `state/`
 * @returns {Promise<boolean>} Whether the response was stored
 */
async function captureFeed(pass, source, feed, url) {
  const fetched = await fetchSource(pass, source, url, feed);
  if (!fetched.ok) {
    pass.log("error", "feed_failed", { system: source.id, feed, ...failedFields(fetched, 0) });
    return false;
  }

  const put = await putOnce(pass.bucket, rawKey(source.id, feed, pass.runId), fetched.body, pass.limits);
  if (!put.ok) {
    pass.log("error", "feed_failed", { system: source.id, feed, ...writeFailedFields(fetched, put) });
    return false;
  }
  pass.log("info", "feed_captured", {
    system: source.id,
    feed,
    status: fetched.status,
    latency_ms: fetched.latencyMs,
    bytes: fetched.body.byteLength,
    write_attempts: put.write_attempts,
    recompressed: fetched.recompressed,
  });
  return true;
}

/**
 * Fetches the source's index, stores it under `raw/` whether or not it is valid, and
 * adopts it only once it is valid and also stored under `state/`, so the index in use
 * is always in bronze; otherwise the last valid index stays in use (d004, Index state).
 * @param {Pass} pass
 * @param {import("./sources.js").Source} source
 * @returns {Promise<void>}
 */
async function refreshIndex(pass, source) {
  const adapter = ADAPTERS[source.kind];
  const reject = (fields) => pass.log("error", "index_rejected", { system: source.id, ...fields });

  const fetched = await fetchSource(pass, source, source.indexUrl, null);
  if (!fetched.ok) return reject(failedFields(fetched, 0));

  // Bronze keeps every response captured, so an invalid index is stored too, before
  // it is validated (d004 D5, Hourly index refresh).
  const put = await putOnce(pass.bucket, rawKey(source.id, adapter.indexFeed, pass.runId), fetched.body, pass.limits);
  if (!put.ok) return reject(writeFailedFields(fetched, put));

  const response = { status: fetched.status, latency_ms: fetched.latencyMs, write_attempts: put.write_attempts };
  const text = await gunzipText(fetched.body, pass.limits.maxBytes);
  if (!text.ok) return reject({ ...response, error_type: text.errorType, error: text.error });
  const parsed = adapter.parseIndex(text.text, requiredFeeds(source));
  if (!parsed.ok) return reject({ ...response, error_type: "invalid_index", error: parsed.error });

  const state = await writeIndex(pass.bucket, source.id, { refreshed_at: isoSeconds(pass.start), feeds: parsed.feeds }, pass.limits);
  if (!state.ok) return reject(writeFailedFields(fetched, state));

  pass.log("info", "index_refreshed", {
    system: source.id,
    status: fetched.status,
    latency_ms: fetched.latencyMs,
    bytes: fetched.body.byteLength,
    write_attempts: put.write_attempts,
    recompressed: fetched.recompressed,
    unknown_feeds: parsed.unknownFeeds,
  });
}

/**
 * Fetches one of the source's URLs, retrying a 403 once where the source says so
 * (ADR-0039, Retry a 403 only on sources where it is shown to be transient). Each retry
 * is logged as `fetch_retried` before the wait, at `warn` since it does not affect
 * the data; the caller logs the outcome (d006 D4, A retry is logged as its own event).
 * @param {Pass} pass
 * @param {import("./sources.js").Source} source
 * @param {string} url
 * @param {string | null} feed Null for the source's index
 * @returns {Promise<import("./fetch.js").FetchOk | import("./fetch.js").FetchFailed>}
 */
function fetchSource(pass, source, url, feed) {
  return fetchFeed(url, pass.limits, {
    retryOn403: source.retryOn403,
    onRetry: (retried) =>
      pass.log("warn", "fetch_retried", {
        system: source.id,
        feed,
        status: retried.status,
        latency_ms: retried.latencyMs,
        headers: retried.headers,
        body: retried.body,
      }),
  });
}

/**
 * Sends the heartbeat. A failed signal does not affect the data, so it is logged at
 * `warn` (d004 D10, Capture heartbeat).
 * @param {Pass} pass
 * @param {string} url
 * @returns {Promise<void>}
 */
async function heartbeat(pass, url) {
  const result = await sendHeartbeat(url, pass.limits);
  if (result.ok) {
    pass.log("info", "heartbeat_sent", { status: result.status, latency_ms: result.latencyMs });
    return;
  }
  pass.log("warn", "heartbeat_failed", {
    status: result.status,
    latency_ms: result.latencyMs,
    error_type: result.errorType,
    error: result.error,
  });
}

/**
 * The fields of a failed source fetch, in the order of the failure events.
 * @param {import("./fetch.js").FetchFailed} fetched
 * @param {number} writeAttempts Writes of the object tried
 */
function failedFields(fetched, writeAttempts) {
  return {
    status: fetched.status,
    latency_ms: fetched.latencyMs,
    write_attempts: writeAttempts,
    error_type: fetched.errorType,
    error: fetched.error,
  };
}

/**
 * The fields of a response fetched but not stored.
 * @param {import("./fetch.js").FetchOk} fetched
 * @param {{ write_attempts: number, error?: string }} put
 */
function writeFailedFields(fetched, put) {
  return {
    status: fetched.status,
    latency_ms: fetched.latencyMs,
    write_attempts: put.write_attempts,
    error_type: "write",
    error: put.error ?? "write failed",
  };
}

/** ISO 8601 UTC to the second, as `runId` truncates the start. @param {Date} date */
function isoSeconds(date) {
  return `${date.toISOString().slice(0, 19)}Z`;
}
