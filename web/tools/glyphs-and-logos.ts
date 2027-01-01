/**
 * Generates the files of letters (glyphs) and the logos that the map loads, and downloads them.
 * In the name of each file, `__` takes the place of each `/` of its path in `web/public/`.
 */
import "@fontsource-variable/inter/wght.css";
import "@fontsource-variable/inter/wght-italic.css";
import TinySDF from "@mapbox/tiny-sdf";
import { cssVariables, TOKENS } from "../src/tokens.ts";
import fgc from "./logos/fgc.png";
import metro from "./logos/metro.png";
import rodalies from "./logos/rodalies.png";

const FONT_FAMILY = cssVariables()["--font"];
const FALLBACK = "sans-serif";

const STACKS = [
  { name: `${TOKENS.font} Regular`, weight: "400", style: "normal" },
  { name: `${TOKENS.font} Bold`, weight: "700", style: "normal" },
  { name: `${TOKENS.font} Italic`, weight: "400", style: "italic" },
];
type Stack = (typeof STACKS)[number];

/** They hold the letters of Catalan and Spanish and their signs. */
const RANGES: [first: number, last: number][] = [[0, 255], [256, 511], [8192, 8447]];

// The size, margin and softness that the map expects in every file.
const GLYPH_SIZE = 24;
const GLYPH_FORMAT = { fontSize: GLYPH_SIZE, buffer: 3, radius: 8, cutoff: 0.25 };
/** From the top of the line to the baseline of the letters, about the same as in OpenFreeMap's files. */
const BASELINE = 26;

/**
 * crop: the symbol without its text, as x, y, width and height in the original; size: on the map, in px;
 * white: the area behind the letter, painted white in case the original has it transparent.
 */
interface Logo {
  name: string;
  url: string;
  crop: [x: number, y: number, width: number, height: number];
  size: [width: number, height: number];
  white: [x: number, y: number, width: number, height: number];
}

const LOGOS: Logo[] = [
  { name: "metro", url: metro, crop: [0, 0, 330, 248], size: [24, 18], white: [100, 66, 130, 116] },
  { name: "fgc", url: fgc, crop: [0, 0, 206, 206], size: [16, 16], white: [2, 2, 202, 202] },
  { name: "rodalies", url: rodalies, crop: [0, 0, 108, 108], size: [16, 16], white: [2, 2, 104, 104] },
];
/** Image pixels per px on the map, so that the logos are sharp on a phone. */
const LOGO_RATIO = 3;

/** Chrome drops some of the downloads that start at the same time. */
const PAUSE_BETWEEN_DOWNLOADS_MS = 300;

type Bytes = ArrayLike<number> & Iterable<number>;
type Glyph = ReturnType<TinySDF["draw"]>;

// The files of letters are protocol buffers: each field is its number and type, then its value.
function varint(n: number): number[] {
  const out: number[] = [];
  while (n > 127) {
    out.push((n & 127) | 128);
    n >>>= 7;
  }
  return [...out, n];
}
const numberField = (field: number, n: number) => [...varint(field << 3), ...varint(n)];
const signedField = (field: number, n: number) => numberField(field, n < 0 ? -2 * n - 1 : 2 * n);
const bytesField = (field: number, data: Bytes) => [...varint((field << 3) | 2), ...varint(data.length), ...data];
const textField = (field: number, text: string) => bytesField(field, new TextEncoder().encode(text));

/** Control, invisible and unassigned characters are left out, since they have no drawing. */
function charactersOf([first, last]: [number, number]): string[] {
  const all = Array.from({ length: last - first + 1 }, (_, i) => String.fromCharCode(first + i));
  return all.filter((character) => !/\p{C}/u.test(character));
}

function isSameDrawing(a: Glyph, b: Glyph): boolean {
  return (
    a.glyphAdvance === b.glyphAdvance &&
    a.data.length === b.data.length &&
    a.data.every((value, i) => value === b.data[i])
  );
}

