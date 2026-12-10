<!--
Spike doc template. A spike is a time-boxed investigation of one task: it reaches the decisions a task needs, by analysis where possible and with evidence only where an unknown would change the choice. Its output is knowledge (decisions, answers, a verdict, inputs for designs and ADRs); its code is throwaway and lives in spikes/<name>/.
Blocks: Questions (what we need to know), Method (how we find out), Steps, Findings (filled during execution), Conclusion (filled after the last step).
Sections marked Optional are kept only when they apply.
-->

# Spike: dbt model rows

- **Task:** T084
- **ADRs:** [ADR-0036](../decisions/0036-log-convention-across-components.md), [ADR-0053](../decisions/0053-monitoring-reads-metrics-from-recording-rules.md), [ADR-0054](../decisions/0054-monitoring-rules-bounded-by-window-and-cadence.md)
- **Code:** `spikes/dbt-model-rows/`

## Status

<!-- State: Draft 📝 · Ready 🎬 · Running 🔄 · Concluded ✅.
Phase: the blocks and the review completed.
Started / Finished: UTC dates of the first step executed and of the Conclusion.
Current: where work resumes, with only the context the next session needs: the step being executed, or the section of the report; — when concluded. -->

- State: Draft 📝
- Phase: [ ] Questions · [ ] Method · [ ] Steps · [ ] Steps review · [ ] Conclusion
- Started: — · Finished: —
- Current: —

## 1. Questions — what we need to know

### 1.1 Context

<!-- 2–4 sentences: the decisions this spike takes, which of them depend on evidence and why, and the spikes or designs it builds on. -->

