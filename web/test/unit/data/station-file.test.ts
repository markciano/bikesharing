/** What the check of the stations' file returns, and when it finds the file damaged. */
import { describe, expect, it } from "vitest";
import { isDrawn, parseStationFile } from "../../../src/data/station-file.ts";

const present = (overrides: Record<string, unknown> = {}) => ({
  system: "bicing",
  station_id: "42",
  num_vehicles_available: 3,
  num_docks_available: 17,
  is_renting: true,
  is_returning: true,
  last_reported: "2026-10-18T11:59:30Z",
  captured_at: "2026-10-18T12:00:00Z",
  name: "Gran Via, 760",
  latitude: 41.39,
  longitude: 2.18,
  capacity: 20,
  has_plus_p: false,
  is_frozen: false,
  ...overrides,
});

const absent = (overrides: Record<string, unknown> = {}) => ({
  system: "bicing",
  station_id: "7",
  name: "Roger de Flor, 126",
  latitude: 41.39,
  longitude: 2.17,
  capacity: 27,
  has_plus_p: false,
  last_seen_at: "2026-10-12T09:15:00Z",
  ...overrides,
});

const file = (stations: unknown[], absentStations: unknown[] = []) =>
  JSON.stringify({
    data_instant: "2026-10-18T12:00:00Z",
    stations,
    stations_absent_from_latest_capture: absentStations,
  });

describe("parseStationFile", () => {
  it("returns the stations of both lists by their key, with instants in milliseconds", () => {
    const stations = parseStationFile(file([present()], [absent()]));

    expect(stations?.get("bicing-42")).toMatchObject({
      key: "bicing-42",
      absent: false,
      num_vehicles_available: 3,
      captured_at: Date.UTC(2026, 9, 18, 12),
    });
    expect(stations?.get("bicing-7")).toMatchObject({
      key: "bicing-7",
      absent: true,
      last_seen_at: Date.UTC(2026, 9, 12, 9, 15),
    });
  });

  it("keeps the first station when one is repeated", () => {
    const stations = parseStationFile(
      file(
        [present(), present({ num_vehicles_available: 9 })],
        [absent({ station_id: "42" })],
      ),
    );

    expect(stations?.size).toBe(1);
    expect(stations?.get("bicing-42")).toMatchObject({ absent: false, num_vehicles_available: 3 });
  });

  // Verifies d018 R1
  it("leaves out the test station bicing-536", () => {
    const stations = parseStationFile(
      file([present(), present({ station_id: "536" })], [absent({ station_id: "536" })]),
    );

    expect([...(stations?.keys() ?? [])]).toEqual(["bicing-42"]);
  });

  // Verifies d018 R42
  it("accepts a station without position, which is not drawn", () => {
    const stations = parseStationFile(file([present({ latitude: null, longitude: null })]));
    const station = stations?.get("bicing-42");

    expect(station).toBeDefined();
    expect(isDrawn(station!)).toBe(false);
  });

  it("draws a station with latitude and longitude", () => {
    const station = parseStationFile(file([present()]))?.get("bicing-42");

    expect(isDrawn(station!)).toBe(true);
  });

  // Verifies d018 R36
  it.each([
    ["a text that is not JSON", "<html>"],
    ["a JSON that is not an object", "null"],
    ["no station", file([], [absent()])],
    ["bicing-536 as its only station", file([present({ station_id: "536" })], [absent()])],
    ["an instant that does not exist", file([present({ captured_at: "2026-13-45T00:00:00Z" })])],
    ["a day that its month lacks", file([present({ captured_at: "2026-02-30T00:00:00Z" })])],
    ["an instant without the Z of UTC", file([present({ captured_at: "2026-10-18T12:00:00" })])],
    ["a negative count", file([present({ num_docks_available: -1 })])],
    ["a count with decimals", file([present({ num_vehicles_available: 1.5 })])],
    ["an empty station_id", file([present({ station_id: "" })])],
    ["an unknown system", file([present({ system: "velib" })])],
    ["one wrong station among good ones", file([present(), present({ station_id: "43", name: 5 })])],
    ["one wrong absent station", file([present()], [absent({ last_seen_at: null })])],
  ])("returns null with %s", (_case, text) => {
    expect(parseStationFile(text)).toBeNull();
  });
});
