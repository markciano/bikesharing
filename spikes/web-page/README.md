# Web page mock-up

Throwaway mock-up that helps decide how the page looks and moves. The decisions are in the report, [s024](../../docs/spikes/s024-web-page.md).

## Prerequisites

- Python 3, only to serve the files on the local machine.
- An internet connection: the map library (MapLibre GL JS 5.24.2), the typefaces (Google Fonts) and the base map (OpenFreeMap) are loaded from the web.
- `data/latest-station-count.json`: a copy of the file the page publishes, ignored by Git.

## Screen layout

- **Question:** which colours does the page have, how does each station look at each distance, and where does each panel go, so that a phone keeps its map clear and its controls near the thumb?
- **Evidence for:** [s024 › D3](../../docs/spikes/s024-web-page.md#d3-stations-on-the-map), [D4](../../docs/spikes/s024-web-page.md#d4-station-card) and [D5](../../docs/spikes/s024-web-page.md#d5-visual-direction-and-screen-sizes).
- **Input:** `data/latest-station-count.json`. The chart of the fleet's use shows invented data, since its file is not published yet.
- **Files,** in `screen-layout/`:
  - `styles.js`: the colours, the typeface and the corners;
  - `mockup.html`, `mockup.css` and `mockup.js`: the page, with a switch between the stations and their availability;
  - `glyphs.js`: draws the letters of the map in the page's typeface, with TinySDF 2.0.6, loaded from the web;
  - `logos/`: the original logos of the metro, FGC and Rodalies, which `mockup.js` crops to their symbol;
  - `index.html`: the page at phone and computer size, side by side.
- **Command:** start the server from the project root, then open the address. `Ctrl+C` stops it.

  ```bash
  python3 -m http.server 8041 --bind 127.0.0.1 --directory spikes/web-page
  ```

- **Open:** <http://127.0.0.1:8041/screen-layout/>, or <http://127.0.0.1:8041/screen-layout/mockup.html> for the page alone. With `mockup.html?late` it shows the notice of late data.
- **Output:** the page on screen, in a few seconds.
