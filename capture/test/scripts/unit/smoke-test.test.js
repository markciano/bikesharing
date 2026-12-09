// Unit tests of the smoke test's pure functions: each one runs on values, with no I/O.
import { gzipSync } from "node:zlib";
import { describe, expect, it } from "vitest";

import { SOURCES } from "../../../src/sources.js";
import {
  checkLog,
  deadline,
  isGzip,
  isPassOf,
  listedKeys,
  logPrefixes,
  parseLog,
  startAfter,
} from "../../../scripts/smoke-test.js";

const VERSION = "11111111-2222-3333-4444-555555555555";

/** Every dynamic feed of every source, as `{ system, feed }`. */
const DYNAMIC = SOURCES.flatMap((s) => s.dynamic.map((feed) => ({ system: s.id, feed })));

/** A `feed_captured` event of `version`. */
const captured = ({ system, feed }, extra = {}) => ({
  event: "feed_captured",
  version: VERSION,
  system,
  feed,
  recompressed: false,
  ...extra,
});

describe("startAfter", () => {
  // Verifies d013 R7
  it("returns the log key of the second before t0", () => {
    expect(startAfter(new Date("2026-12-09T10:15:40.500Z"))).toBe("logs/date=2026-12-09/20261209T101539Z.jsonl");
  });

  // Verifies d013 R7
  it("crosses a minute boundary", () => {
    expect(startAfter(new Date("2026-12-09T10:16:00Z"))).toBe("logs/date=2026-12-09/20261209T101559Z.jsonl");
  });

  // Verifies d013 R7
  it("crosses a day boundary", () => {
    expect(startAfter(new Date("2026-12-10T00:00:00Z"))).toBe("logs/date=2026-12-09/20261209T235959Z.jsonl");
  });
});

describe("logPrefixes", () => {
  // Verifies d013 R7
  it("returns one day while now is still in the day of t0", () => {
    expect(logPrefixes(new Date("2026-12-09T23:58:00Z"), new Date("2026-12-09T23:59:59Z"))).toEqual([
      "logs/date=2026-12-09/",
    ]);
  });

  // Verifies d013 R7
  it("returns two days once now has crossed midnight UTC", () => {
    expect(logPrefixes(new Date("2026-12-09T23:58:00Z"), new Date("2026-12-10T00:00:10Z"))).toEqual([
      "logs/date=2026-12-09/",
      "logs/date=2026-12-10/",
    ]);
  });
});

describe("deadline", () => {
  // Verifies d013 R7
  it("is the second cron minute after a t1 on a minute boundary, plus the grace", () => {
    expect(deadline(new Date("2026-12-09T10:17:00Z"), 90_000)).toEqual(new Date("2026-12-09T10:20:30Z"));
  });

  // Verifies d013 R7
  it("is the same for a t1 inside that minute", () => {
    expect(deadline(new Date("2026-12-09T10:17:20Z"), 90_000)).toEqual(new Date("2026-12-09T10:20:30Z"));
  });
});

describe("listedKeys", () => {
  // Verifies d013 R7
  it("returns the keys of a ListObjectsV2 body in the order listed", () => {
    const xml =
      '<?xml version="1.0" encoding="UTF-8"?><ListBucketResult><Name>b</Name>' +
      "<Contents><Key>logs/date=2026-12-09/20261209T101600Z.jsonl</Key><Size>10</Size></Contents>" +
      "<Contents><Key>logs/date=2026-12-09/20261209T101700Z.jsonl</Key><Size>12</Size></Contents>" +
      "</ListBucketResult>";
    expect(listedKeys(xml)).toEqual([
      "logs/date=2026-12-09/20261209T101600Z.jsonl",
      "logs/date=2026-12-09/20261209T101700Z.jsonl",
    ]);
  });

  // Verifies d013 R7
  it("returns no keys for a body with none", () => {
    expect(listedKeys("<ListBucketResult><Name>b</Name><KeyCount>0</KeyCount></ListBucketResult>")).toEqual([]);
  });
});

describe("parseLog", () => {
  // Verifies d013 R9
  it("returns one event per JSON line and ignores a trailing newline", () => {
    expect(parseLog('{"event":"a"}\n{"event":"b"}\n')).toEqual([{ event: "a" }, { event: "b" }]);
  });
});

describe("isPassOf", () => {
  // Verifies d013 R9
  it("is true when every event carries the version", () => {
    expect(isPassOf([{ version: VERSION }, { version: VERSION }], VERSION)).toBe(true);
  });

  // Verifies d013 R9
  it("is false for a log of another version", () => {
    expect(isPassOf([{ version: "other" }, { version: "other" }], VERSION)).toBe(false);
  });

  // Verifies d013 R9
  it("is false when one event carries another version", () => {
    expect(isPassOf([{ version: VERSION }, { version: "other" }], VERSION)).toBe(false);
  });

  // Verifies d013 R9
  it("is false for a log with no events", () => {
    expect(isPassOf([], VERSION)).toBe(false);
  });
});

describe("checkLog", () => {
  // Verifies d013 R10
  it("checks every dynamic feed when all are captured", () => {
    const result = checkLog(DYNAMIC.map((f) => captured(f)));
    expect(result).toEqual({ checked: DYNAMIC, unchecked: [], failed: null });
  });

  // Verifies d013 R10
  it("leaves out a feed with feed_failed", () => {
    const [failedFeed, ...rest] = DYNAMIC;
    const events = [{ event: "feed_failed", version: VERSION, ...failedFeed }, ...rest.map((f) => captured(f))];
    const result = checkLog(events);
    expect(result.unchecked).toEqual([failedFeed]);
    expect(result.checked).toEqual(rest);
    expect(result.failed).toBeNull();
  });

  // Verifies d013 R10
  it("leaves out a feed with no event", () => {
    const [missing, ...rest] = DYNAMIC;
    const result = checkLog(rest.map((f) => captured(f)));
    expect(result.unchecked).toEqual([missing]);
    expect(result.failed).toBeNull();
  });

  // Verifies d013 R9
  it("fails when a captured feed has recompressed true", () => {
    const [first, ...rest] = DYNAMIC;
    const result = checkLog([captured(first, { recompressed: true }), ...rest.map((f) => captured(f))]);
    expect(result.failed).toContain(`${first.system}/${first.feed}`);
  });

  // Verifies d013 R9
  it("fails when a captured feed has no recompressed field", () => {
    const [first, ...rest] = DYNAMIC;
    const { recompressed, ...bare } = captured(first);
    const result = checkLog([bare, ...rest.map((f) => captured(f))]);
    expect(result.failed).toContain(`${first.system}/${first.feed}`);
  });

  // Verifies d013 R10
  it("ignores events of feeds that are not dynamic", () => {
    const result = checkLog([...DYNAMIC.map((f) => captured(f)), captured({ system: "bicing", feed: "system_hours" })]);
    expect(result.checked).toEqual(DYNAMIC);
  });
});

describe("isGzip", () => {
  const complete = gzipSync("{\"ok\":true}".repeat(100));

  // Verifies d013 R8
  it("is true for a complete stream", () => {
    expect(isGzip(complete)).toBe(true);
  });

  // Verifies d013 R8
  it("is false for a truncated stream whose header is intact", () => {
    expect(isGzip(complete.subarray(0, complete.length - 8))).toBe(false);
  });

  // Verifies d013 R8
  it("is false for plain bytes", () => {
    expect(isGzip(new TextEncoder().encode('{"ok":true}'))).toBe(false);
  });
});
