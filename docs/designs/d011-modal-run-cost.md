<!--
Design doc template. A design doc is the working document of one task: Spec (what and why), Plan (how), Steps (implementation), Close (what was delivered).
It is detailed enough that Code can implement it without making design decisions.
Sections marked Optional are kept only when they apply.
Kind: a build task builds code or configuration and has every block. A document-only task delivers documents only, written during the Spec and the Plan, and has no Steps block. A parent is a document-only task with children (`TNNN.M`): it holds what its children share, and its Children section.
-->

# Design: Modal run cost

- **Task:** T081
- **Kind:** build
- **ADRs:** none
- **New ADRs from this doc:** none

## Status

<!-- State: Draft 📝 · Ready for implementation 🎬 · In progress 🔄 · Complete ✅. A document-only task goes from Draft to Complete.
Phase: the blocks and reviews completed. A document-only task shows only Spec · Plan · Plan review.
Current: where work resumes (the step being implemented, or the block and section of the design; — when complete), plus only what the next session cannot derive from the document, such as an instruction from the owner. Nothing it can re-derive: options, recommendations, files to read, later sections. A document-only task names the section. -->

- State: Draft 📝
- Phase: [x] Spec · [ ] Plan · [ ] Plan review · [ ] Steps · [ ] Steps review
- Current: Plan › list of concerns

## 1. Spec — what and why

<!-- What the result does seen from outside, not how it is built. The test: if whoever uses the result would notice a change, it belongs here; if not, it belongs to the Plan. External systems and their data (feeds, fields) may be named. -->

### 1.1 Context

<!-- 2–4 sentences for a reader with no prior context: the problem or need and why it matters now; who or what uses the result; where things stand today, including any design or spike this builds on. No solution here: it starts in Decided at framing. For a correction: current vs expected behaviour and how to reproduce it. -->

