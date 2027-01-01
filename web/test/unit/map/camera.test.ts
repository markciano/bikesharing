/** Where the map opens, and how far it moves to leave a station in sight. */
import { describe, expect, it } from "vitest";
import { freeCentre, openingCamera, shiftToShow, STATION_MARGIN } from "../../../src/map/camera.ts";

const WINDOW = { width: 400, height: 800 };
const CLOSED = { top: 0, right: 0, bottom: 0, left: 0 };
const AT_BOTTOM = { ...CLOSED, bottom: 300 };
const AT_RIGHT = { ...CLOSED, right: 150 };

// Verifies d018 R10
describe("openingCamera", () => {
  it("opens as on a phone in a window narrower than 800 px", () => {
    expect(openingCamera(799)).toEqual({ center: [2.15, 41.395], zoom: 11 });
  });

  it("opens as on a computer from 800 px", () => {
    expect(openingCamera(800)).toEqual({ center: [2.13, 41.395], zoom: 12 });
  });
});

// Verifies d018 R35
describe("freeCentre", () => {
  it.each([
    ["the card at the bottom", AT_BOTTOM, { x: 200, y: 250 }],
    ["the card at the right", AT_RIGHT, { x: 125, y: 400 }],
    ["no card", CLOSED, { x: 200, y: 400 }],
  ])("is the centre of the free part with %s", (_case, covered, expected) => {
    expect(freeCentre(WINDOW, covered)).toEqual(expected);
  });
});

// Verifies d018 R51
describe("shiftToShow", () => {
  it("is null for a station in sight", () => {
    expect(shiftToShow({ x: 200, y: 200 }, WINDOW, AT_BOTTOM)).toBeNull();
  });

  it("is null for a station exactly a margin away from the covered edge", () => {
    const point = { x: 200, y: 500 - STATION_MARGIN };

    expect(shiftToShow(point, WINDOW, AT_BOTTOM)).toBeNull();
  });

  it.each([
    ["the card at the bottom", { x: 200, y: 600 }, AT_BOTTOM, { x: 0, y: -148 }],
    ["the card at the right", { x: 390, y: 400 }, AT_RIGHT, { x: -188, y: 0 }],
    ["the edges of the window", { x: 10, y: -20 }, CLOSED, { x: 38, y: 68 }],
  ])("is the shortest shift out of %s", (_case, point, covered, expected) => {
    expect(shiftToShow(point, WINDOW, covered)).toEqual(expected);
  });

  it("moves to the centre only in the direction in which the margins do not fit", () => {
    // 80 px of free height are less than both margins; the free width is enough.
    const covered = { ...CLOSED, bottom: 720 };

    expect(shiftToShow({ x: 100, y: 600 }, WINDOW, covered)).toEqual({ x: 0, y: -560 });
  });

  it("is null for a station already at the centre of a free part smaller than the margins", () => {
    const covered = { ...CLOSED, bottom: 720 };

    expect(shiftToShow({ x: 100, y: 40 }, WINDOW, covered)).toBeNull();
  });
});
