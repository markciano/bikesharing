---
status: Accepted
date: 2026-12-31
---

# Web page written by hand, without a framework

## Context and problem statement

The visualization is a static web page fed by prepared files ([ADR-0032](0032-static-web-page-for-visualization.md)), which left open how the page is built. The choice shapes all its code, so it has to be made before the first line is written.

- The main view is a full-screen map with panels over it, designed first for the phone. Its look and identity are the project's own ([s024 › D5](../spikes/s024-web-page.md#d5-visual-direction-and-screen-sizes)).
- The page grows in increments: a map first, and later areas with charts, filters and guided stories ([s024 › D14](../spikes/s024-web-page.md#d14-order-after-the-first-version)).
- The first load on a phone with mobile data has to be fast.
- The page may only run code served from its own address, with locked versions ([d002 › R33](../designs/d002-requirements.md#requirements)).
- The data files have fields that may be missing, such as the counts of an out-of-service station.
- One person maintains the page, and front-end tools are new to the project.

## Considered Options

### 1. Written by hand, with a build tool

HTML, CSS and TypeScript, with a library only where it helps. A build tool (Vite) gathers our files and the libraries into the folder that is published.

- Pros:
  - full control of the layout, as the full-screen map needs;
  - the visitor downloads only what the page uses;
  - the type check finds a wrong or forgotten field before publishing;
  - little depends on the build tool, since the code stays standard.
- Cons:
  - what a framework gives has to be built, such as updating the charts when a filter changes;
  - a build step and a type check to run and keep up to date.

### 2. Observable Framework

A generator of static sites for data, with charts and reactive filters included.

- Pros:
  - charts that follow the filters with little code;
  - made for pages of data.
- Cons:
  - its layout suits a report, so it would have to be replaced for a full-screen map;
  - few releases: one in the 11 months before it was evaluated.

### 3. General web framework

Such as Next.js or Astro, which organise a whole site.

- Pros:
  - ready-made structure for a site with many pages.
- Cons:
  - it sets how the page is organised, and is one more tool to learn and update;
  - its main gains are for sites with many pages or a server, which this one does not have.

### 4. Written by hand, with no build tool

The browser loads our files as they are.

- Pros:
  - the simplest setup, enough for the first version.
- Cons:
  - each library has to be copied into the page by a script of our own;
  - TypeScript cannot be used, since browsers do not run it.

## Decision Outcome

**Chosen option:** 1. Written by hand, with a build tool.

The main view is a full-screen map with its own identity, and only hand-written code gives full control of it without working against a tool. The build tool serves the libraries from the page's own address with locked versions, and the types cover the fields that may be missing. The cost is more code of our own, which is small in the first version.

Why not the others:

- Observable Framework: its report layout would have to be replaced in the main view.
- General web framework: it adds structure and upkeep that a page with no server does not need.
- No build tool: the later areas bring more code and libraries, which would be managed by hand.

**Scope:** The code of the public web page. It does not choose the map library ([ADR-0059](0059-maplibre-as-map-library.md)) or a chart library, which is decided when the data area is designed. The capture Worker keeps its own language.

### Consequences

#### Positive

- **Own identity:** nothing in the structure or the look comes from a tool.
- **Light page:** each library is added only when a little code of our own cannot do the same.
- **Easy to move:** changing the build tool leaves almost all the code as it is.

#### Negative

- **More code to write:** the data area has to build its own link between filters and charts. If Observable Framework saves enough work there, it can build that area alone, at the cost of a second project with the same style.
- **One more language in the project:** the page uses TypeScript, while the capture Worker stays in JavaScript.
- **Types are not a check at run time:** they describe the data files, but do not verify the ones that arrive.

## More information

- Full reasoning: [s024 › D6](../spikes/s024-web-page.md#d6-page-written-by-hand), [D10](../spikes/s024-web-page.md#d10-build-tool) and [D11](../spikes/s024-web-page.md#d11-code-of-the-page).
- Scores of the hand-written page and Observable Framework: [s013 › D3](../spikes/s013-visualization-tool.md#d3-static-web-page-with-javascript).
