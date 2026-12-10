# Spike: dbt model rows

- **Task:** T084
- **ADRs:** [ADR-0036](../decisions/0036-log-convention-across-components.md), [ADR-0053](../decisions/0053-monitoring-reads-metrics-from-recording-rules.md), [ADR-0054](../decisions/0054-monitoring-rules-bounded-by-window-and-cadence.md)
- **Code:** none; decided by analysis, with no run

## Status

- State: Concluded ✅
- Phase: [x] Questions · [x] Conclusion
- Started: — · Finished: 2026-12-10
- Current: —

## 1. Questions — what we need to know

### 1.1 Context

The pipeline runs about every 15 minutes and builds its tables with dbt. It reports each stage as a structured log event that goes to Grafana Cloud, where recording rules turn fields of those events into metrics that dashboards and alerts read ([s020 › D2](s020-grafana-monitoring-approach.md#d2-signals-come-from-the-events-through-recording-rules)). One of the pipeline's monitoring needs, "Rows per table follow their trend" ([s020 › D1](s020-grafana-monitoring-approach.md#d1-monitoring-needs-by-component-and-signal)), is still uncovered. The event that dbt's run writes for each model, `node_finished`, always carries `rows` null: `dbt-duckdb` reports no rows affected ([s017 › F9](s017-dbt-in-the-pipeline.md#f9-dbt-duckdb-reports-no-rows-affected)), and the Python code around dbt does not yet count them as s017 intended. As a result, the metric's recording rule and DSH4's panel were retired ([d012 › DI13](../designs/d012-metrics-based-monitoring.md#43-decisions-taken-during-implementation)). This spike decides which tables the need covers, where each one's count comes from, and how it reaches a recording rule and a panel in DSH4 Pipeline's Data row without adding load to the evaluation of the alerts; it also settles which fields `node_finished` keeps once rows are no longer expected from it. Every decision follows from the events the pipeline already writes, the monitoring ADRs and arithmetic, so the spike runs nothing. Its decisions feed the design that builds them.

### 1.2 Decided at framing

#### D1. Volume is monitored on the tables that leave the pipeline

The need "Rows per table follow their trend" is met on the tables the pipeline writes for others to read: `station_stock`, merged into the Delta lakehouse (silver), and `latest_station_count`, written as the published file (gold). This follows data observability's volume pillar, whose monitors watch each table a system persists or publishes, not each step that builds it. A loss of rows between steps is already caught by the data quality rules, which alert (`rule_checked`, ALR1 and ALR2).

The intermediate and audit models are left out:

| Model | Kind | Why its rows are not monitored |
|---|---|---|
| `stg_bicing__station_status`, `stg_ambici__station_status` | View over bronze | An internal step; counting it runs the view again and reads bronze from R2 a second time |
| `capture_volume`, `schema_drift` | Audit view | Its row count has no trend to follow; its findings reach the log as their own events |

Rejected: a count per dbt model, which [s017 › P4](s017-dbt-in-the-pipeline.md#55-production-inputs) planned on the scratch tables. It locates a loss step by step, which the data quality rules already do, it costs a second read of bronze for the staging views, and two of its six counts carry no meaning. A new table that leaves the pipeline, such as a further gold table, joins this decision with its own count.

#### D2. Two shared volume measures, one per kind of table

A table's volume is followed by one of two measures, chosen by what its row count means, and each measure is shared by every table of its kind. This follows Prometheus's naming practice: one metric holds one meaning, and what varies within it, here the table, is a label.

| Measure | Kind of table | Meaning | Today |
|---|---|---|---|
| Rows added per run | Grows with each run, written by a MERGE into Delta | How much new data arrived | `station_stock` |
| Rows published | Replaced whole on each run, written as a published file | How large the published snapshot is | `latest_station_count` |

Each measure has one event that carries the table as a label and its row count, one recording rule that writes one series per table, and one panel in DSH4 Pipeline's Data row with one line per table, one point per run. A table a later slice adds emits the event of its kind and shows on its panel with no new rule or panel, so monitoring stays at two rules and two panels however many tables the pipeline writes; e.g. the quarantine table T060.5 plans grows with each run and joins rows added per run. Today the counts exist in other shapes: `batch_committed` carries `rows_inserted` with no table, and `file_built` carries `stations`; the design that builds this names the events, their fields and the label, and how each write emits the event of its kind, on [ADR-0052](../decisions/0052-delta-maintenance-and-access-pattern.md)'s single module for Delta and the event registry's checks.

Rejected:

- **One rule and one panel per table:** each slice would add monitoring by hand, and a table could ship without it.
- **One measure for both kinds:** rows added and rows published share a unit but not a meaning, so one line could fall because less data arrived or because fewer stations were published, and the panel could not tell which.

#### D3. The volume measures have no alert, and REC7 stays

- **No alert:** an alert on volume needs a threshold per table or weeks of history, beyond the 14 days metrics are kept, and its likely causes are alerted already ([s020 › D4](s020-grafana-monitoring-approach.md#d4-a-technique-per-need)). The panels are read for diagnosis. An alert added later follows [ADR-0054](../decisions/0054-monitoring-rules-bounded-by-window-and-cadence.md)'s limits and reads these series, not the logs.
- **Cost:** each of the two rules reads only the pipeline's stream over its last 5 min, every 5 min, as the pipeline's other rules do, so each log line is read once more per rule ([ADR-0053](../decisions/0053-monitoring-reads-metrics-from-recording-rules.md)). They write one series per table. With no alert reading them, ADR-0054 adds no series reads; a dashboard view is outside its scope. Two rules more stay well within the stack's limit of 35 rule groups of 20 rules ([Grafana Cloud › Free tier](../sources/grafana-cloud.md#free-tier)).
- **REC7 stays:** "Rows per run follow their trend" is a need of its own in [s020 › D1](s020-grafana-monitoring-approach.md#d1-monitoring-needs-by-component-and-signal), the run's total, which REC7 and DSH4's Rows per run panel already cover ([d012 › D14](../designs/d012-metrics-based-monitoring.md#d14-dsh4-pipeline-shows-its-runs-its-maintenance-and-its-data)). It matches rows added per run while `station_stock` is the only table that grows, and departs from it once a slice adds another. **→ [d014 › D2](../designs/d014-pipeline-volume-and-rule-failures.md#d2-rec7-is-retired-replaced-by-rows-added-per-run)**

With D2, D3 and D4, DSH4's Data row covers each of the pipeline's data needs in s020 › D1: the rules of severity error and warn (ALR1, ALR2, Failing rules and batches), rows per table (D2) and rows per run (REC7).

#### D4. `node_finished` records a node's run, and `rule_checked` its failing rows

`node_finished` keeps `node`, `status` and `duration_s`, and loses `rows` and `num_failures`. Each event then serves one purpose: `node_finished` records how each dbt node ran, and `rule_checked` gives each data quality rule's verdict ([ADR-0042](../decisions/0042-data-quality-classes-and-severity.md)), with its failing rows in `failures`.

- **`rows`:** after D1 no producer will ever fill it, and a field that is always null leaves the event registry, the source of truth for what rules may read, promising a value that never comes. No rule reads it, since REC8 is retired.
- **`num_failures`:** it repeats `rule_checked.failures`, which the shell builds from the same dbt result. REC9 moves to `rule_checked.failures`, by `rule`, and keeps its series name. It then covers every data quality rule the pipeline checks, those the shell checks in Python included, instead of the dbt tests only, and its label is the rule's ID (`DQR1`), as ALR1 and ALR2 name it, instead of dbt's node ID with its hash. DSH4's Failing rows per test panel becomes Failing rows per rule. A changed label starts new series, so REC9's history by `node` ends with the change and expires with the metrics' 14 days.
- **Every rule checked emits `rule_checked`:** of the rules in [data-quality.md](../data-quality.md#runtime-rules), those checked today are DQR1, DQR11, DQR12 and DQR13 as dbt tests named after their rule, which the shell turns into `rule_checked`, and DQR2 and DQR14 as checks in Python that emit it themselves. DQR3 to DQR10 belong to tables later slices build. A rule checked as a dbt test named after it reaches REC9 with no further code; a rule checked in Python emits `rule_checked` itself, as DQR2 and DQR14 do.

The two panels of DSH4's Data row that read data quality rules stay, since they answer different questions: Failing rules and batches (REC4) shows which rules failed and how often, with ALR1's and ALR2's states, the failed batches, invalid files, and rules in `error`, which have no row count; Failing rows per rule (REC9) shows how many rows each failure held, which tells a few odd stations from a broken feed.

Rejected: keeping `num_failures` on `node_finished`. It leaves REC9 unchanged, but keeps one fact in two events and leaves the rules the shell checks without a row count on any panel.

### 1.3 Questions

Main question: how does the pipeline's monitoring cover its data, today and as later slices add to it?

It breaks into three parts, each answered at framing:

- How is the volume of each table followed? (D1, D2, D3)
- Where do the failing rows of every data quality rule come from? (D4)
- How do the tables and rules a later slice adds reach the monitoring with no new rule or panel? (D2, D4)

No part needs a run: each decision rests on the events the pipeline already writes, the monitoring ADRs and arithmetic.

## 2. Conclusion

Observed window: none; the spike ran nothing. Its facts come from the pipeline's code and event registry, d012's backtest of 2026-12-02 and the Grafana Cloud source card.

### 2.1 Verdict

The monitoring covers the pipeline's data from the events it already writes, with no count added to the run and no load added to the alerts. Volume is followed by two measures shared by kind of table, rows added per run and rows published, each with one event labelled by table, one recording rule and one panel in DSH4's Data row, with no alert, while REC7 keeps the run's total (D1 to D3); the failing rows of every data quality rule come from `rule_checked`, by rule, and `node_finished` records only each node's run (D4). The tables and rules later slices add, such as T060.5's quarantine table, reach the monitoring with no new rule or panel.

### 2.2 Not verified

- **Failing rows of a rule in `error`** — the shell writes `failures` 0 for a rule it could not evaluate, so Failing rows per rule would show 0 where the count is unknown — the panel is read together with Failing rules and batches, which shows the `error` status; the design decides whether REC9 leaves those events out.

### 2.3 Records

| Output | From | Destination | Commit |
|---|---|---|---|
| Change link: the shell no longer counts each model's rows | D1 | [s017 › P4](s017-dbt-in-the-pipeline.md#55-production-inputs), ending with `**→ …**` to this spike | Done |
| Change links: the need "Rows per table follow their trend" is met per table by two shared measures, and failing rows come from `rule_checked` | D1, D2, D4 | [s020 › D1](s020-grafana-monitoring-approach.md#d1-monitoring-needs-by-component-and-signal) and [D4](s020-grafana-monitoring-approach.md#d4-a-technique-per-need), each ending with `**→ …**` to this spike | Done |
| Change links: REC8 is not restored and two shared rules take its place, REC9 reads `rule_checked` by `rule`, and DSH4's Data row gains the two volume panels and Failing rows per rule | D2, D4 | [d012 › D4](../designs/d012-metrics-based-monitoring.md#d4-one-event-counter-per-component-and-one-rule-per-measure), [D14](../designs/d012-metrics-based-monitoring.md#d14-dsh4-pipeline-shows-its-runs-its-maintenance-and-its-data) and DI13 in [4.3 Decisions taken during implementation](../designs/d012-metrics-based-monitoring.md#43-decisions-taken-during-implementation), each ending with `**→ …**` to this spike | Done |
| T084's issue: its title and body restated to this spike's decisions, effort 5, and the `monitoring` label | D1 to D4 | GitHub issue #129 | Done |
