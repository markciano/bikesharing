/** How each action changes the state of the page, and who is told of the change. */
import { describe, expect, it } from "vitest";
import type { Station, StationKey } from "../../src/data/station-file.ts";
import {
  type Action,
  createStore,
  openStation,
  reduce,
  type State,
  type StationData,
} from "../../src/state.ts";

const NOW = Date.UTC(2026, 9, 18, 12);
const LATER = NOW + 60_000;

const station = (key: StationKey, changes: Partial<Station> = {}): Station =>
  ({
    key,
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

const stationMap = (...stations: Station[]) => new Map(stations.map((s) => [s.key, s]));

const DRAWN = station("bicing-1");
const OTHER = station("bicing-2");
const WITHOUT_POSITION = station("bicing-3", { latitude: null, longitude: null });
const STATIONS = stationMap(DRAWN, OTHER, WITHOUT_POSITION);

const WAITING: StationData = { status: "waiting" };
const FAILED: StationData = { status: "failed" };
const ARRIVED: StationData = { status: "arrived", stations: STATIONS };

const stateWith = (changes: Partial<State> = {}): State => ({
  view: "stations",
  openKey: null,
  data: ARRIVED,
  now: NOW,
  mapAvailable: true,
  ...changes,
});

const NOT_DRAWN: [string, StationKey][] = [
  ["is not in the data", "bicing-999"],
  ["has no position", WITHOUT_POSITION.key],
  ["carries HTML", "bicing-<img src=x onerror=alert(1)>"],
];

describe("stations-arrived", () => {
  // Verifies d018 R26
  it("updates the data and the time, and keeps the open station and the view", () => {
    const state = stateWith({ view: "availability", openKey: DRAWN.key });
    const stations = stationMap(station(DRAWN.key, { captured_at: LATER }));

    const next = reduce(state, { type: "stations-arrived", stations, now: LATER });

    expect(next).toEqual({ ...state, data: { status: "arrived", stations }, now: LATER });
  });

  // Verifies d018 R26
  it("closes the card of a station that is no longer in the data", () => {
    const state = stateWith({ openKey: DRAWN.key });

    const next = reduce(state, {
      type: "stations-arrived",
      stations: stationMap(OTHER),
      now: LATER,
    });

    expect(next.openKey).toBeNull();
  });

  // Verifies d018 R40
  // Verifies d018 R47
  it.each(NOT_DRAWN)("drops a station of the address that %s", (_case, key) => {
    const state = stateWith({ view: "availability", data: WAITING, openKey: key });

    const next = reduce(state, { type: "stations-arrived", stations: STATIONS, now: NOW });

    expect(next.openKey).toBeNull();
    expect(next.view).toBe("availability");
  });
});

describe("address-read", () => {
  it("sets the view and the station", () => {
    const next = reduce(stateWith(), {
      type: "address-read",
      view: "availability",
      key: DRAWN.key,
    });

    expect(next).toEqual(stateWith({ view: "availability", openKey: DRAWN.key }));
  });

  it("closes the card with an address that has no station", () => {
    const state = stateWith({ openKey: DRAWN.key });

    const next = reduce(state, { type: "address-read", view: "stations", key: null });

    expect(next.openKey).toBeNull();
  });

  // Verifies d018 R40
  // Verifies d018 R47
  it.each(NOT_DRAWN)("applies the view and drops a station that %s", (_case, key) => {
    const state = stateWith({ openKey: DRAWN.key });

    const next = reduce(state, { type: "address-read", view: "availability", key });

    expect(next).toEqual(stateWith({ view: "availability" }));
  });

  it("keeps the station until the data arrives to check it", () => {
    const state = stateWith({ data: WAITING });

    const next = reduce(state, { type: "address-read", view: "stations", key: DRAWN.key });

    expect(next.openKey).toBe(DRAWN.key);
  });
});

describe("station-chosen", () => {
  it("opens the station", () => {
    const next = reduce(stateWith(), { type: "station-chosen", key: DRAWN.key });

    expect(next.openKey).toBe(DRAWN.key);
  });

  it.each(NOT_DRAWN)("changes nothing with a station that %s", (_case, key) => {
    const state = stateWith({ openKey: DRAWN.key });

    expect(reduce(state, { type: "station-chosen", key })).toBe(state);
  });
});

describe("card-closed", () => {
  it("closes the card", () => {
    const next = reduce(stateWith({ openKey: DRAWN.key }), { type: "card-closed" });

    expect(next.openKey).toBeNull();
  });

  // Verifies d018 R36
  it.each([WAITING, FAILED])(
    "keeps the station of the address while the data is $status, and it opens when it arrives",
    (data) => {
      const state = stateWith({ data, openKey: DRAWN.key });

      const closed = reduce(state, { type: "card-closed" });
      const arrived = reduce(closed, { type: "stations-arrived", stations: STATIONS, now: NOW });

      expect(closed).toBe(state);
      expect(openStation(arrived)).toBe(DRAWN);
    },
  );
});

describe("request-failed", () => {
  // Verifies d018 R37
  it("keeps the data on the page, and updates only the time", () => {
    const state = stateWith({ openKey: DRAWN.key });

    const next = reduce(state, { type: "request-failed", now: LATER });

    expect(next).toEqual({ ...state, now: LATER });
    expect(next.data).toBe(state.data);
  });

  // Verifies d018 R36
  it.each([WAITING, FAILED])("leaves the data failed when it was $status", (data) => {
    const next = reduce(stateWith({ data }), { type: "request-failed", now: LATER });

    expect(next).toEqual(stateWith({ data: FAILED, now: LATER }));
  });
});

describe("the other actions", () => {
  it.each<[Action, Partial<State>]>([
    [{ type: "view-chosen", view: "availability" }, { view: "availability" }],
    [{ type: "time-passed", now: LATER }, { now: LATER }],
    [{ type: "map-unavailable" }, { mapAvailable: false }],
  ])("$0.type changes only its own part", (action, changes) => {
    expect(reduce(stateWith(), action)).toEqual(stateWith(changes));
  });

  it.each<[Action, State]>([
    [{ type: "view-chosen", view: "stations" }, stateWith()],
    [{ type: "station-chosen", key: DRAWN.key }, stateWith({ openKey: DRAWN.key })],
    [{ type: "card-closed" }, stateWith()],
    [{ type: "address-read", view: "stations", key: null }, stateWith()],
    [{ type: "request-failed", now: NOW }, stateWith({ data: FAILED })],
    [{ type: "time-passed", now: NOW }, stateWith()],
    [{ type: "map-unavailable" }, stateWith({ mapAvailable: false })],
  ])("$0.type returns the same object when nothing changes", (action, state) => {
    expect(reduce(state, action)).toBe(state);
  });
});

describe("openStation", () => {
  it("returns the open station with its data", () => {
    expect(openStation(stateWith({ openKey: DRAWN.key }))).toBe(DRAWN);
  });

  it.each<[string, Partial<State>]>([
    ["no station is open", {}],
    ["the data has not arrived", { data: WAITING, openKey: DRAWN.key }],
  ])("returns null when %s", (_case, changes) => {
    expect(openStation(stateWith(changes))).toBeNull();
  });
});

describe("createStore", () => {
  it("calls the listeners in the order they subscribed, with both states and the action", () => {
    const initial = stateWith();
    const store = createStore(initial);
    const calls: unknown[][] = [];
    store.subscribe((...args) => calls.push(["first", ...args]));
    store.subscribe((...args) => calls.push(["second", ...args]));
    const action: Action = { type: "view-chosen", view: "availability" };

    store.dispatch(action);

    expect(calls).toEqual([
      ["first", store.get(), initial, action],
      ["second", store.get(), initial, action],
    ]);
    expect(store.get().view).toBe("availability");
  });

  it("calls no listener when the state does not change", () => {
    const store = createStore(stateWith());
    let calls = 0;
    store.subscribe(() => {
      calls += 1;
    });

    store.dispatch({ type: "card-closed" });

    expect(calls).toBe(0);
  });
});
