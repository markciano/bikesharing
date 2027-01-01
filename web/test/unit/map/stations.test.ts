/** What the map draws for each station: its state, its ring and its numbers. */
import { describe, expect, it } from "vitest";
import type { Station, StationKey } from "../../../src/data/station-file.ts";
import { ringName, ringShare, stationState, toFeatures } from "../../../src/map/stations.ts";

const NOW = Date.UTC(2026, 9, 18, 12);

const station = (changes: Record<string, unknown> = {}): Station =>
  ({
    key: "bicing-1",
    system: "bicing",
    name: "Rambla",
    latitude: 41.39,
    longitude: 2.17,
    capacity: 20,
    has_plus_p: false,
    absent: false,
    num_vehicles_available: 3,
    num_docks_available: 17,
    is_renting: true,
    is_returning: true,
    is_frozen: false,
    captured_at: NOW,
    ...changes,
  }) as Station;

const counts = (bikes: number | null, docks: number | null): Station =>
  station({ num_vehicles_available: bikes, num_docks_available: docks });

const ABSENT = station({ absent: true, last_seen_at: NOW });

const features = (...stations: Station[]) =>
  toFeatures(new Map<StationKey, Station>(stations.map((s) => [s.key, s]))).features;

// Verifies d018 R6
// Verifies d018 R9
describe("stationState", () => {
  it.each([
    ["empty with no bikes", counts(0, 20), "empty"],
    ["full with no free docks", counts(20, 0), "full"],
    ["other with both bikes and free docks", counts(3, 17), "other"],
    ["off when it does not rent", station({ is_renting: false }), "off"],
    ["off when it does not accept bikes", station({ is_returning: false }), "off"],
    ["off when its bikes are unknown", counts(null, 17), "off"],
    ["off when its free docks are unknown", counts(3, null), "off"],
    ["off when bikes and free docks are both zero", counts(0, 0), "off"],
  ])("is %s", (_case, given, expected) => {
    expect(stationState(given)).toBe(expected);
  });

  // Verifies d018 R41
  it("is off when the station is absent from the latest capture", () => {
    expect(stationState(ABSENT)).toBe("off");
  });
});

// Verifies d018 R4
describe("ringShare", () => {
  it.each([
    ["rounds the bikes' part to 5%", counts(1, 2), 35],
    ["keeps a visible part for one bike among many free docks", counts(1, 99), 5],
    ["keeps a visible part for one free dock among many bikes", counts(99, 1), 95],
    ["is 0 with no bikes", counts(0, 20), 0],
    ["is 100 with no free docks", counts(20, 0), 100],
    ["does not use the capacity", station({ capacity: 40 }), 15],
  ])("%s", (_case, given, expected) => {
    expect(ringShare(given)).toBe(expected);
  });

  it("is null when the station is off", () => {
    expect(ringShare(counts(0, 0))).toBeNull();
  });
});

describe("ringName", () => {
  it("names the ring by its system and its share", () => {
    expect(ringName("ambici", 35)).toBe("ring-ambici-35");
  });

  it("names the ring of a station that is off by its system, whose initial it holds", () => {
    expect(ringName("ambici", null)).toBe("ring-ambici-off");
  });
});

// Verifies d018 R1
describe("toFeatures", () => {
  it("returns a point with what the layers read", () => {
    expect(features(station())).toEqual([
      {
        type: "Feature",
        geometry: { type: "Point", coordinates: [2.17, 41.39] },
        properties: {
          key: "bicing-1",
          system: "bicing",
          state: "other",
          ring: "ring-bicing-15",
          order: expect.any(Number),
          bikes: "3",
          docks: "17",
        },
      },
    ]);
  });

  it("gives an AMBici station the ring of its system", () => {
    const [feature] = features(station({ key: "ambici-1", system: "ambici" }));

    expect(feature?.properties.ring).toBe("ring-ambici-15");
  });

  it.each([
    ["the one further south", { latitude: 41.389 }],
    ["the one further east, at the same height", { longitude: 2.171 }],
    ["the one further south, even if it is as far to the west", { latitude: 41.389, longitude: 2.169 }],
  ])("puts in front, of two stations that overlap, %s", (_case, changes) => {
    const [behind, front] = features(station(), station({ key: "bicing-2", ...changes }));

    expect(front?.properties.order).toBeGreaterThan(behind?.properties.order as number);
  });

  it("includes an absent station", () => {
    expect(features(ABSENT)).toHaveLength(1);
  });

  it.each([
    ["latitude", { latitude: null }],
    ["longitude", { longitude: null }],
  ])("leaves out a station without %s", (_case, changes) => {
    expect(features(station(changes))).toEqual([]);
  });

  // Verifies d018 R42
  it("includes a station once its position arrives", () => {
    const without = features(station({ latitude: null, longitude: null }));
    const withPosition = features(station());

    expect([without.length, withPosition.length]).toEqual([0, 1]);
  });

  // Verifies d018 R9
  it("gives a station that is off the ring of off of its system and no numbers", () => {
    const [feature] = features(station({ is_renting: false }));

    expect(feature?.properties).toMatchObject({
      state: "off",
      ring: "ring-bicing-off",
      bikes: "",
      docks: "",
    });
  });
});
