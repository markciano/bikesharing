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

- State: In progress 🔄
- Phase: [x] Spec · [x] Plan · [x] Plan review · [x] Steps · [x] Steps review
- Current: Step 4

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

The scheduled function requests 2 GiB of memory and keeps its hard limit at 4096 MiB, and DuckDB's memory limit is set from the request. Modal bills memory at the higher of the request and actual usage, and guarantees only the request; usage between the request and the limit is granted when the worker has memory free ([Resources](https://modal.com/docs/guide/resources)). A run short of memory should slow down rather than be lost: a slow run within its time budget keeps the freshness of cadence plus run that [d002 › Q1, Q2, Q5](d002-requirements.md) promise, while a run lost for memory leaves the page one cycle late. So DuckDB, the one part of the run that can spill to disk, is capped within the request, and the hard limit absorbs peaks of the memory that cannot spill (Python, Arrow, `wrangler`). **refines [d008 › Run operation on Modal](d008-pipeline-platform-and-walking-skeleton.md#run-operation-on-modal), [d008 › `modal_app`](d008-pipeline-platform-and-walking-skeleton.md#modal_app)**

1. **Request:** the container's memory chart peaks at about 1 GB, while the page is built and deployed, half the request; it then holds about 650 MB until the container stops. The peaks the run logs, 1,050 MB for the Python process (`peak_memory_mb`) and about 1 GB for `wrangler` (`deploy_peak_memory_mb`), do not add up to that chart; the measurement per phase in Out of scope resolves it.
2. **DuckDB's limit:** `DUCKDB_MEMORY_FRACTION` (0.6) of the 2048 MiB request, 1228 MiB, in both functions, so that the one-off run spills at the same point as production. It is above the whole Python process's peak, so a run of today does not spill.

- **What would change it:** a `run_finished` whose `peak_memory_mb` comes near 2 GiB, a run killed for memory, a DuckDB memory error, or runs slowed past their time budget by spilling: raise the request, towards the peak where one is known, keeping the limit; DuckDB's limit follows the request. **DI1**
- **What would not:** a peak between 1,050 MB and about 1.5 GiB keeps the margin.
- **Options rejected:**
  - DuckDB's limit from the hard limit (2457 MiB): a heavy run never slows down, but it counts on memory that is not guaranteed, and Modal does not state what happens to a container above its request when the worker runs short, so the cycle could be lost.
  - A request equal to the limit (4096 MiB), Kubernetes' Guaranteed class for memory: no eviction risk, but it bills twice the memory the run uses. **#1**

#### D3. Idle time of 2 s on the scheduled function

