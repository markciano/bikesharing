/** What is happening now in the page, and the only way to change it. */
import { isDrawn, type Station, type StationKey, type Stations } from "./data/station-file.ts";

export type View = "stations" | "availability";

export type StationData =
  | { readonly status: "waiting" } // the first request has not ended
  | { readonly status: "failed" } // no file has arrived yet, and a request has failed
  | { readonly status: "arrived"; readonly stations: Stations };

export interface State {
  readonly view: View;
  /** The open station. Until the data arrives, the one that the address asks for. */
  readonly openKey: StationKey | null;
  readonly data: StationData;
  /** The server's time, for the age of the data. */
  readonly now: number;
  /** False when the browser cannot draw the map. */
  readonly mapAvailable: boolean;
}

export type Action =
  | { readonly type: "view-chosen"; readonly view: View }
  | { readonly type: "station-chosen"; readonly key: StationKey }
  | { readonly type: "card-closed" }
  | { readonly type: "address-read"; readonly view: View; readonly key: StationKey | null }
  | { readonly type: "stations-arrived"; readonly stations: Stations; readonly now: number }
  | { readonly type: "request-failed"; readonly now: number }
  | { readonly type: "time-passed"; readonly now: number }
  | { readonly type: "map-unavailable" };

function drawnStation(stations: Stations, key: StationKey | null): Station | null {
  const station = key === null ? undefined : stations.get(key);
  return station !== undefined && isDrawn(station) ? station : null;
}

function change(state: State, changes: Partial<State>): State {
  const names = Object.keys(changes) as (keyof State)[];
  return names.every((name) => changes[name] === state[name]) ? state : { ...state, ...changes };
}

/** Returns the state after the action, or the same object if nothing changes. */
export function reduce(state: State, action: Action): State {
  const { data } = state;
  switch (action.type) {
    case "view-chosen":
      return change(state, { view: action.view });
    case "station-chosen": {
      const isShown = data.status === "arrived" && drawnStation(data.stations, action.key);
      return isShown ? change(state, { openKey: action.key }) : state;
    }
    case "card-closed":
      // Before the data arrives there is no card, and a tap on the map would
      // lose the station of the link.
      return data.status === "arrived" ? change(state, { openKey: null }) : state;
    case "address-read": {
      const openKey =
        data.status === "arrived"
          ? (drawnStation(data.stations, action.key)?.key ?? null)
          : action.key;
      return change(state, { view: action.view, openKey });
    }
    case "stations-arrived":
      return change(state, {
        data: { status: "arrived", stations: action.stations },
        openKey: drawnStation(action.stations, state.openKey)?.key ?? null,
        now: action.now,
      });
    case "request-failed":
      return change(state, {
        data: data.status === "waiting" ? { status: "failed" } : data,
        now: action.now,
      });
    case "time-passed":
      return change(state, { now: action.now });
    case "map-unavailable":
      return change(state, { mapAvailable: false });
  }
}

/** Returns the station whose card is shown, or null. */
export function openStation(state: State): Station | null {
  return state.data.status === "arrived" ? drawnStation(state.data.stations, state.openKey) : null;
}

export type Listener = (state: State, previous: State, action: Action) => void;

export interface Store {
  get(): State;
  dispatch(action: Action): void;
  subscribe(listener: Listener): void;
}

/** Calls the listeners, in the order they subscribed, after each change of the state. */
export function createStore(initial: State): Store {
  let state = initial;
  const listeners: Listener[] = [];
  return {
    get: () => state,
    dispatch(action) {
      const previous = state;
      state = reduce(previous, action);
      if (state === previous) return;
      for (const listener of listeners) listener(state, previous, action);
    },
    subscribe(listener) {
      listeners.push(listener);
    },
  };
}
