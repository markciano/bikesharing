/**
 * The types of the stations' file, and its check before the data reaches the state:
 * one wrong station makes the whole file damaged, so no count is shown in doubt.
 */
export type System = "bicing" | "ambici";

/** Both systems, in the order in which the page lists them. */
export const SYSTEMS: readonly System[] = ["bicing", "ambici"];

/** Identifies a station in the whole page, its address included, e.g. `bicing-42`. */
export type StationKey = `${System}-${string}`;

interface StationAttributes {
  readonly key: StationKey;
  readonly system: System;
  readonly name: string;
  readonly latitude: number | null;
  readonly longitude: number | null;
  readonly capacity: number | null;
  readonly has_plus_p: boolean;
}

/** A station of its system's latest capture. */
export interface PresentStation extends StationAttributes {
  readonly absent: false;
  readonly num_vehicles_available: number | null;
  readonly num_docks_available: number | null;
  readonly is_renting: boolean;
  readonly is_returning: boolean;
  readonly is_frozen: boolean;
  /** Milliseconds since the Unix epoch. */
  readonly captured_at: number;
}

/** A station missing from its system's latest capture. */
export interface AbsentStation extends StationAttributes {
  readonly absent: true;
  /** Milliseconds since the Unix epoch. */
  readonly last_seen_at: number;
}

export type Station = PresentStation | AbsentStation;
export type Stations = ReadonlyMap<StationKey, Station>;

// A station that its system publishes for tests; no part of the page knows of it.
const TEST_STATION: StationKey = "bicing-536";

const INSTANT = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?Z$/;

// Thrown by every check below, and turned into null by parseStationFile.
class DamagedFile extends Error {}

type Fields = Readonly<Record<string, unknown>>;

function check<T>(value: unknown, isValid: (value: unknown) => value is T): T {
  if (!isValid(value)) throw new DamagedFile();
  return value;
}

const isObject = (value: unknown): value is Fields =>
  typeof value === "object" && value !== null && !Array.isArray(value);
const isList = (value: unknown): value is unknown[] => Array.isArray(value);
const isString = (value: unknown): value is string => typeof value === "string";
const isBoolean = (value: unknown): value is boolean => typeof value === "boolean";
const isSystem = (value: unknown): value is System => SYSTEMS.includes(value as System);
const isId = (value: unknown): value is string => isString(value) && value !== "";
const isCoordinate = (value: unknown): value is number | null =>
  value === null || Number.isFinite(value);
const isCapacity = (value: unknown): value is number | null =>
  value === null || Number.isInteger(value);
const isCount = (value: unknown): value is number | null =>
  value === null || (Number.isInteger(value) && (value as number) >= 0);

function instant(value: unknown): number {
  const text = check(value, isString);
  const time = INSTANT.test(text) ? Date.parse(text) : Number.NaN;
  // Date.parse moves a day that does not exist, such as 30 February, to the next month.
  if (Number.isNaN(time) || new Date(time).toISOString().slice(0, 19) !== text.slice(0, 19)) {
    throw new DamagedFile();
  }
  return time;
}

function attributes(fields: Fields): StationAttributes {
  const system = check(fields.system, isSystem);
  return {
    key: `${system}-${check(fields.station_id, isId)}`,
    system,
    name: check(fields.name, isString),
    latitude: check(fields.latitude, isCoordinate),
    longitude: check(fields.longitude, isCoordinate),
    capacity: check(fields.capacity, isCapacity),
    has_plus_p: check(fields.has_plus_p, isBoolean),
  };
}

function presentStation(value: unknown): PresentStation {
  const fields = check(value, isObject);
  return {
    ...attributes(fields),
    absent: false,
    num_vehicles_available: check(fields.num_vehicles_available, isCount),
    num_docks_available: check(fields.num_docks_available, isCount),
    is_renting: check(fields.is_renting, isBoolean),
    is_returning: check(fields.is_returning, isBoolean),
    is_frozen: check(fields.is_frozen, isBoolean),
    captured_at: instant(fields.captured_at),
  };
}

function absentStation(value: unknown): AbsentStation {
  const fields = check(value, isObject);
  return {
    ...attributes(fields),
    absent: true,
    last_seen_at: instant(fields.last_seen_at),
  };
}

function readStations(file: unknown): Stations {
  const fields = check(file, isObject);
  const present = check(fields.stations, isList)
    .map(presentStation)
    .filter((station) => station.key !== TEST_STATION);
  const absent = check(fields.stations_absent_from_latest_capture, isList)
    .map(absentStation)
    .filter((station) => station.key !== TEST_STATION);
  if (present.length === 0) throw new DamagedFile();

  const stations = new Map<StationKey, Station>();
  for (const station of [...present, ...absent]) {
    if (!stations.has(station.key)) stations.set(station.key, station);
  }
  return stations;
}

/** Returns the stations of both lists of the file, or null if it is damaged. */
export function parseStationFile(text: string): Stations | null {
  try {
    return readStations(JSON.parse(text));
  } catch (error) {
    if (error instanceof DamagedFile || error instanceof SyntaxError) return null;
    throw error;
  }
}

/** Returns whether the page draws the station: it has latitude and longitude. */
export function isDrawn(station: Station): boolean {
  return station.latitude !== null && station.longitude !== null;
}
