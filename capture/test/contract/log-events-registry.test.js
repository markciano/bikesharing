// Contract tests of the log events registry, capture's side: the registry is valid against
// its schema, and it holds exactly the events capture writes, read from its source code,
// so that a new event cannot be left out of a list. The registry is reference data that
// capture and the pipeline both read, so it has a schema and no vectors.
import { Validator } from "@cfworker/json-schema";
import { describe, expect, it } from "vitest";
import vectors from "../../../contracts/capture-logs.json";
import registry from "../../../contracts/log-events.registry.json";
import schema from "../../../contracts/log-events.schema.json";

const captureEvents = registry.events.filter((e) => e.component === "capture");

/** The text of every source module of capture, joined. */
const source = Object.values(import.meta.glob("../../src/**/*.js", { query: "?raw", import: "default", eager: true })).join("\n");

// An event is written by `pass.log(level, event, …)` or `buildEvent(ctx, ts, level, event, …)`,
// with its level and name as literals.
const LITERAL_CALL = /\b(pass\.log|buildEvent)\([^";]*?"(?:info|warn|error)",\s*"([^"]+)"/g;
const literalCalls = [...source.matchAll(LITERAL_CALL)];

describe("log events registry", () => {
  // Verifies d009 R25
  it("is valid against its schema", () => {
    const { valid, errors } = new Validator(schema, "2020-12").validate(registry);

    expect(errors).toEqual([]);
    expect(valid).toBe(true);
  });

  // Verifies d009 R25
  it("lists each pair of component and event once", () => {
    const pairs = registry.events.map((e) => `${e.component}/${e.event}`);

    expect(pairs.filter((p, i) => pairs.indexOf(p) !== i)).toEqual([]);
  });

  // Verifies d009 R25
  it("holds exactly the events capture's source code writes", () => {
    const written = new Set(literalCalls.map(([, , event]) => event));

    expect(new Set(captureEvents.map((e) => e.event))).toEqual(written);
  });

  // Verifies d009 R25
  it("can read the name of every event the source code writes", () => {
    // The only calls that pass a name on instead of writing it: the definition of
    // `buildEvent` and the function behind `pass.log`.
    const calls = source
      .replace("function buildEvent(", "")
      .replace("buildEvent(ctx, now(), level, event, fields)", "")
      .match(/\b(?:pass\.log|buildEvent)\(/g);

    expect(literalCalls.length).toBe(calls?.length);
  });

  // Verifies d009 R25
  it("has a valid capture log vector for each of its capture events", () => {
    const covered = new Set(vectors.valid.flatMap((v) => v.inputs.map((i) => i.event)));

    expect(captureEvents.map((e) => e.event).filter((event) => !covered.has(event))).toEqual([]);
  });

  // Verifies d009 R27
  it("registers each valid vector at one of the levels of its event", () => {
    const levels = new Map(captureEvents.map((e) => [e.event, e.levels]));
    const used = vectors.valid.flatMap((v) => v.inputs.map((i) => [i.event, i.level]));

    for (const [event, level] of used) {
      expect(levels.get(event), `levels of ${event}`).toContain(level);
    }
  });
});
