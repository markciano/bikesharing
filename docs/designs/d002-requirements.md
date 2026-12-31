# Design: Requirements

- **Task:** T034
- **ADRs:** [ADR-0005](../decisions/archive/0005-utc-for-all-stored-timestamps.md), [ADR-0006](../decisions/0006-raw-layer-keeps-source-responses-untouched.md), [ADR-0008](../decisions/archive/0008-common-model-on-gbfs-3-0.md), [ADR-0011](../decisions/0011-cloudflare-workers-r2-for-realtime-capture.md)
- **New ADRs from this doc:** [ADR-0018](../decisions/0018-medallion-architecture.md)

## Status

- State: Done ✅
- Phase: [x] Spec · [x] Plan · [x] Plan review · [ ] Steps · [ ] Steps review
- Current step: None: closed after the Plan review (Decision summary › Delivery).

## 1. Spec — what and why

### Context

The project is a portfolio piece that shows data engineering skills: near-real-time capture, a modern architecture, Python, medallion layers and a polished visualization. This design contains the requirements that storage, engine, execution target and visualization (T035–T038) are sized against. Bicing archives add past data the feeds cannot provide and show batch file loading alongside real-time capture. Criteria throughout: be pragmatic, data engineering skills rather than data science, and prefer free tiers when options tie.

### Guiding questions

Decisions T035–T038 are sized against Must, Should and Could; Must is the minimum, and the first vertical slice. Each question states what sizing needs (measures, grain, window, freshness); exact formulas and thresholds belong to the design of the slice that builds it. *Window* is the period gold must answer; upstream retention is sized from it (T035). Every question can be compared across services (AMBici, Bicing). Bike IDs rotate after each trip, so every question relies on station or zone-level aggregates, never on tracking a bike ([ambici](../sources/ambici.md)).

The data fits Kimball's inventory case: stations are stores, available bikes are stock, each feed capture is a periodic stock count, and pick-ups and returns are stock movements derived from consecutive counts. Every measure derives from these two base facts: the stock snapshot (semi-additive) and the movements (additive); a measure that does not derive from them is not feasible.

