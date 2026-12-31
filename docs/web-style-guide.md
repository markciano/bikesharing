# Web style guide

The rules that keep the public page looking like one page, for whoever builds or changes it. The images show how it looks; the text gives only what an image cannot say, and prevails where they differ.

- **Reasons and rejected options:** [s024 › Decided at framing](spikes/s024-web-page.md#12-decided-at-framing).
- **Exact values:** the mock-up's [`styles.js`](../spikes/web-page/screen-layout/styles.js), named here by their role.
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

The typeface is Inter, on the map too. The texts are in Spanish, in a file apart from the code so that they can be translated:

| Subject | Write |
|---|---|
| Page and systems, always in lowercase | "bikesharing", "bicing", "ambici" |
| States of a station, with a capital | "Llena", "Vacía", "Fuera de servicio" |
| Free docks | "huecos", not "anclajes libres" |
| Labels and options of a switch, with a capital | "Bicis", "Huecos", "Capacidad"; "Estaciones", "Disponibilidad" |
| +P station | "Estación **+P**", with no explanation |
| Places that are neither a bike nor a free dock | "2 plazas no disponibles, según bicing", with no cause |
| More bikes and free docks than places | "Más bicis y huecos que plazas, según ambici"; not shown in a +P station |
| Notices | One per line, with no full stop |
| Time, in local time | "21:45h" |
| Day and time | "miércoles 30-12-2026, 21:45h" |
| Last complete day | "ayer", or its date when it is an earlier day |

## Layout

The mock-up in `spikes/web-page/screen-layout/` shows it. The images of this guide do not include it.

| Part | Phone | Computer |
|---|---|---|
| Menu, once there is a second area | Square button at the top left | The same |
| Title box: page, time of the data and contact | Square button with an "i" at the top right. It starts open and folds after 3 s or when the map moves | Top right, always open |
| Notice of late data | At the top, between the two buttons, always in sight | At the top, in the centre |
| Switch of the map with its legend | At the bottom, over the use of the fleet | The same, at the left |
| Station card | At the bottom, in the place of the use of the fleet | At the right, under the title box |
| Credits of the base map | Over the switch, at the left | Bottom right |

What opens at the bottom pushes up what is over it. On a phone, the menu and the title box do not fit open together, so opening one folds the other.

## Stations on the map

From far, a switch chooses what the dots show. All dots have the same size.

| "Estaciones" | "Disponibilidad" |
|---|---|
| ![Map from far with every station in the colour of its system](images/web-style-guide/map-stations.png) | ![Map from far where full, empty and out-of-service stations stand out](images/web-style-guide/map-availability.png) |

From near, both are the same: the solid part of the ring is bikes and the soft part, free docks. An out-of-service station is grey and has no numbers.

![Stations from near, with their ring, initial and numbers](images/web-style-guide/map-near.png)

Metro and train stations appear from zoom 14, under the bike stations: the original logo of their network, in its own colours and without its text, 16 px wide (24 px the metro's), with the name below in the grey of the map's labels. The images do not show them yet.

Base map in the images: [OpenFreeMap](https://openfreemap.org/), © [OpenMapTiles](https://openmaptiles.org/), data from [OpenStreetMap](https://www.openstreetmap.org/copyright).

The initials and numbers of the stations are in bold. The names of the streets are smaller and in a lighter grey than the rest, so that they stay in the background. The images still show the map in its former typeface, Noto Sans.

## Station card and use of the fleet

| Station card | Use of the fleet |
|---|---|
| ![Card of a station with its bikes, free docks and capacity](images/web-style-guide/station-card.png) | ![Table and line chart of the bikes in use during the day](images/web-style-guide/fleet-use.png) |

- **Card:** each label is centred over its number. The numbers are neutral, since the bar already gives the colours: the bikes in the colour of the text, the free docks in a dark grey, and the capacity smaller and lighter, as context.
- **Notices of the card:** they sit between the bar and the time, only when they apply, in this order: a +P station, a frozen count, and counts that do not add up to the capacity. In an out-of-service station, "Fuera de servicio" with its grey dot takes the place of the counts, smaller than the station's name; a capacity of 0 is not shown.
- **Use of the fleet:** the switch changes only the chart, and the table always gives both units. The chart has one axis at a time. The panel starts folded on every screen.
- **On a phone,** the card takes the place of the use of the fleet; on a computer, both are seen at once.

## Author and credits

- **Author:** inside the title box, below a line and the label "Contacto": the name and the logos of LinkedIn and GitHub, in the colour of the text. The space is the same on both sides of the line, and the name stays close to its label.
- **Credits of the base map:** they start visible and fold after 5 s or when the map moves. Their "i" is small and grey, so that it is not taken for the title box's.

## Motion

Every movement is short, about 0.3 s, and shows where something comes from or what changed. With "reduce motion" on the visitor's device, there is none.

| When | What moves |
|---|---|
| A switch changes | Its fill slides to the chosen option |
| The view of the map changes | The dots crossfade, and the legends slide sideways in the direction of the switch |
| A panel unfolds | It grows and pushes what is next to it; the credits unfold sideways, and the menu and the title box from their button |
| The card opens | It fades in while it rises slightly |
