/** The design tokens: the colours, sizes, typeface and movement that several parts share. */
import type { System } from "./data/station-file.ts";

interface SystemColours {
  /** Dots and bikes. */
  readonly solid: string;
  /** Free docks, and stations without problems in the availability view. */
  readonly soft: string;
  readonly bikesText: string;
  readonly docksText: string;
}

export interface Tokens {
  /** The name of the map's letters; the styles use the one of `--font`. */
  readonly font: string;
  readonly map: {
    readonly land: string;
    readonly park: string;
    readonly water: string;
    readonly building: string;
    readonly road: string;
    readonly minor: string;
    readonly casing: string;
    readonly rail: string;
    readonly label: string;
    /** Logos of metro and train, painted into their image files by the tool that makes them. */
    readonly logo: string;
    /** Names of the streets. */
    readonly street: string;
    /** Size of the names of the streets, as a proportion of the base map's own. */
    readonly streetSize: number;
  };
  readonly ui: {
    readonly surface: string;
    readonly text: string;
    readonly muted: string;
    readonly line: string;
    readonly radius: string;
  };
  readonly systems: Readonly<Record<System, SystemColours>>;
  /** Stations out of service. */
  readonly off: string;
}

export const TOKENS: Tokens = {
  font: "Inter",
  map: {
    land: "#e7e7e5",
    park: "#dbdbd8",
    water: "#cacccd",
    building: "#ddddda",
    road: "#ffffff",
    minor: "#f4f4f3",
    casing: "#cececb",
    rail: "#cbcbc8",
    label: "#666664",
    logo: "#555553",
    street: "#7c7c7a",
    streetSize: 0.92,
  },
  ui: {
    surface: "#ffffff",
    text: "#1c1c1b",
    muted: "#666664",
    line: "#e2e2e0",
    radius: "14px",
  },
  // The red is AMBici's Bright Red U, and the blue approximates its Reflex Blue U.
  // The colours of the numbers are darker than the ring's, so that they can be read on white: the bikes at 4.5:1
  // or more. The free docks stay lower, at about 2.7:1 in Bicing and 3.5:1 in AMBici: any darker, and they no
  // longer look like the soft part of the ring, which also shows them.
  systems: {
    bicing: { solid: "#ff3b0f", soft: "#ffb3a1", bikesText: "#d92b00", docksText: "#ee7d65" },
    ambici: { solid: "#344893", soft: "#aeb6d6", bikesText: "#344893", docksText: "#7a86b8" },
  },
  off: "#7d7d7b",
};

/** Duration of every transition, in ms. */
export const TRANSITION_MS = 300;

/** Returns the tokens as CSS variables, e.g. `--bicing-solid`. */
export function cssVariables(): Readonly<Record<string, string>> {
  const { map, ui, systems, off } = TOKENS;
  return {
    // The name that the package of the typeface declares, not that of the map's letters.
    "--font": '"Inter Variable"',
    "--land": map.land,
    "--surface": ui.surface,
    "--text": ui.text,
    "--muted": ui.muted,
    "--line": ui.line,
    "--radius": ui.radius,
    "--bicing-solid": systems.bicing.solid,
    "--bicing-soft": systems.bicing.soft,
    "--ambici-solid": systems.ambici.solid,
    "--ambici-soft": systems.ambici.soft,
    "--off": off,
    "--transition": `${TRANSITION_MS}ms`,
    "--ease": "cubic-bezier(0.3, 0, 0.1, 1)",
  };
}