The pipeline runs about every 15 minutes and builds its tables with dbt. It reports each stage as a structured log event that goes to Grafana Cloud, where recording rules turn fields of those events into metrics that dashboards and alerts read ([s020 › D2](s020-grafana-monitoring-approach.md#d2-signals-come-from-the-events-through-recording-rules)). One of the pipeline's monitoring needs, "Rows per table follow their trend" ([s020 › D1](s020-grafana-monitoring-approach.md#d1-monitoring-needs-by-component-and-signal)), is still uncovered. The event that dbt's run writes for each model, `node_finished`, always carries `rows` null: `dbt-duckdb` reports no rows affected ([s017 › F9](s017-dbt-in-the-pipeline.md#f9-dbt-duckdb-reports-no-rows-affected)), and the Python code around dbt does not yet count them as s017 intended. As a result, the metric's recording rule and DSH4's panel were retired ([d012 › DI13](../designs/d012-metrics-based-monitoring.md#43-decisions-taken-during-implementation)). This spike decides which tables the need covers, where each one's count comes from, and how it reaches a recording rule and a panel in DSH4 Pipeline's Data row without adding load to the evaluation of the alerts; it also settles which fields `node_finished` keeps once rows are no longer expected from it. Every decision follows from the events the pipeline already writes, the monitoring ADRs and arithmetic, so the spike runs nothing. Its decisions feed the design that builds them.

### 1.2 Decided at framing

<!-- In this order, so the reader finds what matters first:
1. The decision and why, in one short paragraph. If it depends on a Q, name it and what happens if its Gate fails.
2. What would change it, and what would not, each with the action to take. Only when a later event could reopen it.
3. The options rejected and how robust the result is.
4. The evaluation behind it: the table or weighted matrix (needs, cuts, anchors and scores) if one was used. A security decision lists its threats in a table: `| # | Threat (STRIDE) | Impact | Control | Requirement |`, with IDs `TH1`, `TH2`… per document. -->

#### D1. Volume is monitored on the tables that leave the pipeline

The need "Rows per table follow their trend" is met on the tables the pipeline writes for others to read: `station_stock`, merged into the Delta lakehouse (silver), and `latest_station_count`, written as the published file (gold). This follows data observability's volume pillar, whose monitors watch each table a system persists or publishes, not each step that builds it. A loss of rows between steps is already caught by the data quality rules, which alert (`rule_checked`, ALR1 and ALR2).

The intermediate and audit models are left out:

| Model | Kind | Why its rows are not monitored |
|---|---|---|
| `stg_bicing__station_status`, `stg_ambici__station_status` | View over bronze | An internal step; counting it runs the view again and reads bronze from R2 a second time |
| `capture_volume`, `schema_drift` | Audit view | Its row count has no trend to follow; its findings reach the log as their own events |

Rejected: a count per dbt model, which [s017 › P4](s017-dbt-in-the-pipeline.md#55-production-inputs) planned on the scratch tables. It locates a loss step by step, which the data quality rules already do, it costs a second read of bronze for the staging views, and two of its six counts carry no meaning. A new table that leaves the pipeline, such as a further gold table, joins this decision with its own count.

#### D2. Silver's volume stays on REC7

`station_stock`'s volume is already covered: each run's `run_finished` event carries `rows_inserted`, the rows its MERGE added to the Delta table, which REC7 writes as a series and DSH4's Rows per run panel shows, one point per run ([d012 › D4, D14](../designs/d012-metrics-based-monitoring.md#d14-dsh4-pipeline-shows-its-runs-its-maintenance-and-its-data)). REC7 passed its backtest against a day of logs (d012 Step 21: 96 runs, 12,544 rows). Nothing changes for silver.

#### D3. Gold's volume takes a new recording rule and a panel, with no alert

`latest_station_count`'s rows are the stations in the published file, which the `file_built` event already carries as `stations`, with no rule or panel reading it. A new recording rule writes that field as a series, and a panel in DSH4 Pipeline's Data row shows it, one point per run, beside Rows per run. Its rule ID is the next free one, since REC8 is retired and not reused; the design that builds it names the rule, its series and its panel.

- **A rule of its own, not REC7:** a recording rule reads one numeric field of one event and writes one metric ([d012 › D4](../designs/d012-metrics-based-monitoring.md#d4-one-event-counter-per-component-and-one-rule-per-measure), R10). Silver and gold come from different events and fields, so one rule for both would join two queries and relabel them, against one rule per measure.
- **No alert:** an alert on volume needs a threshold per table or weeks of history, beyond the 14 days metrics are kept, and its likely causes are alerted already ([s020 › D4](s020-grafana-monitoring-approach.md#d4-a-technique-per-need)). The panel is read for diagnosis.
- **Cost:** the rule reads only the pipeline's stream over its last 5 min, every 5 min, as the pipeline's other rules do, so each log line is read once more ([ADR-0053](../decisions/0053-monitoring-reads-metrics-from-recording-rules.md)). It writes one series. With no alert reading the series, [ADR-0054](../decisions/0054-monitoring-rules-bounded-by-window-and-cadence.md) adds no series reads; a dashboard view is outside its scope. One rule more stays well within the stack's limit of 35 rule groups of 20 rules ([Grafana Cloud › Free tier](../sources/grafana-cloud.md#free-tier)).

An alert on gold's volume, if one is wanted later, follows ADR-0054's limits and reads this series, not the logs.

#### D4. `node_finished` records a node's run, and `rule_checked` its failing rows

`node_finished` keeps `node`, `status` and `duration_s`, and loses `rows` and `num_failures`. Each event then serves one purpose: `node_finished` records how each dbt node ran, and `rule_checked` gives each data quality rule's verdict ([ADR-0042](../decisions/0042-data-quality-classes-and-severity.md)), with its failing rows in `failures`.

- **`rows`:** after D1 no producer will ever fill it, and a field that is always null leaves the event registry, the source of truth for what rules may read, promising a value that never comes. No rule reads it, since REC8 is retired.
- **`num_failures`:** it repeats `rule_checked.failures`, which the shell builds from the same dbt result. REC9 moves to `rule_checked.failures`, by `rule`, and keeps its series name. It then covers every data quality rule the pipeline checks, those the shell checks in Python included, instead of the dbt tests only, and its label is the rule's ID (`DQR1`), as ALR1 and ALR2 name it, instead of dbt's node ID with its hash. DSH4's Failing rows per test panel becomes Failing rows per rule. A changed label starts new series, so REC9's history by `node` ends with the change and expires with the metrics' 14 days.

The two panels of DSH4's Data row that read data quality rules stay, since they answer different questions: Failing rules and batches (REC4) shows which rules failed and how often, with ALR1's and ALR2's states, the failed batches, invalid files, and rules in `error`, which have no row count; Failing rows per rule (REC9) shows how many rows each failure held, which tells a few odd stations from a broken feed.

Rejected: keeping `num_failures` on `node_finished`. It leaves REC9 unchanged, but keeps one fact in two events and leaves the rules the shell checks without a row count on any panel.

### 1.3 Questions

<!-- The main question, answered by the Verdict. Then Q1..Qn, each answerable with evidence.
"Observe only": things to note during the run with no dedicated effort. -->

Main question: `<one sentence>`

- **Q1.** `<question>`
- **Observe only:** `<item>`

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
| | |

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

<!-- It logs decisions about the method, before and during the run, including changes of course. Oldest first.
Entries follow .claude/rules/docs/decision-log.md (log only, change links).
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
