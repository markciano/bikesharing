<!--
Design doc template. A design doc is the working document of one task: Spec (what and why), Plan (how), Steps (implementation), Close (what was delivered).
It is detailed enough that Code can implement it without making design decisions.
Sections marked Optional are kept only when they apply.
Kind: a build task builds code or configuration and has every block. A document-only task delivers documents only, written during the Spec and the Plan, and has no Steps block. A parent is a document-only task with children (`TNNN.M`): it holds what its children share, and its Children section.
-->

# Design: First version of the web page

- **Task:** T041.2
- **Kind:** build
- **ADRs:** `<ADRs this design must respect, or "none">`
- **New ADRs from this doc:** `<ADRs created during this design, or "none">`

## Status

<!-- State: Draft 📝 · Ready for implementation 🎬 · In progress 🔄 · Complete ✅. A document-only task goes from Draft to Complete.
Phase: the blocks and reviews completed. A document-only task shows only Spec · Plan · Plan review.
Current: where work resumes (the step being implemented, or the block and section of the design; — when complete), plus only what the next session cannot derive from the document, such as an instruction from the owner. Nothing it can re-derive: options, recommendations, files to read, later sections. A document-only task names the section. -->

- State: Draft 📝
- Phase: [ ] Spec · [ ] Plan · [ ] Plan review · [ ] Steps · [ ] Steps review
- Current: Spec, 1.1 Context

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
- the title box with the time of the data and the contact links, the look and the layout of each screen, as [s024 › D5](../spikes/s024-web-page.md#d5-visual-direction-and-screen-sizes) sets.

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
- **Title box:** it always shows the symbol. The time is one line for both systems, and splits into one line per system, each with its symbol and its time, only when one is late and the other is not.
- **Title box folded, on a phone:** its button shows the triangle instead of the "i" while any system is late, so that the mark is always in sight.
- **Station card:** the triangle goes before its time when the data of its system is late; otherwise the time has no symbol.
- **Look:** both are line icons in the colours of the text. Green and red are not used, since colour is for the data and red means Bicing; emojis are not either, since each device draws its own.
- **Time zone:** every time is shown in Barcelona's, whatever the visitor's device uses.
- **Rejected:** a notice with a text, such as "Sin datos nuevos de bicing desde…". It explains itself better, but it does not fit well between the two buttons of a phone and adds a panel over the map.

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

- **R1** `<EARS statement>` (D`<N>`)

### 1.4 Done when

<!-- Optional. Only what closes this task and Requirements cannot express: operational actions, checks on real data, understanding. The general closing rule is checked in `.claude/skills/implement/review.md`. -->

- `<extra condition>`

### 1.5 Out of scope

<!-- Optional. What someone could expect and will not be done, each item pointing to the task that covers it. An item that its task must pick up and does not yet have in its scope is written as `TODO(TNNN):` (CLAUDE.md › Pending items). -->

- The chart of the fleet's use and the daily file it reads, with its production input ([s024 › P4](../spikes/s024-web-page.md#55-production-inputs)) — T041.3.

### 1.7 Open questions

<!-- Optional. The decisions still to take about the what, in dependency order. Each one closes as a decision in Decided at framing and leaves the table, so it is empty at Spec approval. Questions about the how are Plan decisions. -->

| OQ | Question | Depends on | Notes |
|---|---|---|---|
| `OQ4` | What part of what the visitor has selected is kept in the page's address: the station, the view, the position of the map? | — | [s024 › D2](../spikes/s024-web-page.md#d2-first-version), Room to grow |
| `OQ5` | Is a living style guide, a page with the real components and tokens, part of this task? | — | It would replace the images of the [web style guide](../web-style-guide.md) |
| `OQ6` | Is the link shared when this task closes, or when T041.3 adds the chart? | — | |
| `OQ7` | Is a custom domain bought before the link is shared? | `OQ6` | Without one, the page uses a free `workers.dev` address: [s013 › D4](../spikes/s013-visualization-tool.md#d4-data-published-by-redeploying-on-workers-static-assets). If bought, `page_base_url` in `monitoring/variables.tf` changes |
| `OQ8` | When is the public copy of the mock-up, the Worker `bikesharing-mockups`, deleted? | `OQ6` | Once the real page is published ([s024 › P7](../spikes/s024-web-page.md#55-production-inputs)); the mock-up also shows the chart |
| `OQ9` | Does the page use cookies or analytics? | — | None planned: [s013 › P7](../spikes/s013-visualization-tool.md#55-production-inputs) |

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
  - generate the map's letters from Inter, and publish them with the page's own copy of the map's style ([s024 › P3](../spikes/s024-web-page.md#55-production-inputs));
  - turn the values of the mock-up's `styles.js` into design tokens, and keep every text in a file apart from the code ([s024 › P5](../spikes/s024-web-page.md#55-production-inputs));
  - escape the feeds' texts, such as station names, when the page shows them ([d016 › D11, `TH1`](d016-station-stock-and-dimensions.md#d11-security-threats)).
- **Deployment:**
  - run the build before the deployment, and make the data of `web/public/` reach the folder that is deployed ([s024 › P2](../spikes/s024-web-page.md#55-production-inputs));
  - keep a fixed name, with no hash, for the data files ([s013 › P1](../spikes/s013-visualization-tool.md#55-production-inputs));
  - check the Worker and its Editor token, scoped to "Specified Workers" with static assets; the fallback is a separate Cloudflare account ([s013 › P2](../spikes/s013-visualization-tool.md#55-production-inputs));
  - measure the errors while deploying, and how soon a file with the same name refreshes ([s013 › P3](../spikes/s013-visualization-tool.md#55-production-inputs)).
- **Documents:** replace the notice of late data in the [web style guide](../web-style-guide.md#layout) with the mark of D4.
- **Conventions:**
  - pin the runtimes of the page's stack, lock its dependencies and give it its own CI job ([s013 › P6](../spikes/s013-visualization-tool.md#55-production-inputs));
  - write the rules file of `web/` in `.claude/rules/code/`, and check the types in CI ([s024 › P6](../spikes/s024-web-page.md#55-production-inputs)).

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

### 2.4 File layout

<!-- Every file and folder the task creates or modifies, documents included, as a tree: (new) or (modified), and its purpose or change in one line. A task that adds a component also lists its CI job in `.github/workflows/ci.yml` (recipe in `.claude/rules/code/ci.md`), and its version files, manifest and lockfile (`.claude/rules/code/dependencies.md`). -->

```text
<path>/
└── <file>      (new)        <purpose>
```

### 2.5 Components

<!-- Optional. One subsection per component. The contract is exact, in the component's own language, never pseudocode. -->

#### `<ComponentName>`

- **Responsibility:** `<one sentence>`
- **Location:** `path/to/file`
- **Contract:**

```python
```

### 2.6 Test plan

<!-- Optional. Every requirement has at least one verification method (IADT: Inspection, Analysis, Demonstration, Test). Test is the default, at the lowest level that can verify the requirement. Another method only when no test can: Inspection for configuration or documents, Analysis for production data or measurements, Demonstration for behaviour observed end to end, such as a third-party service. -->

| R | Method | What is verified | Level |
|---|---|---|---|
| R1 | Test / Inspection / Analysis / Demonstration | | unit / integration / e2e; — for other methods |

### 2.7 Breaking changes

<!-- Optional. Shared models or interfaces this design changes, and how their dependants are handled. -->

| File | Why it breaks | Strategy |
|---|---|---|
| | | |

### 2.8 What does not change

<!-- Optional. Code or documents that must not be modified. Out of scope limits the what; this section limits the how. -->

-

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

### Step 1 — `<Title>`

- **Status:** 💤 todo
- **Who:** Owner
- **Commit:** following the Git conventions in CLAUDE.md, with the design and step ID first in the description: `<type>: dNNN.sN <description>`.
- **R:** R1, R3 (or —)
- **Model:** `<model · effort>` (or —)
- **Review:** `<code | security | code and security | no>`
- **Records:** `<what the step writes in 4.1 Implemented>` (optional)

#### Scope

<!-- The result of the step. List the components, the files created or changed (code, tests, docs), and the tests from the Test plan that cover it. A reviewer should know what the diff will contain from this section alone. -->

#### Reads

<!-- List of reads containing what to read (be specific with paragraph or line), what contains the read, and why it is interesting here.  -->

#### Do

<!-- Numbered actions in execution order, one verb each (write, implement, update, run). Every file named here must appear in Scope; add nothing Scope does not list. -->

#### Check

<!-- command/s or verification with a yes/no result. -->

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
| | | | | |
