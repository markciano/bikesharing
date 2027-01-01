/** The page accepts and rejects the shared cases of the stations' file that the pipeline publishes. */
import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { parseStationFile } from "../../src/data/station-file.ts";

interface Cases {
  readonly valid: readonly { name: string; file: unknown }[];
  readonly invalid: readonly { reason: string; file: unknown }[];
}

const cases: Cases = JSON.parse(
  readFileSync(new URL("../../../contracts/latest-station-count.json", import.meta.url), "utf8"),
);

// The page ignores a field it does not know, so that a later task can add one
// without breaking the published page, although the pipeline must not publish it.
const hasUnknownField = ({ reason }: { reason: string }) =>
  reason.startsWith("field outside the list");

// Verifies d018 R36
describe("parseStationFile with the shared cases", () => {
  it.each(cases.valid)("accepts a file with $name", ({ file }) => {
    expect(parseStationFile(JSON.stringify(file))).not.toBeNull();
  });

  it.each(cases.invalid.filter((c) => !hasUnknownField(c)))(
    "rejects a file with a $reason",
    ({ file }) => {
      expect(parseStationFile(JSON.stringify(file))).toBeNull();
    },
  );

  it.each(cases.invalid.filter(hasUnknownField))(
    "accepts a file although the contract forbids it: $reason",
    ({ file }) => {
      expect(parseStationFile(JSON.stringify(file))).not.toBeNull();
    },
  );
});
