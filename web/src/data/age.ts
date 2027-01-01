/** The server's time, and how old the data of each system is. */
import { SYSTEMS, type Stations, type System } from "./station-file.ts";

/** Data older than this is late (d018 D4, Mark of late data). */
export const LATE_AFTER_MS = 30 * 60_000;

/** The device's clock, corrected with the server's time. */
export interface Clock {
  /** Takes the `Date` header of a response received just now. */
  correct(dateHeader: string | null): void;
  now(): number;
}

export function createClock(deviceNow: () => number): Clock {
  let correction = 0;
  return {
    correct(dateHeader) {
      const serverNow = Date.parse(dateHeader ?? "");
      if (!Number.isNaN(serverNow)) correction = serverNow - deviceNow();
    },
    now: () => deviceNow() + correction,
  };
}

export interface SystemTime {
  readonly system: System;
  /** The most recent `captured_at` or `last_seen_at` of its stations. */
  readonly dataAt: number;
  readonly late: boolean;
}

/** Returns one entry per system with stations, in the order of SYSTEMS. */
export function systemTimes(stations: Stations, now: number): readonly SystemTime[] {
  const latest = new Map<System, number>();
  for (const station of stations.values()) {
    const time = station.absent ? station.last_seen_at : station.captured_at;
    latest.set(station.system, Math.max(time, latest.get(station.system) ?? time));
  }
  return SYSTEMS.flatMap((system) => {
    const dataAt = latest.get(system);
    return dataAt === undefined ? [] : [{ system, dataAt, late: now - dataAt > LATE_AFTER_MS }];
  });
}
