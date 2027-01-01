/** The provider's style of the base map, turned into that of the page. */
import type { LayerSpecification, StyleSpecification } from "maplibre-gl";
import { describe, expect, it } from "vitest";
import { repaint } from "../../../scripts/build-map-style.ts";
import { TOKENS } from "../../../src/tokens.ts";

const TILES = { source: "openmaptiles", "source-layer": "any" };

const KEPT: LayerSpecification[] = [
  { id: "background", type: "background", paint: { "background-color": "#abcdef" } },
  { id: "water", type: "fill", ...TILES, paint: { "fill-color": "#0000ff", "fill-outline-color": "#00ffff" } },
  { id: "park", type: "fill", ...TILES, paint: { "fill-color": "#00ff00" } },
  { id: "highway_minor", type: "line", ...TILES },
  {
    id: "highway-name-minor",
    type: "symbol",
    ...TILES,
    layout: {
      "text-field": "{name}",
      "text-font": ["Noto Sans Regular"],
      "text-size": ["interpolate", ["linear"], ["zoom"], 13, 10, 18, 14],
    },
    paint: { "text-color": "#ff0000", "text-halo-color": "#ffff00" },
  },
  {
    id: "label_city",
    type: "symbol",
    ...TILES,
    layout: { "text-field": "{name}", "text-font": ["Noto Sans Bold"], "icon-image": "circle", "icon-size": 0.4 },
    paint: { "text-color": "#ff0000", "icon-color": "#ff00ff" },
  },
];

const LEFT_OUT: LayerSpecification[] = [
  { id: "ne2_shaded", type: "raster", source: "ne2_shaded" },
  { id: "boundary_3", type: "line", ...TILES, paint: { "line-color": "#123456" } },
  { id: "label_country_1", type: "symbol", ...TILES },
  { id: "label_state", type: "symbol", ...TILES },
  { id: "airport", type: "symbol", ...TILES },
  { id: "highway-name-path", type: "symbol", ...TILES },
  { id: "highway-shield-non-us", type: "symbol", ...TILES },
];

const providerStyle = (...extra: LayerSpecification[]): StyleSpecification => ({
  version: 8,
  sprite: "https://tiles.example.org/sprites/positron",
  glyphs: "https://tiles.example.org/fonts/{fontstack}/{range}.pbf",
  sources: {
    openmaptiles: { type: "vector", url: "https://tiles.example.org/planet" },
    ne2_shaded: { type: "raster", tiles: ["https://tiles.example.org/{z}/{x}/{y}.png"] },
  },
  layers: [...KEPT, ...LEFT_OUT, ...extra],
});

const layerOf = (style: StyleSpecification, id: string) => style.layers.find((layer) => layer.id === id);

describe("repaint", () => {
  // Verifies d018 R22
  it("returns only colours of the tokens", () => {
    const style = repaint(providerStyle(), TOKENS);

    const colours = style.layers.flatMap((layer) =>
      Object.entries(layer.paint ?? {}).filter(([name]) => name.endsWith("-color")).map(([, value]) => value),
    );
    const tokenColours: unknown[] = Object.values(TOKENS.map);
    expect(colours.length).toBeGreaterThanOrEqual(KEPT.length);
    expect(colours.filter((colour) => !tokenColours.includes(colour))).toEqual([]);
  });

  // Verifies d018 R22
  it("leaves out the layers that the page does not use", () => {
    const style = repaint(providerStyle(), TOKENS);

    expect(style.layers.map((layer) => layer.id)).toEqual(KEPT.map((layer) => layer.id));
    expect(Object.keys(style.sources)).toEqual(["openmaptiles"]);
  });

  // Verifies d018 R22
  it("fails with the names of the layers that keep a colour of the provider", () => {
    const style = providerStyle(
      { id: "new_circles", type: "circle", ...TILES, paint: { "circle-color": "#ff0000" } },
      { id: "new_default_colour", type: "circle", ...TILES },
      { id: "new_pattern", type: "fill", ...TILES, paint: { "fill-pattern": "dots" } },
    );

    expect(() => repaint(style, TOKENS)).toThrow(/new_circles, new_default_colour, new_pattern$/);
  });

  it("removes the icons", () => {
    const style = repaint(providerStyle(), TOKENS);

    expect(style.sprite).toBeUndefined();
    expect(JSON.stringify(style.layers)).not.toContain("icon-");
  });

  it("writes the names in the letters of the page", () => {
    const style = repaint(providerStyle(), TOKENS);

    expect(style.glyphs).toBe("/glyphs/{fontstack}/{range}.pbf");
    expect(layerOf(style, "label_city")?.layout).toMatchObject({ "text-font": ["Inter Bold"] });
  });

  // Verifies d018 R22
  it("writes the names in Catalan, or else in the local language, and never in English", () => {
    const english = ["coalesce", ["get", "name_en"], ["get", "name"]];
    const park = { id: "park_name", type: "symbol", ...TILES, layout: { "text-field": english } } as LayerSpecification;
    const style = repaint(providerStyle(park), TOKENS);

    const names = ["label_city", "park_name"].map((id) => layerOf(style, id)?.layout);
    const catalanOrLocal = { "text-field": ["coalesce", ["get", "name:ca"], ["get", "name"]] };
    expect(names).toMatchObject([catalanOrLocal, catalanOrLocal]);
  });

  it("makes the names of the streets smaller at every zoom", () => {
    const style = repaint(providerStyle(), TOKENS);

    const { streetSize } = TOKENS.map;
    expect(layerOf(style, "highway-name-minor")?.layout).toMatchObject({
      "text-size": ["interpolate", ["linear"], ["zoom"], 13, 10 * streetSize, 18, 14 * streetSize],
    });
  });
});
