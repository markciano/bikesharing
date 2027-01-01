# Web style guide

The rules that keep the public page looking like one page, for whoever builds or changes it. The images show how it looks; the text gives only what an image cannot say, and prevails where they differ.

- **Reasons and rejected options:** [s024 › Decided at framing](spikes/s024-web-page.md#12-decided-at-framing) and, for what changed when the page was designed, [d018 › D4, D5](designs/d018-web-page-first-version.md#12-decided-at-framing).
- **Exact values:** in [`tokens.ts`](../web/src/tokens.ts), named here by their role.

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
| Labels and options of a switch, with a capital | "Bicis", "Huecos", "Capacidad", "Total"; "Estaciones", "Disponibilidad" |
| +P station | "Estación **+P**", with no explanation |
| Places that are neither a bike nor a free dock | "2 plazas no disponibles, según bicing", with no cause |
| More bikes and free docks than places | "Más bicis y huecos que plazas, según ambici"; not shown in a +P station |
| Notices | One per line, with no full stop |
| Time, always Barcelona's | "21:45h" |
| Day and time: in the title box, and in the card when its data is late | "miércoles 30-12-2026, 21:45h" |
| Last complete day | "Ayer", or its date when it is an earlier day |

## Layout

The mock-up in `spikes/web-page/screen-layout/` shows it on both screens; where it differs from this guide, the guide prevails. The phone layout is for windows less than 800 px wide, and the computer's for the rest.

| Part | Phone | Computer |
|---|---|---|
| Menu, once there is a second area | Square button at the top left | The same |
| Title box: page, time of the data and contact | Square button with an "i" at the top right. It starts open and folds after 3 s or when the map moves | Top right, always open |
| Switch of the map with its legend | At the bottom, over the use of the fleet | The same, at the left |
| Station card | At the bottom, in the place of the use of the fleet | At the right, under the title box |
| Credits of the base map | Over the switch, at the left | Bottom right |

What opens at the bottom pushes up what is over it. On a phone, the menu and the title box do not fit open together, so opening one folds the other.

**Low screen,** such as a phone on its side: in windows less than 500 px high, whatever their width, the title box folds into its button as on a phone, and the card opens at the right, below that button, and scrolls inside when it does not fit. Both are as wide as on a computer, and the credits of the base map go over the switch, at the left, so that the card never covers them. Every new panel also has to fit in it.

### Mark of late data

A symbol before the time of the data tells whether it is up to date, with no text and no notice over the map. The data of a system is late when it is more than 30 min old.

| Place | Up to date | Late |
|---|---|---|
| Title box | Check mark, and one time for both systems | One line per system, each with its symbol and its time |
| Button of the folded title box | "i" | Triangle with an exclamation mark |
| Station card | The time, with no symbol | Triangle before the day and time |

Both symbols are line icons in the colours of the text: never green or red, since colour is for the data, nor emojis, since each device draws its own.

## Stations on the map

From far, a switch chooses what the dots show. All dots have the same size.

| "Estaciones" | "Disponibilidad" |
|---|---|
| ![Map from far with every station in the colour of its system](images/web-style-guide/map-stations.png) | ![Map from far where full, empty and out-of-service stations stand out](images/web-style-guide/map-availability.png) |

In the legend of "Disponibilidad", "Llena", "Vacía" and "Fuera de servicio" share one line, so that the panel keeps its height when the view changes.

From near, both are the same: the solid part of the ring is bikes and the soft part, free docks. An out-of-service station is grey and has no numbers. Where two stations overlap, the one further south covers the other, numbers included.

![Stations from near, with their ring, initial and numbers](images/web-style-guide/map-near.png)

Metro and train stations appear from zoom 14, under the bike stations: the logo of their network, without its text, in a grey a little darker than that of the map's labels, 16 px wide (24 px the metro's), with the name below in the grey of the map's labels.

Base map in the images: [OpenFreeMap](https://openfreemap.org/), © [OpenMapTiles](https://openmaptiles.org/), data from [OpenStreetMap](https://www.openstreetmap.org/copyright).

The initials and numbers of the stations are in bold. The names of the streets are smaller and in a lighter grey than the rest, so that they stay in the background.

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
| The card opens or closes on a phone | It slides up from the bottom edge, and back down |
| The card opens or closes on a computer | It fades in while it rises slightly, and the reverse |
| Another station is selected with the card open | Nothing: the content of the card changes in place |
| The panels would cover the selected station | The map moves just enough to leave it in sight, at the same zoom; it does not move back when the card closes |
