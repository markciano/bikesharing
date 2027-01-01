/**
 * Trial of the map: the provider's own style and every station as a plain dot,
 * to prove the tools, the security policy and the worker of the map together.
 */
import type { Feature, FeatureCollection } from "geojson";
import { Map as MapLibreMap, setWorkerUrl } from "maplibre-gl";
import workerUrl from "maplibre-gl/dist/maplibre-gl-worker.mjs?worker&url";
import "maplibre-gl/dist/maplibre-gl.css";
import "./layout.css";

interface Station {
  readonly longitude: number | null;
  readonly latitude: number | null;
}

interface StationFile {
  readonly stations: readonly Station[];
  readonly stations_absent_from_latest_capture: readonly Station[];
}

// Without it, MapLibre can load its worker from a blob: address, which the
// security policy forbids.
setWorkerUrl(workerUrl);

const map = new MapLibreMap({
  container: "map",
  style: "https://tiles.openfreemap.org/styles/positron",
  center: [2.13, 41.395],
  zoom: 12,
});

async function requestStations(): Promise<FeatureCollection> {
  // No `cache` option: the server already asks for a check before each use of a copy,
  // and with `no-cache` Safari downloads the file twice when the page is reloaded.
  const response = await fetch("/latest-station-count.json");
  if (!response.ok) {
    throw new Error(`The stations' file answered ${response.status}`);
  }
  const file = (await response.json()) as StationFile;
  const features: Feature[] = [];
  for (const { longitude, latitude } of [
    ...file.stations,
    ...file.stations_absent_from_latest_capture,
  ]) {
    if (longitude === null || latitude === null) continue;
    features.push({
      type: "Feature",
      properties: {},
      geometry: { type: "Point", coordinates: [longitude, latitude] },
    });
  }
  return { type: "FeatureCollection", features };
}

function markFirstFrameWithStations(): void {
  if (map.queryRenderedFeatures({ layers: ["stations"] }).length === 0) return;
  map.off("render", markFirstFrameWithStations);
  performance.mark("stations-visible");
}

// Both start at once; the style's event, unlike "load", does not wait for the tiles.
const [stations] = await Promise.all([requestStations(), map.once("style.load")]);

map.addSource("stations", { type: "geojson", data: stations });
map.addLayer({
  id: "stations",
  type: "circle",
  source: "stations",
  paint: { "circle-radius": 4, "circle-color": "#333333" },
});
map.on("render", markFirstFrameWithStations);
