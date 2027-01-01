/**
 * Draws the images that the map places on the stations: each one holds the whole station, with its ring, its
 * centre and its initial, so that where two overlap one covers the other instead of mixing with it.
 */
import { SYSTEMS, type System } from "../data/station-file.ts";
import { cssVariables, TOKENS } from "../tokens.ts";
import { ringName } from "./stations.ts";

/** Pixels of the image per pixel on the map, so that the initial is sharp on a phone. */
export const RING_RATIO = 3;
const SIZE = 48;
const CENTRE = SIZE / 2;
const RADIUS = 18;
const WIDTH = 6;
const OFF_WIDTH = 2;
const SEPARATOR_WIDTH = 2.5;
// 2 px wider than the ring: its white edge tells apart two stations that overlap.
const DISC_RADIUS = RADIUS + WIDTH / 2 + 2;
// About the size of the dot that the map draws under the image, which grows into this one.
const DOT_RADIUS = 9;
const SHARES = Array.from({ length: 21 }, (_, index) => index * 5);

const INITIALS: Readonly<Record<System, string>> = { bicing: "b", ambici: "a" };
const INITIAL_FONT = `700 12px ${cssVariables()["--font"]}, sans-serif`;
// What browsers usually wait for a typeface before they use another one.
const FONT_WAIT_MS = 3_000;

// From the top, clockwise; `from` and `to` are parts of a turn.
const angle = (part: number): number => part * 2 * Math.PI - Math.PI / 2;

function disc(context: CanvasRenderingContext2D, radius: number, colour: string): void {
  context.fillStyle = colour;
  context.beginPath();
  context.arc(CENTRE, CENTRE, radius, 0, 2 * Math.PI);
  context.fill();
}

function arc(context: CanvasRenderingContext2D, from: number, to: number, colour: string, width: number): void {
  context.strokeStyle = colour;
  context.lineWidth = width;
  context.beginPath();
  context.arc(CENTRE, CENTRE, RADIUS, angle(from), angle(to));
  context.stroke();
}

// Straight strips: a gap between the arcs would widen outwards, like a wedge.
function separator(context: CanvasRenderingContext2D, part: number): void {
  const x = Math.cos(angle(part));
  const y = Math.sin(angle(part));
  context.strokeStyle = TOKENS.ui.surface;
  context.lineWidth = SEPARATOR_WIDTH;
  context.beginPath();
  context.moveTo(CENTRE + x * (RADIUS - 4), CENTRE + y * (RADIUS - 4));
  context.lineTo(CENTRE + x * (RADIUS + 4), CENTRE + y * (RADIUS + 4));
  context.stroke();
}

/** The bikes take `share` percent of the ring, in the solid colour, and the free docks the rest, in the soft one. */
function ring(context: CanvasRenderingContext2D, system: System, share: number): void {
  const { solid, soft } = TOKENS.systems[system];
  if (share === 0) arc(context, 0, 1, soft, WIDTH);
  else if (share === 100) arc(context, 0, 1, solid, WIDTH);
  else {
    arc(context, 0, share / 100, solid, WIDTH);
    arc(context, share / 100, 1, soft, WIDTH);
    separator(context, 0);
    separator(context, share / 100);
  }
}

// Centred by its drawing and not by its line: the "a" has no ascender, and would look low.
function initial(context: CanvasRenderingContext2D, letter: string): void {
  context.font = INITIAL_FONT;
  context.fillStyle = TOKENS.ui.surface;
  const box = context.measureText(letter);
  context.fillText(
    letter,
    CENTRE + (box.actualBoundingBoxLeft - box.actualBoundingBoxRight) / 2,
    CENTRE + (box.actualBoundingBoxAscent - box.actualBoundingBoxDescent) / 2,
  );
}

function stationImage(system: System, share: number | null): ImageData {
  const canvas = document.createElement("canvas");
  canvas.width = canvas.height = SIZE * RING_RATIO;
  const context = canvas.getContext("2d");
  if (!context) throw new Error("The browser gives no 2D canvas");
  context.scale(RING_RATIO, RING_RATIO);
  disc(context, DISC_RADIUS, TOKENS.ui.surface);
  if (share === null) arc(context, 0, 1, TOKENS.off, OFF_WIDTH);
  else ring(context, system, share);
  disc(context, DOT_RADIUS, share === null ? TOKENS.off : TOKENS.systems[system].solid);
  initial(context, INITIALS[system]);
  return context.getImageData(0, 0, canvas.width, canvas.height);
}

/** Returns every image by the name that `ringName` gives it, once the typeface of the initials is ready or late. */
export async function ringImages(): Promise<ReadonlyMap<string, ImageData>> {
  // Without its file, or if it is late, the initials are drawn in the typeface of the system.
  await Promise.race([
    document.fonts.load(INITIAL_FONT, Object.values(INITIALS).join("")).catch(() => []),
    new Promise((resolve) => setTimeout(resolve, FONT_WAIT_MS)),
  ]);
  const images = new Map<string, ImageData>();
  for (const system of SYSTEMS) {
    for (const share of [...SHARES, null]) images.set(ringName(system, share), stationImage(system, share));
  }
  return images;
}