| Priority | # | Question | Measures | Grain | Window | Freshness |
|---|---|---|---|---|---|---|
| Must | Q1 | How many bikes and free docks does each station have right now? | Bikes available by type, docks available | Snapshot | Latest | Cadence + run (R3) |
| Must | Q2 | Do the feeds arrive on time and complete? | Age of latest data, minutes without capture, % records breaking invariants, frozen stations | Minute | 30 days | Cadence + run (R3) **[d007 › D3](d007-pipeline-design.md#d3-continuous-mode-with-a-15-minute-cadence)** |
| Must | Q3 | When is each station full or empty, and for how long? | Occupancy %, count and duration of empty and full episodes | Hour | 12 months | 1 hour |
| Should | Q4 | How many trips are made per day, by municipality and post code, and in Barcelona by district and neighbourhood? **[d005 › D10](d005-data-model.md#d10-barcelona-district-and-neighbourhood)** | **KPI** estimated trips (lower bound), trips per dock | Day | 12 months | 1 hour |
| Should | Q5 | What share of the fleet is in use right now? **→ [d016 › D4](d016-station-stock-and-dimensions.md#d4-estimated-fleet-and-its-share-in-use)** | **KPI** % of fleet in use (estimated) | Snapshot | Latest | Cadence + run (R3) **[d007 › D3](d007-pipeline-design.md#d3-continuous-mode-with-a-15-minute-cadence)** |
| Should | Q6 | Which stations are used most and least? | Changes per day, mean time between consecutive changes | Day | 12 months | 1 day |
| Could | Q7 | Which stations and zones act as sources or sinks by time band? | Net flow (arrivals − departures) | Hour | 12 months | 1 hour |
| Could | Q8 | How has the station network changed over time? **→ [d016 › #5](d016-station-stock-and-dimensions.md#22-decision-summary)** | Capacity, location, name, stations added and removed | Change event | Since the earliest archive loaded | 1 day |

**Won't (now):** rebalancing, outages, trend since 2019, correlation at border stations, spatial clusters, 300 m coverage, anomalies, estimated origin-destination matrix.

### Done when

- Every item in File layout is delivered.
- Every TODO citing this task is resolved or re-pointed.
- The guiding questions that size the project are selected.
- `docs/architecture.md` states every requirement and the guiding questions, each in the arc42 section it belongs to.

### Requirements

- **R1** The visualization shall be publicly accessible, read-only, without login.
- **R2** The visualization shall show the attribution each data source's licence requires.
- **R3** The visualization shall show current station status (Q1) captured no more than one pipeline cadence plus one run earlier. **[d007 › D3](d007-pipeline-design.md#d3-continuous-mode-with-a-15-minute-cadence)**
- **R4** The solution shall cost less than €10 per month to run.
- **R5** The solution shall load, once, the Bicing monthly archives covering the 12 months before the first load.
- **R6** The solution shall organize data in medallion layers: bronze (raw as captured), silver (cleaned and conformed), gold (modelled for the guiding questions).
- **R7** If a feed stops updating, then the visualization shall show the age of the latest data instead of presenting it as current.
- **R8** If the capture is interrupted, then the solution shall alert the owner.
- **R9** If a monthly archive is missing or has gaps, then the solution shall record the gap and keep loading the other months.
- **R10** If the monthly cost is forecast to exceed €10, then the solution shall alert the owner.
- **R11** When processing resumes after a stop, the solution shall process all data captured since its last run, at each question's grain.
- **R12** The solution shall compute and show hour and day boundaries in Europe/Madrid local time.
- **R13** The solution shall be able to rebuild silver and gold from bronze.
- **R14** The solution shall distinguish gaps caused by its own capture from gaps in a provider's feed.
- **R15** The solution shall give each component its own storage credential, limited to the buckets and access its role needs.
- **R16** The solution shall prevent deleting or overwriting bronze data that cannot be rebuilt: captured objects, capture logs and history archives.
- **R17** The solution shall give write access to bronze only to capture and to the one-off history load.
- **R18** The solution shall keep stored data private, except what the visualization publishes.
- **R19** The pipeline shall run only SQL versioned in the repository, and shall never place values taken from captured data in the query text.
- **R20** The pipeline shall run only pinned code installed ahead of the run, and shall not download extensions or dependencies at run time.
- **R21** If a history archive exceeds the extraction size limit or holds a path outside its working folder, then the solution shall reject it, record the gap and keep loading the other months.
- **R22** The pipeline shall not write storage credentials to logs, query text or engine files.
- **R23** If a pipeline run fails or exceeds its time limit, then the solution shall stop after a limited number of retries and alert the owner.
- **R24** The solution shall require two-factor authentication on the accounts that can deploy or run the pipeline.
- **R25** The pipeline shall receive its credentials only from the execution platform's secret store, never from its image or the repository.
- **R26** The solution shall deploy the pipeline only from a commit on `main`.
- **R27** The pipeline shall expose no inbound endpoint.
- **R28** If the execution platform's spend reaches its limit, set no higher than the pipeline's share of the budget, then the solution shall stop pipeline runs.
- **R29** The visualization shall adapt to any screen size, from phone to desktop.
- **R30** The solution shall give the visualization's deployment its own credential, limited to what publishing needs.
- **R31** The solution shall require two-factor authentication on the accounts that can publish the visualization.
- **R32** The visualization shall publish only the files on an explicit list, never the contents of a bucket.
- **R33** The visualization shall load its code only from its own address, with pinned dependencies and no third-party scripts. **→ [d018 › D9](d018-web-page-first-version.md#d9-visits-counted-without-cookies)**
- **R34** The visualization shall display data from the feeds as text, never as HTML.

### Out of scope

- Retention per layer, sized for the gold windows; if 12 months does not fit R4, about 3 months is the minimum — T035
- Loading archives published after the initial load
- Table format (Delta Lake or an alternative) — T035
- Whether the capture restarts on its own after an interruption — T037
- Capture completeness target — T037
- Data quality checks and targets beyond R14 and Q2 — T060 **[d007 › D4](d007-pipeline-design.md#d4-data-quality-in-four-classes)**
- Which Must question the first vertical slice builds — T040
- Checking the Bicing archive against the real-time capture, scope to be decided — T040

## 2. Plan — how

### Decision summary

| Concern | Decision | R |
|---|---|---|
| Traceability in architecture | Every table row, bullet and paragraph of `docs/architecture.md` cites its own source (designs with requirement numbers, ADRs, spikes, source cards): a `Source` column in tables, links at the end of bullets and paragraphs, written as `[doc › section or items](path#anchor)`. A section-level line was rejected because it cannot tell which item each source belongs to (ISO/IEC/IEEE 29148 traceability, per requirement). | — |
| Architecture style guide | A new path-scoped rule, `.claude/rules/architecture.md`, holds the arc42 style guide (current state only, section purpose, summarise don't copy, tables before prose) and the source rule, from which TODOs and pointers to other sections are exempt; the Architecture bullet moves there from `.claude/rules/docs.md` (arc42, path-scoped rules). | — |
| ADRs from this task | Only the medallion layering becomes an ADR (ADR-0018); the other requirements turn into decisions in T035–T038. | R6 |
| Decision references | Decisions are referenced by task ID (T035, T036…); the D1–D5 labels are dropped, since they would be confused with design numbers (dNNN), which follow creation order. | — |
| Requirements in architecture | Each requirement goes to the arc42 section whose purpose it fits: functional ones and the guiding questions to §1.1, constraints to §2, solution decisions to §4, conventions to §8, quality scenarios to §10. §1 uses the arc42 subsections 1.1–1.3; quality goals are named after ISO/IEC 25010 and ISO/IEC 25012 characteristics; the terms this design introduces go to the glossary (§12). | R1–R14 |
| Delivery | The File layout is built during the Plan, so there are no Steps; the Plan review checks it against this design. | — |

### File layout

```text
CLAUDE.md                                (modified)  Project structure: rules list removed
.claude/rules/
├── architecture.md                      (new)       arc42 style guide and the Source rule, scoped to docs/architecture.md
└── docs.md                              (modified)  Architecture bullet moved to architecture.md
docs/
├── architecture.md                      (modified)  §1.1–1.3, §2, §4, §8, §10 and §12 with the requirements; a source on every item; TODOs citing T034 resolved or re-pointed; D labels replaced by task IDs
├── tasks.md                             (modified)  T034 to 📝 with its doc; D labels dropped; T015 removed; T042, T043 added
├── decisions/
│   └── 0018-medallion-architecture.md   (new)       bronze, silver, gold layering (R6)
├── designs/
│   └── d002-requirements.md             (new)       this design
└── spikes/
    └── s004-bicing-historical-data.md   (modified)  T015 references re-pointed to T040
```

### What does not change

- `docs/architecture.md` §3, §5–7, §9 and §11, except for re-pointed TODOs, D labels, item sources and the §3 consumers line.
- ADR-0011: reassessed in T035, not here.

## 3. Implementation

None: the File layout was delivered during the Plan (Decision summary › Delivery).

## 4. Close

### Implemented

Every item in File layout, checked at the Plan review: `docs/architecture.md` states R1–R14 and Q1–Q8 in their arc42 sections, with a source per item; the medallion ADR (ADR-0018); the architecture rule; the task table and s004 re-pointed.

### Known gaps at close

None.

### Decisions taken during implementation

None.
