/** Decides what each station shows on the map: its state, its ring and its numbers. */
import { isDrawn, type Station, type StationKey, type Stations, type System } from "../data/station-file.ts";

export type StationState = "full" | "empty" | "off" | "other";

/** `off` also covers a station that is absent, or whose counts are unknown or both zero. */
export function stationState(station: Station): StationState {
  if (station.absent || !station.is_renting || !station.is_returning) return "off";
  const { num_vehicles_available: bikes, num_docks_available: docks } = station;
  if (bikes === null || docks === null || bikes + docks === 0) return "off";
  if (bikes === 0) return "empty";
  return docks === 0 ? "full" : "other";
}

/** Returns the bikes' part of the ring, from 0 to 100 in steps of 5, or null when the station is off. */
export function ringShare(station: Station): number | null {
  const state = stationState(station);
  // The state already covers the first three cases: they are repeated to narrow the types.
  if (state === "off" || station.absent) return null;
  const bikes = station.num_vehicles_available ?? 0;
  const docks = station.num_docks_available ?? 0;
  // Of the counts and not of the capacity, which they do not always add up to.
  const share = Math.round((bikes / (bikes + docks)) * 20) * 5;
  // With both bikes and free docks, rounding must not hide either part.
  return state === "other" ? Math.min(95, Math.max(5, share)) : share;
}

/** Returns the name of a ring's image, e.g. `ring-bicing-35`, or `ring-bicing-off`. */
export function ringName(system: System, share: number | null): string {
  return `ring-${system}-${share ?? "off"}`;
}

// Above 0, so that of two stations at the same height the one further east goes in front. Well below 1, since
// many streets of Barcelona run at 45°, and the stations along some of them would tie.
const EAST_WEIGHT = 0.2;

export interface StationProperties {
  readonly key: StationKey;
  readonly system: System;
  readonly state: StationState;
  readonly ring: string;
  /** Where two stations overlap, the one with the higher value goes in front: the one further south. */
  readonly order: number;
  /** Empty when the station is off. */
  readonly bikes: string;
  readonly docks: string;
}

type StationFeature = GeoJSON.Feature<GeoJSON.Point, StationProperties>;

function toFeature(station: Station): StationFeature {
  const state = stationState(station);
  const counts = state === "off" || station.absent ? null : station;
  // Only drawn stations get here, so both coordinates are numbers.
  const [longitude, latitude] = [station.longitude as number, station.latitude as number];
  return {
    type: "Feature",
    geometry: { type: "Point", coordinates: [longitude, latitude] },
    properties: {
      key: station.key,
      system: station.system,
      state,
      ring: ringName(station.system, ringShare(station)),
      order: longitude * EAST_WEIGHT - latitude,
      bikes: String(counts?.num_vehicles_available ?? ""),
      docks: String(counts?.num_docks_available ?? ""),
    },
  };
}

/** Returns the stations that the page draws, as the data of the map's layers. */
export function toFeatures(stations: Stations): GeoJSON.FeatureCollection<GeoJSON.Point, StationProperties> {
  return {
    type: "FeatureCollection",
    features: [...stations.values()].filter(isDrawn).map(toFeature),
  };
}
