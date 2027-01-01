/** Creates the map, draws its parts in order, so that nothing delays the stations, and redraws it from the state. */
import {
  GPUInitializationError,
  type MapMovementEvent,
  Map as MapLibreMap,
  type StyleSpecification,
  setWorkerUrl,
} from "maplibre-gl";
import workerUrl from "maplibre-gl/dist/maplibre-gl-worker.mjs?worker&url";
import "maplibre-gl/dist/maplibre-gl.css";
import type { Store } from "../state.ts";
import { ES } from "../texts/es.ts";
import { TRANSITION_MS } from "../tokens.ts";
import baseStyle from "./base-style.json";
import { type CoveredEdges, openingCamera } from "./camera.ts";
import { addDetail, addDots, showView, updateStations } from "./station-layers.ts";
import { addTransitStations } from "./transit-stations.ts";

export interface MapOptions {
  readonly container: HTMLElement;
  readonly store: Store;
  /** Measures what the panels cover in their final place, not during their movement. */
  readonly coveredEdges: () => CoveredEdges;
  /** Called once, when the visitor first moves the map. */
  readonly onFirstMove: () => void;
  /** Called once, just after the mark `stations-visible`. */
  readonly onStationsVisible: () => void;
}

// The area that the visitor cannot leave, from Tarragona to Lloret de Mar. It is as tall as the tallest phones
// show at the farthest zoom: a lower one would force them closer, and the metropolitan area would not fit.
const AREA: [west: number, south: number, east: number, north: number] = [1.2, 40.9, 3.0, 41.9];
const FARTHEST_ZOOM = 9;

// Without it, MapLibre can load its worker from a blob: address, which the security policy forbids.
setWorkerUrl(workerUrl);

/** Returns null when the browser cannot draw the map. */
function createMap(container: HTMLElement): MapLibreMap | null {
  // MapLibre does not accept a relative address for the letters.
  const style = { ...baseStyle, glyphs: `${location.origin}${baseStyle.glyphs}` };
  try {
    const map = new MapLibreMap({
      container,
      // The types of a JSON file are wider than those of a style.
      style: style as unknown as StyleSpecification,
      ...openingCamera(window.innerWidth),
      minZoom: FARTHEST_ZOOM,
      maxBounds: AREA,
      attributionControl: false,
      dragRotate: false,
      touchPitch: false,
      locale: { "Map.Title": ES.screenReader.map },
    });
    map.touchZoomRotate.disableRotation();
    map.keyboard.disableRotation();
    return map;
  } catch (error) {
    if (error instanceof GPUInitializationError) return null;
    throw error;
  }
}

function fadeDuration(): number {
  return matchMedia("(prefers-reduced-motion: reduce)").matches ? 0 : TRANSITION_MS;
}

export function startMap({ container, store, onFirstMove, onStationsVisible }: MapOptions): void {
  const map = createMap(container);
  if (map === null) {
    const message = document.createElement("p");
    message.textContent = ES.titleBox.mapUnavailable;
    container.replaceChildren(message);
    store.dispatch({ type: "map-unavailable" });
    return;
  }

  let isStyleReady = false;
  let hasDots = false;

  const styleReady = async (): Promise<void> => {
    if (!isStyleReady) await new Promise((resolve) => map.once("style.load", resolve));
  };

  const noteFirstMove = ({ originalEvent }: MapMovementEvent) => {
    // The movements that the page makes come from no gesture, wheel or key.
    if (originalEvent === undefined) return;
    map.off("movestart", noteFirstMove);
    onFirstMove();
  };

  const noteStationsVisible = () => {
    // Both together: every tile of the stations is in the frame just drawn, and there is some station in them.
    if (!map.isSourceLoaded("stations") || map.querySourceFeatures("stations").length === 0) return;
    map.off("render", noteStationsVisible);
    performance.mark("stations-visible");
    onStationsVisible();
    // Only seen from near, so they wait for the dots.
    void addDetail(map, styleReady);
    void addTransitStations(map, styleReady);
  };

  // The style and the data arrive in any order.
  const addDotsWhenReady = () => {
    const { data, view } = store.get();
    if (!isStyleReady || data.status !== "arrived") return;
    hasDots = true;
    addDots(map, data.stations, view);
    map.on("render", noteStationsVisible);
  };

  // A map that recovers returns as it was when it lost its memory, without what has changed since.
  const redraw = () => {
    const { data, view } = store.get();
    if (data.status === "arrived") updateStations(map, data.stations);
    showView(map, view, 0);
  };

  map.on("movestart", noteFirstMove);
  // Unlike "load", it does not wait for the tiles, which may never arrive.
  map.on("style.load", () => {
    isStyleReady = true;
    if (hasDots) redraw();
    else addDotsWhenReady();
  });
  // A phone can take the graphics memory of a page in the background away, and the style is loaded again on
  // return. An image or a layer added in the meantime would take the place of the whole map.
  map.on("webglcontextlost", () => {
    isStyleReady = false;
  });
  store.subscribe(({ data, view }, previous) => {
    if (!hasDots) {
      addDotsWhenReady();
      return;
    }
    if (data !== previous.data && data.status === "arrived") updateStations(map, data.stations);
    if (view !== previous.view) showView(map, view, fadeDuration());
  });
}
