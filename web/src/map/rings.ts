/** Draws the images of the rings that the map places on the stations. */
import { SYSTEMS } from "../data/station-file.ts";
import { TOKENS } from "../tokens.ts";
import { ringName } from "./stations.ts";

// Pixels of the image per pixel on the map, so that the ring is sharp.
const RATIO = 2;
const SIZE = 48;
const CENTRE = SIZE / 2;
const RADIUS = 18;
const WIDTH = 6;
const OFF_WIDTH = 2;
const SEPARATOR_WIDTH = 2.5;
const SHARES = Array.from({ length: 21 }, (_, index) => index * 5);

// From the top, clockwise; `from` and `to` are parts of a turn.
const angle = (part: number): number => part * 2 * Math.PI - Math.PI / 2;

/** `draw` paints on a white disc, which keeps the base map out of the ring. */
function image(draw: (context: CanvasRenderingContext2D) => void): ImageData {
  const canvas = document.createElement("canvas");
  canvas.width = canvas.height = SIZE * RATIO;
  const context = canvas.getContext("2d");
  if (!context) throw new Error("The browser gives no 2D canvas");
  context.scale(RATIO, RATIO);
  context.fillStyle = TOKENS.ui.surface;
  context.beginPath();
  context.arc(CENTRE, CENTRE, RADIUS + 4, 0, 2 * Math.PI);
  context.fill();
  draw(context);
  return context.getImageData(0, 0, canvas.width, canvas.height);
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
function ringImage({ solid, soft }: { solid: string; soft: string }, share: number): ImageData {
  return image((context) => {
    if (share === 0) arc(context, 0, 1, soft, WIDTH);
    else if (share === 100) arc(context, 0, 1, solid, WIDTH);
    else {
      arc(context, 0, share / 100, solid, WIDTH);
      arc(context, share / 100, 1, soft, WIDTH);
      separator(context, 0);
      separator(context, share / 100);
    }
  });
}

/** Returns every ring by the name that `ringName` gives it. */
export function ringImages(): ReadonlyMap<string, ImageData> {
  const images = new Map<string, ImageData>();
  images.set(
    ringName("bicing", null),
    image((context) => arc(context, 0, 1, TOKENS.off, OFF_WIDTH)),
  );
  for (const system of SYSTEMS) {
    for (const share of SHARES) images.set(ringName(system, share), ringImage(TOKENS.systems[system], share));
  }
  return images;
}
