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
- Current: Questions, framing: D1 sets the areas and Q1 looks for the opening's content; next, rating the ideas of Open questions area by area, starting with the map.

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
| Opening | A short guided sequence over the map, which ends by letting the visitor explore |
| Map | The stations on a full-width map; selecting one opens its details in a card over the map |
| Data | KPIs, charts and filters to investigate the data |
| How it works | The path of the data through the system, explained visually |

The content of the opening depends on what the data shows. It tells a story only if gold holds a finding worth telling. Otherwise, it is a quick tour of what the page can do. Both use the same sequence over the map, so the other areas do not depend on the result.

<!-- In this order, so the reader finds what matters first:
1. The decision and why, in one short paragraph. If it depends on a Q, name it and what happens if its Gate fails.
2. What would change it, and what would not, each with the action to take. Only when a later event could reopen it.
3. The options rejected and how robust the result is.
4. The evaluation behind it: the table or weighted matrix (needs, cuts, anchors and scores) if one was used. A security decision lists its threats in a table: `| # | Threat (STRIDE) | Impact | Control | Requirement |`, with IDs `TH1`, `TH2`… per document. -->

### 1.3 Questions

<!-- The main question, answered by the Verdict. Then Q1..Qn, each answerable with evidence.
"Observe only": things to note during the run with no dedicated effort. -->

Main question: what does the page include, how does it look and move, and which tools build it?

- **Q1.** Which findings about the use of the bikes, in the data captured since October 2026, are worth telling in the opening? A finding is worth telling if it is not obvious, holds on the project's own data without assuming causes, and fits in one image or movement.
  - **Unblocks:** the content of the opening (D1).
  - **Candidate:** how a day beats in each system and city: when each one peaks, and what changes at weekends and on holidays.
  - **Gate:** no finding meets the three conditions → the opening is the quick tour of D1.

### 1.4 Exit criteria

<!-- Fixed before the first run; a later change is recorded in the Decision log.
Derived from the standard that applies to this kind of question, named in the first line: e.g. DAMA data quality dimensions for a data source, a weighted decision matrix for a technology choice.
Each criterion is measurable and says whether it is a hard cut or a guide. The timebox says what ends the run. State whether one variant meeting the criteria is enough. -->

- **Standard:** `<standard or pattern applied>`
- **Timebox:** `<window, and what ends it>`
- `<criterion>` — `<threshold>` — hard cut | guide

### 1.5 Out of scope

<!-- Optional. What someone could expect this spike to answer and it will not, each item pointing to the task that covers it. -->

- `<item>` — TNNN

### 1.6 Open questions

<!-- Optional. Unresolved questions about what to find out. Questions about how belong to Method. -->

| Question | Notes |
|---|---|
| Is the page written by hand or with Observable Framework? | From [s013 › D3](s013-visualization-tool.md#d3-static-web-page-with-javascript): Observable's look and capability scores are inferred, so its documentation must be read |
| Which base map provider is used, and which is the alternative? | From [s013 › P5](s013-visualization-tool.md#55-production-inputs): licence, limits and attribution of each one |
| How are stations grouped when the map is zoomed out, and how do the map and the charts work on a phone? | From [s013 › P4](s013-visualization-tool.md#55-production-inputs) |
| How fast do about 780 stations render, and how large are the data files? | From [s013 › P3](s013-visualization-tool.md#55-production-inputs): both are estimates so far |
| Is the map on a phone the first slice to build? | From [s013 › Production inputs](s013-visualization-tool.md#55-production-inputs): it is taken as the riskiest slice |
| How is the reader guided from each question to its answer? | From [d016 › Out of scope](../designs/d016-station-stock-and-dimensions.md#15-out-of-scope). Candidate: a list of ready-made questions that open the Data area already filtered |
| Which of the ideas below enter the page, now or later? | Each one is rated by effort and benefit |

Ideas to rate:

- **Opening:** a story in the style of [Subway Stories](https://subwaystories.nyc/), which joins stories and free exploration.
- **Map:**
  - a layer with the stations most often empty or full, without the shortest episodes;
  - bikes and free docks, with a switch or in one view;
  - the visitor's position on a phone;
  - favourite stations;
  - the bike lanes of Barcelona and the nearby municipalities, whose sources and licences are to be confirmed;
  - a day in motion, by grid cell or zone, with a time slider.
- **Station card:** the occupancy of a typical day by hour, with today's on top; how long the station usually stays empty or full.
- **Data:** the fleet in use over time; a heat map of days by hours; a comparison of zones; stations and bikes per inhabitant.
- **How it works:** animated data flow through capture, storage, pipeline and monitoring, in 2D, isometric or 3D (Blender).
- **Whole page:**
  - a label that shows whether the data is up to date;
  - author badge and contact links;
  - the logos of Bicing and AMBici to tell the services apart, if their terms allow it;
  - an assistant that answers free questions, which would need a server and a cost per question.
- **Look and motion:** crossfade, shared element, magnification and blur; Inter, Geist or Space Grotesk as typefaces; an identity of its own, away from generic templates.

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
