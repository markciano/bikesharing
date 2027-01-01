/** Draws the bike stations as layers of the map, and finds the one that the visitor points at. */
import type {
  CircleLayerSpecification,
  ExpressionSpecification,
  GeoJSONSource,
  Map as MapLibreMap,
} from "maplibre-gl";
import type { StationKey, Stations } from "../data/station-file.ts";
import type { View } from "../state.ts";
import { TOKENS } from "../tokens.ts";
import type { Point } from "./camera.ts";
import { RING_RATIO, ringImages } from "./rings.ts";
import { toFeatures } from "./stations.ts";

type Value = number | string | ExpressionSpecification;
type CirclePaint = NonNullable<CircleLayerSpecification["paint"]>;

const SOURCE = "stations";
const DOTS: Readonly<Record<View, string>> = { stations: "dots", availability: "dots-availability" };

// The dots grow into the centre of the rings between these two zooms; from the second on, both views are equal.
const RING_START = 13.5;
const RING_END = 14;

// A finger is less exact than a mouse, so a station is also chosen from this far, in px.
const REACH = 14;

const { bicing, ambici } = TOKENS.systems;
const { surface, text } = TOKENS.ui;

const byZoom = (...stops: Value[]) =>
  ["interpolate", ["linear"], ["zoom"], ...stops] as unknown as ExpressionSpecification;

const byState = (values: { empty: Value; full: Value; off: Value; other: Value }) =>
  [
    "match",
    ["get", "state"],
    "empty",
    values.empty,
    "full",
    values.full,
    "off",
    values.off,
    values.other,
  ] as unknown as ExpressionSpecification;

const emptyOr = (empty: Value, rest: Value) => byState({ empty, full: rest, off: rest, other: rest });

const bySystem = (colour: keyof typeof bicing): ExpressionSpecification => [
  "match",
  ["get", "system"],
  "bicing",
  bicing[colour],
  ambici[colour],
];

const SOLID = bySystem("solid");
const SOLID_OR_OFF: ExpressionSpecification = ["case", ["==", ["get", "state"], "off"], TOKENS.off, SOLID];

// Where two dots overlap, the same one goes in front as in their rings. In the availability view, the stations that
// it highlights go over the rest first: the factor is larger than any difference of `order` within the map.
const ORDER: ExpressionSpecification = ["get", "order"];
const DOTS_ORDER: Readonly<Record<View, ExpressionSpecification>> = {
  stations: ORDER,
  availability: ["+", ["*", 10, byState({ empty: 3, full: 2, off: 1, other: 0 })], ORDER],
};

// An empty station has a wider outline, which is taken from its radius so that every dot has the same outer size.
const DOTS_PAINT: Readonly<Record<View, CirclePaint>> = {
  stations: {
    "circle-radius": byZoom(10, 1.8, 12, 3.4, RING_START, 4.8, RING_END, 7, 16, 11),
    "circle-color": byZoom(RING_START, SOLID, RING_END, SOLID_OR_OFF),
    "circle-stroke-color": surface,
    "circle-stroke-width": byZoom(10, 0.3, RING_START, 0.6, RING_END, 0),
  },
  availability: {
    "circle-radius": byZoom(
      ...[10, emptyOr(1.1, 1.8)],
      ...[12, emptyOr(2.6, 3.4)],
      ...[RING_START, emptyOr(3.6, 4.8)],
      ...[RING_END, 7],
      ...[16, 11],
    ),
    "circle-color": byZoom(
      ...[RING_START, byState({ empty: surface, full: SOLID, off: TOKENS.off, other: bySystem("soft") })],
      ...[RING_END, SOLID_OR_OFF],
    ),
    "circle-stroke-color": emptyOr(SOLID, surface),
    "circle-stroke-width": byZoom(
      ...[10, emptyOr(1, 0.3)],
      ...[12, emptyOr(1.4, 0.5)],
      ...[RING_START, emptyOr(1.8, 0.6)],
      ...[RING_END, 0],
    ),
  },
};

