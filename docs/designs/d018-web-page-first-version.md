<!--
Design doc template. A design doc is the working document of one task: Spec (what and why), Plan (how), Steps (implementation), Close (what was delivered).
It is detailed enough that Code can implement it without making design decisions.
Sections marked Optional are kept only when they apply.
Kind: a build task builds code or configuration and has every block. A document-only task delivers documents only, written during the Spec and the Plan, and has no Steps block. A parent is a document-only task with children (`TNNN.M`): it holds what its children share, and its Children section.
-->

# Design: First version of the web page

- **Task:** T041.2
- **Kind:** build
- **ADRs:** [ADR-0032](../decisions/0032-static-web-page-for-visualization.md), [ADR-0033](../decisions/0033-data-published-by-redeploying-static-assets.md), [ADR-0058](../decisions/0058-web-page-written-by-hand-without-framework.md), [ADR-0059](../decisions/0059-maplibre-as-map-library.md)
- **New ADRs from this doc:** none

## Status

<!-- State: Draft 📝 · Ready for implementation 🎬 · In progress 🔄 · Complete ✅. A document-only task goes from Draft to Complete.
Phase: the blocks and reviews completed. A document-only task shows only Spec · Plan · Plan review.
Current: where work resumes (the step being implemented, or the block and section of the design; — when complete), plus only what the next session cannot derive from the document, such as an instruction from the owner. Nothing it can re-derive: options, recommendations, files to read, later sections. A document-only task names the section. -->

- State: In progress 🔄
- Phase: [x] Spec · [x] Plan · [x] Plan review · [x] Steps · [x] Steps review
- Current: Step 22.
  - The owner has no experience in web design: each piece is explained, in plain words, before they decide on it.
  - The owner does not want Claude to see the name and the links of "Contacto": Claude never asks for them, nor opens the published page or a capture of it that shows them.

## 1. Spec — what and why

<!-- What the result does seen from outside, not how it is built. The test: if whoever uses the result would notice a change, it belongs here; if not, it belongs to the Plan. External systems and their data (feeds, fields) may be named. -->

### 1.1 Context

<!-- 2–4 sentences for a reader with no prior context: the problem or need and why it matters now; who or what uses the result; where things stand today, including any design or spike this builds on. No solution here: it starts in Decided at framing. For a correction: current vs expected behaviour and how to reproduce it. -->

