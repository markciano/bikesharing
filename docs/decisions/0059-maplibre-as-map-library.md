---
status: Accepted
date: 2026-12-31
---

# MapLibre as the map library

## Context and problem statement

The main view of the web page is a map of about 780 stations. A browser cannot draw a map by itself: it needs a library that paints the streets, handles moving and zooming, and places the stations on top. The code of the map is written with the functions of that library, so changing it later means rewriting the map.

- The base map is in light greys, so that colour is kept for the data ([s024 › D5](../spikes/s024-web-page.md#d5-visual-direction-and-screen-sizes)).
- Each station changes smoothly with the zoom, from a dot to a ring with its numbers ([s024 › D3](../spikes/s024-web-page.md#d3-stations-on-the-map)).
- Later increments colour areas by a value, such as neighbourhoods, and may add bike lanes or a day in motion.
- The page is public, so bots or heavy traffic must not be able to cause a bill ([ADR-0033](0033-data-published-by-redeploying-static-assets.md)).
- The page may only run code served from its own address ([d002 › R33](../designs/d002-requirements.md#requirements)).
- The map must work well on a phone, and load fast.

## Considered Options

### 1. MapLibre GL JS

An open-source library that receives the base map as data and draws it in the visitor's browser.

- Pros:
  - every colour, line and name of the base map can be changed;
  - sizes change continuously with the zoom;
  - no account and no charge per visit, and it can be published with the page;
  - the mock-up already draws the base map and the stations with it.
- Cons:
  - it is heavier than Leaflet;
  - address search and routes are not included.

### 2. Mapbox or Google Maps

Commercial map services, each with its own library.

- Pros:
  - address search, routes and traffic included.
- Cons:
  - they need an account and charge by use above a limit.

### 3. Leaflet

A light open-source library, designed for base maps made of images.

- Pros:
  - the lightest option.
- Cons:
  - repainting the base map and the continuous zoom need add-ons.

### 4. OpenLayers

An open-source library with a wide set of functions.

- Pros:
  - it could cover the same needs, also with no charge.
- Cons:
  - what already works in the mock-up would have to be redone, with no visible gain.

## Decision Outcome

**Chosen option:** 1. MapLibre GL JS.

It covers the two needs that shape the map, a base map in our own greys and stations that change smoothly with the zoom, and no number of visits can cause a bill. Its functions also cover the areas, lines and movement of the later increments.

Why not the others:

- Mapbox or Google Maps: abuse could bill, and no guiding question needs what they add.
- Leaflet: it is not designed for a base map that is repainted and zoomed continuously.
- OpenLayers: the same result with more work.

**Scope:** The library that draws the map of the public web page. It does not decide who provides the data of the base map, which can change without rewriting the map ([s024 › D8](../spikes/s024-web-page.md#d8-base-map-provider)), or how the stations look.

### Consequences

#### Positive

- **No cost under abuse:** the library is one more file of the page.
- **Full control of the look:** the base map follows the page's own style.
- **Free choice of provider:** it is not tied to one company's maps.

#### Negative

- **Weight on the first load:** it is not measured on a phone yet. The map is built and measured first; if it is too slow and lightening the page is not enough, this decision is reviewed ([s024 › D12](../spikes/s024-web-page.md#d12-speed-on-a-phone)).
- **Costly to replace:** another library means rewriting the map, though not the data or the rest of the page.
- **Later needs not tried:** areas, lines and movement rely on the library's known functions, since the mock-up only covers the stations.

## More information

- Needs checked one by one: [s024 › D7](../spikes/s024-web-page.md#d7-map-library).
- Mock-up: `spikes/web-page/`.