/** Adds the source `stations`, the mark of the open station and the dots of both views. */
export function addDots(map: MapLibreMap, stations: Stations, view: View): void {
  map.addSource(SOURCE, { type: "geojson", data: toFeatures(stations) });
  map.addLayer({
    id: "selected",
    type: "circle",
    source: SOURCE,
    filter: ["==", ["get", "key"], ""],
    paint: {
      "circle-radius": byZoom(11, 7, RING_START, 10, RING_END, 21, 16, 30),
      "circle-color": text,
      "circle-opacity": 0.9,
    },
  });
  // The dots of the availability view go on top, so that the change of view fades only them.
  for (const dotsView of ["stations", "availability"] as const) {
    const opacity = dotsView === view ? 1 : 0;
    map.addLayer({
      id: DOTS[dotsView],
      type: "circle",
      source: SOURCE,
      layout: { "circle-sort-key": DOTS_ORDER[dotsView] },
      paint: { ...DOTS_PAINT[dotsView], "circle-opacity": opacity, "circle-stroke-opacity": opacity },
    });
  }
}

/**
 * Adds the rings, with the centre and the initial of each station, and the numbers.
 * `styleReady` resolves when the map accepts images and layers.
 */
export async function addDetail(map: MapLibreMap, styleReady: () => Promise<void>): Promise<void> {
  const images = await ringImages();
  await styleReady();
  for (const [name, image] of images) map.addImage(name, image, { pixelRatio: RING_RATIO });
  // Under the rings: the numbers hang south of their station, so only a ring further south, which goes in front of
  // it, can cover them.
  map.addLayer({
    id: "numbers",
    type: "symbol",
    source: SOURCE,
    minzoom: 14.5,
    filter: ["!=", ["get", "state"], "off"],
    layout: {
      "text-field": [
        "format",
        ["get", "bikes"],
        { "text-color": bySystem("bikesText") },
        "  ",
        {},
        ["get", "docks"],
        { "text-color": bySystem("docksText") },
      ],
      "text-font": [`${TOKENS.font} Bold`],
      "text-size": byZoom(14.5, 13, 16, 16),
      "text-anchor": "top",
      "text-offset": [0, 1.6],
      "text-allow-overlap": true,
      "text-ignore-placement": true,
      "symbol-sort-key": ["get", "order"],
    },
    paint: {
      "text-halo-color": surface,
      "text-halo-width": 1.25,
      "text-opacity": byZoom(14.5, 0, 14.8, 1),
    },
  });
  // Over the dots, which would otherwise show on the ring of a station in front.
  map.addLayer({
    id: "rings",
    type: "symbol",
    source: SOURCE,
    minzoom: RING_START,
    layout: {
      "icon-image": ["get", "ring"],
      "icon-size": byZoom(RING_START, 0.5, RING_END, 0.8, 16, 1.15),
      "icon-allow-overlap": true,
      "icon-ignore-placement": true,
      "symbol-sort-key": ["get", "order"],
    },
    paint: { "icon-opacity": byZoom(RING_START, 0, RING_END, 1) },
  });
}

export function updateStations(map: MapLibreMap, stations: Stations): void {
  map.getSource<GeoJSONSource>(SOURCE)?.setData(toFeatures(stations));
}

function fade(map: MapLibreMap, layer: string, opacity: number, duration: number, delay: number): void {
  for (const property of ["circle-opacity", "circle-stroke-opacity"] as const) {
    map.setPaintProperty(layer, `${property}-transition`, { duration, delay });
    map.setPaintProperty(layer, property, opacity);
  }
}

/** Fades from one view to the other; `fadeMs` is 0 when the device asks for less motion. */
export function showView(map: MapLibreMap, view: View, fadeMs: number): void {
  const isAvailability = view === "availability";
  fade(map, DOTS.availability, isAvailability ? 1 : 0, fadeMs, 0);
  // Hidden only once the others cover them, so that the map never shows through the dots.
  fade(map, DOTS.stations, isAvailability ? 0 : 1, 0, isAvailability ? fadeMs : 0);
}

export function markStation(map: MapLibreMap, key: StationKey | null): void {
  map.setFilter("selected", ["==", ["get", "key"], key ?? ""]);
}

/** Returns the nearest station whose dot is within 14 px of the point, or null. */
export function stationAt(map: MapLibreMap, { x, y }: Point): StationKey | null {
  const features = map.queryRenderedFeatures(
    [
      [x - REACH, y - REACH],
      [x + REACH, y + REACH],
    ],
    { layers: Object.values(DOTS) },
  );
  let nearest: StationKey | null = null;
  let shortest = Number.POSITIVE_INFINITY;
  for (const { geometry, properties } of features) {
    if (geometry.type !== "Point") continue;
    const centre = map.project(geometry.coordinates as [number, number]);
    const distance = Math.hypot(centre.x - x, centre.y - y);
    if (distance < shortest) {
      shortest = distance;
      nearest = properties.key as StationKey;
    }
  }
  return nearest;
}
