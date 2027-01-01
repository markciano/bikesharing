/**
 * Decides where the map opens, and how far it moves to leave a station in sight.
 * Distances are in CSS pixels of the window.
 */

export interface Camera {
  readonly center: [longitude: number, latitude: number];
  readonly zoom: number;
}

/** Zoom at which a link to a station opens. */
export const STATION_ZOOM = 15.5;
/** Room that a station needs around its centre, for its ring and its numbers. */
export const STATION_MARGIN = 48;

// A narrower window is a phone's.
const PHONE_LIMIT = 800;

export function openingCamera(windowWidth: number): Camera {
  return windowWidth < PHONE_LIMIT ? { center: [2.15, 41.395], zoom: 11 } : { center: [2.13, 41.395], zoom: 12 };
}

/** How much of each edge of the window the panels cover. */
export interface CoveredEdges {
  readonly top: number;
  readonly right: number;
  readonly bottom: number;
  readonly left: number;
}

export interface Size {
  readonly width: number;
  readonly height: number;
}

export interface Point {
  readonly x: number;
  readonly y: number;
}

/** Returns the centre of the part of the window that the panels leave free. */
export function freeCentre(size: Size, covered: CoveredEdges): Point {
  return {
    x: (covered.left + size.width - covered.right) / 2,
    y: (covered.top + size.height - covered.bottom) / 2,
  };
}

// One direction of the shift: `start` and `end` limit the free part.
function shiftAlong(position: number, start: number, end: number): number {
  const first = start + STATION_MARGIN;
  const last = end - STATION_MARGIN;
  // Where both margins do not fit, the station goes to the centre.
  if (first > last) return (start + end) / 2 - position;
  return Math.min(last, Math.max(first, position)) - position;
}

/**
 * Returns the shortest shift of the point on the screen that puts it, with its margin, in the free part;
 * null if it is there already. The map moves by the opposite amount.
 */
export function shiftToShow(point: Point, size: Size, covered: CoveredEdges): Point | null {
  const x = shiftAlong(point.x, covered.left, size.width - covered.right);
  const y = shiftAlong(point.y, covered.top, size.height - covered.bottom);
  return x === 0 && y === 0 ? null : { x, y };
}