The scheduled pipeline run on Modal, a cron every 15 min in the `eu` region since T080, is billed for more container time and memory than it uses. On 2026-11-28, Modal's billing report gives $0.1814 of CPU for the app; at the 1-core request, and with the day split between the US and `eu` prices since the region changed at 15:18 UTC ([Modal source card](../sources/modal.md#facts)), that is between about 12,040 s and 13,850 s of container time, or about 125 s to 144 s per run, against a median run of 31.0 s ([d010 › Modal's region](d010-delta-maintenance-and-access.md#modals-region)) plus a cold start of about 5-6 s. Memory is billed at the 4 GiB requested, while the highest peak logged by `run_finished` since compaction was deployed is 1,050 MB. This task lowers the billed cost of each run without changing what the run does.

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

#### D1. The region stays `eu`

The scheduled function stays in Modal's `eu` region, as T080 decided, whatever this task's measurements show: the region is not part of this task, and its cost against the US is not reviewed here. **refines [d010 › Known gaps at close](d010-delta-maintenance-and-access.md#42-known-gaps-at-close)**

#### D2. Memory request of 2 GiB under the 4 GiB limit

The scheduled function requests 2 GiB of memory and keeps its hard limit at 4096 MiB. Modal bills memory at the higher of the request and actual usage, and guarantees only the request; usage between the request and the limit is granted when the worker has memory free ([Resources](https://modal.com/docs/guide/resources)). A request of twice the highest peak logged (1,050 MB) halves the memory billed, and the limit, which sets DuckDB's memory limit ([d008 › #10](d008-pipeline-platform-and-walking-skeleton.md)), stays as it is.

- **What would change it:** a `run_finished` whose `peak_memory_mb` comes near 2 GiB, or a run killed for memory: raise the request towards the peak, keeping the limit.
- **What would not:** a peak between 1,050 MB and about 1.5 GiB keeps the margin.

#### D3. Idle time of 2 s on the scheduled function

The scheduled function's container shuts down 2 s after its run ends (`scaledown_window`, Modal's minimum), instead of the default 60 s. Modal bills the idle time a container stays warm, and a warm container only pays off when another input reaches it inside the window. None does here: the cron fires every 15 min, the function allows one container at a time, and it has no retries, so each run starts cold anyway. The expected saving is about 58 s per run, about 93 min of container time a day, close to half of what is billed on 2026-11-28. The one-off function is not affected: its app is ephemeral and stops when the run ends.

- **What would change it:** a cadence or a retry policy that sends inputs within a minute of each other: widen the window to cover the gap.

#### D4. What must not break

D2 and D3 change only the container the run gets, never what the run does, so the run keeps its behaviour of today:

1. The run writes the same events, tables and published page: no pipeline code changes.
2. Each run fits its time budget of 420 s: every run already starts cold, since the 15-minute cadence is far longer than the 60 s idle time, so D3 adds no cold start.
3. DuckDB's memory limit stays at its share of the container's hard limit ([d008 › #10](d008-pipeline-platform-and-walking-skeleton.md)), which D2 keeps at 4096 MiB.
4. A run lost to a memory eviction, which D2 makes possible above the 2 GiB request, is reported by the pipeline's heartbeat check, as any killed run is ([Heartbeat checks](../observability.md#heartbeat-checks)); no new alert is needed.

#### D5. One deploy, measured later

D2 and D3 ship together in one deploy, and the task does not wait for the measurement: it is taken later, from billed usage and logs that stay available. One deploy still measures each change on its own, since each moves a different line of Modal's billing report (`modal billing report --show-resources`):

1. **D3, idle time:** the CPU cost, which depends only on container time while the 1-core request is unchanged, gives the container seconds per run.
2. **D2, memory:** the memory cost divided by those container seconds gives the GiB billed, about 4 before and about 2 after.
3. **D4, behaviour:** the median `duration_s` of `run_finished` shows the run's own work is unchanged.

The baseline is 2026-11-29, the first full day in `eu`, and the measure is a full day after the deploy, both at hourly resolution so the same clock hours are compared, as in T080.

### 1.3 Requirements

<!-- Optional. The acceptance criteria, cited by number in the Test plan and the steps. They translate Decided at framing and cite the decision they come from; nothing is decided here.
One behaviour per requirement, verifiable, with a measurable threshold where one applies. Written in EARS:
- Ubiquitous: The <system> shall <response>.
- Event: When <trigger>, the <system> shall <response>.
- State: While <state>, the <system> shall <response>.
- Unwanted: If <condition>, then the <system> shall <response>.
- Optional: Where <feature is included>, the <system> shall <response>.
Only requirements specific to this task; project-wide rules (CLAUDE.md, ADRs) are not repeated. -->

- **R1** The scheduled function shall run in Modal's `eu` region. (D1)
- **R2** The scheduled function shall request 2048 MiB of memory, with a hard limit of 4096 MiB. (D2)
- **R3** The run shall set DuckDB's memory limit from the container's hard limit of 4096 MiB. (D2, D4)
- **R4** When a scheduled run ends, its container shall shut down after 2 s of idle time. (D3)
- **R5** The one-off function shall keep its current resources and idle time. (D3)
- **R6** The run shall write the same events, tables and published page as before this change. (D4)

### 1.4 Done when

<!-- Optional. Only what closes this task and Requirements cannot express: operational actions, checks on real data, understanding. The general closing rule is checked in `.claude/skills/implement/review.md`. -->

- The measurement of D5 is recorded in 4.1 Implemented, from a full day after the deploy against the baseline of 2026-11-29: container seconds per run, GiB billed, and the median `duration_s`.

### 1.5 Out of scope

<!-- Optional. What someone could expect and will not be done, each item pointing to the task that covers it. -->

- Memory snapshots (`enable_memory_snapshot=True`) to shorten the cold start of 5-7 s: at best they save about 4-5 s per run, about 6% of the container time expected after D2 and D3, while their billing, the plan they need, and their behaviour with Cron functions and `region=` are not stated by Modal. Reopened if the cold start becomes a larger share of the run — none

## 2. Plan — how

<!-- 2-3 sentences -->

### 2.1 Approach

<!-- Detailed plan organized by #### blocks.
Block `3. Steps` is written using this plan. In a document-only task, Approach lists the main and supporting deliverables instead, each already written.
A block may end with `Options considered`, with pros and cons, only for a decision asked of the owner, and listing only the alternatives that Decided at framing's item 3 keeps; a decision with none such has no Options considered.
-->

### 2.2 Decision summary

<!-- It logs decisions about the plan, including changes. Oldest first.
Entries follow .claude/rules/docs/decision-log.md (log only, change links).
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
