/** Starts the page and connects its parts. */
import "./layout.css";
import { startCredits } from "./credits/view.ts";
import { createClock } from "./data/age.ts";
import { REQUEST_TIMES, startRequests } from "./data/request.ts";
import { startMap } from "./map/view.ts";
import { createStore } from "./state.ts";
import { ES } from "./texts/es.ts";
import { cssVariables } from "./tokens.ts";

const CLOCK_STEP_MS = 60_000;

for (const [name, value] of Object.entries(cssVariables())) {
  document.documentElement.style.setProperty(name, value);
}

const clock = createClock(Date.now);
const store = createStore({
  view: "stations",
  openKey: null,
  data: { status: "waiting" },
  now: clock.now(),
  mapAvailable: true,
});

const container = document.getElementById("map");
if (container === null) throw new Error("The page has no element for the map");

const column = document.createElement("div");
column.className = "bottom";
const creditsRoot = document.createElement("div");
column.append(creditsRoot);
document.body.append(column);
const credits = startCredits(creditsRoot, ES);

startMap({
  container,
  store,
  // No panel covers the map yet.
  coveredEdges: () => ({ top: 0, right: 0, bottom: 0, left: 0 }),
  onFirstMove: () => credits.firstMove(),
  onStationsVisible: () => credits.stationsVisible(),
});

startRequests({
  url: "/latest-station-count.json",
  times: REQUEST_TIMES,
  clock,
  tab: {
    isVisible: () => document.visibilityState === "visible",
    onChange: (listener) => document.addEventListener("visibilitychange", listener),
  },
  // No `cache` option: the server already asks for a check before each use of a copy,
  // and with `no-cache` Safari downloads the file twice when the page is reloaded.
  send: (url, init) => fetch(url, init),
  onArrived: (stations) => store.dispatch({ type: "stations-arrived", stations, now: clock.now() }),
  onFailed: () => store.dispatch({ type: "request-failed", now: clock.now() }),
});

const noteTime = () => store.dispatch({ type: "time-passed", now: clock.now() });
setInterval(noteTime, CLOCK_STEP_MS);
document.addEventListener("visibilitychange", () => {
  if (document.visibilityState === "visible") noteTime();
});
