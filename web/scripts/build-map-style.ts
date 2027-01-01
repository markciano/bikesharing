/**
 * Writes `src/map/base-style.json`, the style of the base map, from OpenFreeMap's Positron.
 * Run by hand, when a grey of the tokens changes: `node web/scripts/build-map-style.ts`.
 */
import { writeFile } from "node:fs/promises";
import type { LayerSpecification, StyleSpecification } from "maplibre-gl";
import { TOKENS, type Tokens } from "../src/tokens.ts";

const PROVIDER_STYLE = "https://tiles.openfreemap.org/styles/positron";
const OUTPUT = new URL("../src/map/base-style.json", import.meta.url);

const LEFT_OUT = /shield|country|state|airport|highway-name-path|boundary|ne2/;
/** The size that the map gives to a text whose style sets none, in px. */
const DEFAULT_TEXT_SIZE = 16;
/** In Catalan, or else in the local language. */
const NAME = ["coalesce", ["get", "name:ca"], ["get", "name"]];

type Properties = Record<string, unknown>;

/** Returns a text size by a factor. It is a number, or sizes by zoom in either of the map's formats. */
function scaled(size: unknown, factor: number): unknown {
  const by = (value: unknown) => (typeof value === "number" ? value * factor : ["*", factor, value]);
  if (Array.isArray(size)) {
    // Where the sizes start; from there, every other item is one.
    const first = size[0] === "interpolate" ? 4 : size[0] === "step" ? 2 : undefined;
    if (first === undefined) return by(size);
    return size.map((value, i) => (i >= first && i % 2 === 0 ? by(value) : value));
  }
  if (typeof size === "object" && size !== null && "stops" in size) {
    return { ...size, stops: (size.stops as [number, unknown][]).map(([zoom, value]) => [zoom, by(value)]) };
  }
  return by(size);
}

function fillColour(id: string, map: Tokens["map"]): string {
  if (id === "water") return map.water;
  if (/park|wood/.test(id)) return map.park;
  if (/building|aeroway/.test(id)) return map.building;
  return map.land;
}

function lineColour(id: string, map: Tokens["map"]): string {
  if (id === "waterway") return map.water;
  if (/dashline/.test(id)) return map.land;
  if (/railway/.test(id)) return map.rail;
  if (/casing/.test(id)) return map.casing;
  if (/path|minor/.test(id)) return map.minor;
  return map.road;
}

function withoutIcons(properties: Properties = {}): Properties {
  return Object.fromEntries(Object.entries(properties).filter(([name]) => !name.startsWith("icon-")));
}

function repaintLayer(layer: LayerSpecification, { font, map }: Tokens): LayerSpecification {
  const paint = withoutIcons(layer.paint as Properties);
  const layout = withoutIcons(layer.layout as Properties);
  const repainted = { ...layer, paint, layout } as LayerSpecification;
  if (layer.type === "background") paint["background-color"] = map.land;
  if (layer.type === "line") paint["line-color"] = lineColour(layer.id, map);
  if (layer.type === "fill") {
    paint["fill-color"] = fillColour(layer.id, map);
    delete paint["fill-outline-color"];
  }
  if (layer.type === "symbol") {
    paint["text-color"] = map.label;
    paint["text-halo-color"] = map.land;
    // The provider asks for the English name first.
    if (JSON.stringify(layout["text-field"] ?? "").includes("name")) layout["text-field"] = NAME;
    const fonts = layout["text-font"];
    if (Array.isArray(fonts)) layout["text-font"] = fonts.map((name: string) => name.replace("Noto Sans", font));
    if (layer.id.includes("highway-name")) {
      // Quieter than the other names.
      paint["text-color"] = map.street;
      layout["text-size"] = scaled(layout["text-size"] ?? DEFAULT_TEXT_SIZE, map.streetSize);
    }
    if (layer.id === "highway-name-minor") repainted.minzoom = 15;
  }
  return repainted;
}

function keepsOwnColour(layer: LayerSpecification, tokenColours: unknown[]): boolean {
  // The other types are drawn in a colour even when their style sets none.
  if (!["background", "line", "fill", "symbol"].includes(layer.type)) return true;
  return Object.entries(layer.paint ?? {}).some(
    ([name, value]) => /-(color|pattern|gradient)$/.test(name) && !tokenColours.includes(value),
  );
}

/**
 * Returns the style without the layers that the page does not use, in the greys of the tokens and with no icons.
 * Throws with the names of the layers that keep a colour of their own.
 */
export function repaint(style: StyleSpecification, tokens: Tokens): StyleSpecification {
  const layers = style.layers
    .filter((layer) => !LEFT_OUT.test(layer.id) && !("source" in layer && layer.source === "ne2_shaded"))
    .map((layer) => repaintLayer(layer, tokens));

  const tokenColours: unknown[] = Object.values(tokens.map);
  const foreign = layers.filter((layer) => keepsOwnColour(layer, tokenColours)).map((layer) => layer.id);
  if (foreign.length > 0) throw new Error(`Layers with a colour of their own: ${foreign.join(", ")}`);

  const { sprite: _sprite, sources, ...rest } = style;
  const { ne2_shaded: _shaded, ...usedSources } = sources;
  return { ...rest, glyphs: "/glyphs/{fontstack}/{range}.pbf", sources: usedSources, layers };
}

if (import.meta.main) {
  const response = await fetch(PROVIDER_STYLE);
  if (!response.ok) throw new Error(`${PROVIDER_STYLE} answered ${response.status}`);
  const style = repaint((await response.json()) as StyleSpecification, TOKENS);
  await writeFile(OUTPUT, `${JSON.stringify(style, null, 2)}\n`);
  console.log(`Written ${style.layers.length} layers to ${OUTPUT.pathname}`);
}
