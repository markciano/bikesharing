# Web style guide

The rules that keep the public page looking like one page, for whoever builds or changes it. The images show how it looks; the text gives only what an image cannot say.

- **Reasons and rejected options:** [s024 › Decided at framing](spikes/s024-web-page.md#12-decided-at-framing).
- **Exact values:** the mock-up's [`styles.js`](../spikes/web-page/visual-style/styles.js), named here by their role.
- TODO(T041): replace the images with a living style guide, a page that shows the real components and tokens, when the page is built.

## Principles

1. **Colour is for the data:** the map and the panels are neutral.
2. **One meaning per colour,** in the map, the card and the chart.
3. **Understood without instructions:** a legend only where the drawing cannot explain itself.
4. **The phone first,** then the extra space of a computer.

## Colour

| Tone | Means |
|---|---|
| Red, dark blue (`solid`) | Bicing, AMBici, and their bikes |
| The same hue, lighter (`soft`) | Free docks |
| The same hue, for numbers (`bikesText`, `docksText`) | The number of bikes, the number of free docks |
| Grey (`off`) | Out of service |

- **Text** has a contrast of at least 4.5:1 (WCAG 2.2, AA). The one exception is Bicing's number of free docks, at about 3.2:1, since a darker tone no longer looks like its ring.
- **Soft tones** are too light to give a figure alone: the solid part or a number goes with them. They are lighter colours, not transparent ones.

## Texts

The typeface is Inter. The texts are in Spanish:

| Subject | Write |
|---|---|
| Page and systems, always in lowercase | "bikesharing", "bicing", "ambici" |
| Free docks | "huecos", not "anclajes libres" |
| Capacity | "Capacidad: 27" |
| +P station | "Estación **+P**", with no explanation |
| Time, in local time | "21:45h" |
| Day and time | "miércoles 30-12-2026, 21:45h" |
| Last complete day | "ayer", or its date when it is an earlier day |

## Stations on the map

From far, a switch chooses what the dots show. All dots have the same size.

| "estaciones" | "disponibilidad" |
|---|---|
| ![Map from far with every station in the colour of its system](images/web-style-guide/map-stations.png) | ![Map from far where full, empty and out-of-service stations stand out](images/web-style-guide/map-availability.png) |

From near, both are the same: the solid part of the ring is bikes and the soft part, free docks. An out-of-service station is grey and has no numbers.

![Stations from near, with their ring, initial and numbers](images/web-style-guide/map-near.png)

Base map in the images: [OpenFreeMap](https://openfreemap.org/), © [OpenMapTiles](https://openmaptiles.org/), data from [OpenStreetMap](https://www.openstreetmap.org/copyright).

TODO(T041.1): decide the typeface of the letters and numbers on the map, now Noto Sans, with the base map.

## Station card and use of the fleet

| Station card | Use of the fleet |
|---|---|
| ![Card of a station with its bikes, free docks and capacity](images/web-style-guide/station-card.png) | ![Table and line chart of the bikes in use during the day](images/web-style-guide/fleet-use.png) |

- **Card:** a notice appears only when it applies: out of service, a frozen count, or a +P station.
- **Use of the fleet:** the switch changes only the chart, and the table always gives both units. The chart has one axis at a time. The panel can be folded on every screen: it starts open on a computer and folded on a phone.
- **On a phone,** the card takes the place of the use of the fleet; on a computer, both are seen at once, and the author and the links sit at the top right, above the card.
