/** The server's time as the page keeps it, and when the data of a system is late. */
import { describe, expect, it } from "vitest";
import { createClock, LATE_AFTER_MS, systemTimes } from "../../../src/data/age.ts";
import type { Station, StationKey, System } from "../../../src/data/station-file.ts";

const NOW = Date.UTC(2026, 9, 18, 12);
const SERVER_DATE = "Sun, 18 Oct 2026 12:00:00 GMT";
const HOURS = 3 * 3_600_000;

const attributes = (system: System, id: string) => ({
  key: `${system}-${id}` as StationKey,
  system,
  name: "Rambla",
  latitude: 41.39,
  longitude: 2.17,
  capacity: 20,
  has_plus_p: false,
});

const present = (system: System, id: string, capturedAt: number): Station => ({
  ...attributes(system, id),
  absent: false,
  num_vehicles_available: 3,
  num_docks_available: 17,
  is_renting: true,
  is_returning: true,
  is_frozen: false,
  captured_at: capturedAt,
});

const absent = (system: System, id: string, lastSeenAt: number): Station => ({
  ...attributes(system, id),
  absent: true,
  last_seen_at: lastSeenAt,
});

const stationMap = (...stations: Station[]) => new Map(stations.map((s) => [s.key, s]));

describe("createClock", () => {
  // Verifies d018 R27
  it("corrects a device clock that is hours off", () => {
    let device = NOW - HOURS;
    const clock = createClock(() => device);

    clock.correct(SERVER_DATE);
    device += 60_000;

    expect(clock.now()).toBe(NOW + 60_000);
  });

  // Verifies d018 R27
  it.each([
    ["no Date", null],
    ["a Date that cannot be read", "soon"],
  ])("keeps its last correction with %s", (_case, header) => {
    const clock = createClock(() => NOW + HOURS);
    clock.correct(SERVER_DATE);

    clock.correct(header);

    expect(clock.now()).toBe(NOW);
  });

  it("gives the device's time before any Date arrives", () => {
    const clock = createClock(() => NOW);

    clock.correct(null);

    expect(clock.now()).toBe(NOW);
  });
});

describe("systemTimes", () => {
  // Verifies d018 R27
  it("takes the most recent time of the present and absent stations of each system", () => {
    const stations = stationMap(
      present("ambici", "1", NOW - 120_000),
      absent("ambici", "2", NOW - 60_000),
      present("bicing", "1", NOW - 30_000),
      absent("bicing", "2", NOW - 90_000),
    );

    expect(systemTimes(stations, NOW)).toEqual([
      { system: "bicing", dataAt: NOW - 30_000, late: false },
      { system: "ambici", dataAt: NOW - 60_000, late: false },
    ]);
  });

  it("returns no entry for a system with no station", () => {
    const times = systemTimes(stationMap(present("ambici", "1", NOW)), NOW);

    expect(times.map((t) => t.system)).toEqual(["ambici"]);
  });

  // Verifies d018 R28
  it.each([
    ["exactly 30 min old", NOW - LATE_AFTER_MS, false],
    ["30 min and 1 ms old", NOW - LATE_AFTER_MS - 1, true],
    ["a few seconds ahead of the clock", NOW + 5_000, false],
  ])("tells whether data %s is late", (_case, dataAt, late) => {
    const [time] = systemTimes(stationMap(present("bicing", "1", dataAt)), NOW);

    expect(time?.late).toBe(late);
  });
});