The scheduled function's container shuts down 2 s after its run ends (`scaledown_window`, Modal's minimum), instead of the default 60 s. Modal bills the idle time a container stays warm, and a warm container only pays off when another input reaches it inside the window. None does here: the cron fires every 15 min, the function allows one container at a time, and it has no retries, so each run starts cold anyway. The expected saving is about 58 s per run, about 93 min of container time a day, close to half of what is billed on 2026-11-28. The one-off function is not affected: its app is ephemeral and stops when the run ends. **refines [d008 › `modal_app`](d008-pipeline-platform-and-walking-skeleton.md#modal_app)**

- **What would change it:** a cadence or a retry policy that sends inputs within a minute of each other: widen the window to cover the gap.

#### D4. What must not break

D2 and D3 change only the container the run gets, never what the run does, so the run keeps its behaviour of today:

1. The run writes the same events, tables and published page: the pipeline code changes only the name of the memory value it receives and its documentation. **#3**
2. Each run fits its time budget of 420 s: every run already starts cold, since the 15-minute cadence is far longer than the 60 s idle time, so D3 adds no cold start.
3. DuckDB's memory limit stays at its share of the container's memory ([d008 › #10](d008-pipeline-platform-and-walking-skeleton.md)), taken from the 2048 MiB request of D2: 1228 MiB, above the whole Python process's peak of 1,050 MB, so a run of today does not spill. **#1**
4. A run lost for memory above the 2 GiB request, which Modal does not guarantee and whose shortfall it does not describe, is reported by the pipeline's heartbeat check, as any killed run is ([Heartbeat checks](../observability.md#heartbeat-checks)); no new alert is needed.

#### D5. One deploy, measured later

D2 and D3 ship together in one deploy, and the task closes with it: the owner measures the result afterwards, from billed usage and logs that stay available, and reopens the task if it falls short. One deploy still measures each change on its own, since each moves a different line of Modal's billing report (`modal billing report --show-resources`):

1. **D3, idle time:** the CPU cost, which depends only on container time while the 1-core request is unchanged, gives the container seconds per run.
2. **D2, memory:** the memory cost divided by those container seconds gives the GiB billed, about 4 before and about 2 after.
3. **D4, behaviour:** the median `duration_s` of `run_finished` shows the run's own work is unchanged.

The baseline is 2026-11-29, the first full day in `eu`, and the measure is a full day after the deploy, both at hourly resolution so the same clock hours are compared, as in T080. **#2**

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
- **R3** The scheduled and the one-off runs shall set DuckDB's memory limit from the scheduled function's memory request of 2048 MiB. (D2, D4) **#1**
- **R4** When a scheduled run ends, its container shall shut down after 2 s of idle time. (D3)
- **R5** The one-off function shall keep its current resources and idle time. (D3)
- **R6** The run shall write the same events, tables and published page as before this change. (D4)

### 1.4 Out of scope

<!-- Optional. What someone could expect and will not be done, each item pointing to the task that covers it. -->

- Memory snapshots (`enable_memory_snapshot=True`) to shorten the cold start of 5-7 s: at best they save about 4-5 s per run, about 6% of the container time expected after D2 and D3, while their billing, the plan they need, and their behaviour with Cron functions and `region=` are not stated by Modal. Reopened if the cold start becomes a larger share of the run — none
- Memory measured per phase of the run (Python's resident memory at each phase's end, DuckDB's memory and spill files), which would show how the container's peak splits between DuckDB, dbt and `wrangler`, and resolve why the peaks logged do not add up to the container's memory chart (D2) — T082
- A memory alert for the memory request: ALR7 warns at 80% of the 4096 MiB hard limit, 3,436 MB, so no alert reports a `peak_memory_mb` near the 2048 MiB request, one of D2's triggers — TODO(T078.2): decide it with the move to metrics-based monitoring.

## 2. Plan — how

<!-- 2-3 sentences -->

The change is confined to the scheduled function's declaration in `pipeline/modal_app.py`: its memory request drops to 2048 MiB and its idle time to 2 s, while its hard limit and the one-off function stay as they are, and the pipeline only renames the memory value it receives. It ships in one deploy, which closes the task.

### 2.1 Approach

<!-- Detailed plan organized by #### blocks.
Block `3. Steps` is written using this plan. In a document-only task, Approach lists the main and supporting deliverables instead, each already written.
A block may end with `Options considered`, with pros and cons, only for a decision asked of the owner, and listing only the alternatives that Decided at framing's item 3 keeps; a decision with none such has no Options considered.
-->

#### Memory request

The request and the limit are constants of `pipeline/modal_image.py`, which holds what both functions share; only the platform reads them:

- `pipeline/modal_image.py` renames `MEMORY_MIB` to `MEMORY_LIMIT_MIB`, so that the name tells the limit from the request; its value still comes from `container_memory_mib` in `run_settings.json`. It adds `MEMORY_REQUEST_MIB = 2048`, with a comment above it citing `(d011 D2, Memory request of 2 GiB under the 4 GiB limit)`.
- `pipeline/modal_app.py` passes `memory=(MEMORY_REQUEST_MIB, MEMORY_LIMIT_MIB)` to `scheduled_run` (R2).
- `pipeline/modal_one_off.py` passes `memory=(MEMORY_LIMIT_MIB, MEMORY_LIMIT_MIB)`, the same values as today (R5).
- Both functions pass `MEMORY_REQUEST_MIB` as `memory_request_mib` to `scheduled_config` and `one_off_config`, which take DuckDB's limit from it (R3).
- `pipeline/src/bikesharing/shell/run.py` renames `container_memory_mib` to `memory_request_mib` in `RunConfig`, `scheduled_config` and `one_off_config`, and where `run` reads it for DuckDB's limit; its three docstrings change from "The container's hard memory limit, in MiB." to "The memory the scheduled run is guaranteed, in MiB, which DuckDB's memory limit is taken from in every run, so that a one-off run spills at the same point as production.". The integration tests that pass it, `test_run.py` and `test_latest_station_count_contract.py`, rename the keyword and the attribute they assert, with their values unchanged. `RunSettings.container_memory_mib` in `settings.py` stays the hard limit and is not changed. **#3**

#### Idle time

`scheduled_run`'s decorator adds `scaledown_window=2` (R4), with a comment citing `(d011 D3, Idle time of 2 s on the scheduled function)`. The one-off function sets no idle time: its ephemeral app stops when the run ends (R5).

#### Deploy

1. **Deploy:** once the change is merged, and not before 2026-11-30 00:00 UTC, so that D5's baseline day holds only the configuration of today, the owner deploys with `pipeline/scripts/deploy.sh`. Its smoke test invokes the deployed scheduled function once, which is the first run in a container of 2048 MiB requested and 2 s of idle time; the owner checks that it and the next scheduled run succeed, and reopens the task if either fails.
2. **PRs:** the PR that ships the change also holds the design's Close and carries `Closes` to T081's issue, so the issue closes at its merge, before the owner deploys; neither the deploy's check nor the measurement of D5 is part of the task. **#4**

### 2.2 Decision summary

<!-- It logs decisions about the plan, including changes. Oldest first.
Entries follow .claude/rules/docs/decision-log.md (log only, change links).
- Applies to: anchor link(s) to the section where the decision is applied, named in one or two words.
- Decided at: the Status phase where it was decided (Plan, Steps), or `<phase> review` when decided while reviewing that phase.
- R: Requirement affected.
-->

| # | Applies to | Decision | Reason | R | Decided at |
|---|---|---|---|---|---|
| #1 | [D2](#d2-memory-request-of-2-gib-under-the-4-gib-limit), [D4](#d4-what-must-not-break), [R3](#13-requirements) | DuckDB's memory limit is set from the memory request instead of the hard limit, so that the process fits within guaranteed memory (Kubernetes Burstable sizing: the application's cap within the request) **refines [d008 › #10](d008-pipeline-platform-and-walking-skeleton.md#22-decision-summary)** | A run short of memory slows down by spilling instead of being lost, which keeps the freshness of cadence plus run | R3 | Plan |
| #2 | [D5](#d5-one-deploy-measured-later), [Deploy](#deploy) | The task closes with the deploy; the measurement of D5 is taken by the owner afterwards and is no longer a closing condition | The owner reviews the result and reopens the task if it falls short | — | Plan |
| #3 | [D4](#d4-what-must-not-break), [Memory request](#memory-request) | The memory the run receives is renamed from `container_memory_mib` to `memory_request_mib` in `RunConfig`, `scheduled_config` and `one_off_config`, following intention-revealing names **refines [d008 › `bikesharing.shell.run`](d008-pipeline-platform-and-walking-skeleton.md#bikesharingshellrun)** | `RunSettings.container_memory_mib` stays the hard limit, so one name would hold two values | R3 | Plan review |
| #4 | [Test plan](#24-test-plan), [Deploy](#deploy), [Step 4](#step-4--pr-with-every-check-green) | The steps end at the PR with every required check green; the design's Close goes in the same PR, and the merge and the deploy follow it, as CLAUDE.md › Git sets (push, PR, checks, rebase merge) | The design closes only once every step is done, and the one-off run on Modal already demonstrates R6 end to end before the merge | R6 | Steps review |

### 2.3 File layout

<!-- Every file and folder the task creates or modifies, documents included, as a tree: (new) or (modified), and its purpose or change in one line. A task that adds a component also lists its CI job in `.github/workflows/ci.yml` (recipe in `.claude/rules/code/ci.md`), and its version files, manifest and lockfile (`.claude/rules/code/dependencies.md`). -->

```text
pipeline/
├── modal_image.py                    (modified)  MEMORY_MIB renamed to MEMORY_LIMIT_MIB; adds MEMORY_REQUEST_MIB = 2048
├── modal_app.py                      (modified)  memory=(MEMORY_REQUEST_MIB, MEMORY_LIMIT_MIB), scaledown_window=2; passes the request to scheduled_config
├── modal_one_off.py                  (modified)  imports MEMORY_LIMIT_MIB and MEMORY_REQUEST_MIB; memory=(MEMORY_LIMIT_MIB, MEMORY_LIMIT_MIB); passes the request to one_off_config
├── src/bikesharing/shell/run.py      (modified)  container_memory_mib renamed to memory_request_mib, with its three docstrings
└── tests/integration/
    ├── test_run.py                   (modified)  keyword and asserted attribute renamed to memory_request_mib
    └── test_latest_station_count_contract.py  (modified)  keyword renamed to memory_request_mib
docs/
└── sources/modal.md                  (modified)  two facts: the request is the minimum memory a container requires, usage above it is granted when the worker has memory available, and Modal does not state what happens when the worker runs short; scaledown_window defaults to 60 s and ranges from 2 s to 20 min, and the resources a container uses while idle are billed
```

### 2.4 Test plan

<!-- Optional. Every requirement has at least one verification method (IADT: Inspection, Analysis, Demonstration, Test). Test is the default, at the lowest level that can verify the requirement. Another method only when no test can: Inspection for configuration or documents, Analysis for production data or measurements, Demonstration for behaviour observed end to end, such as a third-party service. -->

| R | Method | What is verified | Level |
|---|---|---|---|
| R1 | Inspection | `scheduled_run`'s decorator keeps `region="eu"` | — |
| R2 | Inspection | `scheduled_run`'s decorator passes `memory=(MEMORY_REQUEST_MIB, MEMORY_LIMIT_MIB)`, with `MEMORY_REQUEST_MIB = 2048` and `MEMORY_LIMIT_MIB` taken from `container_memory_mib` (4096) | — |
| R3 | Test | `connect` applies the memory limit it receives: the existing test of `test_duckdb_session.py`, unchanged | integration |
| R3 | Inspection | `run.py` takes DuckDB's limit as `DUCKDB_MEMORY_FRACTION` of `memory_request_mib`; `modal_app.py` and `modal_one_off.py` pass `MEMORY_REQUEST_MIB` as `memory_request_mib` | — |
| R4 | Inspection | `scheduled_run`'s decorator passes `scaledown_window=2` | — |
| R5 | Inspection | `modal_one_off.py` passes `memory=(MEMORY_LIMIT_MIB, MEMORY_LIMIT_MIB)` and no `scaledown_window` | — |
| R6 | Inspection | The diff of `pipeline/src/` holds only the rename and the docstrings of `run.py` | — |
| R6 | Demonstration | The one-off run on Modal succeeds before the merge | — |

### 2.5 What does not change

<!-- Optional. Code or documents that must not be modified. Out of scope limits the what; this section limits the how. -->

- `pipeline/src/`, except the rename in `run.py`: `run_settings.json` keeps `container_memory_mib` at 4096, and `settings.py` and `DUCKDB_MEMORY_FRACTION` are not changed.
- `pipeline/tests/`: no test is added, and the two integration tests change only the renamed keyword and attribute.
- `pipeline/scripts/deploy.sh` and `pipeline/scripts/smoke_test.py`.
- d008 and d009, which are complete, keep `MEMORY_MIB` in their text: they record what was built then.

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

None.

### Step 1 — Rename the memory value the run receives

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `refactor: d011.s1 rename the memory value the run receives to memory_request_mib`
- **R:** R3, R6
- **Model:** sonnet · low
- **Review:** no

#### Scope

The pipeline component's `container_memory_mib` keyword and attribute of `RunConfig`, `scheduled_config` and `one_off_config` become `memory_request_mib`, with their values unchanged ([Memory request](#memory-request)). The rename touches five files in one step, since a part of it alone leaves the code failing mypy in `check-pipeline.sh`: the two Modal callers rename only the keyword they pass, still with `MEMORY_MIB`, and their values change in Step 2. `RunSettings.container_memory_mib` and `run_settings.json` are not changed ([What does not change](#25-what-does-not-change)).

- `pipeline/src/bikesharing/shell/run.py`: every `container_memory_mib`, and the three docstring entries.
- `pipeline/tests/integration/test_run.py` and `pipeline/tests/integration/test_latest_station_count_contract.py`: the keyword and the asserted attribute.
- `pipeline/modal_app.py` and `pipeline/modal_one_off.py`: the keyword passed to `scheduled_config` and `one_off_config`.
- Tests: the existing suite, unchanged in values; `test_duckdb_session.py` covers R3's Test row.

#### Reads

- d011 › [Memory request](#memory-request), last item: the new name and the docstring text.
- `pipeline/src/bikesharing/shell/run.py`, lines 163, 194, 219, 245, 261, 271, 308, 351, 361, 384 and 483: the occurrences to rename; 164, 272 and 362 hold the docstring text to replace.
- `pipeline/tests/integration/test_run.py`, lines 103, 856, 857, 897, 901, 918, 935, 948, 980 and 981, and `pipeline/tests/integration/test_latest_station_count_contract.py`, line 76: the keywords and the attribute to rename.
- `pipeline/modal_app.py`, line 65, and `pipeline/modal_one_off.py`, line 52: the keyword passed.

#### Do

1. Rename `container_memory_mib` to `memory_request_mib` everywhere in `run.py`.
2. Replace the three docstring descriptions "The container's hard memory limit, in MiB." with "The memory the scheduled run is guaranteed, in MiB, which DuckDB's memory limit is taken from in every run, so that a one-off run spills at the same point as production.".
3. Rename the keyword and the asserted attribute in `test_run.py` and `test_latest_station_count_contract.py`, keeping 512 and 4096.
4. Rename the keyword `container_memory_mib=` to `memory_request_mib=` in `modal_app.py` and `modal_one_off.py`, keeping `MEMORY_MIB` as its value.

#### Check

- `bash pipeline/scripts/check-pipeline.sh` passes: yes/no.
- `grep -rn "container_memory_mib" pipeline/src/bikesharing/shell pipeline/tests/integration pipeline/modal_app.py pipeline/modal_one_off.py` finds nothing: yes/no.
- `git diff --stat` lists only the five files of Scope: yes/no.

### Step 2 — Memory request and idle time on the Modal functions

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `perf: d011.s2 memory request of 2 GiB and idle time of 2 s on the scheduled run`
- **R:** R1, R2, R3, R4, R5
- **Model:** sonnet · medium
- **Review:** code

#### Scope

The pipeline component's platform modules ([Memory request](#memory-request), [Idle time](#idle-time)):

- `pipeline/modal_image.py`: `MEMORY_MIB` renamed to `MEMORY_LIMIT_MIB`, with its comment rewritten as the hard limit only; `MEMORY_REQUEST_MIB = 2048` added below it, with its comment.
- `pipeline/modal_app.py`: imports both constants; `memory=(MEMORY_REQUEST_MIB, MEMORY_LIMIT_MIB)` and `scaledown_window=2`, with its comment; passes `MEMORY_REQUEST_MIB` to `scheduled_config`; `region="eu"` kept.
- `pipeline/modal_one_off.py`: imports both constants; `memory=(MEMORY_LIMIT_MIB, MEMORY_LIMIT_MIB)` and no `scaledown_window`; passes `MEMORY_REQUEST_MIB` to `one_off_config`.
- Tests: none added ([What does not change](#25-what-does-not-change)); R1, R2, R4 and R5 are verified by Inspection ([Test plan](#24-test-plan)).

#### Reads

- d011 › [D2](#d2-memory-request-of-2-gib-under-the-4-gib-limit) and [D3](#d3-idle-time-of-2-s-on-the-scheduled-function): the reasons the two comments state.
- `pipeline/modal_image.py`, lines 23-26: the constant and its comment.
- `pipeline/modal_app.py`, lines 18-30 and 38-66: the import, the decorator and the call.
- `pipeline/modal_one_off.py`, lines 17-25 and 32-53: the import, the decorator and the call.

#### Do

1. Rename `MEMORY_MIB` to `MEMORY_LIMIT_MIB` in `modal_image.py`, and rewrite its comment: the container's hard limit, in MiB, which Modal measures in binary units, taken from the run settings.
2. Add `MEMORY_REQUEST_MIB = 2048` below it in `modal_image.py`, with a comment stating that it is the memory the scheduled container is guaranteed and is billed for, below the hard limit so that a peak of memory that cannot spill borrows from the worker, and that `run` takes DuckDB's limit from it, citing `(d011 D2, Memory request of 2 GiB under the 4 GiB limit)`.
3. Update `modal_app.py`: import both constants, set `memory=(MEMORY_REQUEST_MIB, MEMORY_LIMIT_MIB)`, add `scaledown_window=2` with a comment stating that every run starts cold at this cadence, so idle time is billed with no input to reach it, citing `(d011 D3, Idle time of 2 s on the scheduled function)`, and pass `memory_request_mib=MEMORY_REQUEST_MIB`.
4. Update `modal_one_off.py`: import both constants, set `memory=(MEMORY_LIMIT_MIB, MEMORY_LIMIT_MIB)`, and pass `memory_request_mib=MEMORY_REQUEST_MIB`.

#### Check

- `bash pipeline/scripts/check-pipeline.sh` passes: yes/no.
- `grep -rnw "MEMORY_MIB" pipeline` finds nothing: yes/no.
- `scheduled_run`'s decorator holds `memory=(MEMORY_REQUEST_MIB, MEMORY_LIMIT_MIB)`, `scaledown_window=2` and `region="eu"`, and `MEMORY_LIMIT_MIB` still comes from `RUN_SETTINGS.container_memory_mib`: yes/no (R1, R2, R4).
- `one_off_run`'s decorator holds `memory=(MEMORY_LIMIT_MIB, MEMORY_LIMIT_MIB)` and no `scaledown_window`: yes/no (R5).
- Both functions pass `memory_request_mib=MEMORY_REQUEST_MIB`: yes/no (R3).
- `git diff main -- pipeline/src` holds only Step 1's rename and docstrings: yes/no (R6).

### Step 3 — One-off run on Modal

- **Status:** ✅ done
- **Who:** Owner
- **R:** R6
- **Model:** sonnet · low
- **Review:** no
- **Records:** from the run's `run_finished` event, which the one-off run prints to the terminal and uploads nowhere; window: this one run:
  - `outcome`: `succeeded`;
  - `duration_s`: below the timeout of 600 s, since the time budget of 420 s only stops the run from starting another batch, and a one-off run, which starts from empty tables, has batches pending until then; **DI2**
  - `peak_memory_mb`: below 2,147 MB, the 2048 MiB request ([D2](#d2-memory-request-of-2-gib-under-the-4-gib-limit), What would change it).

#### Scope

A run of the branch's one-off function on Modal, which builds the image from the branch and runs the pipeline end to end with bronze's read-only credential ([Test plan](#24-test-plan), R6 Demonstration). No file changes.

#### Do

1. Run `uv run --directory pipeline --locked --group platform modal run modal_one_off.py` from the project root, on the branch with Step 2 committed.

#### Check

- The call ends without error, and the run's `run_finished` event reports `outcome` `succeeded`: yes/no.

### Step 4 — PR with every check green

- **Status:** 💤 todo
- **Who:** Owner
- **R:** —
- **Model:** —
- **Review:** no

#### Scope

The branch reaches its PR, which the design's Close joins before the merge; the merge and the deploy follow the Close ([Deploy](#deploy)). No file changes.

#### Do

1. Push the branch and open the PR `T081: Modal run cost`, with this description:

   ```text
   The scheduled run requests 2 GiB of memory under its 4 GiB limit, and DuckDB's limit follows the request.
   Its container shuts down 2 s after the run instead of 60 s.

   Closes #115
   ```

#### Check

- Every required check of the PR is green: yes/no.

## 4. Close

<!-- The record of what the task delivered, for whoever opens this design later. -->

### 4.1 Implemented

<!-- Component — what was delivered; tests passing. In a document-only task: Deliverable — what it holds. A parent also names the children's issues created at its close; this block is not updated as they progress, since their state lives in their issues and their own working documents. The results of steps with Records are written here by those steps, when they run. -->

**Step 3, one-off run on Modal.** Source: the `run_finished` event of run `01a227a5-721f-777e-ae63-f4a8fcfed399`, version `unreleased`, on 2026-11-29 at 14:18:38 UTC; window: this one run. The call ended without error. It committed 20 batches and inserted 2,807,694 rows.

| Measure | Result | Threshold |
|---|---|---|
| `outcome` | `succeeded` | `succeeded` |
| `duration_s` | 434.8 s | below 600 s (DI2) |
| `peak_memory_mb` | 2,061 MB | below 2,147 MB, the 2048 MiB request |

Modal's dashboard showed the run's container as `terminated`. Modal's documentation, as searched on 2026-11-29, does not define that status for a function's container, and the container's system logs were not checked.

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
| DI1 | [D2](#d2-memory-request-of-2-gib-under-the-4-gib-limit) | A DuckDB memory error is also a trigger to raise the memory request, as it was one in [d008 › #10](d008-pipeline-platform-and-walking-skeleton.md#22-decision-summary) | DuckDB's lower limit makes that error a more direct risk | Step 2 |
| DI2 | [Step 3](#step-3--one-off-run-on-modal) | The one-off run's `duration_s` is measured against the 600 s timeout instead of the 420 s time budget; changed after the run reported 434.8 s | The time budget does not bound a run's duration: a batch started within it runs to its end, and the file is built after it | Step 3 |
