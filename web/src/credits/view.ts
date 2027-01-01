/** Draws the credits of the base map and of the data, and folds and unfolds them. */
import type { Texts } from "../texts/es.ts";
import "./credits.css";

// As OpenStreetMap's guidelines allow.
const FOLD_AFTER_MS = 5_000;
const TEXT_ID = "credits-text";

export interface Credits {
  stationsVisible(): void;
  firstMove(): void;
}

function link(name: string, url: string): HTMLAnchorElement {
  const anchor = document.createElement("a");
  anchor.href = url;
  // In a new tab, so that the visitor keeps the map as it was.
  anchor.target = "_blank";
  anchor.rel = "noopener";
  anchor.textContent = name;
  return anchor;
}

function group(...parts: (string | Node)[]): HTMLSpanElement {
  const span = document.createElement("span");
  span.append(...parts);
  return span;
}

// Fixed text: the one that the provider of the map sends could hold code.
function createText({ credits }: Texts): HTMLParagraphElement {
  const text = document.createElement("p");
  text.className = "credits-text";
  text.append(
    group(
      `${credits.data} `,
      link("Bicing", "https://www.bicing.barcelona/"),
      ` ${credits.and} `,
      link("AMBici", "https://www.ambici.cat/"),
    ),
    // The two that their licences require; OpenFreeMap, which serves the map, leaves its own name optional.
    group(
      `${credits.map} © `,
      link("OpenMapTiles", "https://openmaptiles.org/"),
      " © ",
      link("OpenStreetMap", "https://www.openstreetmap.org/copyright"),
    ),
  );
  return text;
}

export function startCredits(root: HTMLElement, texts: Texts): Credits {
  const clip = document.createElement("div");
  clip.className = "credits-clip";
  clip.append(createText(texts));
  const fold = document.createElement("div");
  fold.className = "credits-fold";
  fold.id = TEXT_ID;
  fold.append(clip);

  const toggle = document.createElement("button");
  toggle.type = "button";
  toggle.className = "credits-toggle";
  toggle.textContent = "i";
  toggle.setAttribute("aria-label", texts.screenReader.credits);
  toggle.setAttribute("aria-controls", TEXT_ID);

  let isOpen = true;
  let isToggleUsed = false;
  const show = (open: boolean) => {
    isOpen = open;
    root.classList.toggle("open", open);
    toggle.setAttribute("aria-expanded", String(open));
  };

  toggle.addEventListener("click", () => {
    isToggleUsed = true;
    show(!isOpen);
  });
  root.classList.add("panel", "credits");
  root.append(fold, toggle);
  show(true);

  return {
    stationsVisible() {
      setTimeout(() => {
        // The visitor who has used the button has already decided.
        if (!isToggleUsed) show(false);
      }, FOLD_AFTER_MS);
    },
    firstMove: () => show(false),
  };
}
