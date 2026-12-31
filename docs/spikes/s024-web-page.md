<!--
Spike doc template. A spike is a time-boxed investigation of one task: it reaches the decisions a task needs, by analysis where possible and with evidence only where an unknown would change the choice. Its output is knowledge (decisions, answers, a verdict, inputs for designs and ADRs); its code is throwaway and lives in spikes/<name>/.
Blocks: Questions (what we need to know), Method (how we find out), Steps, Findings (filled during execution), Conclusion (filled after the last step).
Sections marked Optional are kept only when they apply.
-->

# Spike: Web page

- **Task:** T041.1
- **ADRs:** [ADR-0032](../decisions/0032-static-web-page-for-visualization.md), [ADR-0033](../decisions/0033-data-published-by-redeploying-static-assets.md)
- **Code:** `spikes/web-page/`

## Status

<!-- State: Draft 📝 · Ready 🎬 · Running 🔄 · Concluded ✅.
Phase: the blocks and the review completed.
Started / Finished: UTC dates of the first step executed and of the Conclusion.
Current: where work resumes, with only the context the next session needs: the step being executed, or the section of the report; — when concluded. -->

- State: Draft 📝
- Phase: [ ] Questions · [ ] Method · [ ] Steps · [ ] Steps review · [ ] Conclusion
- Started: — · Finished: —
- Current: Questions, framing: D1–D5 set the areas, the first version, the stations on the map, their card and the visual style, approved on the mock-up in `spikes/web-page/screen-layout/`, which replaces the one in `visual-style/` (`spikes/web-page/README.md` says how to open it); D6–D11 set a page written by hand, MapLibre, OpenFreeMap, a chart with no library, Vite and the code rules; D12 leaves the speed on a phone to be checked on the real page; D13 sets the menu, and D14 the order of what comes after the first version. The [web style guide](../web-style-guide.md) says how to apply what is approved; its exact values become design tokens in `web/` when the page is built.
  - Next: the approval of Questions and the Conclusion. No question needs a run, so the spike closes without Method or Steps, and 1.3 and 1.4 are settled then.
  - To tear down when no longer needed: the public copy of the mock-ups, the Cloudflare Worker `bikesharing-mockups`.

## 1. Questions — what we need to know

### 1.1 Context

<!-- 2–4 sentences: the decisions this spike takes, which of them depend on evidence and why, and the spikes or designs it builds on. -->

The page is a public data product about bike sharing in the Barcelona area, for anyone curious about the city and its mobility, with no prior knowledge of the systems or their data. This spike decides what the page includes, how it looks and moves, and the tools that build it. It builds on [s013](s013-visualization-tool.md), which chose a static page fed by prepared files, and on the tables of gold built by [d016](../designs/d016-station-stock-and-dimensions.md).