The project captures and models the data of Bicing and AMBici, but the public cannot see any of it yet: only the prepared files are published, with no page that shows them. The page is for anyone curious about the city and its mobility, with no prior knowledge of the systems, and most visitors are expected to come from a phone. [s024](../spikes/s024-web-page.md#12-decided-at-framing) decided what the page includes, how it looks, its tools and the order in which it grows; this task builds the page with the map and the station card, whose data is already published, and T041.3 completes the first version with the chart of the fleet's use. The later areas rest on what is built here.

### 1.2 Decided at framing

<!-- Optional. One heading per decision about what the result does. In this order, so the reader finds what matters first:
1. The decision and why, in one short paragraph. A decision with several parts (rules, cases, steps) follows it with them as a list, or a numbered list for steps in order, each with its reason.
2. What would change it, and what would not, each with the action to take. Only when a later event could reopen it.
3. The options rejected that a later reader could propose again, each with why it lost: it meets the requirements and the ADRs in force, and lost on a trade-off this project weighed. An option that breaks an ADR or a requirement, only varies a parameter of the chosen one, or merely shapes the choice is left out; with none such, this item is omitted.
4. The artefact that fixes it, in whatever form the decision needs (e.g. a mapping table, a page map, a weighted matrix). An artefact that does not fit here or must outlive the design goes in its own file: the Plan decides where it lives and its format, File layout lists it, and this decision links to it.

A security decision lists its threats in this table, with IDs `TH1`, `TH2`… per document:

| # | Threat (STRIDE) | Impact | Control | Requirement |
|---|---|---|---|---|
| `TH1` | | | | |
-->

#### D1. Content of the page

The page has the parts of the first version of [s024 › D2](../spikes/s024-web-page.md#d2-first-version) except the chart of the fleet's use, which T041.3 adds in its own place without moving the rest:

- the map with every station and its two views, as [s024 › D3](../spikes/s024-web-page.md#d3-stations-on-the-map) sets;
- the station card, as [s024 › D4](../spikes/s024-web-page.md#d4-station-card) sets;
- the title box with the time of the data and the contact links, the look and the layout of each screen, as [s024 › D5](../spikes/s024-web-page.md#d5-visual-direction-and-screen-sizes) sets. The logo of LinkedIn leads to the author's profile, and that of GitHub to the project's repository, so the link to the repository needs no line of its own;
- the credit to Bicing and AMBici as the sources of the data, with a link to each, next to the credits of the base map and folded with them. Their licences do not require it for these data, but the project credits its publishers ([architecture](../architecture.md)), and it makes clear that the page is not theirs.

#### D2. Speed on a phone

On a first visit from a phone with mobile data, the stations are visible on the map in 2.5 s or less, the target of [s024 › D12](../spikes/s024-web-page.md#d12-speed-on-a-phone). The page marks that moment itself, with the User Timing standard, because Largest Contentful Paint ignores what is drawn on a canvas, as the map is, and could give a good value with the map still blank. **refines [s024 › D12](../spikes/s024-web-page.md#d12-speed-on-a-phone)**

- **Measure:** the owner loads the published page 5 times on an iPhone 15 with Safari and mobile data, each time with nothing stored in the browser. The target is met if at least 4 loads are within it, close to the 75% of visits that Core Web Vitals asks for.
- **Smoothness:** in the same check, the owner accepts by eye that the map moves and zooms smoothly.
- **When:** as soon as the map is built, before the rest of the page. If the target is not met, the actions of s024 › D12 apply, in their order.
- **Rejected:** Lighthouse, which simulates a phone from a computer. It is repeatable, but its slow network is not the visit that the target describes; it can still help to find the cause of a slow load.

#### D3. Data updated while the page is open

The page looks for new data when the visitor returns to its tab and every 5 min while it is visible; a hidden tab asks for nothing. On a phone, a tab often stays open for hours, and old counts would mislead whoever is looking for a bike. The pipeline publishes every 15 min, so new data takes at most 5 min more to be seen.

- New data changes the stations, the open card and the time of the data in place: the map does not move and the card stays open.
- **Rejected:** new data only on reload. It is simpler, but a tab left open would show old counts, and the page would mark its data as late because of itself and not because of a real delay.

#### D4. Mark of late data

A symbol before the time of the data tells whether it is up to date: a check mark when it is, and a triangle with an exclamation mark when it is late. The time beside it gives the age that [d002 › R7](d002-requirements.md#requirements) asks for, so no text is needed, and there is no separate notice at the top of the map. The stations keep showing their last counts. **refines [s024 › D5](../spikes/s024-web-page.md#d5-visual-direction-and-screen-sizes)**

- **Late:** the data of a system is late when it is more than 30 min old. In normal operation the page can show data up to 27 min old: the 22 min that ALR4 allows ([d009 › D8](d009-monitoring.md#d8-page-data-age-keeps-its-target)) plus the 5 min of D3. The mark therefore appears only with a real delay, after the alert has warned the owner.
- **By system:** the age is that of the most recent capture among the system's stations. The time of the whole file is that of the most recent data of both systems, so it would hide that one of them has stopped.
- **Title box:** it always shows the symbol. The time is one line for both systems, that of the most recent data, and splits into one line per system, each with its symbol and its time, while any of them is late: with both late, a single time would be false for one of them.
- **Title box folded, on a phone:** its button shows the triangle instead of the "i" while any system is late, so that the mark is always in sight.
- **Station card:** the triangle goes before its time when the data of its system is late, and the time then carries its weekday and date, since an hour alone would look like today's; otherwise the time has no symbol.
- **Look:** both are line icons in the colours of the text. Green and red are not used, since colour is for the data and red means Bicing; emojis are not either, since each device draws its own.
- **Time zone:** every time is shown in Barcelona's, whatever the visitor's device uses.
- **Rejected:** a notice with a text, such as "Sin datos nuevos de bicing desde…". It explains itself better, but it does not fit well between the two buttons of a phone and adds a panel over the map.

#### D5. Changes to the mock-up

The page follows the mock-up in `spikes/web-page/screen-layout/` except in D4 and in these points:

- **Legend of the availability view:** "Llena", "Vacía" and "Fuera de servicio" share one line, so that the panel keeps its height when the view changes.
- **Station card on a phone:** it slides up from the bottom edge when a station is selected, and slides back down when it is closed, so that the visitor sees where it comes from and where it goes. When another station is selected with the card open, its content changes in place.
- **Station card on a computer:** it closes with the reverse of the movement that opens it.
- **Station left under the card:** when the panels would cover the station that the visitor selects, as in the lower half of a phone, the map moves just enough to leave it in sight, at the same zoom, as maps with a bottom sheet usually do. If the station is already in sight, the map stays still, and it does not move back when the card is closed. Centring every station was rejected, since the map would jump with each selection.
- **Low screens, such as a phone on its side:** the title box folds into its button as on an upright phone, and the card opens at the right, below that button, so that the map and the card are seen at once. Neither of the mock-up's two layouts fits in that height.

#### D6. Selection kept in the address

The page's address keeps the open station and the view of the map, so that whoever opens a link sees the same (deep linking). It is the base on which stories and ready-made questions become links ([s024 › D2](../spikes/s024-web-page.md#d2-first-version)). The address stays short, since a station is its system and its identifier, of at most 9 digits today.

- **Link to a station:** the map opens near it and centred on it, with its card open.
- **Default:** the address of the first view, with no station and the stations view, has nothing added.
- **Going back:** the browser's back action undoes what the visitor did: it closes the card that they opened instead of leaving the page. Going from one station to another adds no steps back. The station that comes in a link is the starting point, so going back from it leaves the page, as in any other, and going back from a station opened after it returns to it.
- **Rejected:** keeping also the position and zoom of the map. A reload would keep the place, but the address would be long and change with every movement. It can be added when the stories need it, without breaking the links already shared.

#### D7. Shown first to trusted people

The page is shown in two rounds, as a beta and a public release are. When this task closes, the owner sends the link to people they trust, to get criticism early. The public release, such as in the owner's CV, comes later, when the owner decides that the page has enough to show; it does not close this task.

#### D8. Public mock-up deleted

The owner deletes the public copy of the mock-up, the Cloudflare Worker `bikesharing-mockups`, once the real page is published and accepted on the phone (D2). Two similar pages, one of them with invented data in its chart, would confuse whoever finds them. The code of the mock-up stays in `spikes/web-page/`, where T041.3 can open it on a computer.

#### D9. Visits counted without cookies

The page counts its visits with Cloudflare Web Analytics, to know how many people open it, from which country and site, and with which device. It is free, and it stores nothing in the visitor's browser. **refines [d002 › R33](d002-requirements.md#requirements), [s013 › D6, P7](../spikes/s013-visualization-tool.md#d6-visualization-security)**

- **What it does not tell:** what people do inside the page, such as the stations or the charts they open most. The owner accepts it for now; it is reviewed when the page has charts and is public.
- **Consent notice:** none, since nothing is stored in the browser and nobody is followed. Cloudflare's documentation does not say whether the European Union's rules ask for one, so it is checked before the public release.
- **If Cloudflare does not accept the page's `workers.dev` address,** the page is published without the counter until it has its own domain.

#### D10. Card of a shared link

When the link is sent in a messaging app or a social network, it shows a card declared with the Open Graph standard, since it is the first thing most visitors see of the page:

- the title "bikesharing";
- the sentence "Las bicis compartidas de Barcelona y su área metropolitana". It avoids "AMB", which few people know outside the area and is the name of the institution behind AMBici, so the page could look official;
- a fixed image of the real map with its stations.

The card is the same for every link, those to a station included: one card per station would need a server, and the page is static. The card is in Spanish, the language of this version. Messaging apps read an address once and show everyone the same card, so each later language needs its own address, with its own card.

#### D11. What the visitor sees when something fails

A failure never leaves a blank screen or shows doubtful counts as good ones, and each part that still works stays in use (graceful degradation):

| If this fails | The visitor sees |
|---|---|
| The stations' file, when the page opens | The map without stations and, in the title box, the triangle of D4 with "No se han podido cargar las estaciones". The box does not fold, and the page tries again every 30 s |
| The stations' file, with the page already open | The last data, which gets the mark of D4 when it is late |
| The stations' file arrives damaged | The same as if it had not arrived |
| The base map | The stations, with their numbers and their card, over a plain background, as [s024 › D8](../spikes/s024-web-page.md#d8-base-map-provider) sets |
| The browser cannot draw the map, as in some computers with no graphics acceleration | "Lo sentimos, tu navegador no puede mostrar el mapa" |
| The link leads to a station that is no longer published | The map as it opens without a link, in the view that the link asks for, with no card and no error. A station stops being published after 30 days out of its feed ([d016 › D1](d016-station-stock-and-dimensions.md#d1-current-count-of-a-station)) |
| A station is missing from the latest capture | The station in grey, as one out of service, and in its card "Sin datos desde el…" with the time it was last seen, instead of its counts. "Fuera de servicio" would say something the source does not. The mock-up does not draw these stations |
| A station has no position | Nothing: it is drawn when its position arrives, which for a new station can take up to about 1 h |
| The clock of the visitor's device is wrong | The right mark of D4, since the age of the data is measured with the server's time |

#### D12. Security threats

The page has no users, forms or private data. The controls of [s013 › D6](../spikes/s013-visualization-tool.md#d6-visualization-security) for the page and of [d008 › D10](d008-pipeline-platform-and-walking-skeleton.md#d10-security-of-the-skeleton) for its deployment apply as they stand and are not repeated. One STRIDE pass over D1–D11 leaves the threats below, which come from what is new: an address that carries a selection, a base map and a counter of visits from third parties, and a build before the deployment.

| # | Threat (STRIDE) | Impact | Control | Requirement |
|---|---|---|---|---|
| `TH1` | Tampering: someone shares a crafted link, with code or text in the place of the station or the view (D6) | The page runs code, or shows someone else's text under its address | Following OWASP's allowlist input validation, the page accepts from the address only an existing view and a published station; it ignores anything else and never writes it on the page | R40, R47 |
| `TH2` | Tampering: the base map provider, compromised, returns code in its responses, such as in the credits | Third-party code runs in the visitor's browser | The credits are the page's own fixed text, never the one that the provider sends | R21 |
| `TH3` | Tampering: a control of `TH1` or `TH2`, or the escaping of the feeds' texts, fails | The same as in `TH1` and `TH2` | Defence in depth: a Content Security Policy lets the browser run code only from the page's own address and the script of the counter of D9, and connect only to the page, to the base map provider and to that counter | R48 |
| `TH4` | Spoofing: another site embeds the page in its own | It passes the page off as its own, or surrounds it with misleading content | The same policy forbids embedding the page | R49 |
| `TH5` | Elevation of privilege: a compromised dependency runs while the page is built | It steals the pipeline's credentials | The build runs with locked dependencies and without access to any secret | R50 |

- **Residual risk, accepted:**
  - a compromised dependency could still alter the page it builds. Locked versions make it unlikely, and it is repaired by reverting the change and publishing again;
  - the base map provider could draw false names on the map, but not run code;
  - the script of the counter is the only code from another server, and Cloudflare does not allow its version to be pinned. If it were compromised, it would run in the visitor's browser. Cloudflare already serves the whole page, so it adds no new provider to trust.
- **What would change it:** embedding the page in another site of the owner's, such as a portfolio, needs that site added to the policy. A link to the page needs nothing.

### 1.3 Requirements

<!-- Optional. The acceptance criteria, cited by number in the Test plan and the steps. They translate Decided at framing and cite the decision they come from; nothing is decided here.
Group them by theme under `####` headings, normally 3 to 6, numbered in one sequence across groups.
One behaviour per requirement, verifiable, with a measurable threshold where one applies. Written in EARS:
- Ubiquitous: The <system> shall <response>.
- Event: When <trigger>, the <system> shall <response>.
- State: While <state>, the <system> shall <response>.
- Unwanted: If <condition>, then the <system> shall <response>.
- Optional: Where <feature is included>, the <system> shall <response>.
Only requirements specific to this task; project-wide rules (CLAUDE.md, ADRs) are not repeated. -->

#### Map and stations

- **R1** The page shall draw on the map every published station that has a position, at every zoom and without grouping them, except Bicing's test station. (D1, D11)
- **R2** While the zoom is below 13.5, the page shall draw each station as a dot, of the same size in both views. (D1, D5)
- **R3** Between zoom 13.5 and 14, the dot of each station shall grow smoothly into the centre of a ring, with the initial of its system, and from zoom 14.5 the page shall add the bikes and the free docks of each station in service as numbers. (D1, D5)
- **R4** The page shall split the ring of a station in service in proportion to its counts, rounded to 5%, with a visible part for any count of at least one: the bikes in the solid colour of its system and the free docks in its soft tone, with the numbers in darker tones of the same. (D1)
- **R5** While the zoom is below 13.5 and the stations view is selected, the page shall draw every dot in the solid colour of its system. (D1)
- **R6** While the zoom is below 13.5 and the availability view is selected, the page shall draw each dot as its state sets: full, in the solid colour of its system; empty, in white with an outline of that colour; out of service, in grey; and any other, in the soft tone of its system, under the first three. (D1)
- **R7** When the visitor uses the switch, the page shall change the view without moving the map. (D1)
- **R8** The page shall always show the legend of the selected view: the two systems, or the full, empty and out-of-service stations on one line, with the panel at the same height in both. (D1, D5)
- **R9** The page shall take a station as out of service when it does not rent or does not accept bikes, or when its bikes or its free docks are unknown or both are zero; from zoom 13.5, it shall draw its dot and its ring in grey, with its initial and without numbers. (D1, D5)
- **R10** The page shall open the map at zoom 11 and centred on 2.150, 41.395 on a phone, and at zoom 12 and centred on 2.130, 41.395 on a computer, and keep it between longitudes 1.2 and 3.0 and latitudes 40.9 and 41.9, and at zoom 9 or closer. (D1, D5)
- **R11** From zoom 14, the page shall show the metro, FGC and Rodalies stations, without the funiculars of Montjuïc and Tibidabo or the park trains, with their name and the logo of their network, under the bike stations; if a name does not fit, then its logo shall stay. (D1)

#### Station card

- **R12** When the visitor selects a station, the page shall open its card with its name, its system, its bikes, its free docks, its capacity when it is above zero, the time of its data and, in AMBici, whether it is a +P station, except as R15 and R41 set. While the card is open, the page shall mark its station on the map, and close the card when the visitor uses its close button or selects a point of the map with no station. (D1, D5)
- **R13** While a station is in service, its capacity is above zero and its bikes and free docks do not add up to it, the card shall say so in one line, as the provider's data and with no cause: with the difference when they add up to less and, except in a +P station, with no figure when they add up to more. (D1, D5)
- **R14** While the count of a station in service is frozen, the card shall warn that it may not be correct. (D1)
- **R15** While a station is out of service, the card shall show "Fuera de servicio" in the place of its counts. (D1)
- **R16** On a phone, the card shall slide up from the bottom edge when it opens and back down when it closes, and change its content in place when another station is selected with the card open. (D5)
- **R17** On a computer, the card shall open at the right, below the title box, and close with the reverse of the movement that opens it. (D1, D5)
- **R51** When the visitor selects a station that the open card, or the panels that it pushes, would cover, the page shall move the map just enough to leave the station in sight, without changing the zoom; otherwise, it shall not move the map. (D5)

#### Screen and look

- **R18** The page shall fill the screen with the map and place its panels as the mock-up does on an upright phone and on a computer, with the same content on both, without the menu and the use of the fleet, and with the changes of D4 and D5: the phone layout in windows less than 800 px wide, where the open card pushes the switch and its legend up, and the computer layout from there. In windows less than 500 px high, whatever their width, the title box shall behave as on a phone, and the card shall open at the right, below its button, and scroll inside when it does not fit. (D1, D5)
- **R19** The title box shall show the name "bikesharing", the time of the data and, under "Contacto", the author's name with the logo of LinkedIn, which links to their profile, and that of GitHub, which links to the project's repository. (D1)
- **R20** On a phone, the title box shall start open and fold into a square button 3 s after the first data arrives, unless the visitor has used that button before, or when the visitor first moves the map, except in the case of R36; the button shall unfold it and fold it again. On a computer, it shall always be open. (D1, D5, D11)
- **R21** The page shall show Bicing and AMBici as the sources of the data, and OpenMapTiles and OpenStreetMap as those of the base map, with a link to each that opens in a new tab, when it opens, and fold them behind an "i" 5 s after the stations appear, unless the visitor has used that "i" before, or when the visitor first moves the map; the "i" shall unfold them and fold them again. They shall be the page's own fixed text, never the one that the provider sends. (D1, D12, DI4)
- **R22** The page shall draw the base map in greyscale, the logos of R11 included, and with few labels, with the names of the streets smaller and lighter than the rest; and use the colours of its two systems, their names in lowercase and the typeface Inter, on the map too, as s024 › D5 sets. (D1, DI2)
- **R23** The page shall show its texts in Spanish, and take every one of them from a file apart from the code. (D1)
- **R24** The page shall make its transitions, the crossfade between the two views included, last between 0.2 s and 0.4 s, and make none while the visitor's device asks for less motion. (D1)

#### Age of the data

- **R25** The page shall look for new data when the visitor returns to its tab and every 5 min while the tab is visible, and shall request none while it is hidden. (D3)
- **R26** When new data arrives, the page shall update the stations, the open card and the time of the data without moving the map or closing the card, unless its station is no longer published. (D3)
- **R27** The page shall take as the age of a system's data that of the most recent capture among its stations, measured with the server's time and not with the clock of the visitor's device. (D4, D11)
- **R28** The title box shall show, before each time of the data, a triangle with an exclamation mark while that data is late, which is when it is more than 30 min old, and a check mark otherwise. (D4)
- **R29** While the data of any system is late, the title box shall show one line per system, each with its symbol and its time; otherwise it shall show one line for both, with the time of the most recent data. (D4)
- **R30** While the title box is folded and the data of any system is late, its button shall show the triangle instead of the "i". (D4)
- **R31** While the data of a station's system is late, its card shall show the triangle before its time; otherwise it shall show no symbol. (D4)
- **R32** The page shall draw both symbols as line icons in the colours of the text. (D4)
- **R33** The page shall show every time in Barcelona's time zone, with its weekday and date in the title box, in the card while the data of its system is late, and in "Sin datos desde el…". (D1, D4, D11)

#### Address and shared link

- **R34** The page shall keep the open station and the view in its address, and add nothing to it for the stations view with no station open. (D6)
- **R35** When the page opens from an address with a published station, it shall centre the map on that station, at a zoom that shows its numbers, with its card open and the view of the address. When the visitor goes back in the browser with a card that they opened, the page shall stay open and return to what its address held before, however many stations were opened in a row: no card, or that of the station of the link. (D6)

#### Failures

- **R36** If the stations' file does not arrive, or arrives damaged, when the page opens, then the page shall show the map without stations and, in the title box, which unfolds and stays open until they arrive, the triangle and "No se han podido cargar las estaciones", and try again every 30 s while the tab is visible; when the stations arrive, it shall apply its address as R35 sets. A file is damaged when it is not valid JSON, or when a field that the page uses is missing or has another type than its contract sets; a field that the page does not know is ignored. (D3, D6, D11)
- **R37** If the stations' file does not arrive, or arrives damaged, with the page already open, then the page shall keep the last data, with the mark of R28 when it is late. (D11)
- **R38** If the base map does not load, then the page shall show the stations, with their numbers and their card, over a plain background. (D11)
- **R39** If the browser cannot draw the map, then the page shall show "Lo sentimos, tu navegador no puede mostrar el mapa" in the place of the map, the switch and the legend. (D11)
- **R40** If the address holds a station that the page does not draw, then the page shall ignore it and open the map as R10 sets, in the view of the address when it is a valid one, with no card and no error. (D6, D11, D12)
- **R41** While a station is missing from the latest capture, the page shall draw it as R5, R6 and R9 draw one out of service, and its card shall show "Sin datos desde el…" with the time it was last seen in the place of its counts, and no other time and no symbol of D4. (D11)
- **R42** When the position of a station that lacked it arrives, the page shall draw the station; until then, it shall show no error. (D11)

#### Shared card, speed and security

- **R43** The page shall declare, with Open Graph, one same card for every link: the title "bikesharing", the sentence of D10 and a fixed image of the real map with its stations. (D10)
- **R44** On a first visit from an iPhone 15 with Safari and mobile data, the page shall show the stations on the map in 2.5 s or less in at least 4 of 5 loads. (D2)
- **R45** When the stations become visible on the map, the page shall mark that moment with User Timing. (D2)
- **R46** The published page shall count each opening as one visit, store nothing in the visitor's browser to do so, and send the counter neither the open station nor the view. If the counter does not load, then the page shall work the same. (D9)
- **R47** The page shall accept from its address only an existing view and a published station, ignore anything else and never write it on the page. (D12)
- **R48** The page shall be served with a Content Security Policy that lets the browser run code only from the page's own address and the script of the counter of D9, and connect only to the page, to the base map provider and to that counter. (D9, D12)
- **R49** The Content Security Policy shall forbid any other site to embed the page. (D12)
- **R50** The page shall be built with locked dependencies and without access to any secret. (D12)

### 1.4 Done when

<!-- Optional. Only what closes this task and Requirements cannot express: operational actions, checks on real data, understanding. The general closing rule is checked in `.claude/skills/implement/review.md`. -->

- The owner has accepted by eye, on the iPhone 15 of R44, that the map moves and zooms smoothly (D2).
- The owner has deleted the Cloudflare Worker `bikesharing-mockups`, once the page is published and accepted on the phone (D8).
- The page is published, and its link is ready for the owner to send to the people they trust (D7).

### 1.5 Out of scope

<!-- Optional. What someone could expect and will not be done, each item pointing to the task that covers it. An item that its task must pick up and does not yet have in its scope is written as `TODO(TNNN):` (CLAUDE.md › Pending items). -->

- The chart of the fleet's use and the daily file it reads, with its production input ([s024 › P4](../spikes/s024-web-page.md#55-production-inputs)) — T041.3.
- TODO(T041.3): on a phone, make the panel of the fleet's use turn into the station card, which grows upwards from it, and back into the panel when the card is closed, instead of one disappearing and the other appearing (D5).
- TODO(T041.3): on a low screen, such as a phone on its side, keep the button that closes the panel of the fleet's use always in sight. In the mock-up, the open panel is taller than the screen and cannot be closed without turning the phone (D5).
- The page in Catalan and English, each with its own address and its own card of a shared link (D10) — T041.4.
- TODO(T041): replace the images of the [web style guide](../web-style-guide.md) with a living style guide, a page that shows the real components and tokens, when the page has a second area. With one screen, the page itself already shows them all.
- TODO(T041): credit Bicing and AMBici also in the area "Cómo funciona", where the diagrams of the pipeline show where the data comes from (D1).
- TODO(T041): animate the bike of the page's icon in the screens that take a noticeable time to load: its wheels, which are rings of the map, turn while they fill and empty, as bikes that come and go. This version has no loading screen, since the stations have to be visible in 2.5 s or less (D2).
- TODO(T041): decide whether a short guide shows a new visitor what the page can do, with what the trusted people of D7 did not understand and once the page has more areas. It would be shown only once per browser, which needs a note stored in it: check first whether the European Union's rules ask for consent, and count on Safari and private tabs forgetting it.
- TODO(T041): decide whether to buy a custom domain, before the public release (D7). Until then the page uses its free `workers.dev` address, which shows the name of the owner's Cloudflare account ([s013 › D4](../spikes/s013-visualization-tool.md#d4-data-published-by-redeploying-on-workers-static-assets)). If bought:
  - the name avoids "bicing" and "ambici", which are brands of others, and its renewal is automatic;
  - the old address stays active, so that the links already sent keep working;
  - `PAGE_BASE_URL` changes in `.env`, and the pipeline and the monitoring are deployed again, so that the image of the shared card (D10), the counter of visits (D9) and the synthetic check use the new address;
  - how soon new data is seen is measured again, since a domain can have its own cache settings.

## 2. Plan — how

<!-- 2-3 sentences -->

### 2.1 Approach

<!-- Detailed plan organized by #### blocks.
Block `3. Steps` is written using this plan. In a document-only task, Approach lists the main and supporting deliverables instead, each already written.
A block may end with `Options considered`, with pros and cons, only for a decision asked of the owner, and listing only the alternatives that Decided at framing's item 3 keeps; a decision with none such has no Options considered.
-->

#### Carried-over inputs

Inputs of earlier documents that this Plan must resolve:

- **Page:**
  - build the map on a phone first and measure it before the rest, with the actions of [s024 › D12](../spikes/s024-web-page.md#d12-speed-on-a-phone) if it misses the target (D2);
  - generate the map's letters from Inter, and publish them with the page's own copy of the map's style ([s024 › P3](../spikes/s024-web-page.md#55-production-inputs));
  - turn the values of the mock-up's `styles.js` into design tokens, and keep every text in a file apart from the code ([s024 › P5](../spikes/s024-web-page.md#55-production-inputs));
  - escape the feeds' texts, such as station names, when the page shows them ([d016 › D11, `TH1`](d016-station-stock-and-dimensions.md#d11-security-threats)).
- **Deployment:**
  - run the build before the deployment, and make the data of `web/public/` reach the folder that is deployed ([s024 › P2](../spikes/s024-web-page.md#55-production-inputs));
  - keep a fixed name, with no hash, for the data files ([s013 › P1](../spikes/s013-visualization-tool.md#55-production-inputs));
  - keep the deployment token as it is: [ADR-0038](../decisions/0038-account-wide-workers-editor-deploy-token.md) settled its scope, which [s013 › P2](../spikes/s013-visualization-tool.md#55-production-inputs) left to check;
  - measure the errors while deploying, and how soon a file with the same name refreshes ([s013 › P3](../spikes/s013-visualization-tool.md#55-production-inputs)).
- **Documents:** replace the notice of late data in the [web style guide](../web-style-guide.md#layout) with the mark of D4, and update the movement of the card in [its table](../web-style-guide.md#motion) to D5; replace its images of the mock-up with images of the real page, and its link to the mock-up's `styles.js` with one to the design tokens.
- **Conventions:**
  - pin the runtimes of the page's stack, lock its dependencies and give it its own CI job ([s013 › P6](../spikes/s013-visualization-tool.md#55-production-inputs));
  - write the rules file of `web/` in `.claude/rules/code/`, and check the types in CI ([s024 › P6](../spikes/s024-web-page.md#55-production-inputs)).

#### Build and deployment

The page is built once, while the pipeline's image is created, and each run deploys that same build with its new data. This follows the separation of build, release and run of the Twelve-Factor App.

1. The owner runs `pipeline/scripts/deploy.sh`, as today.
2. `pipeline/modal_image.py` installs the locked dependencies of `web/`, as today, copies its files and then runs the build. No Modal Secret is attached to the creation of the image, so the build has access to none (R50). If the build fails, the deployment stops and the previous version keeps running.
3. Each run writes its data in the folder of the build and deploys it with `wrangler`.

The folders of `web/` separate what is written from what is generated:

| Folder | Content | In Git |
|---|---|---|
| `web/src/` | The code of the page | Yes |
| `web/public/` | The files that Vite copies as they are, such as the logos and the map's letters | Yes |
| `web/dist/` | The result of the build and the data of the run: the folder that is deployed | No |

- **Pipeline:** it writes the data in `web/dist/` instead of `web/public/`, and `web/wrangler.jsonc` deploys that folder. The image leaves out any local `web/dist/`, so that it only holds its own build.
- **File names:** the data files keep a fixed name, so their address does not change; Vite adds a hash of the content to the names of the code and styles, so that a browser never mixes two versions of them.
- **Address of the page:** it holds the name of the owner's Cloudflare account, so it stays out of the repository ([d009](d009-monitoring.md)), as `PAGE_BASE_URL` in `.env`, from which `TF_VAR_page_base_url` also takes its value. A build without it works the same, with no counter of visits and with a relative address in the image of the shared card.
- **Author's name and links, and token of the counter:** they stay out of the repository in the same way, as `PAGE_AUTHOR_NAME`, `PAGE_LINKEDIN_URL`, `PAGE_GITHUB_URL` and `PAGE_VISITS_TOKEN`. They are not secrets, since the published page shows them. A build without any of the first three shows no "Contacto", and one without the token counts no visits.
- **From `.env` to the page:** `deploy.sh` reads those five variables only, and `modal_image.py` passes them to the build. It refuses to deploy without the address, the name or a link, and only warns without the token. The one-off runs build without them.
- **Checks with invented values:** `check-web.sh` sets the five, which take precedence over `.env`, so the checks are the same in CI and on the owner's computer, and no test report holds the real ones.
- **Change of the page:** it reaches the public with a deployment of the pipeline, in the first run after it.
- **Later data files:** a task that publishes another file writes it in the same folder, with no change to the build.

#### Checks before publishing

A change is seen on the owner's computer first and then published, with no test copy on the internet in between. **refines [s024 › D10](../spikes/s024-web-page.md#d10-build-tool)**

1. **While it is built:** Vite's local server shows the page on the computer and, through the home Wi-Fi, on the iPhone. It passes the requests for the data files on to the published page, so the page shows real data. If the phone cannot reach the computer, Chrome's device mode simulates its screen, which does not replace Safari on a real phone.
2. **Before publishing:** `npm run preview` builds the page, downloads the published data files into `web/dist/`, since only the pipeline writes them there, and serves the result on the computer with `wrangler dev`. `wrangler dev` applies the security headers of `_headers`, so a violation of the policy is seen here, before publishing.
3. **Published:** the owner deploys the pipeline.

- **Speed (R44):** it needs mobile data, so the map is published as soon as it is accepted locally, before the rest of the page. `deploy.sh` only deploys `main`, so the map reaches it in a PR of its own, which already includes the credits, since the licence of the map's data requires them. Nobody has the link until D7.
- **Data not published yet:** a screen that reads a new file is built with a sample of it.

Options considered:

- **Local, then published (chosen).** Pros: nothing else to set up or maintain. Cons: a failure that only happens on the internet reaches the visitors until it is fixed.
- **A test copy on Cloudflare in between,** as a staging environment, the usual standard. Pros: it finds those failures first. Cons: one more part to maintain and one more step in each change, with no visitors to protect yet. It can be added before the public release without redoing anything.

#### Tools and CI

| Tool | Version | Use | Kind of dependency |
|---|---|---|---|
| Node | 26.12.1, already in `web/.nvmrc` | Runs the other tools, on the computer, in CI and in the image | Runtime |
| `vite` | 8.4.6 | Local server and build | Development |
| `typescript` | 7.1.2 | Type check | Development |
| `vitest` | 5.1.2 | Unit and contract tests | Development |
| `@playwright/test` | 1.66.1 | Tests in a real browser | Development |
| `@types/node` | 26.6.12 | Types of Node, for the check of the scripts and the configuration | Development |
| `@mapbox/tiny-sdf` | 2.3.0 | Turns Inter into the letters of the map, in `web/tools/` | Development |
| `maplibre-gl` | 6.23.1 | Draws the map | Production |
| `@fontsource-variable/inter` | 6.0.2 | Typeface of the page: one file of 49 kB with every weight, for the Latin letters | Production |

The visitor downloads only the two production ones. The versions were checked on 2027-01-01 in the npm registry, where those of `vite`, `vitest`, `typescript`, `@playwright/test` and `maplibre-gl` accept this version of Node, and the size of Inter in [its list of files](https://data.jsdelivr.com/v1/packages/npm/@fontsource-variable/inter@6.0.2).

- **MapLibre 6:** the mock-up uses 5.24.2, but the page is new code, and starting on the earlier major version would leave an upgrade pending from the first day. It [needs WebGL2](https://github.com/maplibre/maplibre-gl-js/releases/tag/v6.0.0), so a browser without it gets the message of R39. It also changes how some icons are placed and how missing images are requested, so the look is compared with the mock-up when the map is built.
- **CI:** a job `web` in `.github/workflows/ci.yml` checks the types, runs the unit and contract tests, builds the page and runs the browser tests on that build (ADR-0013).

#### Structure of the code

Each part that the visitor sees has its own folder in `web/src/`, with its code and its styles, as [s024 › D11](../spikes/s024-web-page.md#d11-code-of-the-page) sets:

| Path in `web/src/` | Responsibility |
|---|---|
| `main.ts` | Starts the page and connects its parts |
| `state.ts` | What is happening now: the view, the open station and the data |
| `tokens.ts` | The design tokens: colours, sizes and typeface |
| `build-values.ts` | The values that the build receives and are not in the repository: the published address, the author's name and links, and the token of the counter |
| `icons.ts` | The line icons that several parts share, such as the two symbols of D4 |
| `texts/es.ts` | Every text of the page, in Spanish (R23) |
| `data/` | Requests the data, checks it and calculates its age |
| `address/` | Reads and writes the address |
| `map/` | The base map, the bike stations, and the metro and train stations |
| `station-card/` | The station card |
| `title-box/` | The title box |
| `view-switch/` | The switch of the view and its legend |
| `credits/` | The credits |
| `visits/` | The counter of visits, the only folder that knows which tool counts them |

- **Calculation apart from drawing:** in each folder, one file decides what to show and another draws it. The first has no access to the page or the network, so it is tested without a browser. It is the functional core and imperative shell that the pipeline follows (ADR-0046).
- **One state:** a part never changes another. An action of the visitor or new data changes the state, and each part redraws itself from it (unidirectional data flow), so the map, the card and the address cannot contradict each other. It is a small file of our own, with no library.
- **Tokens:** they start from the values of the mock-up's `styles.js`. They are defined in TypeScript because the map cannot read CSS, and `main.ts` gives them to the styles as CSS variables.
- **Growth:** a new part of the page is a new folder, and a new language is a new file in `texts/`; the type check fails if that file lacks a text.

#### Data in the page

The page reads `latest-station-count.json`, whose contract already has every field that the requirements use, so the pipeline's data does not change.

- **Age of the data (R27):** the current time comes from the `Date` header of the last response, a standard of HTTP. The page keeps the difference between that time and the clock of the device, and corrects the clock with it. It calculates the age again every minute with no request, so the mark of late data appears on time even without a connection. The age of a system uses the most recent `captured_at` or `last_seen_at` of its stations.
- **New data (R25):** each request asks the server whether the file has changed since the copy that the browser keeps (`ETag`), so an unchanged file is not downloaded again. The server's `Cache-Control: public, max-age=0, must-revalidate`, which Cloudflare adds by default, orders that check, so the code sets no `cache` option. The request is sent when the page becomes visible and every 5 min while it is visible, one at a time. **DI1**
- **No answer:** a request without a response after 20 s, or with an error status, counts as a file that did not arrive (R36, R37).
- **Check of the file (R36):** a function of our own checks every field that the page uses before the data reaches the state, with no library. Its tests read `contracts/latest-station-count.json`, the same cases as the pipeline's. The page ignores a field it does not know, although the contract forbids the pipeline to publish it, so the cases with a field outside the list are accepted here: a later task can add a field without breaking the published page.
- **Later files:** each one adds its own types and check in `data/`.
- **`Date` from the cache:** it advances also in the answers that come from Cloudflare's cache, those of "not changed" (304) included.

#### Base map

Everything that does not change is prepared once and published with the page, instead of being worked out on each visitor's phone as in the mock-up. Only the tiles, the squares of map data that the browser requests for the area in view, come from OpenFreeMap.

- **Style:** a script in `web/scripts/` takes OpenFreeMap's Positron style, removes its layers and icons that the page does not use, paints it with the greys of `tokens.ts` and writes it as a file of `web/src/map/`, kept in Git. It is run again only when a grey changes. A change of the provider's style does not reach the page.
- **Letters (glyphs):** generated once from Inter in regular, bold and italic, for the ranges of characters that the names of the area use, and kept in `web/public/`.
- **Logos:** those of metro, FGC and Rodalies, cropped once to their symbol, also in `web/public/`, and painted in the grey for logos of `tokens.ts`, with their symbol in white. The originals are kept in `web/tools/logos/`, next to the tool that crops and paints them. **DI2**
- **Tool for the letters and logos:** a page in `web/tools/`, opened in Chrome from the local server and never published, which reuses the code of the mock-up. The owner opens it, downloads the files and moves them to `web/public/`. It is used again only if the typeface, a logo or its grey changes.
- **Metro and train stations (R11):** they come from OpenFreeMap's tiles, which do not tell who runs each one, so the lists of names of the mock-up move to `web/src/map/`.
- **Failure of the provider (R38):** the page adds the bike stations as soon as its own style is ready, without waiting for the tiles, so they are drawn over the plain background if the tiles never arrive.
- **Shade of the greys:** the owner wants the map slightly darker than in the mock-up. They choose the shade by eye on the real map, on the computer and the iPhone, when it is built; the other greys follow as far as needed to keep streets and parks distinct. The final values go in `tokens.ts`, to which the [web style guide](../web-style-guide.md) links.

#### Stations and order of loading

The stations are layers of the map itself, drawn by the graphics card, and not one element of the page per station, which would make the map stutter on a phone. The layers and their values start from those of the mock-up: selected station, rings, one layer of dots per view, initials and numbers.

- **New data:** it replaces the data of the layers, so the map does not move.
- **Rings:** the code draws one image per system and share, in steps of 5%, plus the out-of-service one, so none is downloaded.
- **Selection:** a click or tap opens the nearest station within 14 px, since a finger is less exact than a mouse.
- **Test station (R1):** the page leaves out Bicing's station `536` by its identifier, since its name could change.

Nothing may delay the dots of the stations (R44):

1. The page, the code of the map and the stations' file are requested at the same time: `index.html` announces the file, so it does not wait for the code to run.
2. The dots are drawn. In the frame that shows them, the page sets the User Timing mark `stations-visible` (R45).
3. The tiles are drawn as they arrive.
4. The rings, initials, numbers and logos are added after the dots, since they are only seen from near. If the stations' file does not arrive, they wait for it too, the logos included. When the address holds a station, the map opens near it, so the rings, initials and numbers go with step 2.

#### Panels and screens

One page adapts to the window with CSS media queries (responsive design), by its space and not by the kind of device:

| Window | Layout |
|---|---|
| Less than 500 px high | Low screen: the title box folds into its button, and the card opens at the right, below it |
| Less than 800 px wide | Phone |
| Any other | Computer |

- **Positions and sizes:** they start from the mock-up's `mockup.css`, with the changes of D4 and D5.
- **Low screen:** the unfolded title box and the card are 330 px wide, as on a computer, and the credits go at the bottom left, over the switch, as on a phone, so that the card never covers them. The rest is adjusted by eye on the iPhone.
- **Edges of the phone:** the panels keep clear of the rounded corners and the bar at the bottom (`env(safe-area-inset-*)`, which needs `viewport-fit=cover` in `index.html`), and the page takes the height that Safari's bars leave free (`dvh`).
- **Movements (R24):** they are CSS transitions, with their duration in `tokens.ts` and a single rule that removes them all when the device asks for less motion. The map's crossfade reads the same setting.
- **Typeface:** Inter is installed with npm and published with the page, so no other server is asked for it. The texts show in the device's typeface until it arrives, so it delays nothing.
- **Later panels:** a new one also has to fit in the low screen.

#### Address of the page

The selection goes in the query string, the standard place for it, with names in English so that a link is the same in every language of the page:

| Parameter | Value | Absent |
|---|---|---|
| `station` | `<system>-<station_id>`, e.g. `bicing-42` | No station open |
| `view` | `availability` | The stations view |

- **Steps back (R35):** the History API writes the address. The first station that the visitor opens adds a step, and any other replaces it. Closing the card removes that step or, if the station came in the link, only clears the address. The change of view adds none.
- **Going back:** the page reads the address again and shows what it says, with no special case.
- **Map of a link to a station:** it opens at zoom 15.5, where the numbers are seen, with the station centred in the part of the map that the card leaves free.
- **Values not accepted (R40, R47):** the address is compared with the two views and with the stations drawn; anything else is dropped when the page next writes the address.
- **To check on the iPhone and the computer:** the back action in Safari and Chrome, with and without a link.
- **Later screens:** each adds its own parameter, so the links already shared keep working.

#### Card of a shared link and icon

- **Card (R43):** `index.html` declares the Open Graph tags, the same for every link. The image is a fixed file of `web/public/`, of 1200 × 630 px, with the map and its stations, no panels, and the credit "© OpenStreetMap", which its licence also asks for in images. It is a JPEG under 600 kB, the limit that [WhatsApp sets](https://developers.facebook.com/documentation/business-messaging/whatsapp/link-previews/) to show it, since a PNG of the map at that size could pass it.
- **Tags:** `og:title`, `og:description`, `og:type`, which is `website`, `og:image`, `og:image:width` and `og:image:height`. `og:url`, the official address of the page, is left out, although [the standard](https://ogp.me/) requires it: the page is one file for every link, so it could only name the first view, and Facebook [treats links with the same `og:url` as one](https://developers.facebook.com/docs/sharing/webmasters/getting-started/versioned-link/), so a link to a station could lose it (D6). Without it, Facebook takes the address of the link itself. [LinkedIn](https://www.linkedin.com/help/linkedin/answer/a521928) asks for it too and does not say what happens without it, so its card is checked on the published page; if it fails there, the tag is added with the address of the first view.
- **How the image is made:** once, when the map is finished. A second page of `web/tools/` shows the map at that size, and the owner saves a capture of it from Chrome.
- **Address of the image:** the standard asks for the full address, so the build writes it from `PAGE_BASE_URL` ([Build and deployment](#build-and-deployment)).
- **Icon of the browser tab:** a shared city bike with a thick straight tube from the pedals to the handlebar, a thin fork and seat tube, and an open basket, whose wheels are the rings of the map: the rear one in the red of Bicing and the front one in the blue of AMBici, each split into bikes, in its solid colour, and free docks, in its soft tone. The owner approved the drawing, [`icon.svg`](../images/web-style-guide/icon.svg), which moves to `web/public/` when the page is built, with a PNG copy for the home screen of the iPhone. The web style guide shows it.

#### Security

Cloudflare adds the security headers to every response from `web/public/_headers`, which Vite copies to the folder that is deployed. The Content Security Policy forbids everything by default and allows only what the page needs, as OWASP recommends (R48, R49):

| Directive | Value | Reason |
|---|---|---|
| `default-src` | `'none'` | Whatever is not listed is forbidden |
| `script-src` | `'self' https://static.cloudflareinsights.com/beacon.min.js` | Code only from the page's own address, and the script of the counter |
| `worker-src` | `'self'` | The worker of the map, from the page's own address |
| `style-src`, `font-src` | `'self'` | Styles and typeface published with the page |
| `img-src` | `'self' data: blob:` | [MapLibre's documentation](https://maplibre.org/maplibre-gl-js/docs/) asks for them; an image runs no code |
| `connect-src` | `'self' https://tiles.openfreemap.org https://cloudflareinsights.com` | The data files, the tiles of the base map and the visits |
| `frame-ancestors`, `base-uri`, `form-action` | `'none'` | No other site embeds the page, and it has no forms |

- **Other header:** `X-Content-Type-Options: nosniff`, so that the browser never runs as code a file that is not code.
- **Worker of the map:** MapLibre prepares the map in a separate process, whose code is loaded as a file of the page. `map/` gives its address with `setWorkerUrl`, as [MapLibre's documentation](https://maplibre.org/maplibre-gl-js/docs/) sets for a policy without `blob:`, and Vite's `?worker&url` import, since the automatic detection can use a `blob:` address, which the policy forbids.
- **Files inside the code:** Vite's `assetsInlineLimit` is `0`, so that no small file, such as a typeface, travels as a `data:` address that the policy forbids.
- **Texts of the feeds:** they are written with `textContent`, never as HTML ([s013 › D6](../spikes/s013-visualization-tool.md#d6-visualization-security)).
- **Checked with the real map:** it works with this policy, and the consoles of Chrome and of Safari on the iPhone report no violation. `script-src` is not widened without the owner's approval.
- **Later tasks:** data files published with the page need no change here; only a connection to another server does.

#### Counter of visits

The owner adds the page to Cloudflare Web Analytics once, by the manual way, and writes its token in `.env` ([Build and deployment](#build-and-deployment)). `visits/` loads Cloudflare's script with it:

- **When:** after the mark `stations-visible`, so it does not delay the stations (R44), or as soon as it is known that they will not appear.
- **Where:** only at the published address, so neither the owner's computer nor the tests count visits.
- **One visit per opening:** the option `"spa": false` stops it from counting each change of the address as a visit. The script removes the query string from the addresses of the page that it sends, so Cloudflare does not learn the open station or the view. Both facts come from [its code](https://static.cloudflareinsights.com/beacon.min.js), read on 2027-01-01; it has no fixed version, so they are checked again on the published page (R46).
- **Without the counter:** a browser that blocks the script shows the same page, and its visit is not counted, so the figures are lower than the real ones.
- **To check when it is published:** Cloudflare accepts the `workers.dev` address, which its panel shows by counting visits, and opening several cards counts as one visit. The second is seen in the browser's network panel, where the cards add no visit to what is sent: Cloudflare's panel adds up every opening of the day, so it cannot tell one from the rest.
- **Later, if actions are counted too:** every action already goes through `state.ts`, so `visits/` listens to it, with no change to the map or the card. Another tool changes only `visits/` and the policy.

#### Measures in production

Three facts can only be known with the page published. Each is measured once, by the owner, and nothing of it stays running or in the page.

- **Speed on the iPhone (R44):** the iPhone is connected to the Mac by cable and uses mobile data. The page is opened 5 times, each in a new private tab with the other private tabs closed, so that nothing is stored. Safari's Web Inspector, on the Mac, gives the time of the mark with `performance.getEntriesByName('stations-visible')[0].startTime`. At least 4 of the 5 are 2,500 ms or less.
- **Errors while deploying, and time until new data is seen** ([s013 › P3](../spikes/s013-visualization-tool.md#55-production-inputs)): each run of the pipeline replaces the whole page, and Cloudflare does not document what a visitor receives in that moment. A script in `web/scripts/` requests the page and `latest-station-count.json` every second for 1 h, about 4 deployments, from the owner's computer:
  - it counts the responses that fail, and any old file that comes back after a new one;
  - it takes the time of each deployment from Cloudflare, with `wrangler`, and gives the seconds until the first response with the new file;
  - it ends with a summary of both.
- **Expected result:** no error, and new data seen in less than 1 min. If it is not met, the page keeps its last data and asks again (R25, R37), so the result is recorded and the owner decides whether to correct it.
- **Limit:** the script measures from one place, enough for a page about Barcelona.
- **Where the results go:** [cloudflare.md](../sources/cloudflare.md), whose card says today that neither is documented. [ADR-0033](../decisions/0033-data-published-by-redeploying-static-assets.md) lists them as not measured and stays as it is, since an accepted ADR is not edited; it links to that card.
- **Later files:** the script takes a list of files, so a task that publishes more can repeat the measure with them.

#### Tests

The tests follow the test pyramid: many fast ones of what the page calculates, and a few in a real browser of its main journeys.

| Level | What it covers | Tool | Folder in `web/test/` |
|---|---|---|---|
| Unit | The files that decide what to show, with no browser or network | Vitest | `unit/` |
| Contract, consumer side | The check of the stations' file, on the cases of `contracts/latest-station-count.json` | Vitest | `contract/` |
| End to end | The six journeys below, on the built page | Playwright, with Chromium only | `e2e/` |

1. The page opens and the stations appear.
2. A click on a station opens its card and changes the address, and the card closes.
3. A link to a station opens it, and going back and closing the card work as R35 sets.
4. The change of view changes the legend and does not move the map.
5. If the stations' file does not arrive, the message appears, and the page recovers and opens the station of its address when the file arrives.
6. If the base map does not arrive, the stations are still seen and open.

- **Fixed data, no internet:** Playwright answers every request to the data and to the base map with sample files, or makes it fail. A request to any other server fails the test.
- **Clicks on the map:** the map is a drawing, with no element to look for, so the sample data has stations at known points: one in the centre of the opening map, others near it, and a point with none. Three more are so close together that all of them are in sight at the zoom of a link, so that journey 3 opens one from its link and clicks on the other two. In journey 4, the test drags the map first and clicks on a station away from the centre, so that a map that returned to its opening place or changed its zoom would fail it. That journey asks the browser for less motion, since MapLibre otherwise [keeps moving the map after a drag](https://raw.githubusercontent.com/maplibre/maplibre-gl-js/v6.23.1/src/ui/handler_manager.ts) and the station would not be at a known point.
- **Waiting:** a test waits for something to appear, such as the mark `stations-visible` or a text, never for a fixed time. It looks for the elements by their text or role, not by their position or style.
- **Security policy:** the page is served with `wrangler dev`, and a violation of the policy fails any of the six tests, since `wrangler dev` applies the headers ([Checks before publishing](#checks-before-publishing)).
- **In CI:** only Chromium is installed, with no cache, as Playwright recommends. When a test fails, its trace is kept with the run.
- **On GitHub's servers,** which have no graphics card, Chromium draws the map, and Playwright intercepts the requests of the map's worker.
- **Left to the owner's eye:** the look, the smoothness and Safari on the iPhone. Screenshots are not compared, since small differences in how the map is drawn would raise false alarms.
- **Later screens:** each adds one or two tests of its main journey, with no change to the others.

Options considered:

- **A few browser tests of the main journeys (chosen).** Pros: each PR warns when the parts stop working together, which matters more with one person and no test copy before publishing. Cons: one more tool to maintain and a longer CI job.
- **Only unit and contract tests, and the journeys checked by hand.** Pros: nothing else to maintain. Cons: the owner repeats the journeys in each change, and a failure they miss reaches the visitors.

#### Documents and rules

The documents that state rules are written in this Plan, since the code has to meet them:

| File | Content |
|---|---|
| `.claude/rules/code/web-page.md` | The rules of the page's code and tests: calculation apart from drawing, changes only through `state.ts`, texts in `texts/`, colours and sizes in `tokens.ts`, texts of the feeds never written as HTML, no connection to another server without a change of the security policy, and tests with no internet or fixed waits |
| `.claude/rules/code/general.md`, `.claude/rules/code/testing.md` | They also apply to `web/`, where a public item has a comment only when its name and types do not say enough |
| [Testing strategy](../testing-strategy.md) | A section for the web page, with the five answers that each component gives |
| [Web style guide](../web-style-guide.md) | The mark of late data (D4), the movement of the card (D5) and the low screen |
| `.claude/settings.json` | The checks of `web/` run without asking the owner each time, and `web/dist/` is not read |

The documents that describe what exists change when it is built:

- **[Architecture](../architecture.md):** the web page stops being pending, with the two outside services that it uses, how it reaches the public and how it is protected.
- **`CLAUDE.md`:** Project structure shows the subfolders of `web/`.
- **[Web style guide](../web-style-guide.md):** the images of the real page, its icon, and the link to `tokens.ts`, which holds the exact values.
- **[cloudflare.md](../sources/cloudflare.md):** the results of the [measures in production](#measures-in-production).

One command, `web/scripts/check-web.sh`, checks the types, runs the unit and contract tests, builds the page and runs the browser tests on that build. It is the same on the owner's computer and in CI, as `check-pipeline.sh` is for the pipeline. The page needs no deployment script, since the pipeline publishes it ([Build and deployment](#build-and-deployment)).

Later screens follow the same rules and command, and add only their own part to the web style guide.

### 2.2 Decision summary

<!-- Only the owner's decisions that rewriting the text cannot carry cleanly; empty is normal. Oldest first.
What is logged and how: .claude/rules/docs/decision-log.md.
- Applies to: anchor link(s) to the section where the decision is applied, named in one or two words.
- Decided at: the Status phase where it was decided (Plan, Steps), or `<phase> review` when decided while reviewing that phase.
- R: Requirement affected.
-->

| # | Applies to | Decision | Reason | R | Decided at |
|---|---|---|---|---|---|
| | | | | | |

### 2.3 Architecture

<!-- Optional. One diagram and 2–3 sentences. -->

```mermaid
flowchart LR
    file["latest-station-count.json"] --> request["data/request.ts"]
    clock["Clock, in main.ts"]
    state(["state.ts"])
    map["map/"]
    card["station-card/"]
    switch["view-switch/"]
    address["address/"]
    title["title-box/"]

    request -->|"stations-arrived, request-failed"| state
    clock -->|"time-passed"| state
    map -->|"station-chosen, card-closed, map-unavailable"| state
    card -->|"card-closed"| state
    switch -->|"view-chosen"| state
    address -->|"address-read"| state

    state -.-> map
    state -.-> card
    state -.-> switch
    state -.-> address
    state -.-> title
```

A solid arrow into `state.ts` is an action, and a dotted one is the new state, from which each part redraws itself, or writes the address. No part calls another to change it, so what they show always agrees. The credits and the counter of visits show nothing of the state, so `main.ts` starts them apart ([`main.ts`](#maints)).

### 2.4 File layout

<!-- Every file and folder the task creates or modifies, documents included, as a tree: (new) or (modified), and its purpose or change in one line. A task that adds a component also lists its CI job in `.github/workflows/ci.yml` (recipe in `.claude/rules/code/ci.md`), and its version files, manifest and lockfile (`.claude/rules/code/dependencies.md`). -->

In each folder of `web/src/`, the file that decides what to show is apart from the one that draws it, called `view.ts` ([Structure of the code](#structure-of-the-code)).

```text
web/
├── index.html                       (new)       The page: its root element, the early request of the stations' file, the card of a shared link and the icon
├── package.json                     (modified)  Dependencies of "Tools and CI"
├── package-lock.json                (modified)  Their locked versions
├── tsconfig.json                    (new)       Type check, in strict mode
├── vite.config.ts                   (new)       Build, local server that passes the data requests on to the published page, texts and address of index.html, and Vitest
├── playwright.config.ts             (new)       Browser tests: Chromium, on the built page served with `wrangler dev`
├── wrangler.jsonc                   (modified)  Deploys `dist/` instead of `public/`
├── public/
│   ├── _headers                     (new)       Security headers
│   ├── icon.svg                     (new)       Icon of the browser tab, moved from docs/images/web-style-guide/
│   ├── icon-home-screen.png         (new)       The same, for the home screen of the iPhone
│   ├── share-card.jpg               (new)       Image of the card of a shared link
│   ├── glyphs/                      (new)       Letters of the map, generated from Inter
│   └── logos/                       (new)       Symbols of metro, FGC and Rodalies
├── src/
│   ├── main.ts                      (new)       Starts the page and connects its parts
│   ├── layout.css                   (new)       Base styles, and the column at the bottom; the styles of each part set its place in each window
│   ├── state.ts                     (new)       The view, the open station and the data
│   ├── tokens.ts                    (new)       Design tokens
│   ├── build-values.ts              (new)       Values that the build receives: address, author's name and links, and token of the counter
│   ├── icons.ts                     (new)       Line icons that several parts share
│   ├── texts/es.ts                  (new)       Texts in Spanish
│   ├── data/
│   │   ├── station-file.ts          (new)       Types and check of the stations' file
│   │   ├── age.ts                   (new)       Server's time, age of each system and late data
│   │   ├── times.ts                 (new)       Times and dates as shown, in Barcelona's time zone
│   │   └── request.ts               (new)       Requests the file, and decides when to ask again
│   ├── address/
│   │   ├── address.ts               (new)       Turns the address into a selection, and back
│   │   └── history.ts               (new)       Writes the address and follows the back action
│   ├── map/
│   │   ├── base-style.json          (new)       Style of the base map, written by `build-map-style.ts`
│   │   ├── stations.ts              (new)       What each station shows: state, colour, share of the ring and numbers
│   │   ├── camera.ts                (new)       Where the map opens, and how far it moves to leave a station in sight
│   │   ├── rings.ts                 (new)       Draws the images of the rings
│   │   ├── station-layers.ts        (new)       Layers of the stations
│   │   ├── transit-stations.ts      (new)       Names and layers of the metro and train stations
│   │   └── view.ts                  (new)       Creates the map, its order of loading and its selection
│   ├── station-card/
│   │   ├── content.ts               (new)       What the card shows
│   │   ├── view.ts                  (new)       Draws, opens and closes it
│   │   └── station-card.css         (new)       Its styles
│   ├── title-box/
│   │   ├── content.ts               (new)       Lines of the time of the data, with their symbols
│   │   ├── view.ts                  (new)       Draws, folds and unfolds it
│   │   └── title-box.css            (new)       Its styles
│   ├── view-switch/
│   │   ├── view.ts                  (new)       Draws the switch and its legend
│   │   └── view-switch.css          (new)       Its styles
│   ├── credits/
│   │   ├── view.ts                  (new)       Draws, folds and unfolds the credits
│   │   └── credits.css              (new)       Its styles
│   └── visits/visits.ts             (new)       Loads the counter of visits
├── scripts/
│   ├── check-web.sh                 (new)       Every check of the page, in one command
│   ├── preview.sh                   (new)       Serves the built page on the computer, with the published data
│   ├── build-map-style.ts           (new)       Writes `base-style.json` from OpenFreeMap's Positron
│   └── measure-deployments.ts       (new)       Errors while deploying, and time until new data is seen
├── tools/
│   ├── glyphs-and-logos.html, .ts   (new)       Generates the letters and crops the logos; never published
│   ├── logos/                       (new)       Original logos of metro, FGC and Rodalies, which the tool crops
│   └── share-card.html, .ts         (new)       Shows the map at the size of the shared card, and the icon at that of the home screen; never published
└── test/
    ├── unit/                        (new)       One file per file of `src/` that decides, with the same path, and `scripts/` for the calculations of the scripts
    ├── contract/station-file.test.ts (new)      Check of the stations' file, on the shared cases
    ├── e2e/journeys.spec.ts         (new)       The six journeys
    └── fixtures/                    (new)       Stations' file and base map that the browser tests answer with

pipeline/
├── modal_image.py                   (modified)  Builds the page in the image, with its values and without the local `dist/`
├── scripts/deploy.sh                (modified)  Reads the values of the page from `.env`, and refuses to deploy without them
├── src/bikesharing/shell/run.py     (modified)  Writes the data in `web/dist/`
└── tests/integration/
    ├── test_run.py                  (modified)  The published folder is `dist`
    ├── test_publishing.py           (modified)  The same
    ├── test_latest_station_count_contract.py (modified)  The same
    └── test_deploy_script.py        (modified)  Values of the page: where they are read from, and the refusals

.github/workflows/ci.yml             (modified)  Job `web`, its path filter (`web/**`, `contracts/latest-station-count.json` and `ci.yml`) and its place in `ci-passed`
.gitignore                           (modified)  `web/public/` enters Git; the reports of Playwright stay out
.env.example                         (modified)  `PAGE_BASE_URL`, from which `TF_VAR_page_base_url` takes its value, `PAGE_AUTHOR_NAME`, `PAGE_LINKEDIN_URL`, `PAGE_GITHUB_URL` and `PAGE_VISITS_TOKEN`
CLAUDE.md                            (modified)  Subfolders of `web/` in Project structure

.claude/
├── settings.json                    (modified)  Allows `bash web/scripts/check-web.sh`; `npm test` is allowed already. Denies reading `web/dist/`, which can hold the values of `.env`
└── rules/code/
    ├── web-page.md                  (new)       Rules of the page's code and tests
    ├── general.md                   (modified)  Applies to `web/`
    └── testing.md                   (modified)  Applies to `web/`

docs/
├── architecture.md                  (modified)  The web page is built: its outside services, its deployment and its protection
├── testing-strategy.md              (modified)  Section of the web page
├── web-style-guide.md               (modified)  Mark of late data, movement of the card and low screen; when built, real images, the icon and link to `tokens.ts`
├── images/web-style-guide/          (modified)  Images of the real page, built with the invented values of `check-web.sh`, except `fleet-use.png`, which T041.3 replaces; `icon.svg` leaves
└── sources/cloudflare.md            (modified)  Results of the measures in production
```

### 2.5 Components

<!-- Optional. One subsection per component. The contract is exact, in the component's own language, never pseudocode. -->

The files that decide have an exact contract, with their unusual cases. Those that draw state only what they receive and which actions they report, since their look comes from the mock-up, D4 and D5. Every instant is a number of milliseconds since 1970 in UTC, as `Date.now()` gives it.

#### `data/station-file.ts`

- **Responsibility:** the types of the stations' file, and its check before the data reaches the state ([Data in the page](#data-in-the-page)).
- **Contract:** the fields keep the names of the published file.

```ts
export type System = 'bicing' | 'ambici';
/** Both systems, in the order in which the page lists them. */
export const SYSTEMS: readonly System[] = ['bicing', 'ambici'];

/** Identifies a station in the whole page, its address included, e.g. `bicing-42`. */
export type StationKey = `${System}-${string}`;

interface StationAttributes {
  readonly key: StationKey;
  readonly system: System;
  readonly name: string;
  readonly latitude: number | null;
  readonly longitude: number | null;
  readonly capacity: number | null;
  readonly has_plus_p: boolean;
}

/** A station of its system's latest capture. */
export interface PresentStation extends StationAttributes {
  readonly absent: false;
  readonly num_vehicles_available: number | null;
  readonly num_docks_available: number | null;
  readonly is_renting: boolean;
  readonly is_returning: boolean;
  readonly is_frozen: boolean;
  readonly captured_at: number;
}

/** A station missing from its system's latest capture. */
export interface AbsentStation extends StationAttributes {
  readonly absent: true;
  readonly last_seen_at: number;
}

export type Station = PresentStation | AbsentStation;
export type Stations = ReadonlyMap<StationKey, Station>;

/** Returns the stations of both lists of the file, or null if it is damaged. */
export function parseStationFile(text: string): Stations | null;

/** Returns whether the page draws the station: it has latitude and longitude. */
export function isDrawn(station: Station): boolean;
```

- **Damaged file:** one wrong station makes the whole file damaged, so no count is shown in doubt. Types, nulls and limits are those of `contracts/latest-station-count.schema.json`, which also asks for at least one station in `stations`: a file with none is damaged. So is one with an instant that meets the schema's pattern but does not exist, such as `2026-13-45T00:00:00Z`.
- **Fields not used:** `data_instant` and `last_reported` are not checked, since the page does not use them.
- **Test station:** `bicing-536` is left out here, so that no other part, the address included, knows of it. A file with no other station is damaged, like one with none.
- **Repeated station:** the first one counts, and `stations` is read before `stations_absent_from_latest_capture`.

#### `data/age.ts`

- **Responsibility:** the server's time, and the age of each system's data (R27–R29).
- **Contract:**

```ts
/** Data older than this is late (d018 D4, Mark of late data). */
export const LATE_AFTER_MS = 30 * 60_000;

/** The device's clock, corrected with the server's time. */
export interface Clock {
  /** Takes the `Date` header of a response received just now. */
  correct(dateHeader: string | null): void;
  now(): number;
}
export function createClock(deviceNow: () => number): Clock;

export interface SystemTime {
  readonly system: System;
  /** The most recent `captured_at` or `last_seen_at` of its stations. */
  readonly dataAt: number;
  readonly late: boolean;
}

/** Returns one entry per system with stations, in the order of SYSTEMS. */
export function systemTimes(stations: Stations, now: number): readonly SystemTime[];
```

- **Response with no `Date`, or with one that cannot be read:** the clock keeps its last correction; with none yet, it gives the device's time.
- **Limit:** data exactly 30 min old is not late, nor is data that seems to come from the future, by a few seconds of difference between servers.
- **System with no station in the file:** it has no entry, so the title box shows no line for it. It takes 30 days without data to happen (D11), and until then its line is marked as late.

#### `data/times.ts`

- **Responsibility:** writes an instant as the page shows it, always in the time zone `Europe/Madrid` (R33).
- **Contract:** `locale` comes from the file of texts.

```ts
/** Returns the time, e.g. `21:45h`; midnight is `00:00h`. */
export function timeText(instant: number, locale: string): string;

/** Returns the weekday, date and time, e.g. `miércoles 30-12-2026, 21:45h`. */
export function dayAndTimeText(instant: number, locale: string): string;
```

#### `data/request.ts`

- **Responsibility:** requests the stations' file, and decides when to ask again (R25, R36, R37).
- **Contract:**

```ts
export interface RequestTimes {
  /** Between requests, once the page has data. */
  readonly pollMs: number;
  /** Between requests, until the first file arrives. */
  readonly retryMs: number;
  /** A request without a complete response by then has failed. */
  readonly timeoutMs: number;
}
export const REQUEST_TIMES: RequestTimes = { pollMs: 5 * 60_000, retryMs: 30_000, timeoutMs: 20_000 };

/** The browser's tab, as far as the requests need it. */
export interface Tab {
  isVisible(): boolean;
  /** Calls the listener each time the tab becomes visible or hidden. */
  onChange(listener: () => void): void;
}

export interface RequestOptions {
  readonly url: string;
  readonly times: RequestTimes;
  readonly clock: Clock;
  readonly tab: Tab;
  /** The browser's `fetch`. */
  readonly send: (url: string, init: RequestInit) => Promise<Response>;
  readonly onArrived: (stations: Stations) => void;
  readonly onFailed: () => void;
}

/** Sends the first request now, and the next ones while the tab is visible. */
export function startRequests(options: RequestOptions): void;
```

- **No browser inside:** `main.ts` gives it the tab and `fetch`. The rest, such as `setTimeout`, `AbortController` and `Response`, exists in Node too, so its tests need no browser.
- **Failed:** no response within `timeoutMs`, an error status or a damaged file. The three call `onFailed`, once per request. A response that a page frozen by the phone reads after `timeoutMs` is also discarded, without correcting the clock, since its `Date` is no longer the present time.
- **One at a time:** the wait for the next request starts when the previous one ends, and a request that runs out of time is cancelled, so an old response never arrives after a newer one.
- **Tab hidden:** the wait is cancelled. A request already sent goes on, and its result is used.
- **Tab visible again:** it asks at once. If a request is still open, it waits for it and, if it fails, asks again at once, only that time: a phone can freeze a request while the tab is hidden, and the visitor would otherwise wait 5 min for new data.
- **Page opened in a hidden tab,** such as a link opened in the background: the first request is sent all the same, since `index.html` already announces the file. R25 applies from the second one.
- **File with data older than that of the page,** which Cloudflare could serve for a moment after a deployment: it is shown like any other, with its own time, and the next request corrects it.
- **Request announced by `index.html`:** it is the one that the code uses, so opening the page sends one request in Chrome and in Safari on the iPhone. When the page is reloaded, Safari sends a second one, which sometimes downloads the file again.
- **Answer of "not changed" (304):** it carries its own `Date`, so it also corrects the clock.

#### `state.ts`

- **Responsibility:** what is happening now, and the only way to change it ([Structure of the code](#structure-of-the-code)).
- **Contract:**

```ts
export type View = 'stations' | 'availability';

export type StationData =
  | { readonly status: 'waiting' } // the first request has not ended
  | { readonly status: 'failed' } // no file has arrived yet, and a request has failed
  | { readonly status: 'arrived'; readonly stations: Stations };

export interface State {
  readonly view: View;
  /** The open station. Until the data arrives, the one that the address asks for. */
  readonly openKey: StationKey | null;
  readonly data: StationData;
  /** The server's time, for the age of the data. */
  readonly now: number;
  /** False when the browser cannot draw the map (R39). */
  readonly mapAvailable: boolean;
}

export type Action =
  | { readonly type: 'view-chosen'; readonly view: View }
  | { readonly type: 'station-chosen'; readonly key: StationKey }
  | { readonly type: 'card-closed' }
  | { readonly type: 'address-read'; readonly view: View; readonly key: StationKey | null }
  | { readonly type: 'stations-arrived'; readonly stations: Stations; readonly now: number }
  | { readonly type: 'request-failed'; readonly now: number }
  | { readonly type: 'time-passed'; readonly now: number }
  | { readonly type: 'map-unavailable' };

/** Returns the state after the action, or the same object if nothing changes. */
export function reduce(state: State, action: Action): State;

/** Returns the station whose card is shown, or null. */
export function openStation(state: State): Station | null;

export type Listener = (state: State, previous: State, action: Action) => void;
export interface Store {
  get(): State;
  dispatch(action: Action): void;
  subscribe(listener: Listener): void;
}
/** Calls the listeners, in the order they subscribed, after each change of the state. */
export function createStore(initial: State): Store;
```

- **Open station:** once the data has arrived, `openKey` is always a station that the page draws, or null:
  - `stations-arrived` and `address-read` set it to null when its station is not in the data or has no position (R26, R40);
  - `station-chosen` with such a station changes nothing.
- **`card-closed` before the data arrives:** it changes nothing, since there is no card to close yet. Otherwise, a tap on the map while it loads, or after a failure, would lose the station of the link (R36).
- **Open station that goes missing from the latest capture:** its card stays open and changes to "Sin datos desde el…" (R41).
- **`request-failed`:** with data on the page, it only updates `now`. Without it, the status is `failed` until a file arrives, so the message does not blink with each new try.
- **Browser that cannot draw the map:** the title box and the card of a linked station still work.
- **Time:** `main.ts` sends `time-passed` every minute and as soon as the tab is visible again, so a phone that was locked for hours shows the mark of late data before the new data arrives.
- **Later screens:** each adds its data and its actions here.

#### `address/address.ts`

- **Responsibility:** turns the address into a selection and back, and decides what each change does to the browser's history ([Address of the page](#address-of-the-page)).
- **Contract:**

```ts
export interface Selection {
  readonly view: View;
  readonly key: StationKey | null;
}

/** Reads the query string, e.g. `?station=bicing-42&view=availability`. */
export function readAddress(search: string): Selection;

/** Returns the query string of the selection, empty for the first view. */
export function writeAddress(selection: Selection): string;

/** What a change of the state does to the browser's history. */
export type HistoryStep = 'none' | 'add' | 'replace' | 'go-back';

/** `onCardStep`: the current step was added by a station that the visitor opened. */
export function historyStep(state: State, previous: State, action: Action, onCardStep: boolean): HistoryStep;
```

- **Values not accepted:** a `view` other than `availability` reads as the stations view, and a `station` that does not start with a system and a hyphen reads as none. Whether the station exists is checked by `state.ts` when the data arrives. A repeated parameter counts once, the first; any other is ignored.
- **Steps:**

| Change | On a step added by a station | On any other step |
|---|---|---|
| The visitor opens a station | `replace` | `add` |
| The visitor closes the card | `go-back` | `replace` |
| Any other change of the view or the open station | `replace` | `replace` |
| The change comes from reading the address, or the selection is the same | `none` | `none` |

#### `address/history.ts`

- **Responsibility:** applies those steps with the History API, and reads the address again when the visitor goes back or forward (R34, R35).
- **Contract:** `main.ts` creates the state with the selection of `readAddress` before calling it.

```ts
export function startHistory(store: Store, browser: Window): void;
```

- **Mark of the step:** a step added by a station carries `{ cardStep: true }` in `history.state`, which the browser keeps when the page is reloaded.
- **Closing the card with its button:** after `go-back`, the page writes the current selection in the step it returns to, instead of reading it. Otherwise, closing a station opened after that of a link would open the card of the link again, and a view changed with the card open would be lost.
- **Station chosen before the browser finishes that `go-back`:** it is written when it finishes, as a new step.
- **Going back with the browser:** the page shows what the address held before the card was opened, its view included, and the map does not move.
- **Going forward:** it opens the station again, with the same code.

#### `map/stations.ts`

- **Responsibility:** decides what each station shows on the map (R1–R6, R9, R41, R42).
- **Contract:** the properties are those that the layers read.

```ts
export type StationState = 'full' | 'empty' | 'off' | 'other';
export function stationState(station: Station): StationState;

/** Returns the bikes' part of the ring, from 0 to 100 in steps of 5, or null when the station is off. */
export function ringShare(station: Station): number | null;

/** Returns the name of a ring's image, e.g. `ring-bicing-35`, or `ring-bicing-off`. */
export function ringName(system: System, share: number | null): string;

export interface StationProperties {
  readonly key: StationKey;
  readonly system: System;
  readonly state: StationState;
  readonly ring: string;
  /** Where two stations overlap, the one with the higher value goes in front: the one further south. */
  readonly order: number;
  /** Empty when the station is off. */
  readonly bikes: string;
  readonly docks: string;
}

/** Returns the stations that the page draws, as the data of the map's layers. */
export function toFeatures(stations: Stations): GeoJSON.FeatureCollection<GeoJSON.Point, StationProperties>;
```

- **State, in this order:** `off` when the station is absent, does not rent, does not accept bikes, or its bikes or free docks are null or both zero; `empty` with no bikes; `full` with no free docks; `other` in the rest. The card uses the same function.
- **Share:** bikes ÷ (bikes + free docks), so a count that does not add up to the capacity does not change it. In the state `other` it stays between 5 and 95, so both parts are always visible.
- **Station with no position:** it is left out, with no warning.
- **Order of two rings that overlap:** the one further south goes in front and, at the same height, the one further east. An order along a diagonal would tie the stations of many streets of Barcelona, which run at 45°. **DI3**

#### `map/camera.ts`

- **Responsibility:** decides where the map opens, and how far it moves to leave a station in sight (R10, R35, R51).
- **Contract:** distances in CSS pixels of the window.

```ts
export interface Camera {
  readonly center: [longitude: number, latitude: number];
  readonly zoom: number;
}
/** Zoom at which a link to a station opens. */
export const STATION_ZOOM = 15.5;
/** Room that a station needs around its centre, for its ring and its numbers. */
export const STATION_MARGIN = 48;

/** Returns the camera of R10, by the width of the window. */
export function openingCamera(windowWidth: number): Camera;

/** How much of each edge of the window the panels cover. */
export interface CoveredEdges {
  readonly top: number;
  readonly right: number;
  readonly bottom: number;
  readonly left: number;
}
export interface Size { readonly width: number; readonly height: number }
export interface Point { readonly x: number; readonly y: number }

/** Returns the centre of the part of the window that the panels leave free. */
export function freeCentre(size: Size, covered: CoveredEdges): Point;

/** Returns the shortest shift that puts the point, with its margin, in the free part; null if it is there already. */
export function shiftToShow(point: Point, size: Size, covered: CoveredEdges): Point | null;
```

- **Covered edges with the card open:** on a phone, the bottom one, up to the top of the switch and its legend; in any other window, the right one, up to the left side of the card. The rest are 0.
- **Free part smaller than the margins,** as in a very small window: the station goes to its centre, only in the direction, horizontal or vertical, in which the margins do not fit.

#### `map/rings.ts`

- **Responsibility:** draws the images of the stations, each one with its ring, as `ringImage` in the mock-up does, its centre, its initial and a white edge. **DI3**
- **Contract:** 44 images: 21 shares and the one of `off` per system, at three times their size so that they are sharp. It waits for the typeface of the initials, up to 3 s; without it, they are drawn in the typeface of the system.

```ts
/** Pixels of the image per pixel on the map. */
export const RING_RATIO = 3;
export function ringImages(): Promise<ReadonlyMap<string, ImageData>>;
```

#### `map/station-layers.ts`

- **Responsibility:** the layers of the stations, with the values of `addStations` in the mock-up.
- **Contract:** `MapLibreMap` is MapLibre's `Map`.

```ts
/** Adds the source `stations`, the mark of the open station and the dots of both views. */
export function addDots(map: MapLibreMap, stations: Stations, view: View): void;
/**
 * Adds the rings, with the centre and the initial of each station, and the numbers.
 * `styleReady` resolves when the map accepts images and layers.
 */
export function addDetail(map: MapLibreMap, styleReady: () => Promise<void>): Promise<void>;
export function updateStations(map: MapLibreMap, stations: Stations): void;
/** Fades from one view to the other; `fadeMs` is 0 when the device asks for less motion. */
export function showView(map: MapLibreMap, view: View, fadeMs: number): void;
export function markStation(map: MapLibreMap, key: StationKey | null): void;
/** Returns the nearest station whose dot is within 14 px of the point, or null. */
export function stationAt(map: MapLibreMap, point: Point): StationKey | null;
```

- **Order, from the bottom:** the mark of the open station, the dots of both views, the numbers and the rings. The image of each ring holds its centre and its initial, so it covers its dot, and where two stations overlap, one covers the other whole, numbers included: they hang south of their station, so only a ring in front of it reaches them. The dots overlap in the same order as the rings; in the availability view, the empty stations go over the full ones, and both over the rest, before that order applies. **DI3**

#### `map/transit-stations.ts`

- **Responsibility:** the layer of the metro, FGC and Rodalies stations, with the lists of names and the values of `addRailStations` in the mock-up (R11).
- **Contract:**

```ts
/**
 * Loads the logos and adds the layer under those of the bike stations.
 * `styleReady` resolves when the map accepts images and layers.
 */
export function addTransitStations(map: MapLibreMap, styleReady: () => Promise<void>): Promise<void>;
```

- **Logo that does not load:** its stations show only their name.

#### `map/view.ts`

- **Responsibility:** creates the map, follows the [order of loading](#stations-and-order-of-loading), redraws it when the state changes and reports what the visitor does on it.
- **Contract:**

```ts
export interface MapOptions {
  readonly container: HTMLElement;
  readonly store: Store;
  /** Measures what the panels cover in their final place, not during their movement. */
  readonly coveredEdges: () => CoveredEdges;
  /** Called once, when the visitor first moves the map. */
  readonly onFirstMove: () => void;
  /** Called once, just after the mark `stations-visible`. */
  readonly onStationsVisible: () => void;
}
export function startMap(options: MapOptions): void;
```

- **Actions that it sends:** `station-chosen` or `card-closed` with a click or tap on the map, and `map-unavailable` if the map cannot be created.
- **When it moves the map by itself:** only in these two cases, and never when new data arrives, the view changes or the visitor goes back:
  - with the first data, if the address holds a station that is drawn: at once, to `STATION_ZOOM`, with the station in the free centre;
  - after `station-chosen`, by what `shiftToShow` returns, with the duration of the transitions, or at once when the device asks for less motion.
- **Order of the listeners:** `main.ts` connects the card before the map, so that the card is in its place when the map measures it.
- **First move of the visitor:** only a movement that comes from a gesture, a wheel or a key counts, so those that the page makes do not fold the title box or the credits.
- **Data or style first:** they arrive in any order, and the dots are drawn when both are there.
- **`stations-visible`:** it is set in the first frame drawn with the stations loaded. With no stations, it is not set.
- **Rotation and tilt:** both are off, with fingers, mouse and keyboard.
- **MapLibre's own texts,** such as the name of the map for screen readers, come from the file of texts (R23).
- **Letters:** the style gets the full address of `glyphs/` when the map is created, since MapLibre does not accept a relative one.
- **Long time in the background on the iPhone:** Safari can discard the page and load it again on return, which was seen, or take only the graphics memory of the map away. Without that memory, nothing is added to the map until its style is loaded again, since it would take the place of the whole map. That the map is drawn in both cases is checked on the published page, in [Step 22](#step-22--the-map-published-and-measured-on-the-iphone).
- **Map that cannot be created:** without WebGL 2, the constructor of MapLibre's `Map` throws a `GPUInitializationError`, which the code catches there. The place of the map shows the message of R39.

#### `station-card/content.ts`

- **Responsibility:** decides what the card shows (R12–R15, R31, R33, R41).
- **Contract:**

```ts
export interface CardContent {
  readonly key: StationKey;
  readonly system: System;
  readonly name: string;
  /** Null when `status` takes their place. */
  readonly counts: { readonly bikes: number; readonly docks: number } | null;
  /** "Fuera de servicio" or "Sin datos desde el…". */
  readonly status: string | null;
  /** Null when it is unknown or not above zero. */
  readonly capacity: number | null;
  readonly plusP: boolean;
  /** The frozen count and the difference with the capacity, one line each, in this order. */
  readonly notes: readonly string[];
  /** Null when the station is absent. */
  readonly time: { readonly text: string; readonly late: boolean } | null;
}

/** `systemLate`: the data of the station's system is late. */
export function cardContent(station: Station, systemLate: boolean, texts: Texts): CardContent;
```

- **Notes:** only for a station in service. The difference is capacity − bikes − free docks, with a capacity above zero: above 0, its figure; below 0, the line with no figure, except in a +P station; at 0, nothing.
- **Station out of service or absent:** it still shows its name, its system, its capacity and whether it is +P.

#### `station-card/view.ts`

- **Responsibility:** draws the card, and opens and closes it as the window sets (R16–R18).
- **Contract:** it sends `card-closed` with its close button.

```ts
export function startStationCard(root: HTMLElement, store: Store, texts: Texts): void;
```

- **While it closes,** it keeps its last content. A station chosen meanwhile opens it again from where it is.
- **Redraw:** with each change of the state, only if its content changes, so that a screen reader does not repeat it every minute.

#### `title-box/content.ts`

- **Responsibility:** decides the lines of the time of the data, and when the box folds (R20, R28–R30, R36).
- **Contract:**

```ts
export interface TitleLine {
  readonly symbol: 'check' | 'warning' | null;
  readonly text: string;
}
export interface TitleContent {
  readonly lines: readonly TitleLine[];
  /** The button shows the triangle instead of the "i". */
  readonly warning: boolean;
}
export function titleContent(state: State, texts: Texts): TitleContent;

export interface Fold {
  readonly open: boolean;
  readonly buttonUsed: boolean;
}
export type FoldEvent = 'button' | 'time' | 'first-move' | 'request-failed';
/** `status`: that of the data, since the box does not fold while it is `failed`. */
export function nextFold(fold: Fold, event: FoldEvent, status: StationData['status']): Fold;

/** From the arrival of the first data until the box folds. */
export const FOLD_AFTER_MS = 3_000;
```

| State of the data | Lines |
|---|---|
| Waiting | "Cargando estaciones…", with no symbol |
| Failed | The triangle and "No se han podido cargar las estaciones" |
| Arrived, no system late | One, with the check mark and the most recent time of both |
| Arrived, any system late | One per system, each with its symbol and its time |

- **Start of the 3 s:** the arrival of the first data, so that the visitor has time to see it, also after a failure.
- **Button used before:** the time no longer folds the box; the first movement of the map still does.
- **Button used while the data is `failed`:** it does nothing, since the box does not fold then, and does not count as used.

#### `title-box/view.ts`

- **Responsibility:** draws the box, with the author's name and links (R19), and folds and unfolds it. On a computer, the styles keep it open whatever its fold says.
- **Contract:** the box keeps its own fold, which no other part needs, outside the state.

```ts
export interface TitleBox {
  /** Tells the box that the visitor has moved the map for the first time. */
  firstMove(): void;
}
/** With no `contact`, the box has no "Contacto". */
export function startTitleBox(root: HTMLElement, store: Store, texts: Texts, contact: Contact | null): TitleBox;
```

#### `view-switch/view.ts`

- **Responsibility:** draws the switch and the legend of the view (R7, R8), and hides both when the map is not available (R39).
- **Contract:** it sends `view-chosen`.

```ts
export function startViewSwitch(root: HTMLElement, store: Store, texts: Texts): void;
```

#### `credits/view.ts`

- **Responsibility:** draws the credits, and folds and unfolds them (R21).
- **Contract:** they fold 5 s after `stationsVisible`, unless their button has been used, or with `firstMove`. If the stations never appear, they stay open until one of the two.

```ts
export interface Credits {
  stationsVisible(): void;
  firstMove(): void;
}
export function startCredits(root: HTMLElement, texts: Texts): Credits;
```

- **Content:** two groups, which on a phone take one line each:
  - `Datos: Bicing y AMBici`, where only the two names are links, to <https://www.bicing.barcelona/> and <https://www.ambici.cat/>;
  - `Mapa: © OpenMapTiles © OpenStreetMap`, with the links of the mock-up. **DI4**
- **Links:** they open in a new tab, so that the visitor keeps the map as it was.
- **Words around the names:** they come from `texts/es.ts`.

#### `visits/visits.ts`

- **Responsibility:** loads the counter of visits ([Counter of visits](#counter-of-visits)).
- **Contract:**

```ts
export interface CounterScript {
  readonly src: string;
  /** Value of the script's `data-cf-beacon` attribute, with the token and `"spa": false`. */
  readonly settings: string;
}
/** Returns the script to load, or null if the page is not open at its published address. */
export function counterScript(openOrigin: string, publishedAddress: string, token: string): CounterScript | null;

/** Adds the script of `counterScript` to the page, if there is one. */
export function startVisits(page: Document, publishedAddress: string, token: string): void;
```

- **Address or token empty,** as in a build that does not receive them: `counterScript` returns null.
- **Stations that do not appear:** `main.ts` calls it when the first request fails or the map is not available, so that visit is counted too (R46). It is called once per opening, whichever comes first.

#### `texts/es.ts`

- **Responsibility:** every text of the page (R23). `Texts` is its type, which any other language has to meet.
- **Contract:** `system` is `bicing` or `ambici`, in lowercase, and `when` comes from `times.ts`.

| Where | Text |
|---|---|
| Title and shared card | `bikesharing` · `Las bicis compartidas de Barcelona y su área metropolitana` |
| Time of the data, in the title box | `Datos del ${when}`, or `${system}: ${when}` with one line per system |
| Loading and failure | `Cargando estaciones…` · `No se han podido cargar las estaciones` · `Lo sentimos, tu navegador no puede mostrar el mapa` |
| Contact | `Contacto` |
| Switch | `Estaciones` · `Disponibilidad` |
| Legend | `Llena` · `Vacía` · `Fuera de servicio` |
| Credits, around the names | `Datos:` · `y` · `Mapa:` |
| Counts of the card | `Bicis` · `Huecos` · `Capacidad` |
| In the place of the counts | `Fuera de servicio` · `Sin datos desde el ${when}` |
| Notes of the card | `Estación +P` · `El recuento lleva tiempo sin cambiar y puede no ser correcto` · `1 plaza no disponible, según ${system}` · `${n} plazas no disponibles, según ${system}` · `Más bicis y huecos que plazas, según ${system}` |
| Time of the card | `Datos de las ${when}`, or `Datos de la ${when}` from `01:00h` to `01:59h`; `Datos del ${when}` when it is late |
| Only for screen readers | `Mapa de las estaciones` · `Vista del mapa` · `Sobre esta página` · `Créditos` · `Cerrar` · `Datos al día` · `Datos atrasados` |

It also holds `locale`, `es-ES`. The names of the systems, those of the credits, and `LinkedIn` and `GitHub`, which name their logos for screen readers, are the same in every language, so they are not texts.

#### `tokens.ts`, `icons.ts` and `build-values.ts`

- **Responsibility:** the values that several parts share.
- **Contract:**

```ts
// tokens.ts: `font`, `map`, `ui`, `systems` and `off` keep the names and the starting values of the mock-up's styles.js
export const TOKENS: Tokens;
/** Duration of every transition, in ms. */
export const TRANSITION_MS = 300;
/** Returns the tokens as CSS variables, e.g. `--bicing-solid`. */
export function cssVariables(): Readonly<Record<string, string>>;

// icons.ts
/** Returns a line icon in the colour of the text; `label` is its name for screen readers. */
export function icon(name: 'check' | 'warning', label: string): SVGElement;

// build-values.ts
/** Without a trailing slash; empty when the build receives none. */
export const PAGE_BASE_URL: string;
export interface Contact {
  readonly name: string;
  readonly linkedinUrl: string;
  readonly githubUrl: string;
}
/** Null when the build lacks any of the three values. */
export const CONTACT: Contact | null;
/** Token of the counter of visits; empty when the build receives none. */
export const VISITS_TOKEN: string;
```

- **CSS variables:** `--font`; `--land`; `--surface`, `--text`, `--muted`, `--line` and `--radius`; `--bicing-solid`, `--bicing-soft`, `--ambici-solid` and `--ambici-soft`; `--off`; and, for the transitions, `--transition`, which is `TRANSITION_MS` with its unit, and `--ease`, their curve. The other tokens are used only by the map.
- **Limits of the windows,** 800 and 500 px: CSS does not accept variables in its media queries, so they are written in the styles, and `camera.ts` repeats the first one, each with a comment that names the other.

#### `main.ts`

- **Responsibility:** starts the page and connects its parts, in this order:
  1. the CSS variables, and the state with the selection of the address;
  2. the card, the title box, the switch and the credits;
  3. the history, the map and the requests;
  4. the clock's `time-passed`, every minute and when the tab becomes visible.
- **Elements of the parts:** it creates the one that each part receives as its `root`, and the column at the bottom, which holds, from top to bottom, the credits, the switch and the card. `index.html` only has that of the map.
- **Between parts:** the map's `onFirstMove` folds the title box and the credits, and its `onStationsVisible` starts the time of the credits and the counter of visits. `coveredEdges` measures the panels here, since no part knows the others. For the same reason, a `ResizeObserver` here follows the height of the title box and gives it to the styles as the CSS variable `--title-box-height`, from which the card takes its place on a computer. The requests receive from here the browser's `fetch` and the visibility of the tab.

#### `vite.config.ts` and `tsconfig.json`

- **Responsibility:** the build, the local server and the type check ([Build and deployment](#build-and-deployment), [Checks before publishing](#checks-before-publishing)).
- **Values of the page:** the five variables of [Build and deployment](#build-and-deployment) come from the environment or, if they are not there, from the `.env` of the project's root, with Vite's `loadEnv` limited to those names, so that no secret of that file reaches the page.
- **Local server:** it passes the requests for the data files on to `PAGE_BASE_URL`, and does not start without it. The build does not need it.
- **`index.html`:** the build writes in it the language of the page (`lang`), the title, the sentence and the address of the shared card, from `texts/es.ts` and `PAGE_BASE_URL`.
- **`npm` scripts:** `dev`, `build`, `preview` (`scripts/preview.sh`), `test` (unit and contract tests) and `test:e2e`.
- **TypeScript that Node runs as it is:** the scripts of `web/scripts/` use `tokens.ts` with no build, so the imports name the `.ts` file and the code uses only types that can be erased (`allowImportingTsExtensions`, `erasableSyntaxOnly`).

#### `scripts/build-map-style.ts`

- **Responsibility:** writes `src/map/base-style.json` from OpenFreeMap's Positron ([Base map](#base-map)).
- **Contract:** `node web/scripts/build-map-style.ts`, run by hand.

```ts
/**
 * Returns the style without the layers that the page does not use, in the greys of the tokens and with no icons.
 * Throws with the names of the layers that keep a colour of their own.
 */
export function repaint(style: StyleSpecification, tokens: Tokens): StyleSpecification;
```

- **Starting point:** `repaint` and `scaled` of the mock-up. The letters point to `/glyphs/{fontstack}/{range}.pbf`, and the tiles keep the provider's address.
- **Names:** in Catalan (`name:ca`), or else in the local language (`name`). The provider's style asks for the English one first.
- **Change of the provider's style that leaves a colour of its own:** the script stops with the names of those layers and writes nothing, so the file in Git stays valid.

#### `scripts/measure-deployments.ts`

- **Responsibility:** measures the errors while deploying, and how soon new data is seen ([Measures in production](#measures-in-production)).
- **Contract:** `node --env-file=.env web/scripts/measure-deployments.ts --minutes 60 --file latest-station-count.json`, run by the owner; `--file` can be repeated, and the errors of the page itself are always measured.

```ts
export interface Sample {
  readonly at: number;
  readonly path: string;
  /** Null when no response arrived. */
  readonly status: number | null;
  readonly etag: string | null;
}
export interface Summary {
  readonly requests: number;
  /** Responses other than 200, and requests with none. */
  readonly failures: readonly Sample[];
  /** Responses with a version that a newer one had already replaced. */
  readonly oldAfterNew: readonly Sample[];
  /** Per deployment and data file, without the page itself, which a deployment of new data does not change; null if no new version was seen before the next deployment. */
  readonly untilNew: readonly { readonly deployedAt: number; readonly path: string; readonly seconds: number | null }[];
}
export function summarise(samples: readonly Sample[], deployments: readonly number[]): Summary;
```

- **Version of a file:** its `ETag`, which changes with its content, so the script serves for any later file.
- **Stopped with Ctrl+C:** it prints the summary of what it has.

#### `scripts/check-web.sh`

- **Responsibility:** every check of the page, fastest first, stopping at the first failure: types, unit and contract tests, build and browser tests. The build receives invented values, never those of `.env`.
- **Contract:** `bash web/scripts/check-web.sh`, from any folder. As in `check-pipeline.sh`, outside CI it prints only what fails and the closing lines. It installs nothing: `npm ci` and Playwright's Chromium come before, in a step of the CI job and, on the owner's computer, in [Step 4](#step-4--browser-tests-and-ci-job), since Chromium's version is that of the installed package.

#### `scripts/preview.sh`

- **Responsibility:** serves the built page on the computer as it will be published, for the owner's check before publishing ([Checks before publishing](#checks-before-publishing)).
- **Contract:** `npm run preview --prefix web`, run by the owner. It builds the page, downloads `latest-station-count.json` from `PAGE_BASE_URL` into `web/dist/`, and starts `wrangler dev`. A later data file is added to its list.
- **Address of the page:** it takes only `PAGE_BASE_URL` from `.env`, as `deploy.sh` does, and stops without it or if a download fails, naming what is missing.
- **Data that does not change:** the downloaded file stays as it was, so after about 30 min the page shows the mark of late data (D4), as it should.

#### Pipeline: `modal_image.py`, `run.py` and `deploy.sh`

- **`modal_image.py`:**
  - `LOCAL_ONLY` adds `**/dist` and Playwright's reports, so that no local build reaches the image;
  - after copying `web/`, the image stores the five values of the page from the deploying shell's environment, empty when they are unset, as it does with `CODE_VERSION`, and runs `npm run build`;
  - it is placed before `CODE_VERSION`, so that a deployment that does not change `web/` reuses the build.
- **Build that fails:** `modal deploy` stops, and the previous version keeps running with its own page.
- **`run.py`:** `_ASSETS_DIR` is `dist`. `publishing.py` does not change.
- **`deploy.sh`:** it takes the five values of the page from the environment or, if they are not there, from `.env`, read in a subshell so that no other variable of that file reaches Modal. Its messages name the variable, never its value:
  - it refuses to deploy if `PAGE_BASE_URL` is empty, does not start with `https://` or ends with `/`, the rule of `monitoring/variables.tf`; if `PAGE_AUTHOR_NAME` is empty; or if either link does not start with `https://`;
  - it warns if `PAGE_VISITS_TOKEN` is empty, and deploys.

### 2.6 Test plan

<!-- Optional. Every requirement has at least one verification method (IADT: Inspection, Analysis, Demonstration, Test). Test is the default, at the lowest level that can verify the requirement. Another method only when no test can: Inspection for configuration or documents, Analysis for production data or measurements, Demonstration for behaviour observed end to end, such as a third-party service. -->

The owner does the demonstrations, on the iPhone and on the computer, with real data unless the row says otherwise. The journeys are those of [Tests](#tests).

#### Tests of the map and its stations

| R | Method | What is verified | Level |
|---|---|---|---|
| R1 | Test | `toFeatures` returns every station with a position, an absent one included, and leaves out one without it; `parseStationFile` leaves out `bicing-536` | unit |
| R1 | Inspection | The source `stations` has no clustering, and the layers of the dots and the rings let the stations overlap | — |
| R2, R3 | Demonstration | The dots have the same size in both views, grow into the ring between zoom 13.5 and 14, and show the numbers from 14.5 | — |
| R4 | Test | `ringShare` rounds to 5%, stays between 5 and 95 with one bike or one free dock among many, and does not use the capacity | unit |
| R4, R5, R6 | Demonstration | The colours of the rings, the numbers and the dots of each view, with the soft dots under the others | — |
| R6, R9 | Test | `stationState` returns each state, and `off` in each case of R9: it does not rent, it does not accept bikes, a null count, and both at zero | unit |
| R9 | Test | `toFeatures` gives a station that is off the ring `ring-off`, its initial and no numbers | unit |
| R7, R8 | Test | Journey 4: with the map dragged, a click opens a station away from the centre; with its card closed and the view changed, a click on the same point opens it again. The address holds `view=availability`, and each view shows its legend, with the panel at the same height | e2e |
| R10 | Test | `openingCamera` returns the camera of the phone at 799 px and that of the computer at 800 px | unit |
| R10 | Demonstration | The map stops at its limits of area and zoom | — |
| R11 | Demonstration | From zoom 14, the stations of the three networks with their name and logo, under the bike stations; none of those left out; the logo stays where the name does not fit | — |

#### Tests of the station card

| R | Method | What is verified | Level |
|---|---|---|---|
| R12 | Test | `cardContent` returns every field, with no capacity when it is null or zero, and `plusP` only when the station has it | unit |
| R12 | Test | Journey 2: a click on a station opens its card, and the close button and a click on a point with no station close it | e2e |
| R12 | Demonstration | The open station is marked on the map | — |
| R13 | Test | `cardContent` gives the difference when the counts add up to less, in singular and plural; the line with no figure when they add up to more, except in a +P station; and none when they match, the capacity is unknown or zero, or the station is out of service | unit |
| R14 | Test | `cardContent` warns of a frozen count in a station in service, before the difference, and not in one out of service | unit |
| R15 | Test | `cardContent` gives "Fuera de servicio" and no counts | unit |
| R16, R17 | Demonstration | The card opens, closes and changes its station as set on the phone and on the computer | — |
| R51 | Test | `shiftToShow` returns null for a station in sight, the shortest shift for a covered one, and its move to the centre when the free part is smaller than the margins | unit |
| R51 | Demonstration | A station that the card would cover stays in sight, with the same zoom | — |

#### Tests of the screen and look

| R | Method | What is verified | Level |
|---|---|---|---|
| R18 | Demonstration | The layouts of the phone, the computer and the low screen, the last one with the iPhone on its side, against the mock-up and D4 and D5; in Chrome, the layout changes at 800 px wide and 500 px high, and the card scrolls inside when it does not fit | — |
| R19 | Test | Journey 1: "Contacto" shows the invented name and leads to both invented links | e2e |
| R19 | Demonstration | On the published page, the name is right and both links open their page; the owner checks it alone | — |
| R20 | Test | `nextFold` folds with the time and the first move, not with the time once the button has been used, and never while the data is `failed` | unit |
| R20 | Demonstration | The box folds and unfolds on the phone, and is always open on the computer | — |
| R21 | Demonstration | The credits show every link, fold after 5 s or with the first move, and unfold with their button | — |
| R21 | Inspection | The credits are fixed text of the page, and the map's own credits control is off | — |
| R22 | Test | `repaint` returns only colours of the tokens and none of the layers left out, and fails with the names of the layers that keep a colour of the provider | unit |
| R22 | Demonstration | The map against the mock-up, with the final greys | — |
| R23 | Inspection | A search of `web/src/` and `index.html` finds no text of the page outside `texts/es.ts`, except the names that its [component](#textsests) leaves out | — |
| R24 | Inspection | Every transition takes its duration from `TRANSITION_MS` | — |
| R24 | Demonstration | With "Reduce Motion" on in the iPhone, nothing moves on its way | — |

#### Tests of the age of the data

| R | Method | What is verified | Level |
|---|---|---|---|
| R25, R27 | Test | With simulated time, and the tab and the responses given by the test, `startRequests` asks every 5 min while the tab is visible, not while it is hidden, and at once when it returns, never with two requests open; a request open at the return that fails is repeated at once, only once; the `Date` of each response corrects the clock | unit |
| R26 | Test | `stations-arrived` keeps the open station and the view, and closes the card of a station that is no longer in the data | unit |
| R26 | Demonstration | With a card open while new data arrives, its time and that of the title box change, the card stays open and the map does not move | — |
| R27 | Test | `createClock` corrects a device clock that is hours off, and keeps its last correction without a valid `Date`; `systemTimes` takes the most recent time of present and absent stations | unit |
| R28 | Test | `systemTimes` marks as late data 30 min and 1 ms old, not data exactly 30 min old | unit |
| R28, R29, R30, R33 | Test | `titleContent` gives one line with the check mark and the most recent time of both when no system is late; one per system, each with its symbol and its time, when any is; and the warning of the button only then. Every time has its weekday and date | unit |
| R31 | Test | `cardContent` marks the time only when the data of the station's system is late | unit |
| R32 | Demonstration | Both symbols, as line icons in the colour of the text; the late one, in a preview left open until its data is more than 30 min old | — |
| R33 | Test | `timeText` and `dayAndTimeText` give Barcelona's time in winter, in summer and at midnight, with the computer in another time zone; `cardContent` adds the date when the data is late and in "Sin datos desde el…", and writes "de la" at 01:15 and "de las" at 21:45 | unit |

#### Tests of the address

| R | Method | What is verified | Level |
|---|---|---|---|
| R34 | Test | `writeAddress` returns an empty text for the stations view with no station, and `readAddress` reads back every other selection | unit |
| R34 | Test | Journey 2: the address changes with the station | e2e |
| R35 | Test | `historyStep` returns each case of its table | unit |
| R35 | Test | `freeCentre` returns the centre of the free part with the card at the bottom, at the right and closed | unit |
| R35 | Test | Journey 3: a link opens the card of its station in its view; after two more stations, going back once returns to that of the link; closing with its button a station opened after the link leaves no card, and no station in the address. Without a link, going back closes the card and stays on the page | e2e |
| R35 | Demonstration | A link opens with its station centred in the free part and its numbers in sight; the back action in Safari and Chrome, with and without a link | — |
| R40, R47 | Test | `readAddress` returns only an existing view, and no station when the value does not start with a system; `reduce` drops a station that is not in the data or has no position, with a value that carries HTML among the cases | unit |
| R47 | Inspection | The query string goes only to `readAddress`; no part shows `openKey`, only the data of `openStation`; and no file of `web/src/` writes HTML from a text | — |

#### Tests of the failures

| R | Method | What is verified | Level |
|---|---|---|---|
| R36 | Test | `parseStationFile` accepts and rejects the cases of `contracts/latest-station-count.json`, and accepts those with an unknown field | contract |
| R36 | Test | `parseStationFile` returns null with a text that is not JSON, with a file whose only station is `bicing-536`, and with an instant that does not exist; `startRequests` reports a failure with no response in 20 s, an error status or a damaged file, and tries again every 30 s until the first file, with no try while the tab is hidden | unit |
| R36 | Test | `titleContent` gives the message with the triangle, and `nextFold` opens the box with `request-failed` while the data is `failed` | unit |
| R36 | Test | `card-closed` keeps the station of the address while the data is `waiting` or `failed`, and `stations-arrived` then opens it | unit |
| R36 | Test | Journey 5, opened from a link to a station: the message appears over the map and, when the file arrives, the message goes and the card of that station opens. Playwright moves the browser's clock forward, so the test does not wait 30 s; it waits for the card and not for the mark, which that clock could affect | e2e |
| R37 | Test | `request-failed` with data on the page keeps it, and updates only the time | unit |
| R38 | Test | Journey 6: with the base map refused, the stations appear and a click opens a card | e2e |
| R38 | Demonstration | In Chrome with `tiles.openfreemap.org` blocked, the stations show their numbers over a plain background | — |
| R39 | Demonstration | In Chrome with WebGL off, the message takes the place of the map, the switch and the legend, and the title box still works | — |
| R41 | Test | `stationState` returns `off` for an absent station, and `cardContent` gives "Sin datos desde el…" with no counts and no other time | unit |
| R42 | Test | `toFeatures` includes a station once its position arrives, and `parseStationFile` accepts it without one | unit |

#### Tests of the shared card, speed and security

| R | Method | What is verified | Level |
|---|---|---|---|
| R43 | Test | Journey 1: the page, built with an invented `PAGE_BASE_URL`, declares the title, the sentence and the full address of the image | e2e |
| R43 | Demonstration | A published link to a station, sent in a chat and written in a LinkedIn post, shows the card, and opens that station from the chat | — |
| R44 | Analysis | At least 4 of 5 first loads on the iPhone take 2,500 ms or less ([Measures in production](#measures-in-production)) | — |
| R45 | Test | Journey 1: the mark `stations-visible` is absent while the stations' file is held back, and appears once it is delivered | e2e |
| R46 | Test | `counterScript` returns null outside the published address, or when the address or the token is empty, and otherwise the script with the token and `"spa": false` | unit |
| R46 | Demonstration | On the published page, opened from a link with a station and a view, the browser's network panel shows that opening several cards sends the counter no other visit, and that no request to it holds the station or the view; the browser stores nothing, and with the script blocked the page works the same. The next day, Cloudflare's panel shows visits | — |
| R48 | Test | Every journey fails with a violation of the policy | e2e |
| R48, R49 | Inspection | `_headers` holds the policy of [Security](#security), and `curl -I` on the published page returns it | — |
| R50 | Inspection | The image builds the page with `npm ci`, and its definition gives no secret to that step | — |

Two groups of tests follow from the Plan and not from a requirement:

- **`summarise`,** of `measure-deployments.ts`: a failed response, an old version after a new one, and the seconds until the new one, null when it is not seen (unit).
- **Pipeline** ([File layout](#24-file-layout)): three modified integration tests write the data in `dist`; `test_deploy_script.py` checks that `deploy.sh` takes the five values of the page from the environment or from `.env`, passes on no other variable of that file, makes each refusal of its [component](#pipeline-modal_imagepy-runpy-and-deploysh) without showing a value, and deploys without the token.

### 2.7 Breaking changes

<!-- Optional. Shared models or interfaces this design changes, and how their dependants are handled. -->

| File | Why it breaks | Strategy |
|---|---|---|
| `web/wrangler.jsonc`, `pipeline/src/bikesharing/shell/run.py` | The published folder passes from `web/public/` to `web/dist/`. With only one of them changed, the page would stay online without new data | Both change in one commit, with the three integration tests that name the folder. The image holds both, so production never runs one without the other |
| `.gitignore` | `web/public/` enters Git, so a data file left there would be committed | It changes in the same commit as `run.py`, after which nothing writes data in that folder |
| `pipeline/scripts/deploy.sh` | It refuses to deploy without `PAGE_BASE_URL`, the author's name and both links, which no `.env` has yet | The owner adds them to `.env` before the first step, as one of the Prerequisites. `TF_VAR_page_base_url` takes its value from `PAGE_BASE_URL`, so the monitoring does not change |

### 2.8 What does not change

<!-- Optional. Code or documents that must not be modified. Out of scope limits the what; this section limits the how. -->

- **Data contract:** `contracts/latest-station-count.json`, its schema and what the pipeline publishes. The page uses the fields that exist.
- **`pipeline/src/bikesharing/shell/publishing.py`:** it receives the folder as an argument, whatever its name.
- **Name of the data file and address of the page:** the synthetic check of the monitoring requests that file at that address.
- **Deployment token:** its scope stays as [ADR-0038](../decisions/0038-account-wide-workers-editor-deploy-token.md) sets.
- **`capture/` and `monitoring/`.**
- **Mock-up in `spikes/`:** its code and values are copied, and its files stay as they are.

## 3. Steps

<!-- Build tasks only; a document-only task removes this block.
Each step is one reviewable result and one commit, touching at most 2–3 files.
- Status: where the step is: 💤 todo · 🎬 ready · 🔄 in progress · ⛔ blocked · ✅ done
- Who: Owner (manual actions: dashboards, accounts, deploys, runs, checks) or Claude (code and documents).
- R: the requirements the step implements or tests, or —.
- Commit: the proposed message, following the Git conventions in CLAUDE.md.
- Model: the model and effort the step's session runs with, fitted to the step: the lightest that does it well, never more than it needs nor less (e.g. sonnet · medium). For an Owner step, those of the session that guides the owner, or — when the owner works alone.
- Review: `code`, `security`, `code and security`, or `no`. A review goes on the step that completes a reviewable unit (a flow or action, usually built over several steps); the last code step has at least `code`.
- Records: only for a step whose result cannot be obtained again later, such as a measure on production over its window, the output of an owner's run, or logs that expire: what it writes in 4.1 Implemented (each measure with its result, threshold, window and source). Omitted otherwise; a test run is not recorded, since it can run again. -->

### 3.1 Prerequisites

<!-- Owner actions outside the repo, each with its exact version or value and how to verify it. Write "None" when empty. -->

The owner does them alone, and Claude never sees the values of `.env`:

1. **Counter of visits:** in Cloudflare, Web Analytics › Add a site, by the manual way, with the host name of the published page. The token is the value of `token` in the script that Cloudflare shows. If Cloudflare does not accept the `workers.dev` address, `PAGE_VISITS_TOKEN` stays empty (D9).
2. **Values of the page in `.env`,** as `.env.example` explains them: `PAGE_BASE_URL`, `PAGE_AUTHOR_NAME`, `PAGE_LINKEDIN_URL`, `PAGE_GITHUB_URL`, `PAGE_VISITS_TOKEN`, and `TF_VAR_page_base_url=${PAGE_BASE_URL}`. To verify it without showing a value, this lists the names that have one: `grep -E '^(PAGE_[A-Z_]+|TF_VAR_page_base_url)="?[^" ]' .env | cut -d= -f1`.
3. **Node 26.12.1,** the version of `web/.nvmrc`. To verify it: `node --version`, in `web/`.
4. **iPhone 15 and Mac:** a cable, the same Wi-Fi network, the iPhone's Web Inspector on (Settings › Apps › Safari › Advanced) and the Develop menu of Safari on the Mac. To verify it: with the cable, the iPhone appears in Develop.
5. **Google Chrome** on the Mac.

Chromium for the browser tests is not here, since its version is that of the package that Step 2 installs: the owner installs it at the start of Step 4.

### Step 1 — Data written in `web/dist/`

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `refactor: d018.s1 publish the data from web/dist`
- **R:** —
- **Model:** sonnet · medium
- **Review:** no

#### Scope

The pipeline writes the data in the folder that the build will create, and `web/public/` enters Git. All in one commit, as [Breaking changes](#27-breaking-changes) sets:

- `pipeline/src/bikesharing/shell/run.py` (modified): `_ASSETS_DIR` is `dist`.
- `web/wrangler.jsonc` (modified): `assets.directory` is `./dist`, and its comment names that folder.
- `.gitignore` (modified): `web/public/` and its comment leave; `dist/` is ignored already. `web/test-results/` and `web/playwright-report/` enter.
- `pipeline/tests/integration/test_run.py`, `test_publishing.py` and `test_latest_station_count_contract.py` (modified): the published folder is `dist`.

#### Reads

- [Build and deployment](#build-and-deployment): the three folders of `web/`.
- `pipeline/src/bikesharing/shell/run.py`, lines 140–146: the constant.
- `grep -n "public" pipeline/tests/integration/test_run.py pipeline/tests/integration/test_publishing.py pipeline/tests/integration/test_latest_station_count_contract.py`: the five places that name the folder.

#### Do

1. Update the three tests and see them fail.
2. Update `run.py`, `wrangler.jsonc` and `.gitignore`.

#### Check

- `bash pipeline/scripts/check-pipeline.sh` passes.
- `grep -rn "web/public\|\"public\"" pipeline web/wrangler.jsonc .gitignore` finds nothing.

### Step 2 — Tools of the page

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `build: d018.s2 add the tools of the web page`
- **R:** —
- **Model:** sonnet · medium
- **Review:** no

#### Scope

- `web/package.json` and `web/package-lock.json` (modified): the dependencies of [Tools and CI](#tools-and-ci) at their versions, and the `npm` scripts `dev`, `build`, `test` and `test:e2e`. `preview` comes with its script in Step 19.
- `web/tsconfig.json` (new): strict mode, `noEmit`, `allowImportingTsExtensions`, `erasableSyntaxOnly` and `resolveJsonModule`; it covers `src/`, `scripts/`, `tools/`, `test/` and the two configuration files.
- `web/vite.config.ts` (new): the build, the local server and Vitest. The language, title and address of `index.html` are added in Step 33.

#### Reads

- [Tools and CI](#tools-and-ci) and [`vite.config.ts` and `tsconfig.json`](#viteconfigts-and-tsconfigjson).
- [Security](#security): `assetsInlineLimit`.
- `.claude/rules/code/dependencies.md` › Dependencies: how they are added.

#### Do

1. Install the development dependencies with `npm install --save-dev --prefix web <package>@<version>`, and the two production ones with `npm install --prefix web <package>@<version>`.
2. Write `tsconfig.json`.
3. Write `vite.config.ts`:
   - `build.assetsInlineLimit` is `0`, and the output is `dist`;
   - the five values come from `loadEnv`, limited to their names, with the root of the repository as its folder;
   - the local server passes `/latest-station-count.json` on to `PAGE_BASE_URL`, and stops with a message that names the variable when it is missing. Vitest loads this file too, with [`mode` equal to `test`](https://vitest.dev/config/), and must not stop there;
   - Vitest runs only `test/unit/**` and `test/contract/**`, in Node.
4. Add the `npm` scripts. `test` is `vitest run`, which ends by itself; `vitest` alone would stay waiting for changes in a terminal, and `check-web.sh` with it.

#### Check

- `npm ci --prefix web` ends without errors, and `npm ls --prefix web --depth 0` shows the versions of the table.
- `npx --prefix web tsc --project web` passes.

### Step 3 — Trial map under the security policy

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d018.s3 draw a trial map under the security policy`
- **R:** R48, R49
- **Model:** opus · medium
- **Review:** no

#### Scope

The smallest page that proves the tools, the policy and the worker of the map together. Step 17 replaces its `main.ts`:

- `web/index.html` (new): the root element of the map, the early request of the stations' file, `lang="es"`, the title and the `viewport` with `viewport-fit=cover`.
- `web/src/main.ts` (new, trial): OpenFreeMap's own Positron style, with the worker given by `setWorkerUrl`, and every station of the file with a position as a plain dot. It sets the mark `stations-visible` in the first frame drawn with them.
- `web/src/layout.css` (new): the base rules and the map filling the window.
- `web/public/_headers` (new): the policy of [Security](#security) and `X-Content-Type-Options`.

#### Reads

- [Security](#security): the directives, the worker and the files inside the code.
- [Stations and order of loading](#stations-and-order-of-loading): the early request and the mark.
- `web/node_modules/maplibre-gl/package.json` and the list of its `dist/`: the name of the worker's file and of the styles in version 6. The worker is not a `.cjs` file: MapLibre [loads any other as a module](https://raw.githubusercontent.com/maplibre/maplibre-gl-js/v6.23.1/src/util/web_worker.ts), the only form in which Vite's local server gives it.
- `spikes/web-page/screen-layout/mockup.css`, lines 2–9: the base rules.

#### Do

1. Write `index.html`. The early request is a `<link rel="preload" as="fetch" crossorigin>`; if Vite tries to resolve its address, it carries the `vite-ignore` attribute.
2. Write `layout.css` and `main.ts`. The code requests the file with no `cache` option, as the real page will.
3. Write `_headers`, with one policy for every path.
4. Build the page, serve it with `npx --prefix web wrangler dev --config web/wrangler.jsonc` in the background, read its headers with `curl -I`, and stop the server, since Step 4 uses the same port.

#### Check

- `npx --prefix web tsc --project web` and `npm run build --prefix web` pass.
- `curl -I http://localhost:8787/` shows the policy, or the report says that `wrangler dev` does not apply it. Either answer closes the step: Step 4 depends on which one it is.

### Step 4 — Browser tests and CI job

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `ci: d018.s4 test the web page in a browser`
- **R:** R48
- **Model:** opus · medium
- **Review:** code

#### Scope

The browser tests, the command that runs every check and its CI job go together, since each one is checked with the others:

- `web/playwright.config.ts` (new): Chromium only, the built page served with `wrangler dev`, and a trace kept when a test fails.
- `web/test/e2e/journeys.spec.ts` (new): the rules shared by every journey, and a first version of journey 1: the mark `stations-visible` appears.
- `web/test/fixtures/` (new): `stations.json`, the sample stations; `base-map-style.json`, a small style with the source of the tiles; `base-map-tiles.json`, the description of that source. The tiles are answered empty.
- `web/scripts/check-web.sh` (new): types, build with invented values and browser tests. The unit and contract tests enter in Step 6, with the first of them.
- `.github/workflows/ci.yml` (modified): the job `web`, its path filter and its place in `ci-passed`.

#### Reads

- [Tests](#tests) and `.claude/rules/code/web-page.md` › Browser tests: what fails a test, and the points of the sample stations.
- [`scripts/check-web.sh`](#scriptscheck-websh) and `pipeline/scripts/check-pipeline.sh`: what it prints outside CI.
- `.claude/rules/code/ci.md` › Job per component, and Aggregator and required check.
- `.github/workflows/ci.yml`: the jobs `changes`, `capture` and `ci-passed`.
- `contracts/latest-station-count.json`, lines 1–56: the form of the file.

#### Do

1. Ask the owner to install Chromium, with `npx --prefix web playwright install chromium`.
2. Write the samples. `stations.json` has one Bicing station at 2.130, 41.395, the centre of the opening map on a computer; one of AMBici and one of Bicing away from it, in sight at zoom 12 and more than 100 px from the centre and from each other; one without a position; and one absent. The area within 100 px of a noted point stays empty. Apart from them, and more than 100 px from every noted point at zoom 12, a group of three stations for journey 3, about 200 px from each other at zoom 15.5, where a link opens the map. In the window of the tests, no point that a test clicks is under a panel of the computer layout, the open card included. A comment in `journeys.spec.ts` lists the points, since JSON has none.
3. Write `playwright.config.ts` and `journeys.spec.ts`. Every request to `latest-station-count.json` and to `tiles.openfreemap.org` is answered with a sample; any other server, or a `securitypolicyviolation` event, fails the test.
4. Write `check-web.sh`. Its invented values are `https://page.example`, `Ada Example`, `https://www.linkedin.com/in/example`, `https://github.com/example/example` and `invented-token`.
5. Add the job: `npm ci`, `npx playwright install --with-deps chromium`, `bash scripts/check-web.sh` and, only on failure, [`actions/upload-artifact@v7`](https://github.com/actions/upload-artifact) with `web/test-results/`, the folder of the traces. Its path starts at the root of the repository. A failure before the browser tests leaves no trace, and the action then only warns.
6. Add the path filter: `web/**`, `contracts/latest-station-count.json` and `ci.yml`.

#### Check

- `bash web/scripts/check-web.sh` passes.
- With `https://tiles.openfreemap.org` removed for a moment from `connect-src`, the journey fails with the violation, if Step 3 saw that `wrangler dev` applies the headers.

### Step 5 — The trial on GitHub, the computer and the iPhone

- **Status:** ✅ done
- **Who:** Owner
- **Commit:** `docs: d018.s5 settle the facts that only a trial could tell`
- **R:** R48
- **Model:** opus · medium
- **Review:** no

#### Scope

The facts that the Plan left to the first step, each confirmed or corrected:

- this document (modified): each "To check in the first step" of the Plan becomes the fact that was seen. A fact that changes a decision of the Plan stops the step until the owner decides.

#### Reads

- The items "To check in the first step" of [Data in the page](#data-in-the-page), [Security](#security), [Tests](#tests), [`data/request.ts`](#datarequestts) and [`map/view.ts`](#mapviewts), and the headers in [Checks before publishing](#checks-before-publishing).

#### Do

1. Push the branch and open a draft PR with `Refs` to the task's issue.
2. Look at the job `web` of the PR.
3. Serve the built page with the real base map and the published data. Vite's local server does not serve for this check: it applies no security headers, and its page reloads by itself when it recovers a lost connection, which would hide a map that Safari has erased:
   - build it, with `npm run build --prefix web`;
   - download the data, with `curl -o web/dist/latest-station-count.json "<address of the page>/latest-station-count.json"`;
   - serve it, with `npx --prefix web wrangler dev --config web/wrangler.jsonc --ip 0.0.0.0`, and leave it running until the end of Do 7;
   - open `http://localhost:8787` in Chrome on the Mac, and `http://<IP address of the Mac>:8787` in Safari on the iPhone.
4. In Chrome, move and zoom the map, and look in the console for violations of the policy. In its network panel, with the cache off, count the requests of `latest-station-count.json`; do the same in Safari, from the Mac's Develop menu.
5. Ask for the published file twice, 5 s apart, with `curl -sI "<address of the page>/latest-station-count.json"`. Ask again with `-H 'If-None-Match: <the ETag of the response>'`.
6. On the iPhone, leave Safari in the background, with other apps in use, and return to the page. The wait of 30 min is done in Step 22.
7. Open the page in Chrome with no WebGL: `open -na "Google Chrome" --args --user-data-dir=/tmp/chrome-no-webgl --disable-webgl http://localhost:8787`, with a switch that [Chromium's code](https://chromium.googlesource.com/chromium/src/+/main/content/public/common/content_switches.cc) describes as disabling every version of WebGL. Copy the error of the console.
8. Report to Claude what was seen, without the address of the page; Claude updates this document.

#### Check

- The job `web` passes on GitHub: Chromium draws the map there, and Playwright answers the requests of the map's worker.
- The real map is drawn and the console shows no violation of the policy, if Step 3 saw that `wrangler dev` applies the headers; otherwise, it is checked in Step 22.
- The stations' file is downloaded once in both browsers.
- The two answers carry a `Date` that advances, and the third is a 304 with its own `Date`.
- The error of MapLibre without WebGL is known, and how the code receives it.
- `grep -n "To check in the first step" docs/designs/d018-web-page-first-version.md` finds only this step, and [Checks before publishing](#checks-before-publishing) says whether `wrangler dev` applies the headers.

### Step 6 — Check of the stations' file

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d018.s6 check the stations file before using it`
- **R:** R1, R36, R42
- **Model:** sonnet · medium
- **Review:** no

#### Scope

- `web/src/data/station-file.ts` (new): its [component](#datastation-filets).
- `web/test/contract/station-file.test.ts` and `web/test/unit/data/station-file.test.ts` (new): the rows of `parseStationFile` in R1, R36 and R42.
- `web/scripts/check-web.sh` (modified): runs `npm test` after the types.

#### Reads

- [`data/station-file.ts`](#datastation-filets) and [Data in the page](#data-in-the-page): the contract and its cases.
- `contracts/latest-station-count.json` and `contracts/latest-station-count.schema.json`: the shared cases, and the types, nulls and limits.
- `.claude/rules/code/web-page.md` › Contract tests: the two cases with an unknown field, which the page accepts.

#### Do

1. Write both tests and see them fail.
2. Write `station-file.ts`.
3. Add the tests to `check-web.sh`.

#### Check

- `bash web/scripts/check-web.sh` passes.

### Step 7 — Server's time and age of the data

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d018.s7 measure the age of the data with the server time`
- **R:** R27, R28
- **Model:** sonnet · medium
- **Review:** no

#### Scope

- `web/src/data/age.ts` (new): its [component](#dataagets).
- `web/test/unit/data/age.test.ts` (new): the rows of `createClock` and `systemTimes` in R27 and R28.

#### Reads

- [`data/age.ts`](#dataagets): the contract and its cases.
- `web/src/data/station-file.ts`: `Stations` and `SYSTEMS`.

#### Do

1. Write the test and see it fail.
2. Write `age.ts`.

#### Check

- `npm test --prefix web -- test/unit/data/age.test.ts` and `npx --prefix web tsc --project web` pass.

### Step 8 — Requests of the data

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d018.s8 request the data while the page is visible`
- **R:** R25, R27, R36
- **Model:** opus · medium
- **Review:** no

#### Scope

- `web/src/data/request.ts` (new): its [component](#datarequestts).
- `web/test/unit/data/request.test.ts` (new): the rows of `startRequests` in R25, R27 and R36.

#### Reads

- [`data/request.ts`](#datarequestts): the contract and its cases, with what Step 5 settled about the 304.
- `web/src/data/age.ts` and `web/src/data/station-file.ts`: `Clock` and `parseStationFile`.

#### Do

1. Write the test, with Vitest's simulated time and short values of `RequestTimes`, and see it fail. It covers also the page opened in a hidden tab, and a request that ends with the tab hidden, whose result is used.
2. Write `request.ts`.

#### Check

- `npm test --prefix web -- test/unit/data/request.test.ts` and `npx --prefix web tsc --project web` pass.

### Step 9 — State of the page

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d018.s9 keep the state of the page in one place`
- **R:** R26, R36, R37, R40, R47
- **Model:** sonnet · medium
- **Review:** code

#### Scope

- `web/src/state.ts` (new): its [component](#statets).
- `web/test/unit/state.test.ts` (new): the rows of `reduce` and of the actions in R26, R36, R37, R40 and R47, and the order in which `createStore` calls its listeners.

#### Reads

- [`state.ts`](#statets) and [Architecture](#23-architecture): the contract, its cases and who sends each action.
- `web/src/data/station-file.ts`: `Station` and `isDrawn`.

#### Do

1. Write the test and see it fail.
2. Write `state.ts`.

#### Check

- `bash web/scripts/check-web.sh` passes.

### Step 10 — Texts and design tokens

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d018.s10 add the texts and the design tokens of the page`
- **R:** R22, R23, R24
- **Model:** sonnet · medium
- **Review:** no

#### Scope

- `web/src/texts/es.ts` (new): every text of its [component](#textsests), and the type `Texts`. The texts with a value are functions.
- `web/src/tokens.ts` (new): `TOKENS`, `TRANSITION_MS` and `cssVariables`, as their [component](#tokensts-iconsts-and-build-valuests) sets. The greys are those of the mock-up until Step 20.

#### Reads

- [`texts/es.ts`](#textsests) and [`tokens.ts`, `icons.ts` and `build-values.ts`](#tokensts-iconsts-and-build-valuests).
- `spikes/web-page/screen-layout/styles.js`: the starting values.
- `spikes/web-page/screen-layout/mockup.js`, lines 10–12, and `mockup.css`, line 64: the variables that the styles use, and the curve of the movements.
- `web/node_modules/@fontsource-variable/inter/`: the name under which its styles declare the typeface.

#### Do

1. Write `es.ts`.
2. Write `tokens.ts`. `TOKENS.font` is `Inter`, the name of the map's letters; the variable `--font` holds the name that the package declares. `cssVariables` also gives the duration and the curve of the transitions.

#### Check

- `npx --prefix web tsc --project web` passes.
- Each text of the table of `texts/es.ts` is in the file, letter by letter.

### Step 11 — Style of the base map

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d018.s11 prepare the style of the base map`
- **R:** R22
- **Model:** opus · medium
- **Review:** no

#### Scope

- `web/scripts/build-map-style.ts` (new): its [component](#scriptsbuild-map-stylets).
- `web/test/unit/scripts/build-map-style.test.ts` (new): the row of `repaint` in R22.
- `web/src/map/base-style.json` (new): written by the script.

#### Reads

- [Base map](#base-map) and [`scripts/build-map-style.ts`](#scriptsbuild-map-stylets).
- `spikes/web-page/screen-layout/mockup.js`, lines 23–64: `scaled` and `repaint`.
- `web/src/tokens.ts`: the greys.

#### Do

1. Write the test, with a small style written by hand, and see it fail.
2. Write the script. `repaint` also removes the sprite and every `icon-image`; the script downloads the style and writes the file only when it is run directly ([`import.meta.main`](https://nodejs.org/docs/latest-v26.x/api/esm.html), which is [`false` in Vitest](https://raw.githubusercontent.com/vitest-dev/vitest/v5.1.2/packages/vitest/src/runtime/moduleRunner/moduleRunner.ts)), so that the test uses no network.
3. Ask the owner to run `node web/scripts/build-map-style.ts`, which downloads the provider's style.

#### Check

- `npm test --prefix web -- test/unit/scripts/build-map-style.test.ts` and `npx --prefix web tsc --project web` pass.
- `base-style.json` holds no layer of the [list of the mock-up](../../spikes/web-page/screen-layout/mockup.js) that is left out, and its `glyphs` is `/glyphs/{fontstack}/{range}.pbf`.

### Step 12 — Tool for the letters and the logos

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d018.s12 generate the letters and the logos of the map`
- **R:** R11, R22
- **Model:** sonnet · medium
- **Review:** no

#### Scope

- `web/tools/glyphs-and-logos.html` and `web/tools/glyphs-and-logos.ts` (new): a page with one button, which downloads nine files of letters and three logos. They are named as the [component of the base map](#base-map) needs them, with `__` in the place of each `/`:
  - `glyphs__Inter Regular__0-255.pbf` and so on, for `Inter Regular`, `Inter Bold` and `Inter Italic`, and the ranges `0-255`, `256-511` and `8192-8447`, which hold the letters of Catalan and Spanish and their signs;
  - `logos__metro.png`, `logos__fgc.png` and `logos__rodalies.png`, cropped to their symbol at three times their size on the map.
- `web/tools/logos/` (new): the three original logos, `metro.png`, `fgc.png` and `rodalies.png`, copied from the mock-up.

#### Reads

- [Base map](#base-map): what is generated, and that the tool is never published.
- `spikes/web-page/screen-layout/glyphs.js`: the format of the files of letters.
- `spikes/web-page/screen-layout/mockup.js`, lines 86–108: the crop of each logo.
- `web/node_modules/@mapbox/tiny-sdf/`: its options in version 2.3.0, against the 2.0.6 of the mock-up.
- `web/node_modules/@fontsource-variable/inter/`: the styles of the upright letters and of the italic ones.

#### Do

1. Copy the three logos of `spikes/web-page/screen-layout/logos/` to `web/tools/logos/`, since no component imports from `spikes/`.
2. Write the page, which imports them from there. It waits for the typeface in each weight and style before drawing, and says on the page when a letter is drawn in another typeface because Inter lacks it.

#### Check

- `npx --prefix web tsc --project web` passes.
- After `npm run build --prefix web`, `ls web/dist` shows nothing of `tools/`.

### Step 13 — Letters and logos generated

- **Status:** ✅ done
- **Who:** Owner
- **Commit:** `feat: d018.s13 add the letters and the logos of the map`
- **R:** R11, R22
- **Model:** sonnet · low
- **Review:** no

#### Scope

- `web/public/glyphs/` (new): nine files, in the folders `Inter Regular`, `Inter Bold` and `Inter Italic`.
- `web/public/logos/` (new): `metro.png`, `fgc.png` and `rodalies.png`.

#### Reads

- The Scope of Step 12: the names of the files.

#### Do

1. Start the local server with `npm run dev --prefix web`, open `http://localhost:5173/tools/glyphs-and-logos.html` in Chrome, press the button and allow the several downloads.
2. Copy to Claude the letters that the page says are drawn in another typeface. They are accepted unless one is a letter or a sign of Catalan or Spanish, which would mean that Inter was not loaded whole: the tool is then corrected, and its files generated again.
3. Move the files to their folders, with the commands that Claude gives.

#### Check

- `find web/public -type f` shows the nine files of letters, the three logos and `_headers`.
- Claude opens the three logos and sees each symbol whole, with no text.

### Step 14 — What each station shows, and its ring

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d018.s14 decide what each station shows on the map`
- **R:** R1, R4, R6, R9, R41, R42
- **Model:** sonnet · medium
- **Review:** no

#### Scope

- `web/src/map/stations.ts` (new): its [component](#mapstationsts).
- `web/src/map/rings.ts` (new): its [component](#mapringsts).
- `web/test/unit/map/stations.test.ts` (new): the rows of `toFeatures`, `ringShare` and `stationState` in R1, R4, R6, R9, R41 and R42.

#### Reads

- [`map/stations.ts`](#mapstationsts) and [`map/rings.ts`](#mapringsts).
- `spikes/web-page/screen-layout/mockup.js`, lines 133–186: `isOff`, `toFeature` and `ringImage`.
- `web/src/data/station-file.ts` and `web/src/tokens.ts`.

#### Do

1. Write the test and see it fail.
2. Write `stations.ts`.
3. Write `rings.ts`, with the names of `ringName`.

#### Check

- `npm test --prefix web -- test/unit/map/stations.test.ts` and `npx --prefix web tsc --project web` pass.

### Step 15 — Where the map opens and how far it moves

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d018.s15 decide where the map opens and how far it moves`
- **R:** R10, R35, R51
- **Model:** sonnet · medium
- **Review:** no

#### Scope

- `web/src/map/camera.ts` (new): its [component](#mapcamerats).
- `web/test/unit/map/camera.test.ts` (new): the rows of `openingCamera`, `freeCentre` and `shiftToShow` in R10, R35 and R51.

#### Reads

- [`map/camera.ts`](#mapcamerats): the contract, the covered edges and the small window.

#### Do

1. Write the test and see it fail.
2. Write `camera.ts`.

#### Check

- `npm test --prefix web -- test/unit/map/camera.test.ts` and `npx --prefix web tsc --project web` pass.

### Step 16 — Layers of the stations and of the metro and train

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d018.s16 add the layers of the stations and of the metro and train`
- **R:** R1, R2, R3, R4, R5, R6, R9, R11
- **Model:** opus · medium
- **Review:** no

#### Scope

- `web/src/map/station-layers.ts` (new): its [component](#mapstation-layersts).
- `web/src/map/transit-stations.ts` (new): its [component](#maptransit-stationsts).

#### Reads

- [Stations and order of loading](#stations-and-order-of-loading) and both components.
- `spikes/web-page/screen-layout/mockup.js`, lines 66–131 and 216–297: the lists of names, and the values of every layer.
- `web/src/map/stations.ts` and `web/src/map/rings.ts`: the properties and the images that the layers read.
- `web/node_modules/maplibre-gl/`, its types: the placement of icons in version 6, which [Tools and CI](#tools-and-ci) warns about.

#### Do

1. Write `station-layers.ts`. The source has no clustering, and `showView` keeps the crossfade of the mock-up, with `fadeMs` as its duration.
2. Write `transit-stations.ts`. The layer goes under the mark of the open station, and its logos come from `/logos/`.

#### Check

- `npx --prefix web tsc --project web` passes.
- Inspection (R1): the source `stations` has no clustering, and the layers of the dots and the rings let the stations overlap.

### Step 17 — The map running

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d018.s17 draw the map with its stations`
- **R:** R7, R10, R25, R26, R38, R39, R45
- **Model:** opus · high
- **Review:** no

#### Scope

- `web/src/map/view.ts` (new): its [component](#mapviewts), without what a click or a tap does, which Step 25 adds, nor the map of a link to a station, which Step 27 adds.
- `web/src/main.ts` (modified): replaces the trial. It starts the CSS variables, the state, the map, the requests and the clock; the other parts are connected in their steps.
- `web/test/e2e/journeys.spec.ts` and `web/test/fixtures/` (modified): journey 1 with the row of R45, and journey 6 until the stations appear. `base-map-style.json` leaves, since the style is now the page's own.

#### Reads

- [`map/view.ts`](#mapviewts), [`main.ts`](#maints) and [Stations and order of loading](#stations-and-order-of-loading), with what Step 5 settled about a map that cannot be created.
- [Base map](#base-map): the failure of the provider.
- `spikes/web-page/screen-layout/mockup.js`, lines 441–446: the options of the map.
- `web/src/map/`, `web/src/state.ts` and `web/src/data/request.ts`: what it connects.

#### Do

1. Update both journeys and see them fail.
2. Write `view.ts`, with the limits of R10.
3. Write `main.ts`. `coveredEdges` returns zeros until Step 25.

#### Check

- `bash web/scripts/check-web.sh` passes.

### Step 18 — Credits

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d018.s18 show the credits of the map and of the data`
- **R:** R21, R24
- **Model:** sonnet · medium
- **Review:** code

#### Scope

- `web/src/credits/view.ts` and `web/src/credits/credits.css` (new): their [component](#creditsviewts).
- `web/src/layout.css` (modified): the panel, the column at the bottom, the safe areas of the iPhone, the typeface and the single rule for less motion.
- `web/src/main.ts` (modified): creates the column at the bottom with the element of the credits, and connects `onFirstMove` and `onStationsVisible` to them.

#### Reads

- [`credits/view.ts`](#creditsviewts), [`main.ts`](#maints) and [Panels and screens](#panels-and-screens).
- `spikes/web-page/screen-layout/mockup.html`, lines 45–51; `mockup.css`, lines 11–14, 48–49, 134–146 and 149–164; `mockup.js`, lines 419–423 and 447–449.
- `web/src/texts/es.ts` and `web/src/tokens.ts`.

#### Do

1. Write `layout.css`, with the limits of 800 and 500 px that `web-page.md` allows.
2. Write the credits, with their place in the three windows in `credits.css`, and connect them.

#### Check

- `bash web/scripts/check-web.sh` passes.
- Inspection (R21): the credits are fixed text of the page, and the map's own control of credits is off.

### Step 19 — Preview on the computer

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d018.s19 preview the built page on the computer`
- **R:** —
- **Model:** sonnet · medium
- **Review:** no

#### Scope

- `web/scripts/preview.sh` (new): its [component](#scriptspreviewsh).
- `web/package.json` (modified): the `npm` script `preview`.

#### Reads

- [`scripts/preview.sh`](#scriptspreviewsh) and [Checks before publishing](#checks-before-publishing).

#### Do

1. Write `preview.sh`. It reads `PAGE_BASE_URL` in a subshell, and its messages name the variable, never its value.
2. Add the `npm` script.

#### Check

- `bash -n web/scripts/preview.sh` passes.
- The owner runs `npm run preview --prefix web`, and the address that it gives shows the stations on the map.

### Step 20 — Greys chosen and map accepted

- **Status:** ✅ done
- **Who:** Owner
- **Commit:** `feat: d018.s20 set the greys of the base map`
- **R:** R2, R3, R4, R5, R6, R10, R11, R21, R22, R24, R38, R39
- **Model:** sonnet · medium
- **Review:** no

#### Scope

The owner chooses the greys by eye and accepts the map before it is published:

- `web/src/tokens.ts` and `web/src/map/base-style.json` (modified): the final greys.
- `docs/web-style-guide.md` (modified): the exact values are in `web/src/tokens.ts`, and no longer in the mock-up's `styles.js`.
- `web/tools/glyphs-and-logos.ts` and `web/public/logos/` (modified): the logos in their grey.
- `web/public/glyphs/` and `web/tools/glyphs-and-logos.ts` (modified): only if Do 5 finds a range of letters that is missing.

#### Reads

- [Base map](#base-map): the shade that the owner wants, and what has to stay distinct.
- The rows of its R in the [Test plan](#26-test-plan) whose method is Demonstration.

#### Do

1. Open the map with `npm run dev --prefix web -- --host`, on the Mac and on the iPhone.
2. Choose among the shades that Claude proposes in `tokens.ts`. After each change, run `node web/scripts/build-map-style.ts`; after one of the grey of the logos, generate them again with the tool of Step 12.
3. Do the demonstrations of R2, R3, R4, R5, R10, R11, R21, R22 and R24. The dots of the availability view (R6) are seen by setting `view: 'availability'` in `main.ts` for a moment.
4. In Chrome, block `tiles.openfreemap.org` in the network panel and reload (R38).
5. Open the built page with `npm run preview --prefix web`, move the map over the metropolitan area and look in the network panel for letters that were not found (404). Vite's local server does not serve for this check, since it [answers a missing file with the page itself](https://raw.githubusercontent.com/vitejs/vite/v8.4.6/packages/vite/src/node/server/middlewares/htmlFallback.ts). If there is one, generate its range with the tool of Step 12 in this same step.
6. With that preview still running, open the page with no WebGL, with the command of Step 5, which uses the same address (R39): the message takes the place of the map. Its switch and its legend do not exist yet, so the row ends in Step 35.

#### Check

- The owner accepts each demonstration.
- With the preview stopped, since both use the same port and `web/dist/`, `bash web/scripts/check-web.sh` passes, and `git diff web/src/main.ts` is empty.

### Step 21 — The page built in the image and deployed

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d018.s21 build the page in the image of the pipeline`
- **R:** R50
- **Model:** opus · medium
- **Review:** code and security

#### Scope

- `pipeline/modal_image.py` (modified): `LOCAL_ONLY`, the five values and the build, as its [component](#pipeline-modal_imagepy-runpy-and-deploysh) sets.
- `pipeline/scripts/deploy.sh` (modified): reads the five values, refuses and warns.
- `pipeline/tests/integration/test_deploy_script.py` (modified): the row of the [pipeline's tests](#tests-of-the-shared-card-speed-and-security).

#### Reads

- [Build and deployment](#build-and-deployment) and the [component](#pipeline-modal_imagepy-runpy-and-deploysh).
- `pipeline/modal_image.py`, lines 66–77 and 148–229; `pipeline/scripts/deploy.sh`, whole.
- `pipeline/tests/integration/test_deploy_script.py`, lines 23–135: the stand-in of `uv` and the repository of the tests.
- `.env.example`, lines 27–39: the form of the values, one of them in double quotes and with spaces.

#### Do

1. Write the tests and see them fail. The stand-in also records the five values and the names of its environment's variables, and the temporary repository holds valid values, so that the existing tests keep their meaning. The fixture removes the five from the environment that it inherits, so that one exported in the developer's shell does not replace those of the test. The `.env` of a test is ignored by the Git of its repository.
2. Update `deploy.sh`. The values are checked before `git fetch`, so that a refusal needs no network.
3. Update `modal_image.py`. The build goes right after the copy of `web/` and before `CODE_VERSION`.

#### Check

- `bash pipeline/scripts/check-pipeline.sh` passes.
- Inspection (R50): the image installs with `npm ci`, and no Modal Secret is given to the steps that build it.

### Step 22 — The map published and measured on the iPhone

- **Status:** 💤 todo
- **Who:** Owner
- **Commit:** `docs: d018.s22 record the speed of the map on the iPhone`
- **R:** R44, R48, R49
- **Model:** sonnet · medium
- **Review:** no
- **Records:** the five times of `stations-visible` on the iPhone 15 with mobile data, read in Safari's Web Inspector, against the threshold of 4 of 5 in 2,500 ms or less, with their date; and whether the owner accepts that the map moves and zooms smoothly.

#### Scope

The map in production, with its speed known before the rest of the page is built:

- this document (modified): the results, in [Implemented](#41-implemented).

#### Reads

- [Measures in production](#measures-in-production): how the speed is measured.
- [Security](#security): the policy that the published page returns.

#### Do

1. Mark the PR as ready, with the title `feat: publish the map of the web page (T041.2)`, and merge it by rebase once its checks pass.
2. From the updated `main`, run `bash pipeline/scripts/deploy.sh`.
3. Read the headers with `curl -I "<address of the page>/"`.
4. Open the page in Chrome with the console open.
5. Measure the speed on the iPhone, and check that the map moves and zooms smoothly.
6. On the iPhone, leave Safari in the background for 30 min, with other apps in use, and return to the page.
7. Recreate the branch from `main`.

#### Check

- The smoke test of the deployment passes, and the next scheduled run publishes new data on the page.
- The headers are those of `_headers`, and the console shows no violation.
- At least 4 of the 5 times are 2,500 ms or less. If not, the step stays 🔄, and the actions of [s024 › D12](../spikes/s024-web-page.md#d12-speed-on-a-phone) are taken in their order, each one measured again.
- The owner accepts the smoothness.
- After the 30 min, the iPhone shows the map, whether Safari kept the page or loaded it again. If the map is blank, the step stays 🔄 until it is corrected.

### Step 23 — Content of the station card

- **Status:** 💤 todo
- **Who:** Claude
- **Commit:** `feat: d018.s23 decide what the station card shows`
- **R:** R12, R13, R14, R15, R31, R33, R41
- **Model:** sonnet · medium
- **Review:** no

#### Scope

- `web/src/data/times.ts` (new): its [component](#datatimests).
- `web/src/station-card/content.ts` (new): its [component](#station-cardcontentts).
- `web/test/unit/data/times.test.ts` and `web/test/unit/station-card/content.test.ts` (new): the rows of `timeText`, `dayAndTimeText` and `cardContent` in its R.

#### Reads

- [`data/times.ts`](#datatimests), [`station-card/content.ts`](#station-cardcontentts) and [`texts/es.ts`](#textsests).
- `spikes/web-page/screen-layout/mockup.js`, lines 14–21: how the times are written.
- `web/src/map/stations.ts`: `stationState`, which the card uses too.

#### Do

1. Write both tests and see them fail.
2. Write `times.ts` and `content.ts`.

#### Check

- `npm test --prefix web` passes, and so do `TZ=Asia/Tokyo npm test --prefix web` and `npx --prefix web tsc --project web`.

### Step 24 — Station card

- **Status:** 💤 todo
- **Who:** Claude
- **Commit:** `feat: d018.s24 draw the station card`
- **R:** R12, R16, R17, R18, R24, R32, R47
- **Model:** opus · medium
- **Review:** no

#### Scope

- `web/src/station-card/view.ts` and `web/src/station-card/station-card.css` (new): their [component](#station-cardviewts).
- `web/src/icons.ts` (new): the two symbols of D4.
- `web/src/main.ts` (modified): connects the card before the map.

#### Reads

- [`station-card/view.ts`](#station-cardviewts), [`icons.ts`](#tokensts-iconsts-and-build-valuests) and [`main.ts`](#maints).
- D5, [Panels and screens](#panels-and-screens) for the low screen, and the [web style guide](../web-style-guide.md) › Mark of late data, Station card and use of the fleet, and Motion.
- `spikes/web-page/screen-layout/mockup.html`, lines 89–102; `mockup.css`, lines 20–21, 70–73, 79, 105–123 and 161; `mockup.js`, lines 299–328.
- `web/src/layout.css`: the column at the bottom.

#### Do

1. Write `icons.ts`.
2. Write the card, with its place in the three windows in `station-card.css`. "Sin datos desde el…" carries the same grey dot as "Fuera de servicio", since the map draws both stations in grey. Every text of the data goes in with `textContent`, and "+P" in bold is an element of its own.
3. Connect it in `main.ts`.

#### Check

- `bash web/scripts/check-web.sh` passes.
- Inspection (R47): `grep -rnE "innerHTML|insertAdjacentHTML|setHTML" web/src` finds nothing.

### Step 25 — Stations chosen on the map

- **Status:** 💤 todo
- **Who:** Claude
- **Commit:** `feat: d018.s25 open the card of the station chosen on the map`
- **R:** R12, R38, R51
- **Model:** opus · medium
- **Review:** no

#### Scope

- `web/src/map/view.ts` (modified): the click or tap, the mark of the open station and the movement of `shiftToShow`.
- `web/src/main.ts` (modified): `coveredEdges` measures the card in its final place. On a phone, it measures up to the top of the card until Step 30 adds the switch over it.
- `web/test/e2e/journeys.spec.ts` (modified): journey 2 without the address, which comes in Step 27, and the click of journey 6.

#### Reads

- [`map/view.ts`](#mapviewts): the actions that it sends, and when it moves the map by itself.
- [`map/camera.ts`](#mapcamerats): the covered edges with the card open.
- [`main.ts`](#maints): the order of the parts, and who measures the panels.
- `web/src/map/station-layers.ts`: `stationAt` and `markStation`.
- `web/src/station-card/view.ts`: how the card moves, since its place is measured at the end of the movement.

#### Do

1. Update both journeys and see them fail.
2. Update `view.ts` and `main.ts`.

#### Check

- `bash web/scripts/check-web.sh` passes.

### Step 26 — Address read and written

- **Status:** 💤 todo
- **Who:** Claude
- **Commit:** `feat: d018.s26 turn the address into a selection and back`
- **R:** R34, R35, R40, R47
- **Model:** sonnet · medium
- **Review:** no

#### Scope

- `web/src/address/address.ts` (new): its [component](#addressaddressts).
- `web/test/unit/address/address.test.ts` (new): the rows of `readAddress`, `writeAddress` and `historyStep` in its R.

#### Reads

- [Address of the page](#address-of-the-page) and [`address/address.ts`](#addressaddressts).
- `web/src/state.ts`: the actions that the table of steps tells apart.

#### Do

1. Write the test and see it fail.
2. Write `address.ts`.

#### Check

- `npm test --prefix web -- test/unit/address/address.test.ts` and `npx --prefix web tsc --project web` pass.

### Step 27 — Links to a station and the back action

- **Status:** 💤 todo
- **Who:** Claude
- **Commit:** `feat: d018.s27 keep the open station and the view in the address`
- **R:** R34, R35, R40, R47
- **Model:** opus · high
- **Review:** code and security

#### Scope

- `web/src/address/history.ts` (new): its [component](#addresshistoryts).
- `web/src/main.ts` (modified): the state starts with the selection of the address, and the history is connected.
- `web/src/map/view.ts` (modified): the map of a link to a station opens on it, and its rings, initials and numbers go with the dots.
- `web/test/e2e/journeys.spec.ts` (modified): journey 3, and the address in journey 2. The link of journey 3 asks for the availability view, which the test checks in the address; its legend comes in Step 30.

#### Reads

- [`address/history.ts`](#addresshistoryts) and [Address of the page](#address-of-the-page).
- [Stations and order of loading](#stations-and-order-of-loading): the last point of the order.
- [`map/view.ts`](#mapviewts): when it moves the map by itself.
- [`main.ts`](#maints): the order in which it connects the parts.

#### Do

1. Update both journeys and see them fail.
2. Write `history.ts`.
3. Update `view.ts` and `main.ts`.

#### Check

- `bash web/scripts/check-web.sh` passes.
- Inspection (R47): `grep -rn "location.search" web/src` shows that the query string goes only to `readAddress`, and no part shows `openKey`.

### Step 28 — Content of the title box

- **Status:** 💤 todo
- **Who:** Claude
- **Commit:** `feat: d018.s28 decide what the title box shows and when it folds`
- **R:** R20, R28, R29, R30, R33, R36
- **Model:** sonnet · medium
- **Review:** no

#### Scope

- `web/src/title-box/content.ts` (new): its [component](#title-boxcontentts).
- `web/test/unit/title-box/content.test.ts` (new): the rows of `titleContent` and `nextFold` in its R.

#### Reads

- [`title-box/content.ts`](#title-boxcontentts) and [`texts/es.ts`](#textsests).
- `web/src/data/age.ts`, `web/src/data/times.ts` and `web/src/state.ts`.

#### Do

1. Write the test and see it fail.
2. Write `content.ts`.

#### Check

- `npm test --prefix web -- test/unit/title-box/content.test.ts` and `npx --prefix web tsc --project web` pass.

### Step 29 — Title box

- **Status:** 💤 todo
- **Who:** Claude
- **Commit:** `feat: d018.s29 draw the title box with the time and the contact`
- **R:** R18, R19, R20, R24, R30, R32, R36
- **Model:** opus · medium
- **Review:** no

#### Scope

- `web/src/title-box/view.ts` and `web/src/title-box/title-box.css` (new): their [component](#title-boxviewts).
- `web/src/build-values.ts` (new) and `web/vite.config.ts` (modified): the five values reach the code through `build-values.ts` only.
- `web/src/main.ts` (modified): connects the box, and `onFirstMove` to it, and gives the height of the box to the styles.
- `web/src/station-card/station-card.css` (modified): on a computer, the card goes under the box by that height.
- `web/test/e2e/journeys.spec.ts` (modified): the contact in journey 1, and journey 5 whole.

#### Reads

- [`title-box/view.ts`](#title-boxviewts) and [`build-values.ts`](#tokensts-iconsts-and-build-valuests).
- [Build and deployment](#build-and-deployment): a build without the values.
- [Panels and screens](#panels-and-screens): the width of the box on a low screen.
- `spikes/web-page/screen-layout/mockup.html`, lines 30–43; `mockup.css`, lines 25–30, 39–43, 50, 125–132 and 149–155; `mockup.js`, lines 401–413.
- `web/src/station-card/station-card.css`: the card goes under the box on a computer, whose height now changes with one or two lines.

#### Do

1. Update both journeys and see them fail. Journey 5 moves the browser's clock forward with Playwright.
2. Write `build-values.ts` and give it the values with Vite's `define`.
3. Write the box and connect it. On a computer, the place of the card follows the height of the box, as [`main.ts`](#maints) sets, so that they never overlap.

#### Check

- `bash web/scripts/check-web.sh` passes.

### Step 30 — Switch of the view and its legend

- **Status:** 💤 todo
- **Who:** Claude
- **Commit:** `feat: d018.s30 switch between the two views of the map`
- **R:** R7, R8, R18, R24, R35, R39, R51
- **Model:** opus · medium
- **Review:** code

#### Scope

- `web/src/view-switch/view.ts` and `web/src/view-switch/view-switch.css` (new): their [component](#view-switchviewts).
- `web/src/main.ts` (modified): connects the switch, and `coveredEdges` measures, on a phone with the card open, up to the top of the switch and its legend.
- `web/test/e2e/journeys.spec.ts` (modified): journey 4, and in journey 3 the legend of the view that the link asks for.

#### Reads

- [`view-switch/view.ts`](#view-switchviewts), and D5 for the legend on one line.
- [`map/camera.ts`](#mapcamerats): the covered edges with the card open.
- [Tests](#tests): how journey 4 drags the map first, with less motion.
- `spikes/web-page/screen-layout/mockup.html`, lines 53–69; `mockup.css`, lines 52–79; `mockup.js`, lines 188–214.

#### Do

1. Update both journeys and see them fail.
2. Write the switch and connect it.

#### Check

- `bash web/scripts/check-web.sh` passes.

### Step 31 — Counter of visits

- **Status:** 💤 todo
- **Who:** Claude
- **Commit:** `feat: d018.s31 count the visits without cookies`
- **R:** R46
- **Model:** sonnet · medium
- **Review:** no

#### Scope

- `web/src/visits/visits.ts` (new): its [component](#visitsvisitsts).
- `web/test/unit/visits/visits.test.ts` (new): the row of `counterScript` in R46.
- `web/src/main.ts` (modified): calls it once, after the mark, or when it is known that the stations will not appear.

#### Reads

- [Counter of visits](#counter-of-visits) and [`visits/visits.ts`](#visitsvisitsts).

#### Do

1. Write the test and see it fail.
2. Write `visits.ts` and connect it.

#### Check

- `bash web/scripts/check-web.sh` passes, with no request to the counter in the browser tests.

### Step 32 — Script that measures the deployments

- **Status:** 💤 todo
- **Who:** Claude
- **Commit:** `feat: d018.s32 measure the errors and the delay of the deployments`
- **R:** —
- **Model:** sonnet · medium
- **Review:** no

#### Scope

- `web/scripts/measure-deployments.ts` (new): its [component](#scriptsmeasure-deploymentsts).
- `web/test/unit/scripts/measure-deployments.test.ts` (new): the cases of `summarise` in the [Test plan](#tests-of-the-shared-card-speed-and-security).

#### Reads

- [Measures in production](#measures-in-production) and the component.
- The output of `npx --prefix web wrangler deployments list --help`: how the times of the deployments are read.

#### Do

1. Write the test and see it fail.
2. Write the script. It measures only when it is run directly (`import.meta.main`, as in Step 11), so that the test uses no network. It prints its progress every minute, and its output never holds the address of the page.

#### Check

- `npm test --prefix web -- test/unit/scripts/measure-deployments.test.ts` and `npx --prefix web tsc --project web` pass.
- The owner runs the command of the component for 1 min, with `--minutes 1`, and it ends with its summary.

### Step 33 — Card of a shared link and icon

- **Status:** 💤 todo
- **Who:** Claude
- **Commit:** `feat: d018.s33 declare the card of a shared link and the icon`
- **R:** R23, R43
- **Model:** sonnet · medium
- **Review:** code and security

#### Scope

- `web/index.html` and `web/vite.config.ts` (modified): the language, the title, the sentence, the Open Graph tags that the Plan lists, without `og:url`, and the icon of the tab. Their values come from `texts/es.ts` and `PAGE_BASE_URL`.
- `web/public/icon.svg` (new) and `docs/web-style-guide.md` (modified): the icon moves from `docs/images/web-style-guide/`, and this document ([Card of a shared link and icon](#card-of-a-shared-link-and-icon)) links to its new place. The guide gets a section "Icon", after "Author and credits", with the drawing and one sentence: a shared bike whose wheels are the rings of the map, the rear one of Bicing and the front one of AMBici.
- `web/tools/share-card.html` and `web/tools/share-card.ts` (new): the map at 1200 × 630 px with its stations, no panels and its credit, and the icon at 180 × 180 px on a white background, since the iPhone paints black what is transparent.
- `web/test/e2e/journeys.spec.ts` (modified): the row of R43 in journey 1.

#### Reads

- [Card of a shared link and icon](#card-of-a-shared-link-and-icon), D10 and [`vite.config.ts` and `tsconfig.json`](#viteconfigts-and-tsconfigjson).
- [Build and deployment](#build-and-deployment): the address of the image in a build without `PAGE_BASE_URL`.
- `web/src/map/view.ts`, `web/src/map/camera.ts` and `web/src/map/station-layers.ts`: what the tool reuses.
- `grep -rn "icon.svg" docs`: every link to the icon.

#### Do

1. Update journey 1 and see it fail. The address of the image is `https://page.example/share-card.jpg`, from the invented values of `check-web.sh`.
2. Write the tags of `index.html`, and fill them in `vite.config.ts` with Vite's `transformIndexHtml`.
3. Move `icon.svg`, update its link in this document and write the section "Icon" of the guide.
4. Write the tool. It reads the stations through the local server, as the page does. The map opens in the stations view, where `openingCamera` opens it on a computer, and can be moved and zoomed, so that the owner frames it before the capture.

#### Check

- `bash web/scripts/check-web.sh` passes.
- `grep -rnE "\]\([^)]*images/web-style-guide/icon\.svg" docs` finds no link to the old place.

### Step 34 — Images of the card and of the home screen

- **Status:** 💤 todo
- **Who:** Owner
- **Commit:** `feat: d018.s34 add the images of the shared card and of the home screen`
- **R:** R43
- **Model:** sonnet · low
- **Review:** no

#### Scope

- `web/public/share-card.jpg` and `web/public/icon-home-screen.png` (new): captures of the tool of Step 33, the first one turned into a JPEG.
- `web/index.html` (modified): the icon of the home screen, with `apple-touch-icon`.

#### Reads

- [Card of a shared link and icon](#card-of-a-shared-link-and-icon): the size of the card and its credit.

#### Do

1. Open `http://localhost:5173/tools/share-card.html` in Chrome, with the local server on, move and zoom the map until it shows the area that the card should have, and wait until it is whole.
2. In the device mode, with a pixel ratio of 1, capture each of the two elements with "Capture node screenshot". Move the icon to `web/public/icon-home-screen.png`, and turn the map into a JPEG with `sips -s format jpeg -s formatOptions 85 <capture> --out web/public/share-card.jpg`, a tool of macOS.
3. Claude adds the line to `index.html`.

#### Check

- `file web/public/share-card.jpg web/public/icon-home-screen.png` gives 1200 × 630 and 180 × 180, and `ls -l web/public/share-card.jpg` gives less than 600,000 bytes. If not, the JPEG is made again with a lower `formatOptions`.
- Claude opens both images: the map with its stations and its credit, and the whole bike on white.
- `bash web/scripts/check-web.sh` passes.

### Step 35 — The page accepted on the computer and on the iPhone

- **Status:** 💤 todo
- **Who:** Owner
- **Commit:** `docs: d018.s35 show the real page in the web style guide`
- **R:** R1, R2, R3, R4, R5, R6, R10, R11, R12, R16, R17, R18, R20, R21, R22, R23, R24, R26, R32, R35, R38, R39, R47, R50, R51
- **Model:** sonnet · medium
- **Review:** no
- **Records:** for each requirement of its R, whether the owner accepted its demonstration, with the device and the browser, or what its inspection found; and the date.

#### Scope

- this document (modified): the results, in [Implemented](#41-implemented).
- `docs/images/web-style-guide/` (modified): `map-stations.png`, `map-availability.png`, `map-near.png` and `station-card.png`, captures of the real page with invented contact values. `fleet-use.png` stays, since T041.3 replaces it.

#### Reads

- The rows of its R in the [Test plan](#26-test-plan) whose method is Demonstration or Inspection.
- `docs/web-style-guide.md` › Stations on the map, and Station card and use of the fleet: what each image shows.

#### Do

1. Open the page with `npm run dev --prefix web -- --host`, on the Mac and on the iPhone, and do each demonstration. That of R26 waits for new data with a card open, up to 20 min.
2. See the low screen (R18) with the iPhone on its side, and that no panel moves in a strange way while it turns, since iOS already animates the turn and the page adds no movement of its own. See the limits of 800 and 500 px in Chrome.
3. Turn on "Reduce Motion" in the iPhone for that of R24.
4. Leave `npm run preview --prefix web` open until its data is more than 30 min old, to see the mark of late data (R32).
5. With that preview still running, open the page with the command with no WebGL of Step 5, which uses the same address (R39), and, in the usual Chrome, with `tiles.openfreemap.org` blocked in the network panel (R38).
6. Start the local server again with the invented values of `check-web.sh` in place of the real ones, except `PAGE_BASE_URL`, with the command that Claude gives, and capture the four images in Chrome's device mode. Each one shows what the guide says of it, at the size of the one that it replaces: 900 × 679 px both maps from far, 900 × 523 px the map from near and 500 × 343 px the card.
7. Claude does the inspections of R23 and R24, with `grep` over `web/src/` and `web/index.html`, and repeats on the finished page those of R1 (Step 16), R21 (Step 18), R47 (Steps 24 and 27) and R50 (Step 21).

#### Check

- The owner accepts each demonstration. One that fails is corrected in its own commit before this step is closed.
- The owner confirms that every image with "Contacto" shows `Ada Example`, and none their own name. Only then does Claude open the four images and see that each one shows what the guide says of it.
- No text of the page is outside `texts/es.ts`, except the names that its [component](#textsests) leaves out, and every transition takes its duration from `TRANSITION_MS`. The repeated inspections find what their steps set.

### Step 36 — Documents of the page

- **Status:** 💤 todo
- **Who:** Claude
- **Commit:** `docs: d018.s36 describe the web page as built`
- **R:** —
- **Model:** sonnet · medium
- **Review:** no

#### Scope

- `docs/architecture.md` (modified): the web page is built, and its two `TODO(T041)` leave:
  - §3: the two outside services that the visitor's browser uses, in the diagram and in the list: OpenFreeMap, which serves the base map, and Cloudflare Web Analytics, which counts the visits without cookies;
  - §4.5: what the page shows today, the map and the station card, and that the stations are still seen if the base map fails;
  - §5: the introduction and the table, in the present;
  - §7 and §8.4 › Deployments: the page is built with the pipeline's image, when the owner deploys it, and each run publishes that build with its new data;
  - §8.5: the page never shows a text of the sources as HTML, and its security policy only lets it run code of its own and of the counter.
- `CLAUDE.md` (modified): Project structure shows the subfolders of `web/`.
- `docs/web-style-guide.md` (modified): the page itself, and not the mock-up, shows the layout, and its texts match the new images. The use of the fleet still points to the mock-up, with a `TODO(T041.3)` that asks to replace that link and `fleet-use.png` with the real panel.

#### Reads

- [Documents and rules](#documents-and-rules), [Build and deployment](#build-and-deployment) and [Security](#security).
- `docs/architecture.md`, only the sections that the Scope names.
- `.claude/rules/docs/architecture.md` and `.claude/rules/docs/system-documents.md`: how that document is written.
- `docs/web-style-guide.md`, lines 1–7 and 45–57: the links to the mock-up.

#### Do

1. Update the three documents.

#### Check

- `grep -rn "TODO(T041)" docs/architecture.md` finds nothing.
- `grep -n "mock-up" docs/web-style-guide.md` finds only what the use of the fleet needs until T041.3, and `grep -n "TODO(T041.3)" docs/web-style-guide.md` finds its marker.

### Step 37 — The whole page published, checked and measured

- **Status:** 💤 todo
- **Who:** Owner
- **Commit:** `docs: d018.s37 record the checks of the published page`
- **R:** R19, R35, R43, R44, R46, R48, R49
- **Model:** sonnet · medium
- **Review:** no
- **Records:** over 1 h and about 4 deployments, measured from the owner's computer: the requests, the failures (none expected), the old files that came back after a new one (none expected) and the seconds until new data was seen (less than 60 expected); the five times of `stations-visible` on the iPhone 15, against 4 of 5 in 2,500 ms or less; the visits sent to the counter in one opening with several cards, read in Chrome's network panel (1 expected); whether Cloudflare's panel shows visits the next day; whether the other demonstrations of R19, R35, R43 and R46 were as their rows say, without the contact's values; the security headers that the published page returns (R48, R49); and the date of each.

#### Scope

The page in production, with every check that only the published one allows:

- this document (modified): the results, in [Implemented](#41-implemented).

#### Reads

- [Measures in production](#measures-in-production) and [Counter of visits](#counter-of-visits).
- [Card of a shared link and icon](#card-of-a-shared-link-and-icon): the tag `og:url`, left out, and when it is added.
- The Demonstration rows of R19, R35, R43 and R46 in the [Test plan](#26-test-plan).

#### Do

1. Push the branch, open the PR `feat: complete the first version of the web page (T041.2)` with `Refs` to the task's issue, and merge it by rebase once its checks pass.
2. From the updated `main`, run `bash pipeline/scripts/deploy.sh`.
3. Check the contact alone (R19), and the back action in Safari and Chrome, with and without a link (R35).
4. Send a link to a station in a chat, look at its card and open it. Write the same link in a LinkedIn post, look at its card and discard the post (R43).
5. Open a link with a station and a view in Chrome, with its network panel open, and then several cards. Look at what is sent to the counter: one visit, with no other when a card opens, and neither the station nor the view. Look in the storage panel that nothing is stored. Repeat with the script blocked (R46). The next day, look in Cloudflare's Web Analytics that it shows visits. If Cloudflare did not accept the address, and `PAGE_VISITS_TOKEN` is empty, only the storage panel is looked at, and the counter goes to [Known gaps](#42-known-gaps-at-close) (D9).
6. Read the headers with `curl -I "<address of the page>/"` (R48, R49).
7. Run `node --env-file=.env web/scripts/measure-deployments.ts --minutes 60 --file latest-station-count.json`.
8. Measure the speed on the iPhone again, as in Step 22 (R44).
9. Delete the Cloudflare Worker `bikesharing-mockups`, once the page is accepted on the iPhone (D8).
10. Recreate the branch from `main`.

#### Check

- Each demonstration is as its row says, and the console shows no violation of the policy. One that fails leaves the step 🔄: it is corrected in its own commit and PR, and repeated once the page is deployed again. If LinkedIn does not show the card, the correction is the one that the Plan sets: `og:url`, with the address of the first view.
- The results meet what Records expects. Errors while deploying, or a longer delay, are recorded and the owner decides whether to correct them; a speed out of its target leaves the step 🔄, as in Step 22.
- The address of the mock-up no longer answers.

### Step 38 — Results in the documents

- **Status:** 💤 todo
- **Who:** Claude
- **Commit:** `docs: d018.s38 record how deployments behave on Cloudflare`
- **R:** —
- **Model:** sonnet · medium
- **Review:** no

#### Scope

- `docs/sources/cloudflare.md` (modified): what a visitor receives while the page is deployed, and how soon new data is seen, with their date.

#### Reads

- [Implemented](#41-implemented): the results of Step 37.
- `docs/sources/cloudflare.md` › Workers Static Assets.
- `.claude/rules/docs/source-cards.md`.

#### Do

1. Update the card.
2. Give the owner the PR that closes the task, with `Closes` to its issue. It is merged after the review of `/implement d018 review`.

#### Check

- `grep -rnIE "TODO\(T041\.2\)" . --exclude-dir=node_modules --exclude-dir=.venv --exclude-dir=.git --exclude-dir=dist --exclude=.env` finds nothing.
- Every item of [Done when](#14-done-when) is met: the smoothness in Step 22, the mock-up and the published page in Step 37.

## 4. Close

<!-- The record of what the task delivered, for whoever opens this design later. -->

### 4.1 Implemented

<!-- Component — what was delivered; tests passing. In a document-only task: Deliverable — what it holds. A parent also names the children's issues created at its close; this block is not updated as they progress, since their state lives in their issues and their own working documents. The results of steps with Records are written here by those steps, when they run. -->

### 4.2 Known gaps at close

<!-- What the task leaves undone or imperfect, each with its `TODO(TNNN)` marker, which names the task that covers it (CLAUDE.md › Pending items): requirements not fully met, File layout items not delivered, TODOs citing this task. "None" is valid. -->

- `<gap>` — TNNN

### 4.3 Decisions taken during implementation

<!-- Decisions made after the Plan was approved, including deviations from Scope approved by the owner. Oldest first; "None" is valid.
- #: `DI1`, `DI2`… (decision during implementation).
- Applies to: anchor link(s) to the design section the decision changes, or the path of a file outside the design.
- Decision and Reason: one line each; the content goes where it applies.
- Decided at: the step where it was decided (`Step N`).
-->

| # | Applies to | Decision | Reason | Decided at |
|---|---|---|---|---|
| DI1 | [Data in the page](#data-in-the-page) | The requests of the data set no `cache` option, and the server's `Cache-Control` orders the check of each copy, as HTTP caching sets (RFC 9111) | `no-cache` repeats what the header orders, and with it Safari downloaded the file twice in every reload | Step 5 |
| DI2 | [Base map](#base-map), R22, [Step 20](#step-20--greys-chosen-and-map-accepted) | The logos of metro, FGC and Rodalies are drawn in one dark grey, a little darker than the map's names, as the visual hierarchy of a base map sets; **replaces [s024 › D5](../spikes/s024-web-page.md#d5-visual-direction-and-screen-sizes)** | The owner wants the base map with no colour, so that only the bike systems have one | Step 20 |
| DI3 | [`map/stations.ts`](#mapstationsts), [`map/rings.ts`](#mapringsts), [`map/station-layers.ts`](#mapstation-layersts) | Where two rings overlap, one covers the other whole, numbers included, with a white edge, and the one further south goes in front, as maps order symbols that overlap | Drawn in separate layers, the parts of both mixed | Step 20 |
| DI4 | [`credits/view.ts`](#creditsviewts), R21 | The credits are `Datos:` and `Mapa:`, the second one only with the names and links that the licences of [OpenMapTiles](https://raw.githubusercontent.com/openmaptiles/openmaptiles/master/LICENSE.md) and [OpenStreetMap](https://osmfoundation.org/wiki/Licence/Attribution_Guidelines) require, since that of OpenFreeMap [is optional](https://openfreemap.org/); **replaces [s024 › D8](../spikes/s024-web-page.md#d8-base-map-provider)** | Shorter, and in the order of what matters to the visitor | Step 20 |
