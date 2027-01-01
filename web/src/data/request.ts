/** Requests the stations' file, and decides when to ask again. */
import type { Clock } from "./age.ts";
import { parseStationFile, type Stations } from "./station-file.ts";

export interface RequestTimes {
  /** Between requests, once the page has data. */
  readonly pollMs: number;
  /** Between requests, until the first file arrives. */
  readonly retryMs: number;
  /** A request without a complete response by then has failed. */
  readonly timeoutMs: number;
}

export const REQUEST_TIMES: RequestTimes = {
  pollMs: 5 * 60_000,
  retryMs: 30_000,
  timeoutMs: 20_000,
};

/** The browser's tab, as far as the requests need it. */
export interface Tab {
  isVisible(): boolean;
  /** Calls the listener each time the tab becomes visible or hidden. */
  onChange(listener: () => void): void;
}

export interface RequestOptions {
  readonly url: string;
  readonly times: RequestTimes;
  readonly clock: Clock;
  readonly tab: Tab;
  /** The browser's `fetch`. */
  readonly send: (url: string, init: RequestInit) => Promise<Response>;
  readonly onArrived: (stations: Stations) => void;
  readonly onFailed: () => void;
}

/** Sends the first request now, and the next ones while the tab is visible. */
export function startRequests(options: RequestOptions): void {
  // `send` is called on its own, since the browser's `fetch` fails as a method of another object.
  const { url, times, clock, tab, send, onArrived, onFailed } = options;
  let nextRequest: ReturnType<typeof setTimeout> | undefined;
  let isOpen = false;
  let hasData = false;
  // A phone can freeze an open request while the tab is hidden, so its failure
  // after the return says nothing of the connection, and it is repeated at once.
  let returnedWhileOpen = false;

  /** Returns the text of the file, or null if no complete and correct response arrives in time. */
  async function download(): Promise<string | null> {
    const cancellation = new AbortController();
    const timeout = setTimeout(() => cancellation.abort(), times.timeoutMs);
    const sentAt = clock.now();
    try {
      const response = await send(url, { signal: cancellation.signal });
      // A page that a phone froze can read the response before the timeout runs:
      // its `Date` is then old, and would set the clock back.
      if (clock.now() - sentAt > times.timeoutMs) return null;
      clock.correct(response.headers.get("Date"));
      return response.ok ? await response.text() : null;
    } catch {
      return null;
    } finally {
      clearTimeout(timeout);
    }
  }

  async function ask(): Promise<void> {
    isOpen = true;
    returnedWhileOpen = false;
    const text = await download();
    const stations = text === null ? null : parseStationFile(text);
    isOpen = false;

    if (stations !== null) hasData = true;

    // The next request is set before the result is reported, so an error of the
    // page while it redraws does not stop the updates.
    if (tab.isVisible()) {
      if (stations === null && returnedWhileOpen) void ask();
      else nextRequest = setTimeout(ask, hasData ? times.pollMs : times.retryMs);
    }

    if (stations === null) onFailed();
    else onArrived(stations);
  }

  tab.onChange(() => {
    clearTimeout(nextRequest);
    if (!tab.isVisible()) return;
    if (isOpen) returnedWhileOpen = true;
    else void ask();
  });
  void ask();
}