The page answers the [guiding questions](../designs/d002-requirements.md#guiding-questions) and no others: an idea that needs a new slice of the pipeline is left out.

### 1.2 Decided at framing

#### D1. Areas of the page

The page has four areas, which give access to the same data at different depths. They follow Shneiderman's order for exploring data: overview first, zoom and filter, then details on demand.

| Area | What the visitor gets |
|---|---|
| Map | The stations on a full-width map; selecting one opens its details in a card over the map. It is the first thing the visitor sees |
| Stories | Guided sequences over the map, which end by letting the visitor explore |
| Data | KPIs, charts and filters to investigate the data |
| How it works | The path of the data through the system, explained visually |

#### D2. First version

The page is delivered in increments. The first version holds only what the published data and gold already support, plus one new file with the daily use of the fleet.

| In the first version | Later |
|---|---|
| Full-width map: stations, total bikes and free docks, with a switch to see the availability | Electric and mechanical bikes, bike lanes, a day in motion |
| Station card with its current data | Occupancy by hour, how long a station stays empty or full |
| Use of the fleet: a line chart of the last complete day, with each system's bikes in use or their share of the fleet | Other days, cities and neighbourhoods |
| Time of the data, with a notice when it is not up to date | Data area and ready-made questions |
| Author badge, contact links and link to the repository | How it works |
| Own visual style, with crossfade and shared element | Stories; 3D, blur, favourite stations, visitor's position |

- **Reading the chart:** a vertical line follows the mouse or the finger. For that time, the values above the chart give the bikes in use and their share, for each system and in total. A switch changes the chart between bikes, shown first, and share; the values above always give both. There is one axis at a time, since a second one would suggest relations between the lines that do not exist. On a phone, the finger can move anywhere over the chart without zooming the page or covering the values.
- **Two clocks:** the map shows the latest capture and the chart shows the last complete day ([d016 › D4](../designs/d016-station-stock-and-dimensions.md#d4-estimated-fleet-and-its-share-in-use)). The page labels each one, and the chart does not move the map. The map's label gives the weekday, the date and the time; the chart's says "yesterday", or the date when the last complete day is an earlier one.
- **Room to grow:** these rules keep a later addition from changing what is already built:
  - each file answers one view, and its contract only gains fields;
  - the daily use has one file per day, so other days are more files of the same shape;
  - the system is a value in the data, never part of the structure, so a city or a neighbourhood can take its place;
  - what the visitor has selected is kept in the page's address, so a story or a ready-made question is a link to a view.
- **Rejected:** a story in the first version. The one available, how each system beats during a day, is close to common sense, and better ones probably need the stock movements (T060.3) and the station geography (T060.6).

#### D3. Stations on the map

Every station is always drawn, and it shows more as the map gets closer, as in semantic zoom. The level depends only on the zoom: a large screen shows more area at the same level as a phone.

| Distance | Each station is |
|---|---|
| Far | A dot, so the whole network is visible. What it shows depends on the view, below |
| Medium | The same dot with its system's initial in lowercase, inside a ring split between bikes and free docks |
| Near | The same, with its numbers |

The dot of the far view grows smoothly into the centre of the ring, so a station is recognisable at every distance.

A switch on the map chooses between two views, which differ only from far. Every dot has the same size in both:

| Station | Stations view, the default | Availability view |
|---|---|---|
| With bikes and free docks | Solid colour of its system | Soft tone of its system |
| Full | The same | Solid colour of its system |
| Empty | The same | White, with an outline in its system's colour |
| Out of service | The same | Grey |

In the availability view, the stations that stand out are drawn over the rest. The dots last well beyond the first view, until the rings have room (zoom 13.5 in the mock-up), so the availability can still be read after zooming in. Stations that overlap are drawn one over another, and separate as the map gets closer.

- **Colours:** one hue per system. The solid colour means bikes and its soft tone means free docks, in the ring and in the numbers, whose tones are darker so that they can be read. An out-of-service station is grey from near too.
- **Legend:** always open, without a title. It names the two systems, or the full, empty and out-of-service stations. The ring has no legend: it must be understood by itself.
- **Ring:** its parts are proportional to the counts, rounded to 5%. When electric and mechanical bikes are available, the bikes' part splits in two.
- **Extremes:** a count of at least one always has a visible part. The ring of a full station is all solid, and that of an empty one is all soft.
- **System:** it is shown even though the city almost gives it away, since 10 of AMBici's stations are in or at the edge of Barcelona ([AMBici › `system_regions`](../sources/ambici.md#system_regions)).
- **Test station:** the page leaves out Bicing's "Estación de TESTING (no usuarios)", which is not for the public. The data keeps it, since one station hardly changes the totals.
- **Colour blindness:** it is secondary: the palette is chosen first for how it looks and reads. The initials, the outline and the numbers also help a colour-blind visitor, and there is no separate palette.
- **Rejected:**
  - systems and availability in one view, since from far it mixes two messages and needs a long legend;
  - a second map for the availability, since the visitor would have to find the area again;
  - colours of their own for full and empty stations, since they add two meanings to learn and hide the system;
  - grouping nearby stations, since a phone would never show a large area with its stations, and a group's total hides a full station next to an empty one;
  - a fixed set of images for the usual combinations, since code can generate the exact rings at a similar cost.

#### D4. Station card

Selecting a station opens a card over the map: at one side on a large screen, and from the bottom on a phone, without covering the whole map. In the first version it is only read:

- the station's name and system;
- its bikes and free docks, next to its capacity;
- a line when they do not add up to the capacity, as at about 3 of every 4 Bicing stations in the mock-up's data. It gives the difference as the provider's data and no cause, since the feeds do not tell it ([Bicing › `station_status`](../sources/bicing.md#station_status));
- the time of the data, with a notice if the count is frozen ([d016 › D2](../designs/d016-station-stock-and-dimensions.md#d2-frozen-count));
- in AMBici, whether it is a +P station, where a bike can be left beside the docks when they are full.

An out-of-service station shows "Fuera de servicio" in the place of its counts, which are missing or of no use to the visitor: a zero would state something the source does not say. Its capacity is shown when it is above zero.

A link that opens the route in Google Maps can be added at any time, since it only needs the station's coordinates.

#### D5. Visual direction and screen sizes

The base map is light, in greyscale and with few labels, so that colour is reserved for the data: the colours of D3 stand out from the background (figure-ground, in cartography).

- **Colours:** red (`#ff3b0f`) for Bicing and dark blue (`#344893`) for AMBici. Both come from AMBici's brand manual, and the red is also close to Bicing's own. The manual gives no valid screen value for the blue, Pantone Reflex Blue U, so this one is an approximation.
- **Metro and train stations:** from zoom 14, just after the rings appear, each one shows its name and the original logo of its network (metro, FGC or Rodalies), since the logo is what the eye looks for to find its way. The logos are the only colour of the base map. They are small and sit under the bike stations; if a name does not fit, its logo stays.
  - The stations come in the tiles of the base map (D8), so they add no requests but the three logos, which are files of the page itself.
  - The tiles do not say who runs a station: the FGC ones are listed by name, checked against [FGC's open data](https://dadesobertes.fgc.cat/api/explore/v2.1/catalog/datasets/gtfs_stops/records?select=stop_name&group_by=stop_name&limit=300), except its funiculars, which are not in it. A single point shared by two networks keeps the logo of the metro or Rodalies. The funiculars of Montjuïc and Tibidabo and the park trains are left out.
- **Limits of the map:** the visitor can move it from Tarragona to Lloret de Mar (longitude 1.2 to 3.0, latitude 40.9 to 41.9) and zoom out to level 9, so nobody gets lost far from the stations. At that level a phone still shows the whole metropolitan area; a lower area would force the tallest phones closer and cut it.
- **Typeface:** Inter for the whole page, the map included, since it is free and reads well at small sizes. One family is enough: the page has little text, and most of it is data. If Inter ends up looking too common, Barlow takes its place: it is also free, and it was tried on the panels, the card and the chart, but not on the map.
  - The names of the streets are smaller and lighter than the other names of the map, so that they stay in the background.
- **Texts:** the page is called "bikesharing", and the names of the systems are in lowercase, as in their logos.
- **Language:** Spanish in the first version, with every text in a file apart from the code (internationalisation), so that a translation is one more file.
- **Motion:** short transitions, of about 0.3 s, and only where they help to follow what changed. They need no library, and are off for visitors who ask their device for less motion. The shared element of D2 is left for the real page, since the map and the card are drawn apart.
- **Title box:** the name of the page, the time of the data and, under "Contacto", the author's name with the logos of LinkedIn and GitHub. On a computer it is always open. On a phone it starts open, so that a new visitor sees what the page is, and folds into a square button with an "i" after 3 s or when the map moves.
- **Late data:** the notice of D2 is always in sight, also when the title box is folded.
- **Credits of the base map:** visible when the page opens; they fold behind a small "i" after 5 s or when the map moves, as [OpenStreetMap's guidelines](https://osmfoundation.org/wiki/Licence/Attribution_Guidelines) allow.

One page serves every screen and adapts its layout to the width (responsive design), with the same content on all of them:

| Screen | Layout |
|---|---|
| Phone, upright | Full-screen map. At the top, only two square buttons: the menu (D13) at the left and the title box at the right. At the bottom, near the thumb, the switch of the two views with its legend and, below it, the use of the fleet. The station card takes the place of the use of the fleet |
| Computer | Full-screen map. The menu at the top left; the switch with its legend and the use of the fleet at the bottom left; the title box at the top right, with the station card below it. The card and the chart can be seen at the same time |

On both, what opens at the bottom pushes the switch and its legend up. The phone is designed first (mobile first), since it has the least room and is expected to be the most common way in. The computer then uses its extra space to give the fullest view. The layout was approved on the mock-up in `spikes/web-page/screen-layout/`.

- **Rejected:**
  - a dark background, since the dark blue would be lost on it;
  - Basis Grotesque Pro, the typeface of AMBici's manual, since it needs a paid licence and would make the page look official;
  - a separate page for each kind of screen, since everything would be built and maintained twice.

#### D6. Page written by hand

The page is written by hand in HTML, CSS and TypeScript (D11), with separate libraries where they help, such as one for the map. The areas of D1 share one page and one style, and the full-screen map of D5 needs full control of the layout.

- **What would change it:** the design of the Data area, which comes after the first version. If Observable Framework saves enough work there, it can build that area alone, as static pages on the same site, without changing the map. The cost would be a second project with the same style to maintain, and a page change between the map and the data.
- **What would not:** Observable Framework's documentation. Two of its scores in [s013 › D3](s013-visualization-tool.md#d3-static-web-page-with-javascript) are inferred, but with the highest mark on both it would reach 9.0 against 9.2.
- **Rejected:** Observable Framework for the whole page. It suits pages in the form of a report, so its layout would have to be replaced to follow D5, and it had one release in the 11 months before s013. What is lost is mainly its automatic update of the charts when a filter changes, which the Data area will have to build.

#### D7. Map library

The map is drawn with MapLibre GL JS, which is open source, with no account and no charge per visit. It receives the base map as data instead of images, so the map can be repainted in the greys of D5, and it changes sizes continuously with the zoom, as D3 needs. The mock-up already draws the base map and the stations with it.

The library was checked against the [guiding questions](../designs/d002-requirements.md#guiding-questions), the [requirements](../designs/d002-requirements.md#requirements) and the ideas for later. Only the first row has been tried, in the mock-up; the rest relies on the library's known functions.

| Need | Origin | How it is covered |
|---|---|---|
| Stations with their bikes and free docks | Q1 | Points and rings, tried in the mock-up |
| Areas coloured by a value: municipality, post code, district and neighbourhood | Q4, Q7 | Fills and borders, which can be selected |
| Most and least used stations, and those often empty or full | Q3, Q6 | Size and colour of each point |
| Bike lanes | Idea | Lines whose colour and width change with the zoom |
| Visitor's position | Idea | Included in the library |
| A day in motion | Idea | The page updates the data at each moment; the animation is our code |
| 3D | Idea | Simple volumes; anything more elaborate needs another library on top |
| Phone and computer | R29 | Touch and mouse are both supported |
| Code only from the page's own address | R33 | The library is published with the page; the mock-up still loads it from another server |

- **Limits of the geography:** they come from the data, not from the library. Areas need their boundaries in a file, simplified to weigh little, and the sources and licences of the bike lanes are to be confirmed.
- **What would change it:** a first load on a phone that is too slow because of the library's size. A change would rewrite the map, but not the data or the rest of the page.
- **Rejected:**
  - Mapbox and Google Maps, since they need an account and charge by use above a limit, so abuse could bill ([ADR-0033](../decisions/0033-data-published-by-redeploying-static-assets.md)). What is lost is their built-in address search, routes and traffic, which no guiding question needs;
  - Leaflet, which is lighter, but is designed for base maps made of images: repainting the map and the continuous zoom would need add-ons;
  - OpenLayers, which could do the same, but would mean redoing what already works with no visible gain.

#### D8. Base map provider

The streets, the sea and the names behind the stations come from [OpenFreeMap](https://openfreemap.org/), the provider of the mock-up. It is free, with no account and no limit of visits, it allows public use, and it updates its map every week. Abuse therefore cannot bill, and there is nothing to maintain.

- **Risk accepted:** its [terms](https://openfreemap.org/tos/) give no guarantee, and the service may stop without notice. A temporary outage is the likely case, and nothing is done about it: the page keeps its own copy of the map's style and of its letters, so the stations with their initials and numbers, the card and the chart still work over a plain background. No alternative is prepared, since one person maintains the page and a permanent closure is unlikely. **refines [s013 › P5](s013-visualization-tool.md#55-production-inputs)**
- **Letters of the map:** MapLibre does not use the page's typeface, but files with its letters already drawn (glyphs). They are generated once from Inter, in regular, bold and italic, and published with the page. The mock-up draws them in the browser instead.
- **Credits:** `OpenFreeMap © OpenMapTiles Data from OpenStreetMap`, with their links. They fold as D5 sets.
- **Rejected:**
  - a map file of our own, since Cloudflare's static assets [do not serve parts of a file](https://developers.cloudflare.com/workers/static-assets/billing-and-limitations/), which this format needs; it would have to be split and renewed by hand;
  - MapTiler and Stadia Maps, since they need an account and have a monthly quota that abuse could use up, which would leave the map without its background;
  - CARTO, since it [does not allow folding its credits](https://carto.com/attributions).

#### D9. Chart of the fleet's use

The chart of the first version is drawn by our own code, as SVG, with no chart library. The mock-up already draws its three lines, its cursor and its switch in a few dozen lines of code. A library would add little, since D2 shows the values in a table above the chart, and it would add weight to the first load on a phone.

- **Still to build:** the mock-up uses invented data, so the real chart also needs:
  - an axis that adapts its scale to the data;
  - a break in the line where data is missing, instead of a line that joins both ends;
  - the days of 23 and 25 h, when the clocks change.
- **What would change it:** the design of the Data area. Heat maps, comparisons of zones and filters may justify a library, which is chosen then, with those charts defined. The data files stay the same, and this chart can stay as it is.
- **Rejected:** choosing now one library for every chart, such as Observable Plot, Apache ECharts or uPlot, since the charts it would serve are not defined yet.

#### D10. Build tool

The page is put together with [Vite](https://vite.dev/), without a framework. It takes our files and the libraries installed with npm, such as MapLibre, and prepares the folder that is published. The libraries are therefore served from the page's own address with a locked version, as R33 asks. Vite only runs while the page is built: the visitor does not download it.

- **Seeing the changes:** on a computer, Vite's local server refreshes the browser on each change. On a phone, the page is opened from a public copy on Cloudflare, as with the mock-ups.
- **To plan in the design of T041:** the pipeline writes the data in `web/public/` and deploys that folder, while Vite leaves its result in another one, `dist/` by default. The build has to run before the deployment, and the data has to reach the folder that is deployed.
- **What would change it:** little depends on it, since the code stays plain HTML, CSS and TypeScript. Changing the tool would leave almost all of it as it is.
- **Rejected:**
  - no build tool, which is simpler and enough for the first version, but needs a script of our own to copy each library into the page, and the areas of D1 will bring more code and probably more libraries;
  - webpack, Parcel or esbuild, which do the same job with no gain for this page;
  - a framework such as Next.js or Astro, which also sets how the page is organised, against D6.

#### D11. Code of the page

The code is written in TypeScript: JavaScript that also declares the type of each piece of data, which a program checks before publishing. The page mostly reads data files in which some fields may be missing, such as the counts of an out-of-service station, and the check finds a wrong field or a forgotten case before a visitor does. Vite turns it into JavaScript but does not check the types, so the check is a separate step, also in CI.

- **Comments:** each file starts with one line that says what it is responsible for. The other comments only explain a reason that the code does not show. The types are already in the code, so documenting every public item, as the rest of the project does, would repeat them.
- **Limit:** the types describe the data files, but do not check the ones that arrive.
- **Files:** each part of the page, such as the map, the card or the chart, has its own folder with its code and its styles. The calculations are apart from the drawing, so that they have automatic tests. The colours, sizes and typeface are defined once, as design tokens in a common file.
- **Weight:** what the visitor sees first, the map and its stations, loads first, and the data of the chart comes after. A library is added only when a little code of our own cannot do the same, as in D9. There is no limit in kB: what counts is the time to load on a phone.
- **Design skill:** none for the first version, since the mock-up and the [web style guide](../web-style-guide.md) already set the look, and a skill could pull it towards another style. It is considered again for an area with no style yet, such as the stories or How it works.
- **Where the rules go:** when the page is built, they become a rules file for `web/` in `.claude/rules/code/`.
- **Accessibility:** only what comes at no extra cost, such as using the browser's own buttons, which already work with the keyboard. Meeting a standard (WCAG) is not a goal, and nothing is designed or tested for it.
- **Rejected:** JavaScript with the types in comments (JSDoc), as in the capture Worker. It would keep one language in both components, but it is longer to read. The capture Worker stays as it is.

#### D12. Speed on a phone

The speed is checked on the real page and not in this spike, since no likely result would change a decision: a slow first load would be solved by making the page lighter. The mock-up, with the same map and stations, reloads almost at once on a phone with mobile data. A first visit takes longer, since nothing is stored on the phone yet.

- **Target:** on a first visit from a phone with mobile data, the main content shows in 2.5 s or less, the value that [Core Web Vitals](https://web.dev/articles/lcp) rates as good (Largest Contentful Paint).
- **When:** the map on a phone is the first part to be built, as the riskiest one, and it is measured before the rest is built on it. The owner also checks on a phone that the map moves and zooms smoothly.
- **If the target is not met,** in this order: load less at the start, simplify the base map and, as a last resort, review the library (D7).
- **Size of the data:** the file of the stations is 287 kB, and about 30 kB compressed, so it is not a concern.
- **Rejected:** measuring the mock-up, since it loads its libraries from other servers and is not put together as the real page, so its figures would not be those of the page.

#### D13. Menu and ready-made questions

A menu, in a square button at the top left, leads to the areas of D1: Mapa, which is the start, Datos, Historias and Cómo funciona. It lists only the areas that exist, so it appears with the second one.

The first version does not guide the visitor to the answers, since the two guiding questions it answers are already on screen: the bikes and free docks of each station in the map and its card, and the share of the fleet in use in the chart.

The Data area will have filters, and a new visitor would not know where to start. It opens with a short list of questions in plain language, such as "¿Qué estaciones se quedan vacías más a menudo?". Each one is a link to the view that answers it, with its filters already set (D2, Room to grow), and the visitor can go on from there. Their number and wording are set when that area is designed.

#### D14. Order after the first version

The page grows in this order. How it works comes early because this is a portfolio project: it is the area that best shows the engineering behind the page, and it needs no new data.

| Order | Increment | What it includes | Data it needs |
|---|---|---|---|
| 1 | Map improvements | Search by street, visitor's position, link to the route in Google Maps (D4) | None new |
| 2 | How it works | The path of the data through capture, storage, pipeline and monitoring, animated in 2D. The menu (D13) arrives with it | None new |
| 3 | Station card with history | Occupancy of a typical day by hour, with today's on top; how long the station usually stays empty or full | In the lakehouse: `station_stock` and `fct_episode` |
| 4 | Data area | The fleet in use over time, a heat map of days by hours, the stations most often empty or full, the most and least used ones, the comparison of zones and the ready-made questions | T060.3 for the use of each station and T060.6 for the zones; the history of T060.4 gives the charts more months. The rest is in the lakehouse |
| 5 | Stories and a day in motion | Guided sequences over the map, in the style of [Subway Stories](https://subwaystories.nyc/), and the map through a day with a time slider | The search for stories (1.5) |

Data in the lakehouse still has to be published in a file for the page. Electric and mechanical bikes enter the ring and the card when T060.3 provides them, with no place of their own in the order.

- **Search by street:** behind a magnifying-glass button that takes little room. It looks in the names of the stations, which in Bicing are addresses and in AMBici mostly places, so it needs no external service. It must find the street even with some wrong letters, and without accents or capitals.
- **With the pipeline:** its open tasks go between these increments, so that the Data area is built once, with all its data. The [roadmap](https://github.com/markciano/bikesharing/issues/204) keeps the order of both.
- **What would change it:** an increment that waits for its data lets the next one pass.
- **Left out for now:**
  - favourite stations, stations and bikes per inhabitant, and 3D, which add little for their effort;
  - bike lanes, whose sources and licences are to be confirmed;
  - the logos of Bicing and AMBici, whose terms are to be checked;
  - an assistant that answers free questions, since it needs a server and has a cost per question.

<!-- In this order, so the reader finds what matters first:
1. The decision and why, in one short paragraph. If it depends on a Q, name it and what happens if its Gate fails.
2. What would change it, and what would not, each with the action to take. Only when a later event could reopen it.
3. The options rejected and how robust the result is.
4. The evaluation behind it: the table or weighted matrix (needs, cuts, anchors and scores) if one was used. A security decision lists its threats in a table: `| # | Threat (STRIDE) | Impact | Control | Requirement |`, with IDs `TH1`, `TH2`… per document. -->

### 1.3 Questions

<!-- The main question, answered by the Verdict. Then Q1..Qn, each answerable with evidence.
"Observe only": things to note during the run with no dedicated effort. -->

Main question: what does the page include, how does it look and move, and which tools build it?

- **Q1.** `<question>`

### 1.4 Exit criteria

<!-- Fixed before the first run; a later change is recorded in the Decision log.
Derived from the standard that applies to this kind of question, named in the first line: e.g. DAMA data quality dimensions for a data source, a weighted decision matrix for a technology choice.
Each criterion is measurable and says whether it is a hard cut or a guide. The timebox says what ends the run. State whether one variant meeting the criteria is enough. -->

- **Standard:** `<standard or pattern applied>`
- **Timebox:** `<window, and what ends it>`
- `<criterion>` — `<threshold>` — hard cut | guide

### 1.5 Out of scope

<!-- Optional. What someone could expect this spike to answer and it will not, each item pointing to the task that covers it. -->

- The search for stories, once T060.3 and T060.6 are built — new task, to be proposed. A finding is worth telling if it is not obvious, holds on the project's own data without assuming causes, and fits in one image or movement. An agent proposes findings with SQL on a local copy of gold, each with its figure and its query, and a second agent tries to refute them.

## 2. Method — how we find out

### 2.1 Approach

<!-- The variants, options or probes compared, and what each one tells that the others do not. -->

| Variant | What it is | What it tells |
|---|---|---|
| | | |

#### 2.1.1 Shared behaviour

<!-- Optional. Rules every variant follows (schedules, formats, key layouts, logs), stated once so the steps can cite them. -->

-

#### `<A>`. `<Title of variant, option or probe A>`

<!-- Detailed description -->

### 2.3 Decision log

<!-- Only the owner's decisions that rewriting the text cannot carry cleanly, before and during the run; empty is normal. Oldest first.
What is logged and how: .claude/rules/docs/decision-log.md.
- Column Applies to: anchor link(s) to the section where the decision is applied, named in one or two words (e.g. Q1, Probe A, File layout).
- Column Decided at: the Status phase where it was decided (Method, Steps), `<phase> review` when decided while reviewing that phase, or `Running step N` when decided during the run.
-->

| # | Applies to | Decision | Reason | Decided at |
|---|---|---|---|---|
| `<N>` |  |  |  |  |

### 2.4 File layout

<!-- Every file and folder the spike creates, as a tree with its purpose in one line. Captured data and outputs are marked as ignored by Git. The README is always included. -->

```text
spikes/<name>/
├── README.md        Question, setup and commands, what each script does, link to the report
└── <file>           <purpose>
```

## 3. Steps
<!-- Each step is one reviewable result, touching at most 2–3 files.
- Status: where the step is: 💤 todo · 🎬 ready · 🔄 in progress · ⛔ blocked · ✅ done
- Who: Owner (manual actions: dashboards, accounts, deploys, runs, checks) or Claude (code and documents).
- Commit: only in a step that changes committed files: the proposed message, following the Git conventions in CLAUDE.md.
- Model: the model and effort the step's session runs with (e.g. sonnet · medium), or — when Who is Owner.
- Gate: optional. <condition> → <consequence if it fails: variants or steps dropped or re-decided>. -->

### 3.1 Prerequisites

<!-- Owner actions outside the repo, each with its exact version or value and how to verify it. Write "None" when empty. -->

### Step 1 — `<title>`

- **Status:** 💤 todo
- **Who:** Owner
- **Commit:** following the Git conventions in CLAUDE.md.
- **Model:** `<model · effort>` (or —)
- **Gate:** `<condition>` → `<consequence>`

#### Scope

<!-- The result of the step. List the components and the files created or changed (code, tests, docs). A reviewer should know what the diff will contain from this section alone. -->

#### Reads

<!-- List of reads containing what to read (be specific with paragraph or line), what contains the read, and why it is interesting here.  -->

#### Do

<!-- Numbered actions in execution order, one verb each (write, implement, update, run). Every file named here must appear in Scope; add nothing Scope does not list. -->

#### Check

<!-- command/s or verification with a yes/no result. -->

## 4. Findings

<!-- Filled during the run, in the step that produces the evidence. One fact per finding: what was observed, the evidence (figures, tables) and its consequence for the spike. Numbering is never reused. An earlier finding is not rewritten to fit a later result; the later one says which finding it corrects. -->

### F1. `<one-line statement>`

Step N · YYYY-MM-DD · `<source of evidence>`

- `<evidence>`
- Consequence: `<for variants, steps or questions>`

## 5. Conclusion

<!-- Filled after the last step. Covers only the observed window. -->

Observed window: `<from–to, UTC; what it does not cover>`

### 5.1 Answers

- **Q1. Title** `<answer>` (FN)

### 5.2 Exit criteria

<!-- One result per criterion and variant. -->

| Criterion | Kind | Result | Findings |
|---|---|---|---|

### 5.3 Verdict

<!-- The answer to the main question in 2–3 sentences. -->

### 5.4 Not verified

<!-- What the evidence does not cover, each with its risk and mitigation. "None" is valid. -->

- `<item>` — `<risk>` — `<mitigation>`

### 5.5 Production inputs

<!-- Optional. What a later task must take into account when it builds, from any part of the spike: done when that task runs. Each one has a Destination: the `TODO(TNNN)` marker (CLAUDE.md › Pending items), or discarded with a reason. -->

| P | Input | Origin | Destination |
|---|---|---|---|
| P1 | | `<e.g. D1, #2, F3>` | |

### 5.6 Records

<!-- Documents this spike updates before it closes: ADRs from Decided at framing (each in its own commit), architecture, requirements, source cards and new tasks agreed with the owner. A decision that updates no document has no row. Commit: "Done", or "Pending" until delivered; the spike closes when every row is Done. Production inputs are not repeated here. -->

| Output | From | Destination | Commit |
|---|---|---|---|
| `<ADR, requirement, source card or task>` | `<e.g. D1, F3>` | `<document and section>` | `<Done, or Pending>` |

## 6. Sources

<!-- Optional. Earlier spikes, benchmarks and documentation used. -->

-