async function glyphFile(stack: Stack, range: [number, number]) {
  const characters = charactersOf(range);
  const cssFont = `${stack.style} ${stack.weight} ${GLYPH_SIZE}px ${FONT_FAMILY}`;
  await document.fonts.load(cssFont, characters.join(""));

  const style = { ...GLYPH_FORMAT, fontWeight: stack.weight, fontStyle: stack.style };
  const sdf = new TinySDF({ ...style, fontFamily: `${FONT_FAMILY}, ${FALLBACK}` });
  const fallbackSdf = new TinySDF({ ...style, fontFamily: FALLBACK });

  const otherTypeface: string[] = [];
  const letters: number[][] = [];
  for (const character of characters) {
    const glyph = sdf.draw(character);
    // The typeface's files declare the characters they cover, but can lack some of them:
    // those come out the same as without the typeface. A space has no drawing to compare.
    const isDeclared = (await document.fonts.load(cssFont, character)).length > 0;
    const isBlank = glyph.glyphWidth === 0 || glyph.glyphHeight === 0;
    if (!isBlank && (!isDeclared || isSameDrawing(glyph, fallbackSdf.draw(character)))) otherTypeface.push(character);
    letters.push(
      bytesField(3, [
        ...numberField(1, character.charCodeAt(0)),
        ...bytesField(2, glyph.data),
        ...numberField(3, glyph.glyphWidth),
        ...numberField(4, glyph.glyphHeight),
        ...signedField(5, glyph.glyphLeft),
        ...signedField(6, glyph.glyphTop - BASELINE),
        ...numberField(7, Math.round(glyph.glyphAdvance)),
      ]),
    );
  }

  const rangeName = range.join("-");
  const content = bytesField(1, [...textField(1, stack.name), ...textField(2, rangeName), ...letters.flat()]);
  return {
    name: `glyphs__${stack.name}__${rangeName}.pbf`,
    blob: new Blob([new Uint8Array(content)], { type: "application/x-protobuf" }),
    otherTypeface,
  };
}

/**
 * Turns the colour of a logo into the grey of the tokens and keeps its white, with the
 * shades between both at the edges of its symbol.
 */
function paintInGrey(context: OffscreenCanvasRenderingContext2D, width: number, height: number) {
  const grey = [1, 3, 5].map((start) => parseInt(TOKENS.map.logo.slice(start, start + 2), 16));
  const pixels = context.getImageData(0, 0, width, height);
  // A colour of a network has a channel near 0 and white has none, so the lowest channel
  // of a pixel tells how much white it has, in proportion to keep the edges smooth.
  const lowestOf = (i: number) => Math.min(...pixels.data.subarray(i, i + 3));
  let lowestOfColour = 255;
  for (let i = 0; i < pixels.data.length; i += 4) {
    if (pixels.data[i + 3] === 255) lowestOfColour = Math.min(lowestOfColour, lowestOf(i));
  }
  for (let i = 0; i < pixels.data.length; i += 4) {
    const whiteness = Math.max(lowestOf(i) - lowestOfColour, 0) / (255 - lowestOfColour);
    grey.forEach((channel, c) => (pixels.data[i + c] = channel + (255 - channel) * whiteness));
  }
  context.putImageData(pixels, 0, 0);
}

async function logoFile({ name, url, crop, size, white }: Logo) {
  const image = new Image();
  image.src = url;
  await image.decode();
  const [width, height] = [size[0] * LOGO_RATIO, size[1] * LOGO_RATIO];
  const canvas = new OffscreenCanvas(width, height);
  const context = canvas.getContext("2d");
  if (!context) throw new Error("the browser cannot draw the logos");
  const [scaleX, scaleY] = [width / crop[2], height / crop[3]];
  context.fillStyle = "#ffffff";
  context.fillRect(white[0] * scaleX, white[1] * scaleY, white[2] * scaleX, white[3] * scaleY);
  context.imageSmoothingQuality = "high";
  context.drawImage(image, ...crop, 0, 0, width, height);
  paintInGrey(context, width, height);
  return { name: `logos__${name}.png`, blob: await canvas.convertToBlob({ type: "image/png" }) };
}

async function download({ name, blob }: { name: string; blob: Blob }) {
  const link = document.createElement("a");
  link.href = URL.createObjectURL(blob);
  link.download = name;
  link.click();
  await new Promise((resolve) => setTimeout(resolve, PAUSE_BETWEEN_DOWNLOADS_MS));
}

function elementById(id: string): HTMLElement {
  const element = document.getElementById(id);
  if (!element) throw new Error(`the page has no element ${id}`);
  return element;
}

async function generate() {
  const status = elementById("status");
  const list = elementById("other-typeface");
  list.replaceChildren();
  status.textContent = "Generating…";
  try {
    let count = 0;
    for (const stack of STACKS) {
      for (const range of RANGES) {
        const file = await glyphFile(stack, range);
        await download(file);
        count += 1;
        if (file.otherTypeface.length === 0) continue;
        const item = document.createElement("li");
        item.textContent = `${stack.name}, ${range.join("-")}: ${file.otherTypeface.join(" ")}`;
        list.append(item);
      }
    }
    for (const logo of LOGOS) {
      await download(await logoFile(logo));
      count += 1;
    }
    if (!list.hasChildNodes()) list.append("None");
    status.textContent = `Done: ${count} files.`;
  } catch (error) {
    status.textContent = `Failed: ${error instanceof Error ? error.message : error}`;
  }
}

elementById("generate").addEventListener("click", generate);
