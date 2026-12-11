# Design: Metrics-based monitoring on Grafana Cloud

- **Task:** T078.2
- **Kind:** build
- **ADRs:** [ADR-0013](../decisions/0013-github-flow-with-rebase-merge.md), [ADR-0044](../decisions/0044-deployments-tagged-with-their-commit.md), [ADR-0051](../decisions/0051-monitoring-configuration-as-code.md), [ADR-0053](../decisions/0053-monitoring-reads-metrics-from-recording-rules.md)
- **New ADRs from this doc:** [ADR-0054](../decisions/0054-monitoring-rules-bounded-by-window-and-cadence.md)

## Status

- State: In progress 🔄
- Phase: [x] Spec · [x] Plan · [x] Plan review · [x] Steps · [x] Steps review
- Current: Review
  - Every step is ✅; next, the Review session. The PR of Step 49's record carries `Closes #106`.

## 1. Spec — what and why

### 1.1 Context

The project runs capture, the pipeline and the public page in production, over storage on Cloudflare R2, and monitors them on the Grafana Cloud Free tier ([d009](d009-monitoring.md)). Its alerts query the log events directly. The owner needs one point of control for the whole project: being alerted automatically when any parameter or behaviour leaves its expected range, and following how the project's metrics evolve as they happen, in an interface that is friendly and useful. [s020](../spikes/s020-grafana-monitoring-approach.md) decided how to monitor through metrics derived from those events. This design builds it. Together with the catalog of metric definitions in [`docs/observability.md`](../observability.md), it completes the project's observability, and as a portfolio project it shows that approach whole and done to a professional standard.

### 1.2 Decided at framing

#### D1. The catalog says what each artefact is, this Spec its values

Each fact about a monitoring artefact has one place, following a single source of truth and the project's rule of linking instead of copying, as `docs/lakehouse.md` already does for the tables ([d010 › Table settings and catalog](d010-delta-maintenance-and-access.md#table-settings-and-catalog)):

- **The catalog,** [`docs/observability.md`](../observability.md), says what each recording rule, dashboard and alert is: its ID, its summary, what it reads or computes, its urgency and its links. It never holds a value of an artefact's definition: no expression, threshold, window or panel layout, which Terraform holds. It does hold the operational content the owner acts on, which no artefact defines: a runbook's queries to check its alert (D8), the steps to measure a baseline again (D5) and the SQL query of the error budget left in the month. Its alert rows already follow this, since a summary names the kind of failure and never the text of the rule. A value the catalog holds today, such as ALR6's burn rates and windows, leaves it in the slice that rebuilds its alert.
- **This Spec** holds the decisions, with each artefact's values and their reasons, and cites each artefact by its ID; it never copies a catalog entry.
- **Terraform** in `monitoring/` holds the values, derived from this Spec.

The ID and its one-line summary are the only text in both places, since they are what cites the artefact. Each slice writes its catalog entries in the same commit as its artefacts ([s020 › D7](../spikes/s020-grafana-monitoring-approach.md#d7-one-design-built-in-vertical-slices)).

This holds only if the catalog shows the whole monitoring system at a glance, with its sources easy to find; its form is D2.

#### D2. The catalog opens with a map by component, then one section per kind of artefact

The catalog follows the form of a reference document (Diátaxis): a map at the top shows what exists and where, and one section per kind of artefact holds its entries, each kind in one table. The reader sees at once what monitors each component, and finds every artefact of one kind, shared ones included (e.g. ALR8, ALR13), in one place. Its sections, in order:

1. **Opening:** what the catalog holds and what for, in two lines.
2. **At a glance:** a Mermaid diagram of the signal's path (event, recording rule, dashboard panel or alert, notification), then one table with a row per component and a column per kind of artefact (events, recording rules, dashboards, alerts, checks), each cell linking to its entries.
3. **Sources:** the event registry and its schema, under their own heading.
4. **How to read the catalog,** with its worked example.
5. **Events:** the common fields, actionable events, and level and field names.
6. **Recording rules** (REC).
7. **Dashboards** (DSH).
8. **Alerts** (ALR), including the error budget alerts, then one runbook entry per alert in force (D8).
9. **Checks:** the heartbeat checks.
10. **Notifications:** their layout.

The minutes given to the provider, today a query in Grafana's Explore, are replaced by DSH1's panel (D11), so their section gives way to its entry under Dashboards.

Rejected: one section per component holding all its artefacts, which reads one component whole but spreads the shared artefacts and makes a search for every alert walk every section.

#### D3. CI keeps the catalog in step with the code

Two checks keep the catalog from drifting, following d010's check of `docs/lakehouse.md` and the pattern of generated reference documentation checked in CI:

- **Artefact IDs:** a check compares the REC, DSH and ALR IDs of the catalog with the IDs that start the titles of the artefacts in Terraform ([s020 › P4](../spikes/s020-grafana-monitoring-approach.md#23-production-inputs)). An artefact with no entry, or an entry with no artefact, fails the PR. A retired alert keeps its row, marked retired, and has no artefact.
- **Events:** a script renders the registry as a Markdown table in the catalog's Events section, and a check fails the PR when the table differs from the registry. The events can be read in the catalog while the registry stays their only source.

Rejected: checking the IDs only, which saves the script but leaves the events readable only in the registry's JSON.

#### D4. One event counter per component, and one rule per measure

The recording rules follow Prometheus's practice of few metrics with labels: every alert and panel filters the series it needs, so a new reader of an event already counted adds no rule. Each rule reads every log line of the streams it selects ([s020 › D6](../spikes/s020-grafana-monitoring-approach.md#d6-alerts-and-panels-never-read-logs)), so fewer rules query less.

- **Event counter:** one rule per component counts its events per interval, grouped by `event`, `version` and the labels its readers filter on. One series is one combination of labels.
- **Measures:** one rule per numeric field that a panel or an alert reads, such as `run_finished`'s `duration_s`, grouped by the labels its readers need.
- **Interval:** each rule evaluates every minute for capture, its cadence, and every 5 min for the pipeline, at most half its cadence, so that a window holds the end of one run at most, with the offset that covers its component's late events ([s020 › D2](../spikes/s020-grafana-monitoring-approach.md#d2-signals-come-from-the-events-through-recording-rules)): no shorter than the longest a pass or a run can last plus the copy's delivery, so an event sent when its pass or run ends is in Loki before the rule reads its interval. A slow pass is often a failing one, so a shorter offset would lose the very minutes ALR6 counts. **#4** The interval does not change the cost, since each evaluation reads only its own interval. **DI15**
- **Aggregation:** an evaluation writes one value per series. At these cadences an interval holds one event per series, so the value is the event's; when it holds more, as in a catch-up run, the rule keeps the largest for a measure and the sum for a count. Aggregates over longer windows, such as a day's p95, are computed by the panel or alert that reads the series; an alert over a window longer than 1 h reads a series with a step of 5 min or more, such as REC17's, and evaluates no more often than that step ([ADR-0054](../decisions/0054-monitoring-rules-bounded-by-window-and-cadence.md)). **DI28**

Rejected: one rule per alert or panel, which keeps each reader's expression trivial but needs about three times the rules and their query cost, and a new rule for every new signal.

Capture's rules come from its needs in [s020 › D4](../spikes/s020-grafana-monitoring-approach.md#d4-a-technique-per-need): every need but two asks which events arrived in a minute and with which traits, so one counter covers them; the provider's latency and the response size each ask for a value, so each takes a measure. They evaluate every minute.

| REC | Computes, per minute | Events | Labels | Read by |
|---|---|---|---|---|
| REC1 | Capture's events per feed, by type and outcome | Every event of capture | `event`, `system`, `feed`, `error_type`, `write_attempts`, `unknown_feeds`, `version` | REC17, ALR11 (an `error_type` outside DQM11), ALR10 (a non-empty `unknown_feeds`), ALR8 (capture's silence); the panels of the provider's minutes (DQM11) and of retries (`fetch_retried`, `write_attempts` over 1); deployment annotations (`version`) |
| REC2 | The provider's response time, `latency_ms` | `feed_captured`, `feed_failed`, `index_refreshed`, `index_rejected` | `system`, `feed` | The provider's latency panel |
| REC3 | The response size, `bytes` | `feed_captured`, `index_refreshed` | `system`, `feed` | The response size panel |

REC17 sums REC1 over 5 min, every 5 min, by `event`, `system`, `feed` and `error_type`, the labels its readers filter on: ALR6 and ALR15 (clean and failed minutes), and their panels on DSH2. It reads a series, not logs, so it adds no logs query, and each of REC1's samples is read once. **DI28**

A label takes only values from a small set, so the series stay few: REC1 has at most about 200, against the Free tier's 10k active series, and an `error`'s text is never a label. `unknown_feeds` is empty in almost every minute; whether it reaches Loki as text or as a list is checked by slice 3's backtest ([s020 › P2](../spikes/s020-grafana-monitoring-approach.md#23-production-inputs)).

The pipeline's rules come from its needs in the same way: the needs that ask which events a run wrote, and with which outcome, read one counter, and each numeric field that a need reads takes a measure. A measure reads its field in every event that carries it, told apart by `event`, so the run's, each dbt node's and each maintenance task's `duration_s` share one rule. They evaluate every 5 min.

| REC | Computes, per 5 min | Events | Labels | Read by |
|---|---|---|---|---|
| REC4 | The pipeline's events, by type and outcome | Every event of the pipeline | `event`, `outcome`, `rule`, `rule_severity`, `status`, `system`, `change`, `table`, `task`, `version` | The run success panel (`run_finished`'s `outcome`); ALR1 (`batch_failed`, `file_invalid`, `rule_checked` with `status` fail or error), ALR2 (`rule_checked` with `status` warn, `schema_drift_field`), ALR3 (`page_deploy_failed`), ALR16 (`maintenance_failed`), ALR8 (the pipeline's silence); ALR20 and the operations per run panel (`run_finished`); the deployments panel (`page_deployed`, `page_deploy_failed`); the stage drained panel; deployment annotations (`version`) |
| REC5 | Duration, `duration_s` | `run_finished`, `node_finished`, `table_compacted`, `table_vacuumed`, `retention_applied`, `log_cleaned` | `event`, `node`, `table` | ALR7 and ALR19 (the run's time), the panels of run time, dbt node time and maintenance time |
| REC6 | Peak memory, `peak_memory_mb` | `run_finished` | — | ALR7 (the run's memory), ALR21, the memory panel |
| REC7 | Rows inserted, `rows_inserted` | `run_finished` | — | The rows per run panel |
| REC9 | Failing rows per rule, `num_failures` | `node_finished` | `node` | The failing rows panel, read when ALR1 or ALR2 fires |
| REC10 | Pending objects per system, each system's `pending` | `objects_discovered` | `system` | The discovery panel |
| REC11 | Files removed, `files_removed` | `table_compacted` | `table` | The compaction panel |
| REC12 | Files added, `files_added` | `table_compacted` | `table` | The compaction panel |
| REC13 | Files deleted, `files_deleted` | `table_vacuumed` | `table` | The vacuum panel |
| REC14 | Partitions deleted, `partitions_deleted` | `retention_applied` | `table` | The retention panel |
| REC15 | Rows deleted, `rows_deleted` | `retention_applied` | `table` | The retention panel |
| REC16 | The page deployment's peak memory, `deploy_peak_memory_mb` | `page_deployed` | — | ALR21, the memory panel |

A Grafana recording rule writes one metric, so `node_finished`'s two series take two rules (REC5, REC9), not one. REC8, rows per dbt model, is retired: `node_finished` carries no rows (s017 F9) until T084. **DI13** `objects_discovered` holds one object per system instead of a `system` field, so REC10 reads each system's `pending` and labels it with its system, still one rule. The pipeline's rules read only its stream, which holds far fewer lines than capture's, so they query less than the ten rules over every line that [s020 › D6](../spikes/s020-grafana-monitoring-approach.md#d6-alerts-and-panels-never-read-logs) estimates. **refines [s020 › D4](../spikes/s020-grafana-monitoring-approach.md#d4-a-technique-per-need)** **#1** **→ [s021 › D2, D4](../spikes/s021-dbt-model-rows.md#12-decided-at-framing)**

#### D5. Each alert reads a series, with its threshold of today

Each alert takes the action that [s020 › D5](../spikes/s020-grafana-monitoring-approach.md#d5-the-alerts-reconciled-with-the-needs) set for it. A rebuilt alert keeps its meaning and its threshold, already a named local in `monitoring/locals.tf`, and changes only what it reads: a series of D4 instead of logs.

| ALR | Action | Reads | Fires when |
|---|---|---|---|
| ALR1 | Rebuilt | REC4: `batch_failed`, `file_invalid`, and `rule_checked` with `status` fail or error, the statuses it writes at level error **DI17** | any is counted |
| ALR2 | Rebuilt | REC4: `rule_checked` with `status` warn, the status it writes at level warn, and `schema_drift_field` **DI17** | any is counted |
| ALR3 | Rebuilt | REC4: `page_deploy_failed` | any is counted |
| ALR4 | Kept | Synthetic Monitoring | as today |
| ALR5 | Retired | — | — |
| ALR6 | Rebuilt **DI28** | REC17 | as today, the multiwindow, multi-burn-rate alert of [Error budget alerts](../observability.md#error-budget-alerts): a page at a burn rate of 14.4 over 1 h and 30 min, or of 6 over 6 h and 30 min; a ticket at 1 over 3 d and 6 h; a level fires when both its windows exceed its burn rate **DI33** |
| ALR7 | Rebuilt | REC5 (the run's `duration_s`), REC6 | as today: `alr7_duration_s` and `alr7_memory_mb`, 80% of each limit |
| ALR8 | Rebuilt | REC1 and REC4: no series for its component | as today: `alr8_capture_silent_s`, `alr8_pipeline_silent_s` |
| ALR9 | Retired | — | — |
| ALR10 | Rebuilt | REC1: `index_refreshed` with a non-empty `unknown_feeds` | any is counted |
| ALR11 | Rebuilt | REC1: an `error_type` that DQM11 does not classify | any is counted |
| ALR12 | Kept | The watchdog | as today |
| ALR13 | Kept, and extended | `grafanacloud-usage` | as today for logs and check executions; and 80% of the logs query allowance, of the metrics query allowance and of the 10k active series **DI22** |
| ALR14 | Retired | — | — |
| ALR15 | Rebuilt **DI28** | REC17 | as today: `alr15_minutes_given_to_capture` over `alr15_window` |
| ALR16 | New | REC4: `table_vacuumed`, per `table` | none is counted over 50 h (D6) |
| ALR17 | New, ticket | Infinity: capture's Workers invocations | any invocation cut off for CPU; or, over a day, CPU time's p50 above 8 ms (80% of the 10 ms limit) or the mean subrequests per invocation above 40 (80% of 50) **DI18** **DI19** |
| ALR18 | New, ticket | Infinity: R2's Class A and Class B operations and storage, summed over the account's buckets | the last 30 days' use exceeds R2's free tier for a month |
| ALR19 | New, ticket | REC5 (the run's `duration_s`) | over 24 h, the runs' p90 above 70 s |
| ALR20 | New, ticket | Infinity: `bikesharing-lakehouse`'s operations; REC4: the runs (`run_finished`) | over 24 h, the mean per run above 450 Class B or 45 Class A operations |
| ALR21 | New, ticket | REC6, REC16 | a run's `peak_memory_mb` or a deployment's `deploy_peak_memory_mb` above 1,718 MB, 80% of the memory request (D7) |
| ALR22 | New, ticket | `grafanacloud-usage`: failed rule evaluations | evaluations keep failing for 30 min (D22) |

Each alert evaluates as [ADR-0054](../decisions/0054-monitoring-rules-bounded-by-window-and-cadence.md) sets: ALR6's page levels and ALR8's pipeline rule every 30 min; ALR6's ticket level and ALR16 every 6 h; ALR19 and ALR20 every hour; ALR15 once a day. **DI32**

The thresholds that are not today's:

- **ALR13** gains the logs query allowance, the metrics query allowance and the active series.
  - Why: the recording rules spend the logs queries and the active series, and the alerts and dashboards, DSH8's visitors among them, spend the metrics queries ([Grafana Cloud › Free tier](../sources/grafana-cloud.md#free-tier)); [s020 › D6](../spikes/s020-grafana-monitoring-approach.md#d6-alerts-and-panels-never-read-logs) rests on ALR13 warning before any runs out, in place of a usage budget kept by hand.
  - Margin: 80%, the one ALR13 already uses.
- **ALR17** pairs a signal of harm with an early one, since Cloudflare does not document the statistic its CPU limit is enforced on. **refines [s020 › D4](../spikes/s020-grafana-monitoring-approach.md#d4-a-technique-per-need)**
  - Limits on the Free plan: 10 ms of CPU per Cron Trigger invocation, with infrequent overruns tolerated and an invocation cut off only when they are consistent; 50 subrequests per invocation ([Workers limits](https://developers.cloudflare.com/workers/platform/limits/), read on 2026-11-29).
  - Harm: a cut-off invocation, the one outcome the limit is known to produce.
  - Early signal: CPU time's p50, since passes with a static feed sit above 10 ms by design ([d004](d004-bronze-data-capture.md)) and keep p90 and p99 above it.
  - Measured in Cloudflare's dashboard on 2026-11-29: p50 of 6.85 ms over 24 h, the window ALR17 reads; over 7 days, p50 7.3 ms, p90 10.91 ms, p99 15.11 ms, p999 17.53 ms.
  - Margin: small, so a shift of CPU time on Cloudflare's side, as [d004](d004-bronze-data-capture.md) observed, can fire it; that is the warning it exists for.
  - A cut-off invocation has the status `exceededCpu` in the GraphQL Analytics API ([Workers limits](https://developers.cloudflare.com/workers/platform/limits/), read on 2026-12-03). The memory limit is not watched: a pass uses about 2 MB of its 128 MB. **DI19**
  - Rejected: alerting only on cut-off invocations, which warns only once a minute is lost, which ALR6 already counts.
- **ALR18** follows SRE's alert on resource exhaustion over a sliding window: it warns, while there is time to act, when the recent pace would spend a month's free tier. **#5**
  - Pace: each measure's use over the last 30 days, Class A and Class B operations summed and storage averaged in GB-month, against R2's free tier of 10 GB-month of storage, 1M Class A and 10M Class B operations ([Cloudflare › R2](../sources/cloudflare.md)); use beyond it is billed.
  - Window: 30 days, a month's length within R2's query limit of 31 days ([Cloudflare › R2: metrics](../sources/cloudflare.md#r2-metrics)); an alert's query takes only a fixed relative range, so it cannot start on the month's first day ([Grafana Cloud › Alerting](../sources/grafana-cloud.md#alerting)).
  - Differs from the bill: after a month's change, the window still holds days of the month before, so it can fire for a pace the new month's bill has not reached; it errs toward warning.
  - Rejected: the calendar month's use projected to its end, which follows the bill but needs the current time in Infinity's parser, a function whose format is not documented, and leaves the month's first days unwatched; and firing at 80% of the month's use, as ALR13 does, which at a high pace fires near the month's end, with few days left to act.
- **ALR19 and ALR20** are the regression indicator of [s019 › P9](../spikes/s019-pipeline-run-time-r2-reads.md#55-production-inputs): they report a run that grows slower or reads more, as the GetObject growth that d010 fixed, long before ALR7's limits or ALR18's quota.
  - Over metrics: run time from REC5, and R2's operations through Infinity, the source [s020 › D4](../spikes/s020-grafana-monitoring-approach.md#d4-a-technique-per-need) set; s019's per-run metrics over OTLP were rejected by [s020 › D2](../spikes/s020-grafana-monitoring-approach.md#d2-signals-come-from-the-events-through-recording-rules).
  - Baseline, from the consoles of Modal and Cloudflare since 2026-11-28 03:00 UTC, after d010's maintenance and d011's region, at 4 runs an hour: run time p50 35 s and p90 about the same; on `bikesharing-lakehouse`, about 900 Class B and 90 Class A operations an hour, about 225 and 22 per run.
  - Threshold: twice the baseline, a static threshold from a measured baseline plus a margin; each is a named local with its baseline in a comment, changed when the baseline changes.
  - Window: 24 h, since R2's operation metrics are sampled and only totals compare ([s010 › F14](../spikes/s010-storage-table-format.md#4-findings)), and one long run, such as the daily maintenance, 1 in 96, does not move a day's p90.
  - Re-baselining: the pipeline's run time and operations grow as it gains models and tables, so the baseline is measured again after such a change, with no design: the catalog's entries for ALR19 and ALR20 hold the steps (what to read in Modal's and Cloudflare's consoles, over a window of some days after the change's deployment, and the factor of 2), and the change is the two locals and an apply.
  - Checked first by slice 5: an alert that combines Infinity's operations with REC4's runs.
  - Rejected: 1.5 times the baseline, which warns sooner but fires when a catch-up after a stop of some hours lengthens a day's p90; panels only, the default of s020 › D4 for a trend, since a regression would show only to whoever opens the dashboard; and a baseline computed from the series themselves, such as twice the previous 7 days' p90, which needs no re-baselining but follows a slow regression up.

#### D6. ALR16 warns on the second day without a vacuum

Vacuum is the only maintenance task with a deadline: from the third consecutive day without one on a table, the files removed in that gap stay in R2 unreferenced ([d010 › Vacuum and tombstone retention](d010-delta-maintenance-and-access.md#vacuum-and-tombstone-retention)). ALR16 fires on the second day, following SRE's practice of alerting while there is time to act, so the owner has a day to fix the cause before the third. It is a page, since waiting makes the harm worse ([d009 › D11](d009-monitoring.md#d11-pages-for-what-waiting-makes-worse-tickets-for-the-rest)).

- **Reads the absence of success:** a table with no `table_vacuumed` in REC4 over the window, following the dead man's switch pattern. It fires whether vacuum failed or the daily maintenance did not run, such as when a run reaches its timeout before it.
- **Which tables:** those with the vacuum task's outcome in REC4 over the last 7 d, `table_vacuumed` or `maintenance_failed` of `task` vacuum, following Prometheus's pattern for a series that disappears, one window `unless` the other. Every maintenance day writes one of the two for each Delta table, so a new table is watched from its first maintenance, whatever its outcome, with no list to keep; a maintenance that stops leaves every table in the 7 d window, so each fires. A retired table fires until it leaves the window, and is silenced. **#3**
- **Window of 50 h:** two maintenance days are 48 h, but the maintenance run starts at 04:00 Europe/Madrid, so the change to winter time makes one of them 25 h, 49 h in all. A window of 50 h leaves 1 h of margin, so a second day whose vacuum succeeds never fires it.
- **Not alerted:** one day without a vacuum, and the failures of compaction, retention and log cleanup, since the next run or day does what they left with no loss ([d010 › Maintenance events](d010-delta-maintenance-and-access.md#maintenance-events)). A compaction that keeps failing raises the reads per run that ALR20 watches.

Rejected: two `maintenance_failed` of `task` vacuum on one table within 2 days, which reads the failure directly but misses a daily maintenance that never runs, which ALR8 does not see while the other runs keep writing events.

#### D7. ALR21 warns when a run's memory nears its request

The scheduled run requests 2048 MiB of memory under a hard limit of 4096 MiB. Use above the request is billed and granted only when the worker has memory free, and a peak near the request is the signal to raise it ([d011 › D2](d011-modal-run-cost.md#d2-memory-request-of-2-gib-under-the-4-gib-limit)). ALR7 warns only near the hard limit, so a new alert, ALR21, warns near the request, since its action, raising the request, is not ALR7's. It is a ticket, since that action can wait for days ([d009 › D11](d009-monitoring.md#d11-pages-for-what-waiting-makes-worse-tickets-for-the-rest)).

- **Two peaks, each on its own:** the Python process's, `run_finished`'s `peak_memory_mb` (REC6), and `wrangler`'s, `page_deployed`'s `deploy_peak_memory_mb` (REC16). Their sum is not compared, since the two do not add up to the container's memory chart ([d011 › D2](d011-modal-run-cost.md#d2-memory-request-of-2-gib-under-the-4-gib-limit)); the measurement per phase of T082 resolves it.
- **Threshold:** 1,718 MB, 80% of the request's 2,147 MB, the margin ALR7 uses, in a named local.
- **Every run, the one-off's included:** both functions set DuckDB's limit from the request, so a one-off run shows the peak a scheduled catch-up can reach; d011's one-off run of 20 batches from empty tables peaked at 2,061 MB.

#### D8. Each alert links to its runbook in the catalog

The catalog exists so that the owner can tell, from one place, what to do when an alert fires, and what the owner does about an event belongs in the alert that reads it ([`docs/observability.md`](../observability.md)). Each alert in force therefore has a runbook, and its notification links to it through the `runbook_url` annotation, the convention of Prometheus and Grafana.

- **Content:** what the alert means, how to check it (the dashboard panel or the query that confirms it), and what to do.
- **Where:** one entry per alert under the catalog's Alerts, after its table, headed `#### ALRn. <Summary>`, as the catalog's citable items are. The notification's link to the alert, today to the table, targets that entry.
- **Which alerts:** every alert in force, kept ones included, each written by the slice that builds or keeps it (D1). A retired alert keeps its row and has no runbook. ALR12, sent by the heartbeat service's email with no annotation, has one too.
- **Kept in step:** D3's check of artefact IDs also fails the PR when an alert in force has no runbook entry, or an entry has no alert in force.

Rejected: one file per alert in `docs/runbooks/`, the usual layout of a runbook repository, which lets each runbook grow without lengthening the catalog but splits an alert between two documents and adds a file for D3's check to walk.

#### D9. Each alert is rebuilt in place and checked after its deployment

The owner accepts a gap in an alert's coverage, or a false alarm, while its slice is deployed, so the simplest cut-over applies: each rebuilt alert keeps its ID and changes its query in its slice's apply, which also removes what the slice retires ([s020 › D7](../spikes/s020-grafana-monitoring-approach.md#d7-one-design-built-in-vertical-slices)).

- **Must not break:** each alert's meaning and threshold (D5); the notification's layout, but for its link to the alert, which targets the runbook (D8), its urgency and its routing through IRM; the heartbeat checks and ALR12; the existing tests of what does not change (notifications, routing, IRM, the synthetic check), which keep passing; a rebuilt alert's assertions are rewritten over its series, and a retired alert's are removed with it, its own runs whole and its part of a shared assertion.
- **Checked after each slice's deployment:** every recording rule of the slice writes its series, and every alert it rebuilds or adds evaluates without Error, and the source it reads, without the alert's filters, returns data; one that fires is checked against the events that raised it.
- **Warm-up:** a new series starts empty, and an alert whose window it does not yet fill can fire falsely, such as ALR16 until the first vacuum or ALR20 while its runs are few. So ALR16, ALR19 and ALR20 are created in one apply after the last slice, made at least 3 days after the latest of the series they read started, the longest of their windows that reads them short; the slices do not wait for it. ALR6 changes to REC17 in the apply that creates REC17: its page levels fill their windows within 6 h, and for 3 days its ticket level reads a short window, where a brief real failure can raise a ticket, checked against its events as every firing is (R31). **DI28** Every other alert changes in its slice's apply: ALR15's 7-day sum only reads short, which never fires it.

Rejected: running each rebuilt alert beside its log query, without notifications, and comparing their states before the cut-over, which keeps coverage whole but adds a deployment per slice for a gap the owner accepts.

#### D10. Every dashboard shares one layout

Each component of [s020 › D1](../spikes/s020-grafana-monitoring-approach.md#d1-monitoring-needs-by-component-and-signal) has one dashboard, numbered in that order: DSH1 Source, DSH2 Capture, DSH3 Storage, DSH4 Pipeline, DSH5 Web and DSH6 Monitoring. They share one layout, following Grafana's dashboard practice of a consistent structure across dashboards, so that a reader who knows one reads them all:

1. **Rows:** one per signal of s020 › D1, Service and then Data, the key of its needs and of the catalog, so each panel maps to one need. A signal with many panels splits into one row per group, titled after the signal and the group (e.g. Service · Runs).
2. **Panels:** one per need whose technique is a dashboard, and one per signal an alert reads ([s020 › D4](../spikes/s020-grafana-monitoring-approach.md#d4-a-technique-per-need)). An alert's panel reads the alert's series and shows the alert's state changes, and draws its threshold as a line when the alert compares a value with one; an alert that fires on any count or on an absence has no line. Within a row, panels follow their dashboard's table, left to right and top to bottom; the table opens with the panel that tells whether the component is doing well.
3. **Visualization:** a time series by default, since a panel shows how its signal evolves; a stat only for a current figure, such as the month's use against its quota; a state timeline for a pass or fail, such as a check's result.
4. **Time range:** the last 24 h by default, the window of the daily alerts, for the whole dashboard at once; the reader widens it up to the 14 days metrics are kept, and it returns to 24 h when the dashboard is opened again.
5. **Variable:** `system`, on DSH1, DSH2 and DSH4, the dashboards whose panels compare the two systems, to show one system or both.

Each dashboard's panels are set in its own decision.

#### D11. DSH1 Source shows the provider as capture sees it

DSH1 holds the needs of Source in [s020 › D4](../spikes/s020-grafana-monitoring-approach.md#d4-a-technique-per-need), over capture's series and the pipeline's schema drift. It carries capture's deployment annotations and the `system` variable. The provider's scorecard is not in Grafana (s020 › D4).

| Row | Panel | Reads | Visualization |
|---|---|---|---|
| Service | The provider's minutes per feed (DQM11) | REC1: `feed_failed` with an `error_type` that DQM11 gives to the provider, by `feed` and `error_type` | Stacked bars, and a stat with the total over the time range |
| Service | Blocked requests | REC1: `fetch_retried`, by `feed` | Bars |
| Service | Response time | REC2, by `feed`, the index's included | Time series, in ms |
| Service | Feed index | REC1: `index_rejected`, by `system` | Bars |
| Service | Unknown feeds (ALR10) | REC1: `index_refreshed` with a non-empty `unknown_feeds` | Bars, with ALR10's state |
| Data | Schema drift | REC4: `schema_drift_field`, by `system` and `change` | Bars |

- **The provider's minutes:** the stat sums the time range the reader chooses, so over 7 days it gives the figure that the catalog's query in Explore gives today, which it replaces.
- **ALR2's state:** Grafana links an alert to one panel, so ALR2, which also covers the pipeline's rules of severity warn, shows its state on DSH4's panel of failing rules, and this panel shows its schema drift series only.

#### D12. DSH2 Capture shows its passes, limits and completeness

DSH2 holds the needs of Capture in [s020 › D4](../spikes/s020-grafana-monitoring-approach.md#d4-a-technique-per-need), with the limits of ALR17 read through Infinity and built by slice 5 ([s020 › D7](../spikes/s020-grafana-monitoring-approach.md#d7-one-design-built-in-vertical-slices)). It carries capture's deployment annotations and the `system` variable.

| Row | Panel | Reads | Visualization |
|---|---|---|---|
| Service | Passes | REC1: `heartbeat_sent` and `heartbeat_failed` | Bars |
| Service | New causes of a missed minute (ALR11) | REC1: `feed_failed` with an `error_type` that DQM11 does not classify | Bars, with ALR11's state |
| Service | CPU time (ALR17) | Infinity: the invocations' p50 and p99 | Time series, in ms, with ALR17's threshold of 8 ms and its state |
| Service | Subrequests | Infinity: the mean per invocation, by hour **DI18** | Time series, with ALR17's threshold of 40 |
| Service | Cut-off invocations | Infinity: invocations cut off for CPU **DI19** | Bars |
| Data | Captured and missed minutes | REC1: `feed_captured` and `feed_failed`, by `feed` | Stacked bars |
| Data | Burn rate (ALR6) | REC17: the error rate over the budget, in the windows of 1 h, 6 h and 3 d **DI28** | Time series, with the burn rates 14.4, 6 and 1 and ALR6's state |
| Data | Capture's minutes over 7 days (ALR15) | REC17: the minutes given to capture, as a moving 7-day sum by `feed` **DI28** | Time series, with ALR15's threshold and state |
| Data | Response size | REC3, by `feed` | Time series, in bytes |

- **Passes:** capture's cadence as Grafana sees it; the heartbeat check still watches it from outside, and the silence of the copy to Grafana (ALR8) is on DSH6.
- **Error budget:** the panel shows the burn rate, as SRE's practice sets; the budget left in the month stays a SQL query over R2, since Grafana keeps 14 days of metrics ([Error budget alerts](../observability.md#error-budget-alerts)).
- **Write retries to R2** (`write_attempts` over 1) are on DSH3, where s020 › D4 places them. **#1**

#### D13. DSH3 Storage shows R2's use per bucket, per hour

DSH3 holds the needs of Storage in [s020 › D4](../spikes/s020-grafana-monitoring-approach.md#d4-a-technique-per-need), with the panels that s020 › D4 sets for R2 besides its use against the quota, and ALR18 and ALR20 (D5). It carries the deployment annotations of capture and the pipeline, since both write to R2. It has a Service row only, since Storage has no need of the Data signal, and no `system` variable, since its series are per bucket.

| Row | Panel | Reads | Visualization |
|---|---|---|---|
| Service | The last 30 days' use against the free tier (ALR18) | Infinity: storage (GB-month), Class A and Class B operations, over the last 30 days | One stat per measure against its quota, with ALR18's state |
| Service | Operations per run (ALR20) | Infinity: `bikesharing-lakehouse`'s Class A and Class B operations; REC4: `run_finished` | Bars of each hour's operations over its runs, and a line of the moving 24 h mean, with ALR20's thresholds and state |
| Service | Operations by action type | Infinity, by bucket and action type | Stacked bars |
| Service | Operations by response status | Infinity, by bucket and status | Stacked bars |
| Service | Stored data | Infinity, by bucket | Time series, in GB |
| Service | Object count | Infinity, by bucket | Time series |
| Service | Bytes retrieved | Infinity, by bucket | Bars, in MB |
| Service | Write retries | REC1: capture's events that log `write_attempts`, the feeds' and the index's, with `write_attempts` over 1, by `feed`, the index as one **DI21** | Bars |

- **Per hour:** every panel but the last 30 days' use shows one value per hour, 24 over the default time range and 336 over 14 days. A bar is what happened in its hour; a line is a level, what R2 holds in it. Write retries sums REC1's minutes by hour. Checked first by slice 5: that the GraphQL Analytics API gives R2's operations and storage per hour.
- **Operations per run:** the bars show single hours, such as the daily maintenance or a catch-up after a stop; ALR20 reads the 24 h mean, so one hour above the threshold does not fire it.
- **What each panel tells:** operations by action type, what spends the Class A allowance; operations by response status, R2's failures from capture's; the object count, whether compaction works, beside DSH4's compaction panel.

#### D14. DSH4 Pipeline shows its runs, its maintenance and its data

DSH4 holds the needs of Pipeline in [s020 › D4](../spikes/s020-grafana-monitoring-approach.md#d4-a-technique-per-need), with ALR1, ALR2, ALR7, ALR16, ALR19 and ALR21 (D5). It carries the pipeline's deployment annotations, and the `system` variable on the panels whose series carry it. A count shows as bars per hour, as on DSH3; a measure shows one point per run, about 96 over 24 h, since a run's duration, memory or rows do not add up.

| Row | Panel | Reads | Visualization |
|---|---|---|---|
| Service · Runs | Runs by outcome | REC4: `run_finished`, by `outcome` | Stacked bars per hour |
| Service · Runs | Run time (ALR7, ALR19) | REC5: `run_finished`'s `duration_s` | Points per run and a line of the moving 24 h p90, with the thresholds and states of ALR7 and ALR19 |
| Service · Runs | Peak memory (ALR21) | REC6 and REC16 | Points per run, with lines at 1,718 MB (ALR21) and 3,436 MB (ALR7), and ALR21's state |
| Service · Runs | dbt model time | REC5: `node_finished` of the `model.*` nodes, by `node` | Time series, in s |
| Service · Runs | dbt test time | REC5: `node_finished` of the `test.*` nodes, by `node` | Time series, in s |
| Service · Runs | Discovery backlog | REC10, by `system` | Time series of pending objects |
| Service · Runs | Stage drained | REC4: `stage_drained` | Bars, which show when a catch-up ended |
| Service · Maintenance | Compaction | REC11 and REC12, by `table` | Bars of files removed and added |
| Service · Maintenance | Vacuum (ALR16) | REC4: `table_vacuumed`; REC13, by `table` | Bars of files deleted, with ALR16's state |
| Service · Maintenance | Retention | REC14 and REC15 | Bars of partitions and rows deleted |
| Service · Maintenance | Maintenance time | REC5: `table_compacted`, `table_vacuumed`, `retention_applied` and `log_cleaned`, by `event` and `table` | Time series, in s |
| Service · Maintenance | Maintenance failures | REC4: `maintenance_failed`, by `table` and `task` | Bars |
| Data | Failing rules and batches (ALR1, ALR2) | REC4: `rule_checked` with `status` warn, fail or error, by `rule` and `rule_severity`; `batch_failed`; `file_invalid` **DI17** | Stacked bars, with the states of ALR1 and ALR2 |
| Data | Failing rows per test | REC9 of the `test.*` nodes, by `node` | Bars, read when ALR1 or ALR2 fires **→ [s021 › D4](../spikes/s021-dbt-model-rows.md#d4-node_finished-records-a-nodes-run-and-rule_checked-its-failing-rows)** |
| Data | Rows per run | REC7 | Points per run |

- **Rows per table:** s020's need has no panel until the pipeline reports each model's rows (T084). **DI13** **→ [s021 › D2](../spikes/s021-dbt-model-rows.md#d2-two-shared-volume-measures-one-per-kind-of-table)**
- **dbt's nodes:** a panel filters the `node` label by its prefix, so models and tests take separate panels with no further rule; tests are short and many, and would hide the models' time.
- **Alerts on a panel:** each alert links to one panel, and a panel can show several. ALR7 links to Run time, and its memory threshold shows on Peak memory as a line only.
- **On other dashboards:** the page's deployment (ALR3) on DSH5, the pipeline's silence (ALR8) on DSH6.

#### D15. DSH5 Web shows the page's deployment and its published files

DSH5 holds the needs of Web in [s020 › D4](../spikes/s020-grafana-monitoring-approach.md#d4-a-technique-per-need), with ALR3 and ALR4. Each Synthetic Monitoring check (`published_file_age_*`) reads one published file and fails when it cannot be read or its data is older than ALR4's target, so one `probe_success` serves both needs of the published file. It carries no deployment annotation, since the page deploys in every run (s020 › D4), and no `system` variable, since the checks are per file.

| Row | Panel | Reads | Visualization |
|---|---|---|---|
| Service | Deployments (ALR3) | REC4: `page_deployed` and `page_deploy_failed` | Bars per hour, with ALR3's state |
| Service | Check response time | `probe_duration_seconds` of the checks, by file and probe | Time series, in s |
| Data | Published file read and fresh (ALR4) | `probe_success`, by file and probe | State timeline, with ALR4's state |

The need that the public web serves its visitors is set by the web's design (s020 › D4), and adds its panels then.

#### D16. DSH6 Monitoring shows the copy to Grafana and the Free tier's use

DSH6 holds the needs of Monitoring in [s020 › D4](../spikes/s020-grafana-monitoring-approach.md#d4-a-technique-per-need), with ALR8, ALR13 and ALR22 (D22). It has a Service row only, since Monitoring has no need of the Data signal, and no deployment annotation or `system` variable.

| Row | Panel | Reads | Visualization |
|---|---|---|---|
| Service | Events reaching Grafana (ALR8) | REC1 and REC4, all their events summed, by component | Bars per hour, with ALR8's state |
| Service | The month's use of the Free tier (ALR13) | `grafanacloud-usage`: logs ingested, logs queried, metrics queried, active series and check executions | One stat per measure against its limit, with ALR13's state |
| Service | The Free tier's use over time | The same measures, as a percentage of their limits | Time series, with a line at 80% |
| Service | Rule evaluation failures (ALR22) | `grafanacloud-usage`: failed rule evaluations | Time series, with ALR22's state |

- **ALR8** fires on silence, so its panel shows the events that arrive and the alert's state, with no threshold line.
- **No panel for ALR12:** the watchdog reports a Grafana that has stopped, when no panel of Grafana would show; its notice comes by email from outside it.
- **No panel for the registry:** an event missing from it is prevented in CI (s020 › D4).

#### D17. DSH7 Home shows each component's status and key figure

DSH7 is the entry point to the monitoring system, as [s020 › P6](../spikes/s020-grafana-monitoring-approach.md#23-production-inputs) sets: one card per component, in the order of D10, each linking to the component's dashboard. It reads only alert states and the sources its dashboards already read, and is built in slice 6.

- **Status:** the highest urgency firing among the alerts of the component's folder, the alerts whose panel is on its dashboard: green when none fires, orange when a ticket fires, red when a page fires. It is a Stat coloured by thresholds over `GRAFANA_ALERTS`, the series where Grafana Cloud writes the state of each Grafana-managed alert with its labels, `urgency`, `alert_id` and `grafana_folder` among them; the Alert list panel shows its count with no colour. The series exists only while an alert fires or is pending, so it adds a few series while one fires, and no logs. **DI23**
- **Unknown:** the status shows grey when ALR12's series is missing, since the watchdog always fires and the alert states are then unknown; a key figure with no data, such as a component whose events stop reaching Grafana, shows grey on its own. Each card reads only its own component's alerts, and Monitoring's excludes ALR12: the silence itself is ALR8's, on the Monitoring card. **DI23**
- **Key figure:** one figure that tells how the component is doing when no alert fires, shown under the status; it sets no colour, except grey when it has no data. It covers the dashboard's time range, except Storage's, over the last 30 days, and Monitoring's, the month's use.

| Component | Key figure | Why |
|---|---|---|
| Source | The provider's minutes (DQM11) | What the provider costs capture |
| Capture | The percentage of clean minutes | The SLI of capture's completeness (DQM7) |
| Storage | The highest share of R2's free tier used over the last 30 days | What ALR18 watches |
| Pipeline | The percentage of runs that succeeded | The first need of Pipeline · Service |
| Web | The percentage of the published files' checks that pass | What a visitor sees (ALR4) |
| Monitoring | The highest share of a Free tier limit | What ALR13 watches |

A Stat with no data turns grey through a value mapping of its null value, as Grafana's source code sets and its documentation does not state; slice 6's apply shows it (Step 42).

#### D18. DSH8 Showcase shows the portfolio's visitors how the project runs

DSH8 is a separate dashboard, shared read-only with anyone who has its link (an externally shared dashboard), so the portfolio's visitors see the project running with no Grafana account. It holds the statuses and key figures of DSH7 and the trends that tell the project's story: capture, the pipeline and the page. Its panels read series only, so a visit runs no query against Cloudflare's API and no query over logs.

1. **Series only, no Infinity:** on the Free tier a shared dashboard has no query caching or rate limiting, so each view would call Cloudflare's API with the token that ALR17, ALR18 and ALR20 use. Storage's key figure, read through Infinity, is left out.
2. **Statuses as dots, no links:** each component's status is DSH7's, a series a shared dashboard reads, shown as a dot in its colour on one line above the key figures, so a visitor sees each component's health at a glance and the trends keep the screen. No panel links to a full dashboard, which a visitor cannot open, and DSH8's panels draw their thresholds as lines only, with no alert state. **DI24**
3. **No variables and no annotations by tag:** a shared dashboard supports no template variables, and an annotation query filtered by tag returns the matches of every dashboard in the organization.
4. **Same definitions as the full dashboards:** a shared dashboard supports no library panels, so each panel of DSH8 is built from the same panel definition as its panel of origin.
5. **Time range:** the last 24 h, fixed, since the share does not enable the time picker. Every view reads the same samples, which count against the metrics query allowance like the alerts' own queries, so a visit's cost is bounded; this departs from D10 on DSH8 only, as do its rows, its lack of variables (point 3) and its panels with no alert state (point 2), and the longer history stays on the full dashboards.
6. **The link** can be paused or revoked without deleting the dashboard.
7. **Title:** `Barcelona bike sharing [live]`, the first thing a visitor from the portfolio reads, so it names the project and says its data is live.

Rejected: sharing DSH7 and the full dashboards. They read Infinity and carry the `system` variable, which a shared dashboard does not support, and each view would spend the Cloudflare token's calls.

| Row | Panel | Panel of origin | Visualization |
|---|---|---|---|
| Key figures | Each component's status | DSH7 › each card's status | Stat, as a dot |
| Key figures | The provider's minutes (DQM11) | DSH7 › Source | Stat |
| Key figures | The percentage of clean minutes | DSH7 › Capture | Stat |
| Key figures | The percentage of runs that succeeded | DSH7 › Pipeline | Stat |
| Key figures | The percentage of the published files' checks that pass | DSH7 › Web | Stat |
| Key figures | The highest share of a Free tier limit | DSH7 › Monitoring | Stat |
| Over time | Captured and missed minutes | DSH2 | Stacked bars |
| Over time | Runs by outcome | DSH4 | Stacked bars per hour |
| Over time | Run time | DSH4 | Points per run and a line of the moving 24 h p90, with ALR7's and ALR19's thresholds as lines |
| Over time | Published file read and fresh | DSH5 | State timeline |

#### D19. Every dashboard gives a colour one meaning

The dashboards keep Grafana's font, theme and palette, as a reader who knows Grafana expects, and set only the colours that carry a meaning, the same on every dashboard, so that a colour reads alike on DSH1 to DSH8. The colours are Grafana's named colours.

| Meaning | Colour | Where |
|---|---|---|
| Ok, succeeded, captured | `green` | Runs that succeeded, captured minutes, a check that passes, a status with no alert firing (D17) |
| Warning, retry | `orange` | A ticket (D17), blocked requests, write retries |
| Failure, missed | `red` | A page (D17), failed runs, missed minutes, a check that fails |
| Unknown, no data | Grey, `#808080`, since Grafana's palette has none | A key figure with no data, or a status whose alert states are unknown (D17) **DI23** |
| Neutral measure of one series | `blue` | Times, memory, rows, sizes |
| Several series by a label (`feed`, `table`, `node`…) | Grafana's classic palette | Stacked bars and series by label |
| Alert threshold | A dashed line in its urgency's colour: `orange` for a ticket, `red` for a page | The panels with a threshold (D10) |

- **Green means good only:** a neutral measure takes blue, not the first colour of Grafana's default palette.
- **One series, one colour:** a series takes the same colour on every dashboard it shows on, such as captured and missed minutes on DSH2 and DSH8.

#### D20. A playlist shows DSH1 to DSH6 in turn, to present the project

A Grafana playlist shows DSH1 to DSH6 in the order of D10, one every 20 s, so the owner presents the project's components one after another from a Grafana session. It reuses the dashboards as they are and adds no panel or query.

- **Not DSH7 or DSH8:** the playlist shows the components themselves; DSH7 links to each of them, and DSH8 repeats DSH7's key figures for visitors with no Grafana session.
- **Kiosk mode** is chosen when the playlist starts; without it, Grafana shows the playlist's controls (previous, next, stop), to move on by hand while presenting.
- **No scrolling:** a playlist shows each dashboard from its top, as far as the screen reaches.

#### D21. An alert with no series follows its meaning, and one that fails notifies

Each alert sets the state it takes when its query returns no series, from what it watches, following Prometheus's practice that an absence of events is no failure except where the alert exists to find it; and it keeps Grafana's default for a query that fails, which notifies with the alert's own labels.

| Alerts | No series means | State |
|---|---|---|
| ALR1, ALR2, ALR3, ALR10, ALR11, ALR22 | Nothing to count | Normal |
| ALR6, ALR7, ALR15, ALR17, ALR19, ALR20, ALR21 | No run, invocation or minute to measure; silence is ALR8's | Normal |
| ALR13, ALR18 | No use to compare with its limit | Normal |
| ALR16 | Every table vacuumed in the window, since its expression returns only the tables without one (D6) | Normal |
| ALR8 | The absence it watches | Firing, from the alert's expression itself |

ALR4 and ALR12 keep today's behaviour, since they are kept as they are (D5).

- **A failed query** notifies as `DatasourceError` with the alert's urgency: an alert that cannot evaluate leaves blind what it watches, so it is as urgent as the alert itself ([d009 › D11](d009-monitoring.md#d11-pages-for-what-waiting-makes-worse-tickets-for-the-rest)).
- **Infinity:** an expired or revoked Cloudflare token, or Cloudflare's API down, fails the queries of ALR17, ALR18 and ALR20, which notify this way.

Rejected: notifying every failed query as a ticket, as a failure of the monitoring rather than of the system, which spares a page on a short outage of Loki but leaves a page that cannot evaluate unattended for days.

#### D22. ALR22 warns when rule evaluations keep failing

A recording rule that fails to evaluate notifies no one, and the interval it misses is taken as lost, since no backfill is documented ([Grafana Cloud › Alerting](../sources/grafana-cloud.md#alerting)). ALR8 sees the failure of REC1 and REC4 as silence; the failure of any other rule leaves its readers with no series, Normal by D21. A new alert, ALR22, reads Grafana Cloud's metric of failed rule evaluations, `grafanacloud_grafana_instance_alerting_rule_evaluation_failures_total:rate5m` in `grafanacloud-usage`, following Grafana Cloud's meta-monitoring of alerting.

- **Fires when** evaluations keep failing for 30 min, two of the pipeline's cadences, so a single failed evaluation does not fire it.
- **Ticket:** every alert that reads only the other rules is a ticket (ALR7, ALR19, ALR21), and the pages read REC1 or REC4, whose failure ALR8 pages ([d009 › D11](d009-monitoring.md#d11-pages-for-what-waiting-makes-worse-tickets-for-the-rest)).
- **Which rule:** the metric is per stack, so its runbook (D8) finds the failing rule by its health in Grafana's list of rules.
- **Panel:** DSH6's Service row adds Rule evaluation failures (ALR22), a time series of the metric with ALR22's state.
- **Checked first by its slice:** whether the metric counts the failures of recording rules, by breaking one on purpose; the documentation names only alert rules ([Meta-monitoring](https://grafana.com/docs/grafana-cloud/alerting-and-irm/alerting/set-up/meta-monitoring/), read on 2026-11-30). If it does not, ALR22 becomes one absence alert per rule that always writes a series.

Rejected: one absence alert per rule from the start, which names the failing rule and rests on no unconfirmed fact, but adds about ten rules, and misses a rule that writes zeros by mistake.

#### D23. The monitoring deploys with one command

The owner deploys `monitoring/` with one command, a deploy script that wraps the steps of a Terraform deployment, following the pattern of a wrapper script with a confirmation. The owner still decides when it runs and confirms its plan; the secrets stay in the owner's `.env`.

1. **Checks the commit:** the working tree is clean and its commit is the latest of `main`, as [ADR-0044](../decisions/0044-deployments-tagged-with-their-commit.md) sets for every deployment.
2. **Loads the secrets** from `.env` as the `TF_VAR_*` values.
3. **Saves the plan** to a file and shows how many resources it adds, changes and destroys, and which.
4. **Asks for confirmation,** which names any destroy apart; anything but a yes stops it with nothing applied.
5. **Applies the saved plan only,** so what is applied is what was confirmed.
6. **Records the deployment** as a Grafana annotation tagged `deployment` and `monitoring`, with the commit's SHA as its text, Grafana's deployment marker: Grafana has no deployment tag, the case ADR-0044 leaves to another record, and an annotation stays out of Terraform's state, so it adds no change to any plan.
7. **Deletes the plan file** whether it applied, stopped or failed, since the plan can hold secrets.

Rejected: applying from CI when a PR merges to `main`, the GitOps pattern for infrastructure as code, which approves a deployment with its merge but needs a remote Terraform state, the tokens as GitHub secrets, and a change to [ADR-0013](../decisions/0013-github-flow-with-rebase-merge.md) and to the rule that the owner deploys; it is cross-cutting, for capture and the pipeline too, so it would be its own task.

#### D24. Security of the shared dashboard, the Cloudflare token and the deploy script

One STRIDE pass over D1 to D23 finds three new surfaces: DSH8's public link (D18), the Cloudflare token that Infinity sends (D12, D13, D5), and the deploy script (D23). The rest reads series or reuses what d009 secured: the alerts, IRM's notifications and the watchdog.

| # | Threat (STRIDE) | Impact | Control | Requirement |
|---|---|---|---|---|
| `TH1` | Information disclosure: DSH8 shows more than its panels | A visitor sees other dashboards' data, or runs a query of their own | Saved panels only, with no variables and no annotations by tag (D18); a viewer of a shared dashboard runs no query of their own ([Grafana Cloud › Dashboards](../sources/grafana-cloud.md#dashboards)) | R45, R46 |
| `TH2` | Denial of service: DSH8's link opened in a loop | Every view runs every panel's queries, with no rate limiting on the Free tier, and spends the metrics query allowance the alerts spend | Series only, no logs and no Cloudflare API (D18); a fixed 24 h range bounds a view's cost (D18); ALR13 warns at 80% of the metrics query allowance (D5), and the owner pauses the link | R46, R17 |
| `TH3` | Information disclosure, elevation of privilege: the Cloudflare token leaks from Grafana | A token with wider permissions changes Workers or R2 | A read-only token for Account Analytics, limited to the project's account; kept in Infinity's secure fields; Infinity's allowed hosts hold `api.cloudflare.com` only, so the token is sent nowhere else | R56, R57 |
| `TH4` | Information disclosure: the deploy script exposes a secret | A secret in the plan file or in the terminal's output | The plan file is deleted on every exit (D23); the script never prints a `TF_VAR_*` value and never runs with command tracing | R53, R54 |
| `TH5` | Tampering, repudiation: a deployment of code in no commit | Production holds what Git does not, and no one can rebuild it | The script stops unless the working tree is clean and its commit is the latest of `main`, and records each deployment's commit as a Grafana annotation ([ADR-0044](../decisions/0044-deployments-tagged-with-their-commit.md)) | R55, R58 |

- **Residual, TH2:** the Free tier's handling of the metrics query allowance and its effect on the alerts' own queries are not documented; ALR13 warns before the allowance is spent, and the link pauses in one action.
- **Logs stay the owner's:** s018's TH3 keeps the logs to the owner, with no public dashboards; DSH8 is public but reads series only, counts and measures with no log line, so TH3's aim holds and its control narrows to no public dashboard or shared snapshot over logs. **refines [s018 › D8](../spikes/s018-monitoring-tool.md#d8-monitoring-tool-security-threats)**

### 1.3 Requirements

Catalog:

- **R1** The catalog shall hold, for each recording rule, dashboard and alert, its ID, its summary, what it reads or computes, its urgency where it has one and its links, and no value of an artefact's definition: no expression, threshold, window or panel layout. (D1)
- **R2** When a slice adds, changes or retires an artefact, its catalog entry shall change in the same commit. (D1)
- **R3** The catalog shall hold the sections of D2, in D2's order. (D2)
- **R4** If a REC, DSH or ALR ID of the catalog starts no artefact's title in Terraform, or an artefact's ID has no catalog entry, then CI shall fail the PR, except for a retired alert's row, marked retired. (D3)
- **R5** If the catalog's Events table differs from the table rendered from the event registry, then CI shall fail the PR. (D3)
- **R6** Each alert in force shall have a runbook entry under the catalog's Alerts, headed `#### ALRn. <Summary>`, that says what the alert means, how to check it and what to do. (D8)
- **R7** Each alert's notification, except ALR12's email, shall link to its runbook entry through the `runbook_url` annotation. (D8)
- **R8** If an alert in force has no runbook entry, or a runbook entry has no alert in force, then CI shall fail the PR. (D8)

Recording rules:

- **R9** Capture and the pipeline shall each have one recording rule that counts its events per interval, by the labels of D4's tables: REC1 for capture and REC4 for the pipeline. (D4)
- **R10** Each numeric field that a panel or an alert reads shall have one recording rule, as D4's tables set (REC2, REC3, REC5 to REC7, REC9 to REC16). (D4) **DI13**
- **R11** Capture's recording rules shall evaluate every minute, with an offset no shorter than a pass's longest duration plus the copy's delivery. (D4)
- **R12** The pipeline's recording rules shall evaluate every 5 min, at most half the run's cadence, with an offset no shorter than the run's timeout plus the copy's delivery. (D4) **DI15**
- **R13** When an interval holds more than one event of a series, a measure shall write the largest value and a counter the sum. (D4)
- **R14** Each recording rule shall carry only the labels of D4's tables, and never an error's text. (D4)
- **R59** REC17 shall sum REC1 over 5 min, every 5 min, by `event`, `system`, `feed` and `error_type`. (D4) **DI28**

Alerts:

- **R15** Each alert shall take the action D5 sets for it and read the source D5 names, and no alert shall read logs. (D5)
- **R16** Each rebuilt alert shall keep its ID, its meaning and its threshold. (D5, D9)
- **R17** ALR13 shall also fire at 80% of the logs query allowance, of the metrics query allowance and of the 10k active series. (D5)
- **R18** ALR17 shall raise a ticket when an invocation of capture is cut off for CPU, or when, over a day, CPU time's p50 exceeds 8 ms or the mean subrequests per invocation exceed 40. (D5, DI18, DI19)
- **R19** ALR18 shall raise a ticket when a measure's use over the last 30 days, summed over the account's buckets, exceeds R2's free tier for a month. (D5)
- **R20** ALR19 shall raise a ticket when, over 24 h, the runs' p90 exceeds 70 s. (D5)
- **R21** ALR20 shall raise a ticket when, over 24 h, the mean per run on `bikesharing-lakehouse` exceeds 450 Class B or 45 Class A operations. (D5)
- **R22** The thresholds of ALR19, ALR20 and ALR21 shall be named locals, and those of ALR19 and ALR20 shall carry their baseline in a comment. (D5, D7)
- **R23** The catalog entries of ALR19 and ALR20 shall hold the steps to measure their baseline again. (D5)
- **R24** ALR16 shall page when a table with `table_vacuumed` or a `maintenance_failed` of `task` vacuum over the last 7 d has no `table_vacuumed` over 50 h. (D6)
- **R25** ALR21 shall raise a ticket when a run's `peak_memory_mb` or a deployment's `deploy_peak_memory_mb` exceeds 1,718 MB, in every run, one-off runs included. (D7)
- **R26** While ALR1, ALR2, ALR3, ALR6, ALR7, ALR10, ALR11, ALR13, ALR15, ALR16, ALR17, ALR18, ALR19, ALR20, ALR21 or ALR22 has no series, it shall stay Normal. (D21)
- **R27** While ALR8 has no series for what it watches, it shall fire. (D21)
- **R28** If an alert's query fails, then Grafana shall notify `DatasourceError` with the alert's urgency. (D21)
- **R29** ALR22 shall raise a ticket when rule evaluations keep failing for 30 min. (D22)
- **R30** If the metric of failed rule evaluations does not count recording rules, then ALR22 shall be one absence alert per recording rule that always writes a series. (D22)
- **R60** ALR6's page levels and ALR8's pipeline rule shall evaluate every 30 min, ALR6's ticket level and ALR16 every 6 h, ALR19 and ALR20 every hour, and ALR15 once a day, each over a series with a step of 5 min or more, and no window of ALR6's levels shorter than its rule group's interval. (D4, D5) **DI32** **DI33**

Deployment:

- **R31** When a slice is deployed, every recording rule of the slice shall write its series, and every alert it rebuilds or adds shall evaluate without Error, and the source it reads, without the alert's filters, shall return data; an alert that fires shall match the events that raised it. (D9)
- **R32** The notifications' layout, but for the link to the alert's runbook entry (D8), their urgency and their routing through IRM, the heartbeat checks and ALR12 shall not change, and the existing tests of the notifications, their routing, IRM and the synthetic check shall keep passing. (D9)
- **R33** ALR16, ALR19 and ALR20 shall be created in one apply after the last slice, at least 3 days after the latest series they read started; ALR6 shall change to REC17 in the apply that creates REC17. (D9) **DI28**

Dashboards:

- **R34** Each component shall have one dashboard, DSH1 to DSH6, with one row per signal it has needs of, Service before Data, a signal with many panels split into one row per group, and the panels of each row in its decision's table order. (D10)
- **R35** Each alert's panel shall show the alert's state changes and, where the alert compares a value with a threshold, draw that threshold as a line. (D10)
- **R36** DSH1 to DSH7 shall open on the last 24 h, which the reader widens up to 14 days, and return to it when opened again. (D10)
- **R37** DSH1, DSH2 and DSH4 shall each have a `system` variable that shows one system or both. (D10)
- **R38** DSH1 shall hold the panels, annotations and variable of D11. (D11)
- **R39** DSH2 shall hold the panels, annotations and variable of D12. (D12)
- **R40** DSH3 shall hold the panels and annotations of D13. (D13)
- **R41** DSH4 shall hold the panels, annotations and variable of D14. (D14)
- **R42** DSH5 shall hold the panels of D15. (D15)
- **R43** DSH6 shall hold the panels of D16. (D16, D22)
- **R44** DSH7 shall hold one card per component that links to its dashboard and shows its status, coloured by the highest urgency firing, or grey when the alert states are unknown, and its key figure, grey when it has no data, as D17 sets. (D17) **DI23**
- **R45** DSH8, titled `Barcelona bike sharing [live]`, shall be shared read-only with anyone who has its link, and hold the panels of D18. (D18)
- **R46** DSH8 shall read series only, show a fixed range of the last 24 h, draw thresholds as lines with no alert state, show each status as a dot, and have no variables, no annotations by tag, no links and no Infinity panel. (D18) **DI24**
- **R47** Each panel of DSH8 shall be built from the same panel definition as its panel of origin. (D18)
- **R48** Every dashboard shall colour its panels as D19 sets. (D19)
- **R49** A playlist shall show DSH1 to DSH6, in that order, one every 20 s. (D20)

Deploy script:

- **R50** When the owner runs the deploy script, it shall load the `TF_VAR_*` values from `.env`, save the plan to a file and show how many resources it adds, changes and destroys, and which. (D23)
- **R51** If the owner's answer to the confirmation, which names any destroy apart, is anything but yes, then the deploy script shall apply nothing. (D23)
- **R52** The deploy script shall apply the saved plan only. (D23)
- **R53** When the deploy script exits, applied, stopped or failed, it shall delete the plan file. (D23)
- **R54** The deploy script shall never print a `TF_VAR_*` value or run with command tracing. (D24)
- **R55** If the working tree has uncommitted changes, or its commit is not the latest of `main`, then the deploy script shall stop before it plans. (D23, D24)
- **R58** When the deploy script has applied a plan, it shall create a Grafana annotation tagged `deployment` and `monitoring` whose text is the commit's SHA. (D23, D24)

Cloudflare token:

- **R56** The Cloudflare token that Infinity sends shall be read-only for Account Analytics, limited to the project's account. (D24)
- **R57** Infinity shall keep the token in its secure fields and allow `api.cloudflare.com` as its only host. (D24)

### 1.4 Done when

- ALR16, ALR19 and ALR20 read their series, applied at least 3 days after those series started, and ALR6 reads REC17, applied with it (D9); each evaluates without NoData or Error.

### 1.5 Out of scope

- Duration and peak memory per phase of the pipeline run (start, discovery, batches, dbt, the page's build and deployment), as one `phase_finished` event per phase with `phase`, `duration_s` and its peak memory, in place of T082's new fields in `run_finished`; once it is registered, REC5 and REC6 add the `phase` label and a panel shows each phase's evolution. This design changes no event of the pipeline — T082
- ALR21's threshold derived from the run's memory request, once the request moves from `pipeline/modal_image.py` to `run_settings.json`; this design reads that file and never changes it, so the threshold is a fixed local — T083

## 2. Plan — how

The build follows s020's slices, each deployed with one script and checked before the next. `monitoring/` is reorganized by component, its recording rules come from one map whose windows follow the run's settings, and its dashboards are Terraform values, so DSH8 and the colours reuse one definition. `terraform test` checks the configuration and the catalog, and the owner demonstrates the scripts and what only production shows.

### 2.1 Approach

#### Carried-over inputs

Inputs on how to build, from [s020 › Production inputs](../spikes/s020-grafana-monitoring-approach.md#23-production-inputs) and T078.2's issue:

- **s020 P1:** a deploy script for `monitoring/` runs `terraform plan` and `apply` against the stack, as the check script runs the CI checks.
- **s020 P2:** one backtest procedure, written once and reused by every slice: a recording rule's expression over the previous day's logs, compared with a direct count of the same events, including a window with no matching event.
- **s020 P3:** one folder tree, `bikesharing/`, with one folder per component of s020 › D1 that holds its dashboard, its recording rules and its alerts, each rule in its own evaluation group; severity and network are labels, not folders.
- **s020 P4:** series follow Prometheus's metric naming, and recording rules its `level:metric:operations` form; the title of each recording rule, alert and dashboard starts with its catalog ID (e.g. `ALR11 New cause of a missed minute`).
- **Permanent diff in the rule groups that query data:** every plan proposes `query_type = "instant" -> null` on each `data` block whose model has a `queryType`, in `events`, `thresholds` and ALR6's groups; setting `query_type = "instant"` on those blocks leaves a plan with only real changes (**DI4**).

#### Slices

The build follows the slices of [s020 › D7](../spikes/s020-grafana-monitoring-approach.md#d7-one-design-built-in-vertical-slices), in their order, each in its own PR, merged to `main` before it is deployed ([ADR-0044](../decisions/0044-deployments-tagged-with-their-commit.md)), and deployed and checked (D9) before the next. Slices 3 and 4 take two PRs each, the recording rules and then the dashboards and alerts, so each rule is applied and backtested before the alerts that read it are created (Backtest). This design adds what s020 did not foresee, each where its dependencies are met:

| Slice | Adds to s020 › D7 | Why there |
|---|---|---|
| 1 Registry and CI | The deploy script (D23); the catalog's sections of D2; the events table rendered from the registry, with its check, and the check of artefact IDs (D3) | The slice applies `monitoring/` to retire ALR9 and ALR14, so it needs the script; the alerts' titles already start with their ID, so the ID check holds from the start |
| 2 Capture's `attempts` renamed | The new name, `write_attempts`, in `feed_captured`, `feed_failed`, `index_refreshed` and `index_rejected`; `heartbeat_failed`'s `attempts`, which counts the ping's attempts, keeps its name (#1) | REC1 reads only its last interval, so it needs only the new name |
| 3 Capture | — | — |
| 4 Pipeline | ALR21 | It reads REC6 and REC16, built here |
| 5 Cloudflare | — | — |
| 6 Web and Monitoring | ALR22 and its panel; DSH7 (D17); DSH8 and the playlist; the check of runbooks (D8) | DSH8 repeats panels of DSH2, DSH4 and DSH5 and DSH7's key figures, and the playlist shows DSH1 to DSH6; the slice writes the last runbooks (ALR4, ALR12, ALR13, ALR22), so the check holds once it is added |
| 7 Warm-up | ALR6, ALR16, ALR19 and ALR20 over series, in its own PR (D9) | Their code is written here, not in slices 3 to 5, so no earlier apply creates them before their series are 3 days old |

Until slice 6, each PR's review checks that the alerts it builds have their runbook. **#6**

#### Terraform layout

`monitoring/` groups its resources by component, following the Terraform style guide's logical grouping of files, and matches the Grafana folders of P3:

- **One file per component:** `source.tf`, `capture.tf`, `storage.tf`, `pipeline.tf`, `web.tf` and `monitoring.tf`, each with its Grafana folder, recording rules, alerts and dashboard, so a slice changes mainly its component's file.
- **Shared files:** the base files (`versions.tf`, `providers.tf`, `variables.tf`, `locals.tf`), and one file per shared concern: notifications, IRM, contact points, the message template, the Infinity data source and P3's root folder, `bikesharing`, in `folders.tf`, which every component's folder has as its parent. **DI5**
- **Modules** only for a repeated pattern, such as ALR6's `error_budget_alert`, never to wrap one component.
- **Alerts by folder:** an alert lives in the folder, and the file, of the component whose dashboard holds its panel (D10 to D16), so DSH7's card of each component (D17) summarizes the alerts its dashboard shows. ALR12, with no panel (D16), is Monitoring's.

  | Folder and file | Alerts |
  |---|---|
  | Source, `source.tf` | ALR10 |
  | Capture, `capture.tf` | ALR6, ALR11, ALR15, ALR17 |
  | Storage, `storage.tf` | ALR18, ALR20 |
  | Pipeline, `pipeline.tf` | ALR1, ALR2, ALR7, ALR16, ALR19, ALR21 |
  | Web, `web.tf` | ALR3, ALR4 |
  | Monitoring, `monitoring.tf` | ALR8, ALR12, ALR13, ALR22 |

- **The events link:** each rebuilt alert keeps its `events_query` annotation, which the notification turns into its link to the events in Explore. It is the LogQL of the events the alert counts, built from its REC's `selector` in `recording_rules`, the registry's events that list the alert, and the alert's own filters (e.g. ALR11's `error_type`). It is a link the owner opens, never a query the alert runs ([ADR-0053](../decisions/0053-monitoring-reads-metrics-from-recording-rules.md)). A new alert leaves it empty, as ALR13 does today. **#7**
- **When:** slice 1 moves the resources of one component to its file: ALR6's module to `capture.tf`, the watchdog to `monitoring.tf` and the synthetic check to `web.tf`. A move between files keeps each resource's address, so its plan shows no change. The `events` and `thresholds` rule groups hold alerts of several components, so they stay in `alert_rules.tf` with today's folder; each slice moves out the alerts it rebuilds or keeps, one group per rule (P3). The groups go in slice 6, with the last kept alerts, and the folder and the file in slice 7, with ALR6.

#### Dashboards as code

Each dashboard is a `grafana_dashboard` whose `config_json` is `jsonencode()` of Terraform values, so every panel and setting has one definition, following a single source of truth:

- **Panels:** each panel is a local in its component's file, and its dashboard lists the locals of its panels.
- **Shared settings:** D19's colours and D10's defaults (the 24 h time range, the `system` variable, the deployment annotations) are locals in one shared file, which every dashboard reads.
- **Grid:** each component's file defines its dashboard's rows as lines of panels; the shared file places them on the grid of [Panel sizes](#panel-sizes) at that dashboard's width, and holds the draw styles of a count and a measure. **DI10**
- **DSH8:** its panels are the locals of their panels of origin, adjusted only where D18 departs from D10 (no alert state, no variables, no links, statuses as dots), so D18's point 4 holds by construction. **DI24**
- **Tests:** `terraform test` asserts on the decoded values, such as a panel's colour or DSH8's lack of variables.

Options considered:

- **JSON files in `dashboards/`, loaded with `file()` or `templatefile()`:** a dashboard exported from Grafana's interface is pasted as it is; but DSH8 would copy its panels of origin, or need a template layer over JSON, and D19's colours would repeat in every file.

#### Series names

Each recording rule writes one series named in Prometheus's `level:metric:operations` form (P4): the level is the component, as the usual `job` level; the metric is the measure, in Prometheus's base units, seconds and bytes, so the rule converts `latency_ms`, `duration_s` and the `*_mb` fields; the operations are D4's aggregation and its interval: `1m` for capture, `5m` for the pipeline and for REC17 (Recording rule windows). A panel shows ms or MB through its unit, not its series. Each rule's title starts with its ID, e.g. `REC5 Duration`. REC8 is retired. **DI13** **DI15**

| REC | Series |
|---|---|
| REC1 | `capture:events:count1m` |
| REC2 | `capture:provider_latency_seconds:max1m` |
| REC3 | `capture:response_size_bytes:max1m` |
| REC4 | `pipeline:events:count5m` |
| REC5 | `pipeline:duration_seconds:max5m` |
| REC6 | `pipeline:run_peak_memory_bytes:max5m` |
| REC7 | `pipeline:run_rows_inserted:max5m` |
| REC9 | `pipeline:test_failing_rows:max5m` |
| REC10 | `pipeline:objects_pending:max5m` |
| REC11 | `pipeline:compaction_files_removed:max5m` |
| REC12 | `pipeline:compaction_files_added:max5m` |
| REC13 | `pipeline:vacuum_files_deleted:max5m` |
| REC14 | `pipeline:retention_partitions_deleted:max5m` |
| REC15 | `pipeline:retention_rows_deleted:max5m` |
| REC16 | `pipeline:deploy_peak_memory_bytes:max5m` |
| REC17 | `capture:events:count5m` |

#### Recording rule windows

Each evaluation of a recording rule reads one window of the past, and consecutive windows touch, so each event is read once (D4). The window lags behind the evaluation by an offset, the longest delay between an event's time and its arrival in Loki: a window still receiving events would be read short, and a rule never reads a window again (D22). Grafana chooses the minute of each evaluation within its interval ([Grafana Cloud › Alerting](../sources/grafana-cloud.md#alerting)), so the window must be complete whatever that minute is, and the offset covers the longest delay, not the usual one; the timeline's 10:26 is one example.

- **Expressions:** Loki's metric queries over logs, as D4 sets: a counter is `sum by (<labels>) (count_over_time(<stream> | json [<interval>] offset <offset>))`, a measure `max by (<labels>) (max_over_time(<stream> | json | unwrap <field> [<interval>] offset <offset>))`, with the conversion of Series names. A measure over a field held per system, REC10's, joins with `or` one such `max_over_time` per system, each unwrapping `<system>_<field>`, as Loki's `json` parser flattens a nested field, and labelled with its system by `label_replace`; the systems are the event's `fields` in the registry, so a new system changes no rule. The window, from `now - (interval + offset)` to `now - offset`, is set by the expression itself, through LogQL's `offset` modifier after its range; the query's relative time range ends at `now`, the fixed form Grafana supports, so the window rests on documented behaviour only, whatever time of that range Grafana evaluates an instant query at ([Grafana Cloud › Logs, Alerting](../sources/grafana-cloud.md#logs)). The rule evaluates every interval.
- **Capture:** interval 1 min and offset 240 s, as locals. The offset is the 200 s an event can take to be in Loki, rounded up to a whole minute. A pass sends its events when it ends: its fetches run in parallel, each within `timeoutMs`, 60 s, its 403 retry included; then its heartbeat takes up to `heartbeatTimeoutMs`, 10 s, and its push up to `otlpTimeoutMs`, 10 s. Its writes to R2 have no time limit in the code, so the offset gives them 60 s, and adds the 60 s margin for Loki's ingestion. Capture's `LIMITS` in `capture/src/fetch.js` are JavaScript, which Terraform cannot read, so the local derives its value from them in a comment, and a change to them changes the local. A whole-minute offset makes each rule cut its windows at the second it evaluates, REC1 at `:10`, REC2 at `:00` and REC3 at `:20`, at least 19 s from the events of a pass, which carry times from `:39` to `:41`: a cut next to them puts two events of a series in one window and none in the next. Both seconds are observed, not set: Grafana derives the rules' from a hash of the group, and the passes start when Cloudflare runs them; the passes' second was the same before and after capture's deployment of 2026-12-01. **DI6** **DI14**
- **Pipeline:** interval 5 min, a fixed local, and offset `timeout_s` plus 60 s, with `timeout_s` read by Terraform from `pipeline/src/bikesharing/core/run_settings.json` with `jsondecode(file())`, so a change of timeout reaches the rules in the next apply. The run sends its events when it ends, at most `timeout_s` after the first one, and the export takes up to 10 s; the rest of the 60 s is the margin for Loki's ingestion. Grafana's evaluation minute sets a window's place, not the runs' schedule. The pipeline requires `timeout_s` below the cadence, so runs never overlap, and a test checks that the interval is at most half the cadence read from the same file: a window then holds the end of one run at most when runs last far less than their timeout, as in the normal case, and always with today's values, since two runs' ends are more than the cadence less `timeout_s` apart, 5 min. The windows between runs hold none, which the line panels show as gaps, and a run's events may fall in two windows, which D4's aggregation covers. A `run_settings` variable, `null` by default, takes the file's place in a test, the only way `terraform test` can change them. **#8** **DI15**

The pipeline's window, with today's values (cadence 15 min, timeout 600 s, interval 5 min, offset 11 min), for a run at 10:00 and an evaluation at 10:26:

```text
10:00:00  the run starts; its events carry their own times, from 10:00 on
10:10:00  the run ends, at the latest (timeout_s = 600 s)
10:10:10  its events reach Loki, at the latest (export within 10 s)
10:11:00  the margin for Loki's ingestion ends
10:15:00  the next run starts: its events fall in later windows
10:26:00  the rule evaluates and reads 10:10 to 10:15
            from = now - (5 min + 11 min) = 10:10
            to   = now - 11 min           = 10:15
          an event of 10:15 at the latest is in Loki by 10:25:10, so the window is complete
```

The same, to scale (2 characters a minute):

```text
time     10:00               10:10     10:15                 10:26
         |-------------------|-|-------|---------------------|
run      [===================] up to 600 s
Loki                           ^ every event of the run in Loki by 10:11
next run                               [==========
window                       [---------) read by the rule
offset                                 <--- offset 11 min --->
rule                                                         ^ evaluates at 10:26
```

An alert over the pipeline's series sees a run up to 26 min after it starts, and one over capture's a minute up to about 6 min after it starts: the cost of reading no window short.

REC17 reads REC1, not Loki: every 300 s it sums `capture:events:count1m` over `[5m] offset 1m` in the metrics data source. REC1 writes each minute once and never rewrites it, so the offset only has to cover the time a sample just written takes to become queryable: each rule group evaluates at its own second, and a window read before its last sample arrives would miss it for good. Consecutive windows touch, so each of REC1's samples is read once. It sits outside `recording_rules`, whose rules are LogQL over logs, as a rule of its own in `capture.tf`. **DI28** **DI29**

#### ALR6 over series

ALR6 keeps its module, `modules/error_budget_alert/`, one instance per system, with its levels, its error rate (one minus the clean minutes over the passes), the `or 0 * …` that gives a rate of 1 when a window has passes and no clean minute, its guard, and its labels and annotations (D5, R32). Only its source and its cadence change, in the apply that creates REC17 (D9):

- **Queries:** PromQL over REC17 in the metrics data source: a window's count is `sum_over_time(capture:events:count5m{…}[<window>] offset 1m)`, 1 min behind as REC17 reads REC1, so every window holds REC17's latest sample. **DI29**
- **Cadence:** the page levels in one rule group every 1,800 s, the ticket level in another every 21,600 s (R60); no window is shorter than its group's interval, so the short window of the 1 h level is 30 min. **DI32** **DI33**
- **Clean minute:** the events of the registry that list ALR6 and have level info, selected by `event`, since REC17 has no level label (D4); each event has one level in the registry, so the meaning holds.
- **Guard:** any series of REC1 over `alr8_capture_silent_s`, so a silent capture is ALR8's, as today.

#### Backtest

P2's procedure is a script, `monitoring/scripts/backtest.sh`, that checks one recording rule against the logs it reads, following the automation of a check repeated alike. It is written in slice 3 and run in slices 3 and 4 for each rule, after the rule is applied and before the alerts that read it are created.

- **Source of the rule:** the recording rules are built from one local, `recording_rules`, a map by ID (e.g. `REC5`) of each rule's stream selector and filters, its kind (`counter` or `measure`), its field for a measure, the systems of a field held once per system, its labels, its expression, its interval and its offset. The script reads its rule's entry with `terraform console`, which evaluates the configuration with no call to Grafana, so it tests the expression that is deployed, less its offset (Day).
- **Day:** the previous UTC day, 00:00 to 24:00. Loki aligns a range query's evaluations to multiples of its step ([Grafana Cloud › Logs](../sources/grafana-cloud.md#logs)), so the script removes the rule's `offset` from the expression and evaluates it at the end of each window of the day, which reads the windows the deployed rule reads. It stops if the expression has no offset, or any other than the rule's. **DI7**
- **Queries:** through Grafana's data source proxy to Loki, `<grafana_url>/api/datasources/proxy/uid/<loki_datasource_uid>/loki/api/v1/query_range`, with `TF_VAR_grafana_url`, `TF_VAR_grafana_auth` and `TF_VAR_loki_datasource_uid` from `.env`, the values Terraform already uses. The rule's expression runs with a step equal to its interval, which gives the series the rule would have written that day.
- **Checks of a counter:**
  1. The series' sum over the day equals the direct count, `count_over_time` of the same selector and filters over the whole day, in total and per combination of labels.
  2. An interval with no matching event has no sample (a gap), not a 0 or an error: an absent series is what ALR8 reads as silence and what D21 sets each alert's state for, so a rule never writes zeros (D22).
- **Checks of a measure:** for a field held once per system, such as REC10's, each direct query reads every system's field, labelled with its system, as the rule does.
  1. The events that carry the field, counted interval by interval, add up to their direct count over the day, and the number of intervals with a sample equals the number of intervals with such an event. An interval can hold several, of which the rule keeps the largest (D4). **DI8**
  2. The day's largest value is the same in the series and in a direct `max_over_time` of the field over the day.
  3. An interval with no event has no sample, as for a counter.
- **Output:** each check with its two values and pass or fail, the empty intervals found and, for a measure, the intervals with several events; the script exits non-zero if any check fails. The owner pastes the output in the PR of the slice's dashboards and alerts as its evidence. **#6**
- **Run by the owner,** since it queries production; Bash with `curl`, as the other scripts of `monitoring/scripts/`; it never prints a `TF_VAR_*` value or runs with command tracing (R54).
- **Checked first,** when slice 3 writes the script: that the token of `TF_VAR_grafana_auth` may query a data source through the proxy.
- **After the pipeline's first real runs** (slice 4): the pipeline's delay, which a backtest of past data does not show, is checked on the series, each run counted once in REC4 (D9).

**refines [s020 › Not verified](../spikes/s020-grafana-monitoring-approach.md#22-not-verified)**

#### Catalog checks

D3's and D8's checks are `terraform test` runs in `monitoring/tests/catalog.tftest.hcl`, run by `check-monitoring.sh` in the `monitoring` job, following d010's pattern of a component checking its own catalog. Only Terraform knows the artefacts' titles, many built from expressions (e.g. `"ALR6 ${var.system}"`), so the checks compare the evaluated plan, with the mock provider and no credential, with the catalog read by `file()`:

| Run | Fails when | Its `error_message` |
|---|---|---|
| Every artefact has a catalog entry | A REC, DSH or ALR ID that starts a title in the plan has no row in the catalog | `Artefacts with no catalog entry: <IDs>` |
| Every catalog entry has an artefact | A row's ID starts no title in the plan, and the row is not marked retired | `Catalog entries with no artefact: <IDs>` |
| Every alert in force has a runbook | An alert in force, one in the plan and not paused, has no `#### ALRn.` heading, or a heading has no alert in force (added in slice 6) **DI25** | `Alerts in force with no runbook: <IDs>`, `Runbooks with no alert in force: <IDs>` |
| The events table matches the registry | The catalog's text between `<!-- events:start -->` and `<!-- events:end -->` differs from the table a local renders from the registry | `The events table differs from the registry: run monitoring/scripts/render-events.sh` |

- **Reading the catalog:** `regexall()` takes the IDs from the first cell of each row of the REC, DSH and ALR tables, and the runbooks from their headings, in the forms D2 and D8 fix.
- **The events table:** a local renders it from `contracts/log-events.registry.json`, which Terraform already reads for the alerts; `monitoring/scripts/render-events.sh` prints it with `terraform console` and writes it between the markers.
- **CI:** the `monitoring` filter adds `docs/observability.md`; the registry and its schema are already in it.

Options considered:

- **The events table in the `docs` job, with a Node script at the root:** JavaScript renders a table more readably than HCL, but the checks split between two jobs and two tools.

#### Deploy script

D23's script is `monitoring/scripts/deploy.sh`, run by the owner from the project root as `bash monitoring/scripts/deploy.sh`, like `check-monitoring.sh`. It runs `set -euo pipefail` and never `set -x` (R54). In order:

1. **Commit:** stops before anything else when `git status --porcelain` prints anything, or when `HEAD` differs from `origin/main` after `git fetch origin main` (R55).
2. **Secrets:** exports `.env` with `set -a`, so Terraform reads the `TF_VAR_*` values; no value is printed (R50, R54).
3. **Plan:** the file is made by `mktemp`, and a `trap` on `EXIT` deletes it whether the script applies, stops or fails (R53). The script stops without `monitoring/terraform.tfstate`, since a folder without the local state, such as a new worktree, would plan to create every resource again; it then runs `terraform -chdir=monitoring init -lockfile=readonly`, which installs the locked provider, and `terraform -chdir=monitoring plan -out=<file>` (R50).
4. **Summary:** `terraform show -json <file>` read with `jq`, Terraform's documented machine-readable interface, since its text output is not stable across versions: the count of resources added, changed and destroyed, each resource by address under its action, any other action, such as forget, under its own list with the action's name, the moved and imported ones under their own lists, even with nothing else to change, since only an apply writes them to the state, and the destroys apart, after the other actions (R50).
5. **Confirmation:** only `yes`, typed as is, goes on; any other answer exits with nothing applied (R51).
6. **Apply:** `terraform -chdir=monitoring apply <file>`, the saved plan only (R52).
7. **Record:** a `POST` to Grafana's `/api/annotations` with `curl`, `TF_VAR_grafana_url` and `TF_VAR_grafana_auth`, tags `deployment` and `monitoring` and the SHA of `HEAD` as its text; a failure is reported with the SHA, for the owner to add the annotation by hand, and exits 1, the apply already done (R58).

`jq` is a prerequisite on the owner's machine, which the backtest also needs to read Loki's responses.

#### Infinity and the Cloudflare token

Slice 5 reads Cloudflare's GraphQL Analytics API through the Infinity data source, as D24 secures it:

- **Owner's actions,** before slice 5: install the Infinity plugin from Grafana Cloud's plugin catalog, since installing it from Terraform needs a Grafana Cloud token over the organization for that alone; and create the Cloudflare token, with Account Analytics: Read only, limited to the project's account (R56).
- **Data source:** a `grafana_data_source` of Infinity's type, in the shared Infinity file of Terraform layout, that sends the token as an `Authorization: Bearer` header from `secure_json_data_encoded`, with `https://api.cloudflare.com` as its only allowed host (R57).
- **Variable:** `cloudflare_analytics_token`, `sensitive`, with no default, set from `.env` as `TF_VAR_cloudflare_analytics_token`, which `.env.example` adds empty; the account's ID, not secret, is `TF_VAR_cloudflare_account_id`.
- **Queries:** POSTs to `/client/v4/graphql` with Infinity's backend parser, the one alerts can read, each filtered on the account and on the time range of its panel or alert. The GraphQL text is written in the slice from this table:

| Query | Dataset | Filter | Returns, grouped by | Read by |
|---|---|---|---|---|
| R2 operations | `r2OperationsAdaptiveGroups` | The account's buckets | The sum of requests, by hour, bucket, action type and response status | DSH3's operations panels; ALR18's and ALR20's Class A and Class B, from the action types |
| R2 storage | `r2StorageAdaptiveGroups` | The account's buckets | The largest payload and metadata size and object count, by hour and bucket | DSH3's stored data and object count; ALR18's storage |
| R2 bytes retrieved | `r2OperationsAdaptiveGroups` | The account's buckets | The sum of response bytes, by hour and bucket | DSH3's bytes retrieved |
| Capture's invocations | `workersInvocationsAdaptive` | Capture's script | CPU time's p50 and p99, the sums of subrequests and invocations, whose ratio is the mean per invocation, and the invocations by status, by hour **DI18** | DSH2's CPU time, subrequests and cut-off invocations; ALR17 |

- **Class A and Class B:** an action type's class is a local, a map from each action type to its class as Cloudflare's R2 pricing lists it, so a query sums its requests by class. The pricing's free operations, such as `DeleteObject`, count in neither class, and no panel shows them apart. An action type the pricing does not list, such as `GetBucketNotificationConfiguration` or `GetBucketSippyConfiguration`, counts as Class A. **DI20**
- **ALR18's 30 days:** its queries read a fixed relative range, `now-30d` to `now`; the operations are summed by class, and storage's use is its mean over the range, in GB-month.
- **ALR20's operations per run:** a server-side Math expression divides the 24 h sum of `bikesharing-lakehouse`'s Class A and Class B operations, from the R2 operations query, by the 24 h count of `run_finished` in REC4, so the alert joins both data sources.
- **Checked first by slice 5,** with the Spec's own checks (D5, D13): that `workersInvocationsAdaptive` gives the subrequests and invocations, and its status for an invocation cut off for CPU; that `r2OperationsAdaptiveGroups` gives the response bytes; and that the account's `maxDuration` and `notOlderThan` allow ALR18's 30 days. A fact that does not hold returns to the Plan before its panel or alert is built.

#### Panel sizes

A playlist shows each dashboard from its top, with no scrolling (D20), about three lines of panels 8 units high and their row headers on a 1080p screen in kiosk mode. The panels' size follows one rule on Grafana's grid of 24 columns, within D10's shared layout, so each dashboard shows as much as fits:

- **Width 12,** two panels a line, when the whole dashboard fits one screen at that width; **width 8,** three a line, otherwise.
- **Height 8** for a panel; 4 for a stat, which shares its panel's line with the stats of the same panel (e.g. ALR18's three measures).
- **A status dot** (DSH8) is 2 high and 4 wide, the six components on one line. **DI24**
- **A line with fewer panels** widens them to fill its 24 columns, so a row leaves no gap.

| Dashboard | Width | In the playlist |
|---|---|---|
| DSH1 Source | 8 | Every panel |
| DSH2 Capture | 8 | Every panel but Response size |
| DSH3 Storage | 8 | Every panel |
| DSH4 Pipeline | 8 | The Service · Runs row |
| DSH5 Web | 12 | Every panel |
| DSH6 Monitoring | 12 | Every panel |
| DSH7 Home, DSH8 Showcase | 8 | Not in the playlist; each fits one screen |

Options considered:

- **Width 12 on every dashboard:** larger panels, read better from a distance, but DSH2's Data row and part of DSH3's Service row fall below the screen.
- **A second Pipeline dashboard for the playlist,** with DSH4's Maintenance and Data rows: the playlist would show the pipeline whole, but it adds a dashboard, against D10's one per component, for the playlist alone.

#### Tests

The configuration is tested with `terraform test`, the mock provider and `command = plan`, as `.claude/rules/code/terraform.md` sets, one file per subject in `monitoring/tests/`:

- `recording_rules.tftest.hcl` (new): each REC's expression, interval, offset, the pipeline's from `run_settings.json`, labels and title.
- `dashboards.tftest.hcl` (new): the dashboards' shared settings, D19's colours, the 24 h range and the grid, and the playlist.
- `dsh<N>_<folder>.tftest.hcl` (new), one per dashboard: its panels, range, variable and annotations, and DSH8's lack of variables, Infinity and alert state.
- `alerting.tftest.hcl` (rewritten): the notifications, routing and template, the derived thresholds, and the assertions shared by alerts of several components or by every rule; the runs of ALR5, ALR9 and ALR14 are removed, and their part of the assertions shared with other alerts, in the slice that retires them (D9).
- `alerting_<component>.tftest.hcl` (new), one per component file: each alert's series, threshold, state with no series (D21) and `runbook_url`.
- `catalog.tftest.hcl` (new): the catalog checks.
- `infinity.tftest.hcl` (new): the Infinity data source's secure header and its only allowed host.

The three scripts, `deploy.sh`, `backtest.sh` and `render-events.sh`, wrap `git`, `terraform`, `curl` and `jq` and are run by the owner only, as `check-monitoring.sh` is: they are verified by Demonstration in the slice that writes them, since a failure shows in their output and costs a rerun, and `render-events.sh`'s output is also checked by `catalog.tftest.hcl`.

Options considered:

- **A written procedure with queries pasted in Grafana's Explore:** no code to keep, but 16 rules compared by hand, and a gap told from a 0 by reading a chart.

### 2.2 Decision summary

| # | Applies to | Decision | Reason | R | Decided at |
|---|---|---|---|---|---|
| 1 | [D4](#d4-one-event-counter-per-component-and-one-rule-per-measure), [D13](#d13-dsh3-storage-shows-r2s-use-per-bucket-per-hour), [Slices](#slices) | Capture's `attempts`, the writes of an object to R2, is renamed `write_attempts`, a descriptive snake_case name as the registry's; REC1's label and DSH3's Write retries read it. **refines [s020 › D7](../spikes/s020-grafana-monitoring-approach.md#d7-one-design-built-in-vertical-slices)** **refines [d004 › D9](d004-bronze-data-capture.md#d9-capture-logs)** | s020 set the rename and no name; `write_attempts` names what it counts, as the code does, with no provider in it | R14, R40 | Plan |
| 2 | [D23](#d23-the-monitoring-deploys-with-one-command), [D24](#d24-security-of-the-shared-dashboard-the-cloudflare-token-and-the-deploy-script), [Deploy script](#deploy-script), [Slices](#slices) | The deploy script deploys only the latest commit of `main` and records it as a Grafana annotation tagged `deployment` and `monitoring`, Grafana's deployment marker, as [ADR-0044](../decisions/0044-deployments-tagged-with-their-commit.md) sets; each slice is its own PR **→ #6** | Grafana has no deployment tag; an annotation stays out of Terraform's state, so no plan changes with each deployment | R55, R58 | Plan review |
| 3 | [D6](#d6-alr16-warns-on-the-second-day-without-a-vacuum), [D21](#d21-an-alert-with-no-series-follows-its-meaning-and-one-that-fails-notifies) | ALR16 expects the tables with the vacuum task's outcome over 7 d, `table_vacuumed` or its `maintenance_failed`, Prometheus's pattern for a series that disappears; with no series it is Normal | The vacuum task writes one of the two for every Delta table each maintenance day, so new tables are watched with no list to keep | R24, R26, R27 | Plan review |
| 4 | [D4](#d4-one-event-counter-per-component-and-one-rule-per-measure), [Recording rule windows](#recording-rule-windows) | Capture's rules read with an offset of 200 s, a pass's longest duration plus the push and Loki's margin, the rule the pipeline's offset follows **→ DI14** | A shorter offset loses the events of slow passes, the failing ones ALR6 counts; the owner accepts the delay | R11 | Plan review |
| 5 | [D5](#d5-each-alert-reads-a-series-with-its-threshold-of-today), [D13](#d13-dsh3-storage-shows-r2s-use-per-bucket-per-hour), [D17](#d17-dsh7-home-shows-each-components-status-and-key-figure), [Infinity](#infinity-and-the-cloudflare-token) | ALR18 compares the last 30 days' use of R2 with its monthly free tier, SRE's resource exhaustion alert over a sliding window, in place of the month's use projected to its end | An alert's range cannot start on the month's first day, and the current time in Infinity's parser is not documented | R19 | Plan review |
| 6 | [Slices](#slices), [Backtest](#backtest) | Slices 3 and 4 ship in two PRs each, the recording rules and then the dashboards and alerts, so the backtest runs on applied rules before their alerts exist. **refines #2** | The deploy script applies only the latest commit of `main`, so one PR per slice would create the rules and their alerts in one apply | R13, R31 | Steps |
| 7 | [Terraform layout](#terraform-layout) | Each rebuilt alert builds its `events_query`, the notification's link to its events in Explore, from its REC's selector, the registry's events that list it and its own filters; a new alert leaves it empty | D9 keeps the notification's layout, and the alert's expression, now PromQL over series, no longer holds the events' LogQL | R32 | Steps review |
| 8 | [Recording rule windows](#recording-rule-windows), [Step 20](#step-20--the-pipelines-rules) | The pipeline's cadence and timeout come from a `run_settings` variable, `null` by default, that falls back to `run_settings.json`, so a test sets them; HashiCorp's input variables as the test injection point | `terraform test` overrides variables, resources, data sources and module outputs, never a local ([Tests](https://developer.hashicorp.com/terraform/language/tests)) | R12 | Steps review |

### 2.3 File layout

```text
.
├── .env.example                                  (modified)  TF_VAR_cloudflare_analytics_token and TF_VAR_cloudflare_account_id, empty (slice 5)
├── .claude/rules/code/terraform.md               (modified)  Structure: files by component (Terraform layout); the owner's plan and apply through deploy.sh (Deploy script)
├── .github/workflows/ci.yml                      (modified)  the monitoring filter adds docs/observability.md (slice 1)
├── contracts/
│   ├── capture-logs.json                         (modified)  capture's renamed field (slice 2)
│   ├── log-events.schema.json                    (modified)  an event with needs_action true lists at least one alert (slice 1)
│   └── log-events.registry.json                  (modified)  stage_drained's needs_action false, ALR9 and ALR14 retired (slice 1); capture's renamed field (slice 2); each alert's events, as its slice rebuilds or adds it
├── capture/
│   ├── src/                                      (modified)  the renamed field in pass.js, storage.js and log.js (slice 2)
│   └── test/                                     (modified)  the registry test reads capture's events from its code (slice 1); the renamed field (slice 2)
├── docs/
│   ├── architecture.md                           (modified)  monitoring through recording rules and dashboards; Monitoring security with DSH8's shared dashboard
│   ├── observability.md                          (modified)  the catalog's sections (D2, slice 1), and each slice's entries and runbooks; REC17, and ADR-0054's cadences in Alerts; Query costs (DI30)
│   ├── testing-strategy.md                       (modified)  Terraform: the catalog tests and the filter's docs/observability.md (slice 1)
│   └── sources/
│       ├── cloudflare.md                         (modified)  the GraphQL Analytics API facts that slice 5 checks
│       └── grafana-cloud.md                      (modified)  the facts that slices 3, 5 and 6 check (data source proxy, Infinity, Stat view, failed recording rules)
└── monitoring/
    ├── variables.tf                              (modified)  cloudflare_analytics_token, sensitive, and cloudflare_account_id; run_settings, null but in tests
    ├── locals.tf                                 (modified)  recording_rules, the new thresholds (ALR17 to ALR22), R2's action classes, the events table
    ├── alert_rules.tf                            (removed)   its alerts move to the component files, slice by slice; removed in slice 7
    ├── synthetic_check.tf                        (removed)   moves to web.tf (slice 1)
    ├── source.tf                                 (new)       Source's folder, DSH1 and ALR10
    ├── capture.tf                                (new)       Capture's folder, REC1 to REC3, REC17, DSH2, ALR6, ALR11, ALR15 and ALR17
    ├── storage.tf                                (new)       Storage's folder, DSH3, ALR18 and ALR20
    ├── pipeline.tf                               (new)       Pipeline's folder, REC4 to REC7 and REC9 to REC16, DSH4, ALR1, ALR2, ALR7, ALR16, ALR19 and ALR21
    ├── web.tf                                    (new)       Web's folder, the synthetic check, DSH5, ALR3 and ALR4
    ├── monitoring.tf                             (new)       Monitoring's folder, DSH6, ALR8, ALR12, ALR13 and ALR22
    ├── dashboards.tf                             (new)       D10's and D19's shared settings, DSH7, DSH8 and the playlist
    ├── folders.tf                                (new)       the root folder, bikesharing, parent of each component's folder (slice 3)
    ├── infinity.tf                               (new)       the Infinity data source (slice 5)
    ├── modules/error_budget_alert/               (modified)  the titles of its rule group and rules as outputs (slice 1); ALR6 over REC17, its page and ticket levels in two rule groups
    ├── templates/notification.tmpl               (modified)  the alert's link targets its runbook_url (D8)
    ├── scripts/
    │   ├── deploy.sh                             (new)       D23's deploy script (slice 1)
    │   ├── backtest.sh                           (new)       P2's backtest (slice 3)
    │   └── render-events.sh                      (new)       writes the catalog's events table (slice 1)
    └── tests/
        ├── alerting.tftest.hcl                   (modified)  the shared alerting and the assertions shared by several components; ALR5's, ALR9's and ALR14's assertions removed
        ├── alerting_<component>.tftest.hcl       (new)       one per component: each alert's series, threshold, state with no series and runbook_url
        ├── recording_rules.tftest.hcl            (new)       each REC
        ├── dashboards.tftest.hcl                 (new)       the dashboards' shared settings and the playlist
        ├── dsh<N>_<folder>.tftest.hcl            (new)       one per DSH
        ├── catalog.tftest.hcl                    (new)       the catalog checks
        └── infinity.tftest.hcl                   (new)       the Infinity data source (slice 5)
```

### 2.4 Components

#### `recording_rules`

- **Responsibility:** the single definition of every recording rule over logs, REC17 aside (Recording rule windows), from which the rules, `backtest.sh` and `recording_rules.tftest.hcl` read (Backtest, Recording rule windows).
- **Location:** `monitoring/locals.tf`
- **Contract:** a map by REC ID; `expr` is derived from the other attributes, never written by hand.

```hcl
recording_rules = {
  REC5 = {
    title      = "REC5 Duration"                     # starts with its ID (P4)
    component  = "pipeline"                          # its Grafana folder and file
    metric     = "pipeline:duration_seconds:max_run" # Series names
    kind       = "measure"                           # "counter" or "measure"
    selector   = "{service_name=\"pipeline\"}"
    events     = ["run_finished", "node_finished", "table_compacted", "table_vacuumed", "retention_applied", "log_cleaned"]
    field      = "duration_s"                        # null for a counter
    per_system = false                               # true: field is read under each system's object (REC10)
    scale      = 1                                   # to base units, e.g. 0.001 for *_ms, 1000000 for *_mb
    labels     = ["event", "node", "table"]          # D4's tables
    interval_s = local.run_settings.cadence_min * 60
    offset_s   = local.run_settings.timeout_s + 60
    expr       = "<LogQL built from the attributes above>"
  }
}
```

#### Scripts

- **Responsibility:** the owner's commands for `monitoring/`, run from the project root.
- **Location:** `monitoring/scripts/`
- **Contract:**

```bash
# Checks the commit, plans, shows the summary, asks, applies, records the deployment (Deploy script).
# Exit 0: applied and recorded, or no change to apply (said, with no question).
# Exit 1: stopped (a missing tool, .env or Terraform state, uncommitted changes, a commit that is not the latest of main, an answer other than yes) or failed (the annotation's included).
bash monitoring/scripts/deploy.sh

# Checks one recording rule against the logs of one UTC day, yesterday by default (Backtest).
# Exit 0: every check passes. Exit 1: a check fails. Exit 2: unknown ID, bad date or missing variable.
bash monitoring/scripts/backtest.sh <REC ID> [YYYY-MM-DD]

# Writes the registry's events table between the catalog's markers (Catalog checks). Exit 0, or 1 on a failure.
bash monitoring/scripts/render-events.sh
```

### 2.5 Test plan

A Test is a `terraform test` run with the mock provider (Tests), at unit level; its file is named in the row.

| R | Method | What is verified | Level |
|---|---|---|---|
| R1 | Inspection | The catalog's entries hold no expression, threshold, window or panel layout | — |
| R2 | Inspection | Each slice's PR changes the catalog in the commit of its artefacts | — |
| R3 | Inspection | The catalog's sections and their order | — |
| R4 | Test | `catalog.tftest.hcl`: artefact IDs against catalog rows, both ways, retired rows excepted | unit |
| R5 | Test | `catalog.tftest.hcl`: the events table against the one rendered from the registry | unit |
| R6 | Inspection | Each runbook says what the alert means, how to check it and what to do | — |
| R7 | Test | `alerting.tftest.hcl` and `alerting_<component>.tftest.hcl`: every alert but ALR12 carries `runbook_url` to its entry | unit |
| R8 | Test | `catalog.tftest.hcl`: alerts in force against runbook headings, both ways | unit |
| R9 | Test | `recording_rules.tftest.hcl`: REC1 and REC4 count their component's events by D4's labels | unit |
| R10 | Test | `recording_rules.tftest.hcl`: REC2, REC3, REC5 to REC7 and REC9 to REC16 read their field, scaled to base units | unit |
| R11 | Test | `recording_rules.tftest.hcl`: capture's rules evaluate every 60 s, with an `offset` of 240 s in the expression | unit |
| R12 | Test | `recording_rules.tftest.hcl`: the pipeline's interval is 5 min and at most half the cadence of `run_settings.json`, the expression's `offset` follows its timeout, and the relative time range ends at `now` | unit |
| R13 | Test, Demonstration | `recording_rules.tftest.hcl`: a counter sums and a measure takes the largest; `backtest.sh` on real logs | unit; — |
| R14 | Test | `recording_rules.tftest.hcl`: each rule's labels are D4's, `error` never among them | unit |
| R15 | Test | `alerting.tftest.hcl` and `alerting_<component>.tftest.hcl`: each alert's data source is D5's, never Loki | unit |
| R16 | Test | `alerting.tftest.hcl` and `alerting_<component>.tftest.hcl`: each rebuilt alert's ID, labels and threshold local | unit |
| R17 | Test | `alerting_monitoring.tftest.hcl`: ALR13's three new thresholds at 80% | unit |
| R18 | Test | `alerting_capture.tftest.hcl`: ALR17's conditions and urgency | unit |
| R19 | Test, Demonstration | `alerting_storage.tftest.hcl`: ALR18's 30-day range, conditions and urgency; its figures on Cloudflare's data in slice 5 | unit; — |
| R20 | Test | `alerting_pipeline.tftest.hcl`: ALR19's window, threshold and urgency | unit |
| R21 | Test | `alerting_storage.tftest.hcl`: ALR20's window, thresholds and urgency | unit |
| R22 | Inspection | ALR19's, ALR20's and ALR21's thresholds are named locals, the first two with their baseline | — |
| R23 | Inspection | ALR19's and ALR20's catalog entries hold the re-baselining steps | — |
| R24 | Test | `alerting_pipeline.tftest.hcl`: ALR16's reference of 7 d over the vacuum task's outcome, its window of 50 h, per table, page | unit |
| R25 | Test | `alerting_pipeline.tftest.hcl`: ALR21 reads REC6 and REC16 against 1,718 MB, ticket | unit |
| R26 | Test | `alerting.tftest.hcl` and `alerting_<component>.tftest.hcl`: those alerts' `no_data_state` is OK | unit |
| R27 | Test | `alerting_monitoring.tftest.hcl`: ALR8's expression fires on the absence of its component's series over its silence window | unit |
| R28 | Test | `alerting.tftest.hcl` and `alerting_<component>.tftest.hcl`: every alert's `exec_err_state` is Error, with its urgency label | unit |
| R29 | Test | `alerting_monitoring.tftest.hcl`: ALR22's metric, 30 min and urgency | unit |
| R30 | Demonstration | Slice 6 breaks a recording rule on purpose and reads the metric | — |
| R31 | Demonstration | After each slice's apply: series written, alerts without Error, sources with data, `backtest.sh`'s output in the PR | — |
| R32 | Test, Inspection | The existing tests of the notifications, routing, IRM and the synthetic check keep passing, their assertions unchanged; the notification's layout, routing and the heartbeat checks unchanged in the diff | unit; — |
| R33 | Demonstration | Slice 7's apply, at least 3 days after the latest series started; ALR6 and REC17 in the same apply | — |
| R34 | Test | `dashboards.tftest.hcl`: the grid; `dsh1_source.tftest.hcl` to `dsh6_monitoring.tftest.hcl`: DSH1 to DSH6's rows and panel order | unit |
| R35 | Test | `dsh1_source.tftest.hcl` to `dsh6_monitoring.tftest.hcl`: each alert's panel shows its state, and its threshold line where it has one | unit |
| R36 | Test | `dashboards.tftest.hcl`: the default range; `dsh1_source.tftest.hcl` to `dsh7_home.tftest.hcl`: DSH1 to DSH7 open on 24 h | unit |
| R37 | Test | `dsh1_source.tftest.hcl`, `dsh2_capture.tftest.hcl` and `dsh4_pipeline.tftest.hcl`: DSH1, DSH2 and DSH4's `system` variable | unit |
| R38 | Test | `dsh1_source.tftest.hcl`: DSH1's panels, annotations and variable | unit |
| R39 | Test | `dsh2_capture.tftest.hcl`: DSH2's panels, annotations and variable | unit |
| R40 | Test | `dsh3_storage.tftest.hcl`: DSH3's panels and annotations | unit |
| R41 | Test | `dsh4_pipeline.tftest.hcl`: DSH4's panels, annotations and variable | unit |
| R42 | Test | `dsh5_web.tftest.hcl`: DSH5's panels | unit |
| R43 | Test | `dsh6_monitoring.tftest.hcl`: DSH6's panels | unit |
| R44 | Test, Demonstration | `dsh7_home.tftest.hcl`: DSH7's cards and links; their colours and grey on live alerts in slice 6 | unit; — |
| R45 | Test, Demonstration | `dsh8_showcase.tftest.hcl`: DSH8's title and share; its link opened with no Grafana session | unit; — |
| R46 | Test | `dsh8_showcase.tftest.hcl`: DSH8 reads series only, fixed 24 h, statuses as dots, no variables, tag annotations, links or alert state | unit |
| R47 | Test | `dsh8_showcase.tftest.hcl`: each DSH8 panel equals its panel of origin but for D18's departures | unit |
| R48 | Test | `dashboards.tftest.hcl`: each meaning's colour of D19 | unit |
| R49 | Test | `dashboards.tftest.hcl`: the playlist's dashboards, order and 20 s | unit |
| R50 | Demonstration | Slice 1: `deploy.sh` loads `.env`, saves the plan and shows its summary | — |
| R51 | Demonstration | Slice 1: an answer other than yes applies nothing | — |
| R52 | Demonstration | Slice 1: the apply reads the saved plan | — |
| R53 | Demonstration | Slice 1: no plan file left after an apply, a stop or a failure | — |
| R54 | Demonstration, Inspection | Slice 1: no `TF_VAR_*` value in the output; no `set -x` in the scripts | — |
| R55 | Demonstration | Slice 1: an uncommitted change, and a commit that is not the latest of `main`, each stop the script before it plans | — |
| R56 | Inspection | The owner's token in Cloudflare's console: Account Analytics: Read, on the project's account | — |
| R57 | Test | `infinity.tftest.hcl`: the Infinity data source's secure header and its only allowed host | unit |
| R58 | Demonstration | Slice 1: after its apply, the annotation with the commit's SHA in Grafana | — |
| R59 | Test | `recording_rules.tftest.hcl`: REC17 sums REC1 over 5 min, every 300 s, by its four labels | unit |
| R60 | Test, Demonstration | `alerting_capture.tftest.hcl`, `alerting_pipeline.tftest.hcl` and `alerting_storage.tftest.hcl`: each alert's interval and the step of the series it reads, and no window of ALR6's levels shorter than its interval; after the apply, a day's rise of `grafanacloud_instance_metrics_query_unadjusted_usage`, times 30, below 10% of the allowance | unit; — |

### 2.6 Breaking changes

| File | Why it breaks | Strategy |
|---|---|---|
| `contracts/log-events.registry.json` | Capture's `attempts` becomes `write_attempts` (#1), and capture's logs are append-only | The catalog's Level and field names records the Worker version and date of the change and the name before it, so a query over both periods accepts both; REC1 reads only its last interval, so it reads the new name only |
| `contracts/log-events.schema.json` | An event with `needs_action` true must list an alert | Slice 1 sets `stage_drained`'s `needs_action` to false in the same commit, so the registry meets the schema when it lands |

### 2.7 What does not change

- **The pipeline:** no event, field or setting; `run_settings.json` is read, never changed (Out of scope).
- **Capture:** only its field's name (#1) and its registry test change; no behaviour.
- **Notifications:** `notification_policies.tf`, `contact_points.tf`, `irm.tf` and `message_template.tf`, but for the runbook link in `templates/notification.tmpl` (R32).
- **The heartbeat checks** in Healthchecks.io, ALR12, and ALR4's check script `monitoring/checks/published_file_age.js`.
- **Terraform's state** stays on the owner's machine ([ADR-0051](../decisions/0051-monitoring-configuration-as-code.md)).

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

- **jq 1.7.1,** the build macOS ships at `/usr/bin/jq`, which `deploy.sh` (slice 1) and `backtest.sh` (slice 3) read JSON with; already in place. Verify: `jq --version` prints `jq-1.7.1-apple`.

The Infinity plugin and the Cloudflare token ([Infinity and the Cloudflare token](#infinity-and-the-cloudflare-token)) are Owner steps at the start of slice 5, not prerequisites: only that slice uses them, and a token created when first used is not exposed before.

<!-- Step format: Status · Who · Commit (`<type>: dNNN.sN <description>`) · R · Model · Review · Records (optional); then Scope (the result, files and tests: a reviewer knows the diff from it), Reads (what, where, why), Do (numbered actions, one verb each, only files in Scope), Check (yes/no). -->

A step that builds an artefact writes its catalog entry in the same commit (R2), so an alert's step touches its component's file, `alerting.tftest.hcl` and the catalog, and, where it applies, `locals.tf` and the registry: up to five files, one reviewable result. Step 8's rename touches every file that names the field.

Each slice's PR follows CLAUDE.md › Branches, PRs and CI: `Refs #N`, the last one `Closes #N`, and the branch is recreated from `main` after each merge. An Owner step that merges and applies follows `.claude/rules/code/terraform.md`: Claude states the expected summary beforehand, and an extra change or any destroy is answered no until it is explained.

### Step 1 — Resources of one component in its file

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `refactor: d012.s1 monitoring resources of one component in its file`
- **R:** R32
- **Model:** sonnet · medium
- **Review:** no

#### Scope

`monitoring/` grouped as [Terraform layout](#terraform-layout) sets for slice 1, with every resource address unchanged:

- `monitoring/capture.tf` (new): ALR6's `module "error_budget_alert"`.
- `monitoring/monitoring.tf` (new): `grafana_rule_group.watchdog` (ALR12).
- `monitoring/web.tf` (new): `grafana_synthetic_monitoring_check.published_file_age`, from `synthetic_check.tf` (removed).
- `monitoring/checks/published_file_age.js` (modified): its comment names `web.tf` (**DI1**).
- `monitoring/alert_rules.tf` (modified): keeps `grafana_folder.alerts` and the `events` and `thresholds` groups; `query_type = "instant"` on the `data` blocks of `events`, so a plan shows only real changes ([Carried-over inputs](#carried-over-inputs)).
- Tests: `alerting.tftest.hcl` and `irm.tftest.hcl` unchanged and passing (R32).

#### Reads

- This design › [Terraform layout](#terraform-layout): the files and what moves in slice 1.
- This design › [Carried-over inputs](#carried-over-inputs), the permanent diff: why `query_type` is set.
- `monitoring/alert_rules.tf`, lines 460–530: the module and the watchdog group to move.

#### Do

1. Move `module "error_budget_alert"` to `monitoring/capture.tf`.
2. Move `grafana_rule_group.watchdog` to `monitoring/monitoring.tf`.
3. Move the content of `monitoring/synthetic_check.tf` to `monitoring/web.tf` and remove the file.
4. Set `query_type = "instant"` on each `data` block of `grafana_rule_group.events`.
5. Run `bash monitoring/scripts/check-monitoring.sh`.

#### Check

- `bash monitoring/scripts/check-monitoring.sh` passes, with no test file changed.
- The plan of Step 7 shows no change to the moved resources, except the synthetic check's script, for its comment (checked there, **DI1**).

### Step 2 — An event that needs action lists its alert

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d012.s2 an event that needs action lists its alert`
- **R:** —
- **Model:** sonnet · medium
- **Review:** no

#### Scope

The registry contract of s020 › D7's slice 1, with capture's test reading its events from its code:

- `contracts/log-events.schema.json`: an event with `needs_action` true has `alerts` with at least one item.
- `contracts/log-events.registry.json`: `stage_drained`'s `needs_action` false, in the same commit ([Breaking changes](#26-breaking-changes)).
- `capture/test/contract/log-events-registry.test.js`: the events capture writes are taken from its source code, not from a list in the test, and each is registered.
- `monitoring/tests/alerting.tftest.hcl`: the run of ALR9's selection removed, since no actionable event is left without an alert (**DI2**).
- Tests: capture's contract test, and the pipeline's tests that validate the registry against its schema.

#### Reads

- s020 › [D7](../spikes/s020-grafana-monitoring-approach.md#d7-one-design-built-in-vertical-slices), slice 1: the contract's content.
- `.claude/rules/code/testing.md` › Contracts between components: a component validates the registry and checks its own use of it.
- `capture/test/contract/log-events-registry.test.js` and `capture/test/registry.js`: how the test lists capture's events today.
- `capture/src/log.js`: how capture names an event when it writes it, which the test reads.

#### Do

1. Write the schema rule in `contracts/log-events.schema.json`, and run the tests to see `stage_drained` fail (red).
2. Set `stage_drained`'s `needs_action` to false in `contracts/log-events.registry.json` (green).
3. Rewrite `capture/test/contract/log-events-registry.test.js` to read capture's events from `capture/src/`.
4. Run both components' tests.

#### Check

- `npm test --prefix capture` passes.
- `bash pipeline/scripts/check-pipeline.sh` passes.
- A temporary event name added to a `capture/src/` log call fails the contract test; reverted.

### Step 3 — ALR9 and ALR14 retired

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d012.s3 ALR9 and ALR14 retired`
- **R:** R2, R32
- **Model:** sonnet · medium
- **Review:** code

#### Scope

ALR9 and ALR14 retired ([D5](#d5-each-alert-reads-a-series-with-its-threshold-of-today)), now that Step 2's check replaces them:

- `monitoring/alert_rules.tf`: their rules removed from `grafana_rule_group.events`, with any local only they read.
- `monitoring/tests/alerting.tftest.hcl`: their remaining runs removed, and their part of shared assertions (D9).
- `docs/observability.md`: their rows marked retired, with no runbook (D8).

#### Reads

- This design › [D9](#d9-each-alert-is-rebuilt-in-place-and-checked-after-its-deployment), Must not break: what a retired alert's tests lose.
- `docs/observability.md` › Alerts: the rows of ALR9 and ALR14 and how a retired row is marked (ALR5's form, if any).

#### Do

1. Remove their rules, and locals only they read, from `monitoring/alert_rules.tf`.
2. Remove their runs and assertions from `monitoring/tests/alerting.tftest.hcl`.
3. Mark their rows retired in `docs/observability.md`.
4. Run every check.

#### Check

- `bash monitoring/scripts/check-monitoring.sh`, `npm test --prefix capture` and `bash pipeline/scripts/check-pipeline.sh` pass.
- `grep -rnE "ALR(9|14)\b" monitoring contracts` prints nothing.

### Step 4 — Catalog sections and events table

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d012.s4 catalog sections and events table rendered from the registry`
- **R:** R1, R3, R5
- **Model:** opus · medium
- **Review:** no

#### Scope

The catalog's structure of [D2](#d2-the-catalog-opens-with-a-map-by-component-then-one-section-per-kind-of-artefact), and its events table rendered from the registry ([Catalog checks](#catalog-checks)):

- `docs/observability.md`: D2's sections in D2's order, with the entries that exist today; the events table between `<!-- events:start -->` and `<!-- events:end -->`. Two contents stay until the step that replaces them (D1, D2): ALR6's burn rates and windows in Error budget alerts, until Step 43; and the query in Explore of the provider's minutes, as a provisional entry under Dashboards, until Step 14.
- `monitoring/locals.tf`: a local that renders the events table from `contracts/log-events.registry.json`.
- `monitoring/scripts/render-events.sh` (new): prints the local with `terraform console` and writes it between the markers ([Scripts](#scripts)).
- Tests: none here; Step 5 checks the table.

#### Reads

- This design › [D1](#d1-the-catalog-says-what-each-artefact-is-this-spec-its-values) and [D2](#d2-the-catalog-opens-with-a-map-by-component-then-one-section-per-kind-of-artefact): what an entry holds and the sections.
- `.claude/rules/docs/general.md` › Catalogs: the catalog's opening.
- `docs/observability.md`, whole: today's content to reorganize.
- `monitoring/scripts/check-monitoring.sh`: the scripts' style (`set -euo pipefail`, run from the root).

#### Do

1. Reorganize `docs/observability.md` into D2's sections, with the markers.
2. Write the events table local in `monitoring/locals.tf`.
3. Write `monitoring/scripts/render-events.sh`.
4. Run `bash monitoring/scripts/render-events.sh`.

#### Check

- `bash monitoring/scripts/render-events.sh` exits 0, and running it twice leaves `git diff` unchanged after the first run.
- The sections of `docs/observability.md` are D2's, in D2's order (Inspection, R3).
- No entry holds an expression, threshold, window or panel layout, but for the two contents kept until their step (Inspection, R1).

### Step 5 — Catalog checks in CI

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d012.s5 CI checks the catalog against the artefacts and the registry`
- **R:** R4, R5
- **Model:** opus · high
- **Review:** code

#### Scope

The runs of [Catalog checks](#catalog-checks) but the runbooks', which Step 40 adds:

- `monitoring/tests/catalog.tftest.hcl` (new): artefacts with no catalog entry, catalog entries with no artefact (retired rows excepted), and the events table against the registry, each with its `error_message`.
- `monitoring/modules/error_budget_alert/outputs.tf` (new): the titles of the module's rule group and rules, which the test reads (DI3).
- `.github/workflows/ci.yml`: the `monitoring` filter adds `docs/observability.md`.
- `docs/testing-strategy.md` › Monitoring: the catalog tests and the filter.
- Tests: `catalog.tftest.hcl`, tagged `Verifies d012 R4` and `Verifies d012 R5`.

#### Reads

- This design › [Catalog checks](#catalog-checks): the runs, their messages and how the catalog is read.
- `monitoring/tests/alerting.tftest.hcl`, its header: the mock provider and `command = plan`.
- `.claude/rules/code/ci.md`: the filter's form.
- `docs/testing-strategy.md` › Monitoring: the section to update.

#### Do

1. Write `monitoring/tests/catalog.tftest.hcl`.
2. Add `docs/observability.md` to the `monitoring` filter in `.github/workflows/ci.yml`.
3. Update `docs/testing-strategy.md` › Monitoring.
4. Run `bash monitoring/scripts/check-monitoring.sh`.

#### Check

- `bash monitoring/scripts/check-monitoring.sh` passes.
- Each run fails with its `error_message` when broken by hand: a catalog row removed, a row added with no artefact, a cell of the events table changed; each reverted.

### Step 6 — Deploy script

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d012.s6 deploy script for the monitoring`
- **R:** R50, R51, R52, R53, R54, R55, R58
- **Model:** opus · medium
- **Review:** code and security

#### Scope

`monitoring/scripts/deploy.sh` (new), as [Deploy script](#deploy-script) and [Scripts](#scripts) set. Verified by Demonstration in Step 7.

#### Reads

- This design › [Deploy script](#deploy-script) and [D24](#d24-security-of-the-shared-dashboard-the-cloudflare-token-and-the-deploy-script): the order and the security requirements.
- This design › [Scripts](#scripts): its exit codes.
- [ADR-0044](../decisions/0044-deployments-tagged-with-their-commit.md): the deployment record.
- `monitoring/scripts/check-monitoring.sh`: the scripts' style.

#### Do

1. Write `monitoring/scripts/deploy.sh`, in Deploy script's order.

#### Check

- `grep -n "set -x" monitoring/scripts/deploy.sh` prints nothing (R54).
- Each of Deploy script's seven points is in the script, in order (Inspection).

### Step 7 — Slice 1 merged and applied

- **Status:** ✅ done
- **Who:** Owner
- **Commit:** —
- **R:** R50, R51, R52, R53, R54, R55, R58
- **Model:** sonnet · low
- **Review:** no

#### Scope

PR 1 merged, `deploy.sh` demonstrated, and ALR9 and ALR14 removed from Grafana. Expected summary: 0 to add, 2 to change (`grafana_rule_group.events`, and `grafana_synthetic_monitoring_check.published_file_age["latest-station-count.json"]`, only for its script's comment, **DI1**), 0 to destroy.

#### Reads

- This design › [Deploy script](#deploy-script): what each demonstration shows.

#### Do

1. Open PR 1, wait for its checks, and rebase merge it.
2. Update local `main`.
3. Run `bash monitoring/scripts/deploy.sh` with a tracked file changed, and again on `HEAD~1` detached; revert both.
4. Run it on `main` and answer `no`.
5. Run it again and interrupt it with Ctrl-C at the confirmation.
6. Run it again and answer `yes`.
7. Open Grafana's alert rules and its annotations.

#### Check

- Do 3: each run stops before it plans (R55).
- Do 4: nothing applied, and no plan file left in the `mktemp` directory (R51, R53).
- Do 5: nothing applied, and no plan file left (R53).
- Do 6: the summary is the expected one, the apply reads the saved plan, no plan file is left (R50, R52, R53).
- No `TF_VAR_*` value appears in any output (R54).
- Grafana has an annotation tagged `deployment` and `monitoring` with the SHA of `main` (R58), and no ALR9 or ALR14.

### Step 8 — Capture's `attempts` renamed `write_attempts`

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d012.s8 capture logs write_attempts in place of attempts`
- **R:** R14
- **Model:** sonnet · medium
- **Review:** code

#### Scope

The rename of #1 in `feed_captured`, `feed_failed`, `index_refreshed` and `index_rejected`; `heartbeat_failed`'s `attempts` keeps its name:

- `capture/src/pass.js`, `capture/src/storage.js` and `capture/src/log.js` where it names the field.
- `capture/test/unit/storage.test.js`, `capture/test/unit/index-state.test.js`, `capture/test/integration/pass-failures.test.js`.
- `contracts/capture-logs.json` and `contracts/log-events.registry.json`: the field's new name.
- `docs/observability.md` › Level and field names: the rename, the name before it; the Worker version and date are added by Step 10, once deployed ([Breaking changes](#26-breaking-changes)).
- Tests: capture's unit, integration and contract tests.

#### Reads

- This design › Decision summary #1 and [Breaking changes](#26-breaking-changes).
- `docs/observability.md` › Level and field names: how a rename is recorded.

#### Do

1. Update the tests and `contracts/capture-logs.json` to the new name, and run them to see them fail (red).
2. Rename the field in `capture/src/` (green).
3. Rename it in `contracts/log-events.registry.json`.
4. Record the rename in `docs/observability.md` › Level and field names.
5. Run capture's tests.

#### Check

- `npm test --prefix capture` passes.
- `grep -rn "attempts" capture/src` shows only `write_attempts` and `heartbeat_failed`'s `attempts`.

### Step 9 — Slice 2 merged and capture deployed

- **Status:** ✅ done
- **Who:** Owner
- **Commit:** —
- **R:** —
- **Model:** —
- **Review:** no

#### Scope

PR 2 merged and capture deployed with `write_attempts`.

#### Reads

- [ADR-0044](../decisions/0044-deployments-tagged-with-their-commit.md): how capture is deployed and tagged.

#### Do

1. Open PR 2, wait for its checks, and rebase merge it.
2. Deploy capture from `main`, as ADR-0044 sets.
3. Note the Worker's version ID and the deploy's UTC time, for Step 10.
4. Query in Grafana's Explore `{service_name="capture"} | json | event="feed_captured"` after the next pass.

#### Check

- The events after the deploy carry `write_attempts` and no `attempts`.

### Step 10 — `recording_rules` and capture's rules

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d012.s10 capture's recording rules REC1 to REC3`
- **R:** R9, R10, R11, R13, R14
- **Model:** opus · high
- **Review:** code

#### Scope

The [`recording_rules`](#recording_rules) local and capture's rules, the first part of slice 3 (PR 3a, #6):

- `monitoring/locals.tf`: the `recording_rules` map with REC1 to REC3, each `expr` derived from its attributes as [Recording rule windows](#recording-rule-windows) sets; capture's interval (60 s) and offset (200 s) as locals, the offset's derivation from `capture/src/fetch.js`'s `LIMITS` in a comment.
- `monitoring/folders.tf` (new): the root folder, `bikesharing`. **DI5**
- `monitoring/capture.tf`: Capture's Grafana folder, inside the root folder, and one rule group per REC entry of the component, each writing its series of [Series names](#series-names) to the metrics data source.
- `monitoring/tests/recording_rules.tftest.hcl` (new): REC1 to REC3's expression, interval, offset, labels and title.
- `docs/observability.md`: the REC section's entries for REC1 to REC3; Level and field names gets Step 9's Worker version and date.
- Tests: `recording_rules.tftest.hcl`, tagged `Verifies d012 R9`, `R10`, `R11`, `R13`, `R14` as each run checks.

#### Reads

- This design › [D4](#d4-one-event-counter-per-component-and-one-rule-per-measure): REC1 to REC3's events, fields and labels.
- This design › [Series names](#series-names), [Recording rule windows](#recording-rule-windows) and [`recording_rules`](#recording_rules): names, expressions and the map's contract.
- [Grafana Cloud › Alerting](../sources/grafana-cloud.md#alerting): how a Grafana-managed recording rule is declared and where it writes.
- `capture/src/fetch.js`, its `LIMITS`: the values the offset derives from.

#### Do

1. Write `monitoring/tests/recording_rules.tftest.hcl` for REC1 to REC3, and run it to see it fail (red).
2. Write the `recording_rules` map and capture's locals in `monitoring/locals.tf`.
3. Write Capture's folder and rule groups in `monitoring/capture.tf` (green).
4. Write REC1 to REC3's entries and Step 9's version and date in `docs/observability.md`.
5. Run `bash monitoring/scripts/check-monitoring.sh`.

#### Check

- `bash monitoring/scripts/check-monitoring.sh` passes, `catalog.tftest.hcl` included.
- No REC's `expr` is a literal string in `monitoring/locals.tf` (Inspection).

### Step 11 — Backtest script

- **Status:** ✅ done
- **Who:** Claude, with the owner for Do 1
- **Commit:** `feat: d012.s11 backtest of a recording rule against its logs`
- **R:** R13
- **Model:** opus · medium
- **Review:** code and security

#### Scope

`monitoring/scripts/backtest.sh` (new), as [Backtest](#backtest) and [Scripts](#scripts) set, verified by Demonstration in Step 12; and `docs/sources/grafana-cloud.md`: Do 1's fact, that the token queries a data source through the proxy, with its date.

#### Reads

- This design › [Backtest](#backtest): the day, the queries, the checks and the output.
- This design › [Scripts](#scripts): its arguments and exit codes.
- `monitoring/scripts/deploy.sh`: how `.env` is loaded with no value printed.

#### Do

1. Ask the owner to query Loki's `labels` endpoint through Grafana's data source proxy with `TF_VAR_grafana_auth`, printing only the HTTP status; a status other than 200 stops the step and returns to the Plan.
2. Write `monitoring/scripts/backtest.sh`.
3. Write Do 1's fact in `docs/sources/grafana-cloud.md`.

#### Check

- Do 1 returns 200.
- `grep -n "set -x" monitoring/scripts/backtest.sh` prints nothing (R54).
- Each check of a counter and of a measure in Backtest is in the script (Inspection).

### Step 12 — PR 3a merged, applied and backtested

- **Status:** ✅ done
- **Who:** Owner
- **Commit:** —
- **R:** R13, R31
- **Model:** sonnet · low
- **Review:** no
- **Records:** for REC1, REC2 and REC3, the UTC day backtested and each check of `backtest.sh` with its two values and its result; threshold: the two values equal; window: that day; source: Loki through Grafana's data source proxy, whose logs expire.

#### Scope

Capture's rules in production and checked against their logs. Expected summary: to add, the root folder `bikesharing`, Capture's folder and the three rule groups of REC1 to REC3; nothing to change or destroy. **DI5**

#### Reads

- This design › [Backtest](#backtest), Output.

#### Do

1. Open PR 3a, wait for its checks, and rebase merge it.
2. Apply with `bash monitoring/scripts/deploy.sh`.
3. Query each series of REC1 to REC3 in Grafana's Explore, on the metrics data source.
4. Run `bash monitoring/scripts/backtest.sh` for REC1, REC2 and REC3, on a UTC day after Step 9's deploy, since REC1 reads `write_attempts`.
5. Keep the three outputs for PR 3b.

#### Check

- Each series has samples, and none is 0 for REC1 (R31).
- Each backtest exits 0 (R13).

### Step 13 — Shared dashboard settings

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d012.s13 dashboards' shared settings and colours`
- **R:** R36, R48
- **Model:** opus · medium
- **Review:** no

#### Scope

The shared settings every dashboard reads ([Dashboards as code](#dashboards-as-code)), the start of PR 3b:

- `monitoring/dashboards.tf` (new): D10's defaults (24 h range, the `system` variable, the deployment annotations), D19's colours by meaning, and the grid of [Panel sizes](#panel-sizes) as locals.
- `monitoring/tests/dashboards.tftest.hcl` (new): the colours and the defaults, tagged `Verifies d012 R36` and `R48`.

#### Reads

- This design › [D10](#d10-every-dashboard-shares-one-layout), [D19](#d19-every-dashboard-gives-a-colour-one-meaning) and [Panel sizes](#panel-sizes).
- This design › [Dashboards as code](#dashboards-as-code): one definition per panel and setting.

#### Do

1. Write `monitoring/tests/dashboards.tftest.hcl` for the shared settings, and run it to see it fail (red).
2. Write the locals in `monitoring/dashboards.tf` (green).
3. Run `bash monitoring/scripts/check-monitoring.sh`.

#### Check

- `bash monitoring/scripts/check-monitoring.sh` passes.

### Step 14 — DSH1 Source

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d012.s14 DSH1 Source`
- **R:** R34, R35, R36, R37, R38
- **Model:** opus · medium
- **Review:** no

#### Scope

- `monitoring/source.tf` (new): Source's Grafana folder, DSH1's panels as locals, and its `grafana_dashboard`, with D11's panels, annotations and variable.
- `monitoring/tests/dashboards.tftest.hcl`: DSH1's rows, panel order, range, variable and annotations.
- `docs/observability.md`: DSH1's entry, in place of the provisional query of the provider's minutes (D2).

#### Reads

- This design › [D11](#d11-dsh1-source-shows-the-provider-as-capture-sees-it): DSH1's rows and panels.
- This design › [D10](#d10-every-dashboard-shares-one-layout): rows, order and alert state.
- `monitoring/dashboards.tf`: the shared locals.

#### Do

1. Write DSH1's runs in `monitoring/tests/dashboards.tftest.hcl` (red).
2. Write DSH1 in `monitoring/source.tf` (green).
3. Write DSH1's entry in `docs/observability.md`.
4. Run `bash monitoring/scripts/check-monitoring.sh`.

#### Check

- `bash monitoring/scripts/check-monitoring.sh` passes.

### Step 15 — DSH2 Capture

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d012.s15 DSH2 Capture`
- **R:** R34, R35, R36, R37, R39
- **Model:** opus · medium
- **Review:** code

#### Scope

DSH2 with D12's panels over series; the panels over Infinity are added by Step 31.

- `monitoring/capture.tf`: DSH2's panels as locals and its `grafana_dashboard`.
- `monitoring/tests/dashboards.tftest.hcl`: DSH2's rows, panel order, range, variable and annotations.
- `docs/observability.md`: DSH2's entry.

#### Reads

- This design › [D12](#d12-dsh2-capture-shows-its-passes-limits-and-completeness): DSH2's rows and panels.
- `monitoring/source.tf`: DSH1, the pattern to repeat.

#### Do

1. Write DSH2's runs in `monitoring/tests/dashboards.tftest.hcl` (red).
2. Write DSH2 in `monitoring/capture.tf` (green).
3. Write DSH2's entry in `docs/observability.md`.
4. Run `bash monitoring/scripts/check-monitoring.sh`.

#### Check

- `bash monitoring/scripts/check-monitoring.sh` passes.

### Step 16 — The notification links to the runbook

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d012.s16 notifications link to the alert's runbook`
- **R:** R7, R32
- **Model:** sonnet · medium
- **Review:** no

#### Scope

- `monitoring/templates/notification.tmpl`: the `→ this alert` line targets the `runbook_url` annotation, with `{{ with }}` as the template's other optional links, and today's link to the catalog's Alerts in its `{{ else }}`, so an alert not yet rebuilt keeps its link until its slice adds the annotation (R32); nothing else in the layout changes ([D8](#d8-each-alert-links-to-its-runbook-in-the-catalog)).
- `monitoring/tests/alerting.tftest.hcl`: the template's link, with `runbook_url` and without it, tagged `Verifies d012 R7` and `Verifies d012 R32`.

#### Reads

- This design › [D8](#d8-each-alert-links-to-its-runbook-in-the-catalog).
- `monitoring/templates/notification.tmpl`: today's link to the catalog's table.

#### Do

1. Write the assertions for both cases in `monitoring/tests/alerting.tftest.hcl` (red).
2. Change the `→ this alert` line in `monitoring/templates/notification.tmpl` (green).
3. Run `bash monitoring/scripts/check-monitoring.sh`.

#### Check

- `bash monitoring/scripts/check-monitoring.sh` passes, the other assertions on the template unchanged (R32).
- `git diff` of the template changes only the `→ this alert` line.

### Step 17 — ALR10, ALR11 and ALR15 over REC1

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d012.s17 ALR10, ALR11 and ALR15 read REC1`
- **R:** R2, R6, R7, R15, R16, R26, R28, R32, R35
- **Model:** opus · medium
- **Review:** no

#### Scope

The three alerts rebuilt over REC1 ([D5](#d5-each-alert-reads-a-series-with-its-threshold-of-today)), each in its component's file and its own rule group, linked to its panel, with its runbook; ALR15 resumed:

- `monitoring/alert_rules.tf`: their rules removed from `events` and `thresholds`.
- `monitoring/source.tf`: ALR10. `monitoring/capture.tf`: ALR11 and ALR15.
- `monitoring/tests/alerting.tftest.hcl`: each alert's series, threshold local, labels, `no_data_state` OK, `exec_err_state` Error and `runbook_url`; its `events_query` built from REC1's selector and its events ([Terraform layout](#terraform-layout), the events link), in place of the shared assertion that the expression contains `events_query`, rewritten for the alerts that move to series.
- `docs/observability.md`: their rows and runbooks.

#### Reads

- This design › [D5](#d5-each-alert-reads-a-series-with-its-threshold-of-today), [D8](#d8-each-alert-links-to-its-runbook-in-the-catalog) and [D21](#d21-an-alert-with-no-series-follows-its-meaning-and-one-that-fails-notifies).
- `monitoring/alert_rules.tf`: the three alerts' rules today, whose meaning and thresholds are kept.
- `.claude/rules/code/terraform.md` › Structure: event lists from the registry, labels and annotations.

#### Do

1. Rewrite their runs in `monitoring/tests/alerting.tftest.hcl` over REC1 (red).
2. Write ALR10 in `monitoring/source.tf`, ALR11 and ALR15 in `monitoring/capture.tf`, and remove them from `monitoring/alert_rules.tf` (green).
3. Write their rows and runbooks in `docs/observability.md`.
4. Run `bash monitoring/scripts/check-monitoring.sh`.

#### Check

- `bash monitoring/scripts/check-monitoring.sh` passes.
- No query of the three alerts reads Loki (R15).

### Step 18 — ALR8 over capture's series, and ALR5 retired

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d012.s18 ALR8 reads capture's series, and ALR5 retired`
- **R:** R2, R6, R7, R15, R16, R27, R28, R32
- **Model:** opus · medium
- **Review:** code

#### Scope

- `monitoring/monitoring.tf`: Monitoring's Grafana folder; ALR8's capture part, firing when REC1 has no series for `alr8_capture_silent_s`, in its own rule group.
- `monitoring/alert_rules.tf`: ALR8's capture part and ALR5 removed.
- `contracts/log-events.registry.json`: `ALR5` removed from every event's `alerts`.
- `monitoring/tests/alerting.tftest.hcl`: ALR8's capture part over REC1, its `exec_err_state`, `runbook_url` and `events_query`; ALR5's runs and assertions removed.
- `docs/observability.md`: ALR8's runbook; ALR5's row marked retired.

#### Reads

- This design › [D21](#d21-an-alert-with-no-series-follows-its-meaning-and-one-that-fails-notifies): ALR8 fires on no series.
- `monitoring/alert_rules.tf`: ALR8 and ALR5 today.

#### Do

1. Rewrite ALR8's capture runs, and remove ALR5's, in `monitoring/tests/alerting.tftest.hcl` (red).
2. Write ALR8's capture part in `monitoring/monitoring.tf`, and remove it and ALR5 from `monitoring/alert_rules.tf` (green).
3. Remove `ALR5` from `contracts/log-events.registry.json`.
4. Update `docs/observability.md`.
5. Run every check.

#### Check

- `bash monitoring/scripts/check-monitoring.sh`, `npm test --prefix capture` and `bash pipeline/scripts/check-pipeline.sh` pass.

### Step 19 — PR 3b merged, applied and checked

- **Status:** ✅ done
- **Who:** Owner
- **Commit:** —
- **R:** R31, R32
- **Model:** sonnet · low
- **Review:** no

#### Scope

Slice 3 in production and checked (D9). Expected summary: to add, Source's and Monitoring's folders, DSH1, DSH2 and the rule groups of ALR8's capture part, ALR10, ALR11 and ALR15; to change, `events`, `thresholds`, the message template and the rule groups of REC1 to REC3 (DI14); nothing to destroy.

#### Reads

- This design › [D9](#d9-each-alert-is-rebuilt-in-place-and-checked-after-its-deployment), Checked after each slice's deployment.

#### Do

1. Before opening PR 3b, finish Step 12: run its pending backtests, record their results and mark it ✅; a backtest that fails stops the merge. **DI9**
2. Open PR 3b with Step 12's backtest outputs in its description, wait for its checks, and rebase merge it.
3. Apply with `bash monitoring/scripts/deploy.sh`.
4. Open DSH1 and DSH2, and the alert rules of Source, Capture and Monitoring.
5. Read the notification of the first alert that fires, if any.

#### Check

- Every panel of DSH1 and DSH2 shows data, or no data only where its events did not occur in the time range, such as Unknown feeds; DSH1's Schema drift reads REC4, so it shows data only from slice 4 on; no panel shows an error, and the deployment annotation shows (R31).
- ALR8's capture part, ALR10, ALR11 and ALR15 evaluate without Error; one that fires matches the events that raised it (R31).
- A notification keeps its layout and urgency, and its link opens the runbook (R7, R32).
- Over 30 min of one feed captured every minute, REC1, REC2 and REC3 each hold 30 samples (DI14).

### Step 20 — The pipeline's rules

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d012.s20 the pipeline's recording rules REC4 to REC16`
- **R:** R9, R10, R12, R13, R14
- **Model:** opus · high
- **Review:** code

#### Scope

The first part of slice 4 (PR 4a, #6), on a stacked branch while Steps 12 and 19 are open **DI12**:

- `monitoring/variables.tf`: `run_settings`, of type `object({ cadence_min = number, timeout_s = number })`, `null` by default, its description saying that only tests set it.
- `monitoring/locals.tf`: `run_settings`, `var.run_settings` when a test sets it, otherwise the `cadence_min` and `timeout_s` of `pipeline/src/bikesharing/core/run_settings.json` read with `jsondecode(file())`, so both sides have one type; REC4 to REC16 in `recording_rules`, REC10 joining one `max_over_time` per system as Recording rule windows sets.
- `monitoring/pipeline.tf` (new): Pipeline's Grafana folder and one rule group per REC entry of the component.
- `monitoring/tests/recording_rules.tftest.hcl`: REC4 to REC16, the interval of 5 min at most half the cadence and the offset from `run_settings.json`, the time range ending at `now`. **DI15**
- `docs/observability.md`: REC4 to REC16's entries.

#### Reads

- This design › [D4](#d4-one-event-counter-per-component-and-one-rule-per-measure): REC4 to REC16's events, fields and labels.
- This design › [Recording rule windows](#recording-rule-windows), Pipeline and the timeline.
- `pipeline/src/bikesharing/core/run_settings.json`: `cadence_min` and `timeout_s`.
- `contracts/log-events.registry.json`: the systems in REC10's event's `fields`.

#### Do

1. Write REC4 to REC16's runs in `monitoring/tests/recording_rules.tftest.hcl` (red).
2. Add the `run_settings` variable to `monitoring/variables.tf`, and the `run_settings` local and REC4 to REC16 to `monitoring/locals.tf`.
3. Write Pipeline's folder and rule groups in `monitoring/pipeline.tf` (green).
4. Write the entries in `docs/observability.md`.
5. Run `bash monitoring/scripts/check-monitoring.sh`.

#### Check

- `bash monitoring/scripts/check-monitoring.sh` passes.
- A run that sets `run_settings` to another `timeout_s` changes the `offset` of every pipeline rule and keeps its 5 min interval, and a run that leaves it `null` reads the values of `run_settings.json`, whose cadence is at least twice the interval (R12). **DI15**

### Step 21 — PR 4a merged, applied and backtested

- **Status:** ✅ done
- **Who:** Owner
- **Commit:** —
- **R:** R13, R31
- **Model:** sonnet · low
- **Review:** no
- **Records:** for REC4 to REC16, the UTC day backtested and each check of `backtest.sh` with its two values and its result; threshold: the two values equal; window: that day; source: Loki through Grafana's data source proxy, whose logs expire.

#### Scope

The pipeline's rules in production and checked against their logs. Expected summary: to add, Pipeline's folder and the 12 rule groups of REC4 to REC16, REC8 retired; to change, DSH1's dashboard, whose pipeline query reads REC4's series under its new name; nothing to destroy. **DI13** **DI15**

#### Reads

- This design › [Backtest](#backtest).

#### Do

1. Open PR 4a, wait for its checks, and rebase merge it.
2. Apply with `bash monitoring/scripts/deploy.sh`.
3. Run `bash monitoring/scripts/backtest.sh` for REC4 to REC16.
4. Query each series of REC4 to REC16 in Grafana's Explore, after the first daily maintenance that follows the apply.
5. Keep the outputs for PR 4b.

#### Check

- Each series has samples where its events occurred in the day; REC13 to REC15, which only the daily maintenance writes, have one, and REC11 and REC12 one per run that compacts (R31).
- Each backtest exits 0 (R13).

### Step 22 — DSH4 Pipeline

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d012.s22 DSH4 Pipeline`
- **R:** R34, R35, R36, R37, R41
- **Model:** opus · medium
- **Review:** no

#### Scope

- `monitoring/pipeline.tf`: DSH4's panels as locals and its `grafana_dashboard`, with D14's rows, panels, annotations and variable.
- `monitoring/tests/dashboards.tftest.hcl`: DSH4's rows, panel order, range, variable and annotations.
- `docs/observability.md`: DSH4's entry.

#### Reads

- This design › [D14](#d14-dsh4-pipeline-shows-its-runs-its-maintenance-and-its-data).
- `monitoring/capture.tf`: DSH2, the pattern to repeat.

#### Do

1. Write DSH4's runs in `monitoring/tests/dashboards.tftest.hcl` (red).
2. Write DSH4 in `monitoring/pipeline.tf` (green).
3. Write DSH4's entry in `docs/observability.md`.
4. Run `bash monitoring/scripts/check-monitoring.sh`.

#### Check

- `bash monitoring/scripts/check-monitoring.sh` passes.

### Step 23 — ALR1, ALR2 and ALR7 over the pipeline's series

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d012.s23 ALR1, ALR2 and ALR7 read the pipeline's series`
- **R:** R2, R6, R7, R15, R16, R26, R28, R32, R35
- **Model:** opus · medium
- **Review:** no

#### Scope

- `monitoring/alert_rules.tf`: their rules removed.
- `monitoring/pipeline.tf`: ALR1 and ALR2 over REC4, ALR7 over REC5 and REC6, each in its own rule group, linked to its DSH4 panel.
- `monitoring/tests/alerting.tftest.hcl`: their runs over the series, each with its `events_query` built from its REC's selector and its events.
- `docs/observability.md`: their rows and runbooks.

#### Reads

- This design › [D5](#d5-each-alert-reads-a-series-with-its-threshold-of-today), rows ALR1, ALR2 and ALR7.
- `monitoring/capture.tf`: ALR11, the pattern to repeat.

#### Do

1. Rewrite their runs in `monitoring/tests/alerting.tftest.hcl` (red).
2. Write them in `monitoring/pipeline.tf`, and remove them from `monitoring/alert_rules.tf` (green).
3. Write their rows and runbooks in `docs/observability.md`.
4. Run `bash monitoring/scripts/check-monitoring.sh`.

#### Check

- `bash monitoring/scripts/check-monitoring.sh` passes.

### Step 24 — ALR3, and ALR8 over the pipeline's series

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d012.s24 ALR3 and ALR8 read the pipeline's series`
- **R:** R2, R6, R7, R15, R16, R26, R27, R28, R32
- **Model:** opus · medium
- **Review:** no

#### Scope

- `monitoring/web.tf`: Web's Grafana folder and ALR3 over REC4, in its own rule group; its panel comes with DSH5 in Step 35.
- `monitoring/monitoring.tf`: ALR8's pipeline part, firing when REC4 has no series for `alr8_pipeline_silent_s`.
- `monitoring/alert_rules.tf`: ALR3 and ALR8's pipeline part removed.
- `monitoring/tests/alerting.tftest.hcl`: their runs over REC4, ALR3's `no_data_state` OK, and each one's `exec_err_state`, `runbook_url` and `events_query`.
- `docs/observability.md`: their rows and runbooks.

#### Reads

- This design › [D5](#d5-each-alert-reads-a-series-with-its-threshold-of-today), rows ALR3 and ALR8.
- `monitoring/monitoring.tf`: ALR8's capture part, the pattern to repeat.

#### Do

1. Rewrite their runs in `monitoring/tests/alerting.tftest.hcl` (red).
2. Write ALR3 in `monitoring/web.tf` and ALR8's pipeline part in `monitoring/monitoring.tf`, and remove both from `monitoring/alert_rules.tf` (green).
3. Write their rows and runbooks in `docs/observability.md`.
4. Run `bash monitoring/scripts/check-monitoring.sh`.

#### Check

- `bash monitoring/scripts/check-monitoring.sh` passes.

### Step 25 — ALR21

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d012.s25 ALR21 warns when a run's memory nears its request`
- **R:** R2, R6, R7, R15, R22, R25, R26, R28, R35
- **Model:** opus · medium
- **Review:** code

#### Scope

- `monitoring/locals.tf`: ALR21's threshold, 1,718 MB, a named local with its reason (80% of the 2,147 MB request) in a comment, and `TODO(T083): derive from the memory request in run_settings.json`.
- `monitoring/pipeline.tf`: ALR21 over REC6 and REC16, ticket, in its own rule group, linked to its DSH4 panel; its threshold as a line on DSH4's Peak memory. **DI16**
- `contracts/log-events.registry.json`: `ALR21` in the `alerts` of `run_finished` and `page_deployed`.
- `monitoring/tests/alerting.tftest.hcl`: ALR21's series, threshold, urgency, `no_data_state`, `exec_err_state`, `runbook_url` and panel link.
- `monitoring/tests/dashboards.tftest.hcl`: ALR21's line on Peak memory.
- `docs/observability.md`: ALR21's row and runbook.

#### Reads

- This design › [D7](#d7-alr21-warns-when-a-runs-memory-nears-its-request).

#### Do

1. Write ALR21's runs in `monitoring/tests/alerting.tftest.hcl` (red).
2. Write its local in `monitoring/locals.tf` and the alert in `monitoring/pipeline.tf` (green).
3. Add `ALR21` to the registry's events.
4. Write its row and runbook in `docs/observability.md`.
5. Run every check.

#### Check

- `bash monitoring/scripts/check-monitoring.sh`, `npm test --prefix capture` and `bash pipeline/scripts/check-pipeline.sh` pass.

### Step 26 — PR 4b merged, applied and checked

- **Status:** ✅ done
- **Who:** Owner
- **Commit:** —
- **R:** R31
- **Model:** sonnet · low
- **Review:** no
- **Records:** REC4's count of `run_finished` and the runs in Modal's console, over one UTC day after the apply; threshold: equal, each run counted once; window: that day; sources: REC4 in Grafana and Modal's console.

#### Scope

Slice 4 in production and checked (D9). Expected summary: to add, Web's folder, DSH4 and the rule groups of ALR1, ALR2, ALR3, ALR7, ALR8's pipeline part and ALR21; to change, `events` and `thresholds`; nothing to destroy.

#### Reads

- This design › [D9](#d9-each-alert-is-rebuilt-in-place-and-checked-after-its-deployment).

#### Do

1. Open PR 4b with Step 21's backtest outputs in its description, wait for its checks, and rebase merge it.
2. Apply with `bash monitoring/scripts/deploy.sh`.
3. Open DSH4 and the alert rules of Pipeline, Web and Monitoring.
4. Compare, over a day of the pipeline's real runs, REC4's `run_finished` count with the runs in Modal's console.

#### Check

- Every panel of DSH4 shows data, or no data only where its events did not occur in the time range, such as Maintenance failures; no panel shows an error, and the deployment annotation shows (R31).
- DSH1's Schema drift reads REC4 without an error (R31).
- The six alerts evaluate without Error; one that fires matches the events that raised it (R31).
- REC4 counts each run once (D9).

### Step 27 — Infinity, the Cloudflare token and the GraphQL facts

- **Status:** ✅ done
- **Who:** Owner
- **Commit:** —
- **R:** R56
- **Model:** opus · medium
- **Review:** no

#### Scope

The owner's actions of [Infinity and the Cloudflare token](#infinity-and-the-cloudflare-token), and the facts slice 5 checks first, on a throwaway Infinity data source made by hand and deleted after. The session writes the queries; the owner runs them. A fact that does not hold returns to the Plan before its panel or alert is built.

#### Reads

- This design › [Infinity and the Cloudflare token](#infinity-and-the-cloudflare-token): the queries and the facts to check.
- This design › [D5](#d5-each-alert-reads-a-series-with-its-threshold-of-today), ALR17 and ALR20, and [D13](#d13-dsh3-storage-shows-r2s-use-per-bucket-per-hour), Per hour: the Spec's own checks.
- [Cloudflare › R2: metrics](../sources/cloudflare.md#r2-metrics): what is known of the API today.

#### Do

1. Install the Infinity plugin from Grafana Cloud's plugin catalog, and note its version.
2. Create the Cloudflare token, Account Analytics: Read on the project's account only, and set `TF_VAR_cloudflare_analytics_token` and `TF_VAR_cloudflare_account_id` in `.env`.
3. Query the GraphQL Analytics API for: the subrequests and invocations, and the status of one cut off for CPU (`workersInvocationsAdaptive`); R2's operations and storage per hour; the response bytes (`r2OperationsAdaptiveGroups`); and the account's `maxDuration` and `notOlderThan`.
4. Create a throwaway Infinity data source by hand, run the R2 operations query in Explore, and look at its labels.
5. Preview, without saving, an alert that divides the Infinity operations by REC4's `run_finished` count with a Math expression.
6. Delete the throwaway data source.

#### Check

- The token's permissions in Cloudflare's console are Account Analytics: Read, on the project's account only (R56).
- Each fact of Do 3 to 5 holds: the fields exist, a cut-off invocation has a named status, the ranges allow 30 days, the text columns become labels, and the Math expression joins both sources.

### Step 28 — The GraphQL facts recorded

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `docs: d012.s28 Cloudflare's GraphQL Analytics facts that slice 5 checked`
- **R:** —
- **Model:** sonnet · medium
- **Review:** no

#### Scope

- `docs/sources/cloudflare.md`: Step 27's facts, each with its date, and the Infinity plugin's version.
- `docs/sources/grafana-cloud.md`: Infinity's text columns as labels, and an alert that joins Infinity and a metric through a Math expression.

#### Reads

- Step 27's results, from the owner.
- `.claude/rules/docs/general.md` › References: a citation claims only what its source shows.

#### Do

1. Write the facts in `docs/sources/cloudflare.md` and `docs/sources/grafana-cloud.md`.

#### Check

- Each fact the Plan names as checked first by slice 5 is recorded, with its date.

### Step 29 — Infinity data source

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d012.s29 Infinity data source over Cloudflare's GraphQL Analytics API`
- **R:** R57
- **Model:** sonnet · high
- **Review:** code and security

#### Scope

- `monitoring/infinity.tf` (new): the `grafana_data_source` of Infinity's type, the token in `secure_json_data_encoded` as an `Authorization: Bearer` header, `https://api.cloudflare.com` its only allowed host.
- `monitoring/variables.tf`: `cloudflare_analytics_token`, `sensitive`, with no default, and `cloudflare_account_id`, each with its `description` and `type`.
- `.env.example`: both `TF_VAR_*` names, empty.
- `monitoring/tests/infinity.tftest.hcl` (new): the secure header and the only host, tagged `Verifies d012 R57`.

#### Reads

- This design › [Infinity and the Cloudflare token](#infinity-and-the-cloudflare-token) and [D24](#d24-security-of-the-shared-dashboard-the-cloudflare-token-and-the-deploy-script).
- `.claude/rules/code/terraform.md` › Structure: secrets as sensitive variables.

#### Do

1. Write `monitoring/tests/infinity.tftest.hcl` (red).
2. Add the variables to `monitoring/variables.tf`, and write `monitoring/infinity.tf` (green).
3. Add the names to `.env.example`.
4. Run `bash monitoring/scripts/check-monitoring.sh`.

#### Check

- `bash monitoring/scripts/check-monitoring.sh` passes.
- The token appears in no attribute but `secure_json_data_encoded` (Inspection).

### Step 30 — DSH3 Storage

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d012.s30 DSH3 Storage`
- **R:** R34, R35, R36, R40
- **Model:** opus · medium
- **Review:** no

#### Scope

- `monitoring/storage.tf` (new): Storage's Grafana folder, the R2 operations, storage and bytes retrieved queries of [Infinity and the Cloudflare token](#infinity-and-the-cloudflare-token), DSH3's panels as locals and its `grafana_dashboard`, with D13's panels and annotations; Write retries over REC1.
- `monitoring/locals.tf`: the map of R2's action types to Class A and Class B.
- `monitoring/tests/dashboards.tftest.hcl`: DSH3's rows, panel order, range and annotations.
- `docs/observability.md`: DSH3's entry.

#### Reads

- This design › [D13](#d13-dsh3-storage-shows-r2s-use-per-bucket-per-hour).
- [Cloudflare › R2](../sources/cloudflare.md): the action types and their classes; Step 28's facts.

#### Do

1. Write DSH3's runs in `monitoring/tests/dashboards.tftest.hcl` (red).
2. Write the class map in `monitoring/locals.tf`, and DSH3 in `monitoring/storage.tf` (green).
3. Write DSH3's entry in `docs/observability.md`.
4. Run `bash monitoring/scripts/check-monitoring.sh`.

#### Check

- `bash monitoring/scripts/check-monitoring.sh` passes.

### Step 31 — DSH2's limits

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d012.s31 DSH2 shows capture's Workers limits`
- **R:** R39
- **Model:** sonnet · high
- **Review:** no

#### Scope

- `monitoring/capture.tf`: the capture's invocations query, and DSH2's CPU time, subrequests and cut-off invocations panels of D12.
- `monitoring/tests/dashboards.tftest.hcl`: those panels in DSH2's order.
- `docs/observability.md`: DSH2's entry.

#### Reads

- This design › [D12](#d12-dsh2-capture-shows-its-passes-limits-and-completeness): the limits panels.
- `monitoring/storage.tf`: an Infinity query, the pattern to repeat.

#### Do

1. Write the panels' runs in `monitoring/tests/dashboards.tftest.hcl` (red).
2. Write the query and the panels in `monitoring/capture.tf` (green).
3. Update DSH2's entry in `docs/observability.md`.
4. Run `bash monitoring/scripts/check-monitoring.sh`.

#### Check

- `bash monitoring/scripts/check-monitoring.sh` passes.

### Step 32 — ALR17

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d012.s32 ALR17 warns on capture's Workers limits`
- **R:** R2, R6, R7, R15, R18, R26, R28, R35
- **Model:** opus · medium
- **Review:** no

#### Scope

- `monitoring/locals.tf`: ALR17's thresholds, 8 ms and 40 subrequests, each with its reason (80% of the Free plan's limit) in a comment.
- `monitoring/capture.tf`: ALR17 over the capture's invocations query, ticket, in its own rule group, linked to its DSH2 panel.
- `monitoring/tests/alerting.tftest.hcl`: ALR17's conditions, urgency, `no_data_state`, `exec_err_state`, `runbook_url` and panel link.
- `docs/observability.md`: ALR17's row and runbook.

#### Reads

- This design › [D5](#d5-each-alert-reads-a-series-with-its-threshold-of-today), ALR17.
- Step 28's facts: the cut-off status's name.

#### Do

1. Write ALR17's runs in `monitoring/tests/alerting.tftest.hcl` (red).
2. Write its locals in `monitoring/locals.tf` and the alert in `monitoring/capture.tf` (green).
3. Write its row and runbook in `docs/observability.md`.
4. Run `bash monitoring/scripts/check-monitoring.sh`.

#### Check

- `bash monitoring/scripts/check-monitoring.sh` passes.

### Step 33 — ALR18

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d012.s33 ALR18 warns when R2's 30-day use exceeds its free tier`
- **R:** R2, R6, R7, R15, R19, R26, R28, R35
- **Model:** opus · medium
- **Review:** code

#### Scope

- `monitoring/locals.tf`: R2's monthly free tier (10 GB-month, 1M Class A, 10M Class B), with its source in a comment.
- `monitoring/storage.tf`: ALR18 over the R2 queries on `now-30d` to `now`, operations summed by class and storage averaged in GB-month, ticket, in its own rule group, linked to its DSH3 stats.
- `monitoring/tests/alerting.tftest.hcl`: ALR18's range, conditions, urgency, `no_data_state`, `exec_err_state`, `runbook_url` and panel link.
- `docs/observability.md`: ALR18's row and runbook.

#### Reads

- This design › [D5](#d5-each-alert-reads-a-series-with-its-threshold-of-today), ALR18, and [Infinity and the Cloudflare token](#infinity-and-the-cloudflare-token), ALR18's 30 days.

#### Do

1. Write ALR18's runs in `monitoring/tests/alerting.tftest.hcl` (red).
2. Write its locals in `monitoring/locals.tf` and the alert in `monitoring/storage.tf` (green).
3. Write its row and runbook in `docs/observability.md`.
4. Run `bash monitoring/scripts/check-monitoring.sh`.

#### Check

- `bash monitoring/scripts/check-monitoring.sh` passes.

### Step 34 — PR 5 merged, applied and checked

- **Status:** ✅ done
- **Who:** Owner
- **Commit:** —
- **R:** R19, R31
- **Model:** sonnet · low
- **Review:** no
- **Records:** ALR18's three figures (storage in GB-month, Class A and Class B operations) and Cloudflare's for the same measures; threshold: equal within R2's sampling; window: the 30 days before the check; sources: Infinity in Grafana and Cloudflare's dashboard.

#### Scope

Slice 5 in production and checked (D9). Expected summary: to add, the Infinity data source, Storage's folder, DSH3 and the rule groups of ALR17 and ALR18; to change, DSH2; nothing to destroy.

#### Reads

- This design › [D9](#d9-each-alert-is-rebuilt-in-place-and-checked-after-its-deployment).

#### Do

1. Open PR 5, wait for its checks, and rebase merge it.
2. Apply with `bash monitoring/scripts/deploy.sh`.
3. Open DSH2 and DSH3, and the alert rules of Capture and Storage.
4. Compare ALR18's three figures with R2's use in Cloudflare's dashboard over the same 30 days.

#### Check

- Every panel of DSH2 and DSH3 shows data, or no data only where its events did not occur in the time range, such as Cut-off invocations; no panel shows an error (R31).
- ALR17 and ALR18 evaluate without Error (R31).
- ALR18's figures match Cloudflare's within R2's sampling (R19).

### Step 35 — DSH5 Web, and ALR4 linked

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d012.s35 DSH5 Web, with ALR3 and ALR4 on its panels`
- **R:** R2, R6, R7, R34, R35, R36, R42
- **Model:** opus · medium
- **Review:** no

#### Scope

- `monitoring/web.tf`: DSH5's panels as locals and its `grafana_dashboard`, with D15's panels; ALR4 moved from `alert_rules.tf` to its own rule group, unchanged but for its panel link and `runbook_url`; ALR3 linked to its panel.
- `monitoring/alert_rules.tf`: ALR4 removed.
- `monitoring/tests/dashboards.tftest.hcl` and `monitoring/tests/alerting.tftest.hcl`: DSH5's panels; ALR4's `runbook_url`, its other assertions unchanged.
- `docs/observability.md`: DSH5's entry and ALR4's runbook.

#### Reads

- This design › [D15](#d15-dsh5-web-shows-the-pages-deployment-and-its-published-files).

#### Do

1. Write DSH5's and ALR4's runs in the two test files (red).
2. Write DSH5 and ALR4 in `monitoring/web.tf`, and remove ALR4 from `monitoring/alert_rules.tf` (green).
3. Write DSH5's entry and ALR4's runbook in `docs/observability.md`.
4. Run `bash monitoring/scripts/check-monitoring.sh`.

#### Check

- `bash monitoring/scripts/check-monitoring.sh` passes.

### Step 36 — DSH6 Monitoring, and ALR13 extended

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d012.s36 DSH6 Monitoring, and ALR13 watches the query allowances and active series`
- **R:** R2, R6, R7, R15, R17, R26, R28, R32, R34, R35, R36, R43
- **Model:** opus · medium
- **Review:** no

#### Scope

- `monitoring/monitoring.tf`: DSH6's panels as locals and its `grafana_dashboard`, with D16's panels; ALR13 moved to its own rule group, with the three new thresholds at 80%; ALR8's two parts and ALR13 linked to their DSH6 panels; `grafana_rule_group.watchdog` (ALR12) moved to Monitoring's folder, its rule unchanged ([Terraform layout](#terraform-layout)), so that `grafana_folder.alerts` holds only ALR6 until Step 43.
- `monitoring/alert_rules.tf`: ALR13 removed, and with it the `events` and `thresholds` groups, now empty; `grafana_folder.alerts` stays for ALR6.
- `monitoring/locals.tf`: the three new thresholds of ALR13.
- `monitoring/tests/dsh6_monitoring.tftest.hcl` (new) and `monitoring/tests/alerting.tftest.hcl`: DSH6's panels; ALR13's thresholds, `no_data_state`, `exec_err_state` and `runbook_url`; the panel links of ALR8 and ALR13.
- `docs/observability.md`: DSH6's entry, and ALR12's and ALR13's runbooks.

#### Reads

- This design › [D16](#d16-dsh6-monitoring-shows-the-copy-to-grafana-and-the-free-tiers-use) and [D5](#d5-each-alert-reads-a-series-with-its-threshold-of-today), ALR13.
- [Grafana Cloud › Free tier](../sources/grafana-cloud.md#free-tier): the allowances and their metrics.

#### Do

1. Write DSH6's and ALR13's runs in the two test files (red).
2. Write the thresholds in `monitoring/locals.tf`, DSH6 and ALR13 in `monitoring/monitoring.tf`, and remove ALR13 and the empty groups from `monitoring/alert_rules.tf` (green).
3. Set the watchdog's `folder_uid` to Monitoring's folder in `monitoring/monitoring.tf`.
4. Write DSH6's entry and the two runbooks in `docs/observability.md`.
5. Run `bash monitoring/scripts/check-monitoring.sh`.

#### Check

- `bash monitoring/scripts/check-monitoring.sh` passes, the watchdog's assertions unchanged (R32).
- `monitoring/alert_rules.tf` holds only `grafana_folder.alerts`, and only ALR6's module refers to it.

### Step 37 — ALR22

- **Status:** ✅ done
- **Who:** Claude, with the owner for Do 1
- **Commit:** `feat: d012.s37 ALR22 warns when rule evaluations keep failing`
- **R:** R2, R6, R7, R15, R26, R28, R29, R30, R35
- **Model:** opus · medium
- **Review:** no

#### Scope

ALR22 in the form Do 1's result sets ([D22](#d22-alr22-warns-when-rule-evaluations-keep-failing)):

- `monitoring/monitoring.tf`: ALR22, ticket, 30 min, in its own rule group, linked to its DSH6 panel.
- `monitoring/tests/alerting_monitoring.tftest.hcl`: ALR22's metric, window, urgency, `no_data_state`, `exec_err_state`, `runbook_url` and panel link.
- `docs/observability.md`: ALR22's row and runbook.
- `docs/sources/grafana-cloud.md`: whether the failed evaluations metric counts recording rules, with its date.

#### Reads

- This design › [D22](#d22-alr22-warns-when-rule-evaluations-keep-failing): the check and both forms.

#### Do

1. Ask the owner to create by hand, in a throwaway folder, a recording rule whose query fails, read the failed evaluations metric after 5 min, and delete the rule and the folder.
2. Write ALR22's runs in `monitoring/tests/alerting_monitoring.tftest.hcl` (red).
3. Write ALR22 in `monitoring/monitoring.tf`, over the metric if Do 1 counts the failure, or as one absence alert per recording rule that always writes a series (R30) (green).
4. Write its row and runbook in `docs/observability.md`, and Do 1's fact in `docs/sources/grafana-cloud.md`.
5. Run `bash monitoring/scripts/check-monitoring.sh`.

#### Check

- Do 1 shows whether the metric counted the failure (R30).
- `bash monitoring/scripts/check-monitoring.sh` passes.

### Step 38 — DSH7 Home

- **Status:** ✅ done
- **Who:** Claude, with the owner for Do 1
- **Commit:** `feat: d012.s38 DSH7 Home`
- **R:** R2, R36, R44
- **Model:** opus · high
- **Review:** no

#### Scope

DSH7's cards ([D17](#d17-dsh7-home-shows-each-components-status-and-key-figure)):

- `monitoring/dashboards.tf`: DSH7, one card per component, each linking to its dashboard, with its status over `GRAFANA_ALERTS` by `grafana_folder` and its key figure; Monitoring's card excludes ALR12 by `alert_id`, since the watchdog always fires with `urgency` page. **DI23**
- `monitoring/tests/dsh7_home.tftest.hcl` (new): DSH7's cards, links and range.
- `docs/observability.md`: DSH7's entry.
- `docs/sources/grafana-cloud.md`: that the Alert list's Stat view has no colour, `GRAFANA_ALERTS`'s labels and states, and how a Stat with no data turns grey, with their date.

#### Reads

- This design › [D17](#d17-dsh7-home-shows-each-components-status-and-key-figure): the cards and the check first.

#### Do

1. Ask the owner to try, on a throwaway dashboard made by hand and deleted after, the Alert list's Stat view filtered by folder and excluding one `alert_id`, and a Stat with no data turned grey by a value mapping; and to read `GRAFANA_ALERTS`'s labels in Explore.
2. Write DSH7's runs in `monitoring/tests/dsh7_home.tftest.hcl` (red).
3. Write DSH7 in `monitoring/dashboards.tf`, each card's status over `GRAFANA_ALERTS` (green).
4. Write DSH7's entry in `docs/observability.md`, and Do 1's facts in `docs/sources/grafana-cloud.md`.
5. Run `bash monitoring/scripts/check-monitoring.sh`.

#### Check

- `bash monitoring/scripts/check-monitoring.sh` passes.

### Step 39 — DSH8 Showcase and the playlist

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d012.s39 DSH8 Showcase, shared read-only, and the playlist`
- **R:** R2, R45, R46, R47, R49
- **Model:** opus · high
- **Review:** code and security

#### Scope

- `monitoring/dashboards.tf`: DSH8, titled `Barcelona bike sharing [live]`, its panels the locals of their panels of origin with D18's departures, shared read-only with anyone who has its link; the playlist of DSH1 to DSH6, 20 s each.
- `monitoring/tests/dsh8_showcase.tftest.hcl` (new): DSH8's title, share, fixed 24 h, statuses as dots, no variables, no tag annotations, no links, no Infinity panel, no alert state, each panel equal to its origin but for D18's departures. **DI24**
- `monitoring/tests/dashboards.tftest.hcl`: the playlist's dashboards, order and interval.
- `docs/observability.md`: DSH8's entry and the playlist.

#### Reads

- This design › [D18](#d18-dsh8-showcase-shows-the-portfolios-visitors-how-the-project-runs), [D20](#d20-a-playlist-shows-dsh1-to-dsh6-in-turn-to-present-the-project) and [D24](#d24-security-of-the-shared-dashboard-the-cloudflare-token-and-the-deploy-script).
- This design › [Dashboards as code](#dashboards-as-code), DSH8.

#### Do

1. Write DSH8's runs in `monitoring/tests/dsh8_showcase.tftest.hcl` and the playlist's in `monitoring/tests/dashboards.tftest.hcl` (red).
2. Write DSH8, its share and the playlist in `monitoring/dashboards.tf` (green).
3. Write DSH8's and the playlist's entries in `docs/observability.md`.
4. Run `bash monitoring/scripts/check-monitoring.sh`.

#### Check

- `bash monitoring/scripts/check-monitoring.sh` passes.

### Step 40 — Runbook check

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d012.s40 CI checks every alert in force against its runbook`
- **R:** R8
- **Model:** sonnet · high
- **Review:** code

#### Scope

- `monitoring/tests/catalog.tftest.hcl`: the run of [Catalog checks](#catalog-checks) for runbooks, both ways, tagged `Verifies d012 R8`.

#### Reads

- This design › [Catalog checks](#catalog-checks) and [D8](#d8-each-alert-links-to-its-runbook-in-the-catalog).

#### Do

1. Write the run in `monitoring/tests/catalog.tftest.hcl`.
2. Run `bash monitoring/scripts/check-monitoring.sh`.

#### Check

- `bash monitoring/scripts/check-monitoring.sh` passes.
- The run fails with its `error_message` when a runbook heading is removed, and when one is added with no alert; each reverted.

### Step 41 — Architecture

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `docs: d012.s41 architecture monitors through recording rules and dashboards`
- **R:** —
- **Model:** sonnet · medium
- **Review:** no

#### Scope

- `docs/architecture.md`: monitoring through recording rules and dashboards; Monitoring security with DSH8's shared dashboard and the Cloudflare token.

#### Reads

- `docs/architecture.md`, its monitoring sections.
- This design › [D24](#d24-security-of-the-shared-dashboard-the-cloudflare-token-and-the-deploy-script).

#### Do

1. Update `docs/architecture.md`.

#### Check

- No section of `docs/architecture.md` says an alert reads logs (Inspection).

### Step 42 — PR 6 merged, applied and checked

- **Status:** ✅ done
- **Who:** Owner
- **Commit:** —
- **R:** R31, R32, R44, R45
- **Model:** sonnet · low
- **Review:** no

#### Scope

Slice 6 in production and checked (D9). Expected summary: to add, DSH5 to DSH8, DSH8's share, the playlist and the rule groups of ALR4, ALR13 and ALR22; to change, the groups of ALR3 and of ALR8's two parts, linked to their panels; to replace, `grafana_rule_group.watchdog`, moved to Monitoring's folder; to destroy, the `events` and `thresholds` groups, now empty, their alerts in their own groups. The watchdog's replacement may delay its signal or send one false ALR12 email, which the owner accepts.

#### Reads

- This design › [D9](#d9-each-alert-is-rebuilt-in-place-and-checked-after-its-deployment).

#### Do

1. Open PR 6, wait for its checks, and rebase merge it.
2. Apply with `bash monitoring/scripts/deploy.sh`.
3. Open DSH5 to DSH7, the alert rules of Web and Monitoring, and the playlist.
4. Open DSH8's link in a private window, with no Grafana session.

#### Check

- Every panel of DSH5 to DSH8 shows data, or no data only where its events did not occur in the time range, such as Rule evaluation failures; no panel shows an error (R31).
- ALR4, ALR13 and ALR22 evaluate without Error (R31).
- ALR12 is in Monitoring's folder, and Healthchecks.io receives its signal again after the apply (R32).
- DSH7's cards show their colours on live alerts, and grey for a key figure with no data (R44).
- DSH8 opens read-only with no session (R45).
- DSH8's status dots show their title and a legible dot in their colours, 2 high; if not, they go to 3 high in `panel_grid` (DI24).

### Step 43 — ALR6 over REC1

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d012.s43 ALR6 reads REC1 and is resumed`
- **R:** R2, R6, R7, R15, R16, R26, R28, R32, R33, R35
- **Model:** opus · high
- **Review:** no

#### Scope

ALR6 as [ALR6 over series](#alr6-over-series) sets, in slice 7's PR, resumed:

- `monitoring/modules/error_budget_alert/`: PromQL over REC1 in the metrics data source; clean minutes by the registry's events of level info that list ALR6; the guard over `alr8_capture_silent_s`; `runbook_url`; the dashboard's UID and the panel's ID as inputs, for the link to its panel.
- `monitoring/capture.tf`: the module's instances in Capture's folder, not paused, each linked to DSH2's Burn rate panel.
- `monitoring/alert_rules.tf` (removed): `grafana_folder.alerts`, now empty.
- `monitoring/tests/alerting_capture.tftest.hcl`: ALR6's queries over REC1, its levels, guard and labels unchanged, its panel link, and its `events_query` built from REC1's selector and its events.
- `docs/observability.md`: ALR6's runbook; its burn rates and windows removed from Error budget alerts, which keeps the SQL query of the budget left in the month (D1).
- `monitoring/tests/catalog.tftest.hcl`: the runbook check no longer subtracts `local.paused_alerts`, which goes with `monitoring/alert_rules.tf`. **DI25**

#### Reads

- This design › [ALR6 over series](#alr6-over-series).
- `monitoring/modules/error_budget_alert/`: today's LogQL queries.
- `docs/observability.md` › Error budget alerts: the levels, which do not change in Terraform and leave the catalog in this step.

#### Do

1. Rewrite ALR6's runs in `monitoring/tests/alerting_capture.tftest.hcl` over REC1 (red).
2. Rewrite the module's queries in `monitoring/modules/error_budget_alert/`.
3. Move its instances to Capture's folder, resumed, in `monitoring/capture.tf`, and remove `monitoring/alert_rules.tf` (green).
4. Write ALR6's runbook in `docs/observability.md`.
5. Run `bash monitoring/scripts/check-monitoring.sh`.

#### Check

- `bash monitoring/scripts/check-monitoring.sh` passes.
- No query of the module reads Loki (R15).

### Step 44 — REC17, and ALR6 and ALR15 over it

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d012.s44 ALR6 and ALR15 read REC17 at bounded cadences`
- **R:** R14, R15, R16, R26, R33, R59, R60
- **Model:** opus · high
- **Review:** code

#### Scope

REC17 and the two alerts over it, as [Recording rule windows](#recording-rule-windows) and [ALR6 over series](#alr6-over-series) set, resumed. **DI28**

- `monitoring/capture.tf`: REC17, a recording rule over the metrics data source in its own rule group every 300 s, `sum by (event, system, feed, error_type) (sum_over_time(capture:events:count1m[5m]))`, written as `capture:events:count5m`; ALR15's alert over REC17, its rule group every 3,600 s, not paused; ALR6's instances not paused.
- `monitoring/modules/error_budget_alert/`: its queries over REC17; the page levels in one rule group every 300 s, the ticket level in another every 3,600 s; the `TODO(T078.2)` on its pause removed.
- `monitoring/tests/recording_rules.tftest.hcl`: REC17's expression, interval and labels (R59).
- `monitoring/tests/alerting_capture.tftest.hcl`: ALR6's and ALR15's queries over REC17, each rule group's interval, none paused (R60).
- `monitoring/capture.tf` and `monitoring/tests/dsh2_capture.tftest.hcl`: DSH2's Burn rate and Capture's minutes over 7 days over REC17, as [D12](#d12-dsh2-capture-shows-its-passes-limits-and-completeness) sets.
- `docs/observability.md`: REC17's row in Recording rules; in Alerts, the cadences of [ADR-0054](../decisions/0054-monitoring-rules-bounded-by-window-and-cadence.md); ALR6's and ALR15's runbooks, how late each can fire.

#### Reads

- This design › [Recording rule windows](#recording-rule-windows), REC17, and [ALR6 over series](#alr6-over-series).
- `monitoring/capture.tf`: ALR15's rule group and `alr15_expr`.
- `monitoring/modules/error_budget_alert/`: today's queries over REC1 and its single rule group.

#### Do

1. Write REC17's runs in `monitoring/tests/recording_rules.tftest.hcl` and ALR6's and ALR15's in `monitoring/tests/alerting_capture.tftest.hcl` (red).
2. Write REC17 in `monitoring/capture.tf`.
3. Rewrite the module's queries over REC17 and split its rule group by cadence; move ALR15 to REC17 at its cadence; resume both, removing the pause and its `TODO(T078.2)`; move DSH2's two panels to REC17 (green).
4. Write REC17's row, the cadences and the two runbooks' lag in `docs/observability.md`.
5. Run `bash monitoring/scripts/check-monitoring.sh`.

#### Check

- `bash monitoring/scripts/check-monitoring.sh` passes.
- No alert whose window exceeds 1 h reads `capture:events:count1m` (R60).
- `grep -rn "TODO(T078.2)" monitoring` lists no pause of ALR6 or ALR15.

### Step 45 — ALR16

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d012.s45 ALR16 pages on the second day without a vacuum`
- **R:** R2, R6, R7, R15, R24, R26, R28, R35, R60
- **Model:** opus · medium
- **Review:** no

#### Scope

- `monitoring/pipeline.tf`: ALR16 over REC4, the 7 d reference of `table_vacuumed` or `maintenance_failed` of `task` vacuum `unless` a `table_vacuumed` over 50 h, per `table`, page, in its own rule group every 3,600 s (R60), linked to its DSH4 panel.
- `contracts/log-events.registry.json`: `ALR16` in the `alerts` of `table_vacuumed` and `maintenance_failed`.
- `monitoring/tests/alerting_pipeline.tftest.hcl`: ALR16's reference, window, interval, label and urgency, Normal with no series, its `exec_err_state`, `runbook_url` and panel link.
- `docs/observability.md`: ALR16's row and runbook.

#### Reads

- This design › [D6](#d6-alr16-warns-on-the-second-day-without-a-vacuum).

#### Do

1. Write ALR16's runs in `monitoring/tests/alerting_pipeline.tftest.hcl` (red).
2. Write ALR16 in `monitoring/pipeline.tf` (green).
3. Add `ALR16` to the registry's events.
4. Write its row and runbook in `docs/observability.md`.
5. Run every check.

#### Check

- `bash monitoring/scripts/check-monitoring.sh`, `npm test --prefix capture` and `bash pipeline/scripts/check-pipeline.sh` pass.

### Step 46 — ALR19 and ALR20

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d012.s46 ALR19 and ALR20 report a slower run or more reads per run`
- **R:** R2, R6, R7, R15, R20, R21, R22, R23, R26, R28, R35, R60
- **Model:** opus · medium
- **Review:** code

#### Scope

- `monitoring/locals.tf`: ALR19's 70 s, ALR20's 450 Class B and 45 Class A, each a named local with its baseline in a comment.
- `monitoring/pipeline.tf`: ALR19, the 24 h p90 of REC5's runs, ticket. `monitoring/storage.tf`: ALR20, the 24 h sum of `bikesharing-lakehouse`'s operations by class divided by REC4's `run_finished` count in a Math expression, ticket. Each in its own rule group every 3,600 s (R60), linked to its panel. ALR19's threshold as a line on DSH4's Run time. **DI16**
- `contracts/log-events.registry.json`: `ALR19` and `ALR20` in `run_finished`'s `alerts`.
- `monitoring/tests/alerting_pipeline.tftest.hcl` and `monitoring/tests/alerting_storage.tftest.hcl`: ALR19's and ALR20's windows, intervals, thresholds, urgency, `no_data_state`, `exec_err_state`, `runbook_url` and panel links.
- `monitoring/tests/dsh4_pipeline.tftest.hcl`: ALR19's line on Run time.
- `docs/observability.md`: their rows and runbooks, with the re-baselining steps (R23).

#### Reads

- This design › [D5](#d5-each-alert-reads-a-series-with-its-threshold-of-today), ALR19 and ALR20, and [Infinity and the Cloudflare token](#infinity-and-the-cloudflare-token), ALR20's operations per run.
- Step 28's facts: the Math expression across data sources.

#### Do

1. Write ALR19's runs in `monitoring/tests/alerting_pipeline.tftest.hcl` and ALR20's in `monitoring/tests/alerting_storage.tftest.hcl` (red).
2. Write their locals in `monitoring/locals.tf`, ALR19 in `monitoring/pipeline.tf` and ALR20 in `monitoring/storage.tf` (green).
3. Add them to the registry's `run_finished`.
4. Write their rows and runbooks in `docs/observability.md`.
5. Run every check.

#### Check

- `bash monitoring/scripts/check-monitoring.sh`, `npm test --prefix capture` and `bash pipeline/scripts/check-pipeline.sh` pass.

### Step 47 — PR 7 merged, applied and checked

- **Status:** ✅ done
- **Who:** Owner
- **Commit:** `docs: d012.s47 record PR 7's check and the measured day, and set cadences by response time`
- **R:** R31, R33, R60
- **Model:** sonnet · low
- **Review:** no
- **Records:** the state of ALR6, ALR15, ALR16, ALR19 and ALR20 at their first evaluations, threshold Normal or a firing that matches its events; window: the first hour after the apply; source: Grafana's alert rules. The rise of `grafanacloud_instance_metrics_query_unadjusted_usage` over the first full UTC day after the apply, threshold 30 times it below 10% of the allowance (R60); source: `grafanacloud-usage`.

#### Scope

Slice 7 in production, more than 3 days after Step 21's apply, the latest of the series ALR16, ALR19 and ALR20 read, and ALR6 with REC17 (D9). Expected summary: to add, REC17's rule group, ALR6's ticket rule groups and those of ALR16, ALR19 and ALR20; to change, ALR6's page and ALR15's rule groups, over REC17 and not paused; nothing to destroy. The PR carries `Refs #106`, since Step 49's PR records the measured day and carries `Closes #106`.

#### Reads

- This design › [D9](#d9-each-alert-is-rebuilt-in-place-and-checked-after-its-deployment), Warm-up.

#### Do

1. Once Steps 44 to 46 are pushed, mark PR 7 ready, wait for its checks, and rebase merge it, in the session that applies it.
2. Apply with `bash monitoring/scripts/deploy.sh`.
3. Open the alert rules of Capture, Storage and Pipeline.
4. The next UTC day, read the rise of the metrics query use over the first full day, and add it to `docs/observability.md` › Query costs, Model against measured use.
5. With that day, decide DI31's reductions. **DI32**

#### Check

- ALR6, ALR15, ALR16, ALR19 and ALR20 evaluate without Error, and none is paused (R31, R33).
- None fires on the warm-up but ALR6's ticket level, which reads a short window for 3 days; one that fires matches the events that raised it (R31).
- A full day's metrics query use is recorded against the model, and DI31's reductions are decided; R60's threshold is checked in Step 49. **DI32**

### Step 48 — Cadences by response time

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d012.s48 evaluate the costliest alerts no faster than they can be acted on`
- **R:** R60
- **Model:** sonnet · medium
- **Review:** code

#### Scope

- `monitoring/locals.tf`: one named local per cadence, each with ADR-0054's reason in a comment: 1,800 s for pages and ALR8's pipeline rule, 21,600 s for ALR6's ticket level and ALR16, 86,400 s for ALR15; ALR19 and ALR20 keep 3,600 s. **DI32**
- `monitoring/capture.tf`: ALR6's `group_intervals_s` and ALR15's group over them. `monitoring/pipeline.tf`: ALR16's group. `monitoring/monitoring.tf`: ALR8's pipeline group; its silence window, two runs' cadence, stays no shorter than its interval.
- `monitoring/modules/error_budget_alert/variables.tf`: `group_intervals_s` validates `ticket >= 3600`, no more often than hourly, in place of exactly 3600, with its description and message. **DI32**
- `monitoring/tests/alerting_capture.tftest.hcl`, `alerting_pipeline.tftest.hcl` and `alerting_monitoring.tftest.hcl`: each changed group's interval, ALR8's pipeline silence no shorter than its interval, and the module's invalid ticket interval (1,800 s).
- `docs/observability.md`: Alerts' cadences, the latency each changed runbook states, and Query costs' rows for the changed rules with their total.

#### Reads

- [ADR-0054](../decisions/0054-monitoring-rules-bounded-by-window-and-cadence.md), Cadence by response.
- `docs/observability.md` › Alerts, Query costs, and the runbooks of ALR6, ALR8, ALR15 and ALR16.

#### Do

1. Write the new intervals in the tests (red).
2. Write the locals and point the four rule groups at them (green).
3. Update `docs/observability.md`.
4. Run every check.

#### Check

- `bash monitoring/scripts/check-monitoring.sh`, `npm test --prefix capture` and `bash pipeline/scripts/check-pipeline.sh` pass.

### Step 49 — PR 8 merged, applied and measured

- **Status:** ✅ done
- **Who:** Owner
- **Commit:** `docs: d012.s49 record the measured day and check R60's threshold`
- **R:** R31, R33, R60
- **Model:** sonnet · low
- **Review:** no
- **Records:** the rise of `grafanacloud_instance_metrics_query_unadjusted_usage` over the first full UTC day after the apply, 2026-12-10, plus Query costs' bound for the part of ALR15's window still empty; threshold 30 times it below 10% of the allowance (R60); source: `grafanacloud-usage`, with its hourly rise to tell the rules from dashboard views. **DI34**

#### Scope

Step 48 in production. Expected summary: to change, the rule groups of ALR6, ALR8's pipeline rule, ALR15 and ALR16; nothing to add or destroy. PR 8 carries `Refs #106`; the PR that records the measured day, from its branch recreated from `main`, carries `Closes #106`.

#### Reads

- `docs/observability.md` › Query costs, Measuring it again.

#### Do

1. Push Step 48, mark PR 8 ready, wait for its checks, and rebase merge it.
2. Apply with `bash monitoring/scripts/deploy.sh`.
3. Open the alert rules of Capture, Pipeline and Monitoring.
4. Read the rise of the first full UTC day after the apply, 2026-12-10, and its hourly rise, and add them to `docs/observability.md` › Query costs, Model against measured use.
5. Settle the allowance R60 compares against.

#### Check

- ALR6, ALR8, ALR15 and ALR16 evaluate without Error at their new intervals, and none is paused (R31, R33).
- A full day's metrics query use, times 30, is below 10% of the allowance (R60).

## 4. Close

<!-- The record of what the task delivered, for whoever opens this design later. -->

### 4.1 Implemented

<!-- Component — what was delivered; tests passing. In a document-only task: Deliverable — what it holds. A parent also names the children's issues created at its close; this block is not updated as they progress, since their state lives in their issues and their own working documents. The results of steps with Records are written here by those steps, when they run. -->

- **Capture's recording rules, backtested (Step 12):** REC1 to REC3 against capture's logs of the UTC day 2026-12-02, read from Loki through Grafana's data source proxy, whose logs expire. Threshold: the two values of each check equal. Every check passed:

  | Rule | Check | Series | Direct | Result |
  | --- | --- | --- | --- | --- |
  | REC1 | Sum of the series = count over the day | 4,716 | 4,716 | Pass |
  | REC1 | Samples of 0 | 0 | — | Pass |
  | REC2 | Events counted by window = events that carry `latency_ms` | 4,427 | 4,427 | Pass |
  | REC2 | Samples = windows with such an event | 4,426 | 4,426 | Pass |
  | REC2 | Largest value = largest `latency_ms` over the day | 39.604 s | 39.604 s | Pass |
  | REC2 | Samples in an interval with no event | 0 | — | Pass |
  | REC3 | Events counted by window = events that carry `bytes` | 4,427 | 4,427 | Pass |
  | REC3 | Samples = windows with such an event | 4,426 | 4,426 | Pass |
  | REC3 | Largest value = largest `bytes` over the day | 56,767 | 56,767 | Pass |
  | REC3 | Samples in an interval with no event | 0 | — | Pass |

  No rule had an empty interval. REC2 and REC3 had one window with two events, `{feed=station_status, system=bicing}` at 2026-12-02T13:25:00Z, of which each keeps the largest.

- **The pipeline's recording rules, applied and backtested (Step 21):** applied on 2026-12-03 at about 13:50 UTC. REC4 to REC16, less REC8 (DI13), against the pipeline's logs of the UTC day 2026-12-02, read from Loki through Grafana's data source proxy, whose logs expire. Threshold: the two values of each check equal. Every check passed, series and direct query with the same value; REC4 is a counter, so its columns read the sum over the day and the samples of 0:

  | Rule | Field | Events by window | Samples = windows with an event | Largest value | Samples in an empty interval | Result |
  | --- | --- | --- | --- | --- | --- | --- |
  | REC4 | — (counter) | 2,225 | — | — | 0 | Pass |
  | REC5 | `duration_s` | 1,073 | 1,073 | 47.289 s | 0 | Pass |
  | REC6 | `peak_memory_mb` | 96 | 96 | 1,052.9 MB | 0 | Pass |
  | REC7 | `rows_inserted` | 96 | 96 | 12,544 | 0 | Pass |
  | REC9 | `num_failures` | 384 | 384 | 0 | 0 | Pass |
  | REC10 | `pending` | 192 | 192 | 16 | 0 | Pass |
  | REC11 | `files_removed` | 12 | 12 | 97 | 0 | Pass |
  | REC12 | `files_added` | 12 | 12 | 2 | 0 | Pass |
  | REC13 | `files_deleted` | 2 | 2 | 0 | 0 | Pass |
  | REC14 | `partitions_deleted` | 1 | 1 | 0 | 0 | Pass |
  | REC15 | `rows_deleted` | 1 | 1 | 0 | 0 | Pass |
  | REC16 | `deploy_peak_memory_mb` | 96 | 96 | 1,052.9 MB | 0 | Pass |

  No window held several events. Every rule has empty intervals, as expected: a 5 min interval at a cadence of 10 to 15 min (DI15), REC11 and REC12 written only by a run that compacts, and REC13 to REC15 only by the daily maintenance.

  In Grafana's Explore, over 2026-12-04 from 00:00 UTC, after that day's maintenance at 03:19 UTC, the 12 series of REC4 to REC16 had samples. REC13 had one per table, `processed_objects` and `station_stock`. REC13 to REC15 read 0 at 03:19 UTC, since no file was yet past vacuum's 7-day retention, nor any partition past its 12 months. REC11 and REC12 had samples about every 2 h, 20 files removed and 2 added per compaction.

- **Slice 4 in production (Step 26):** PR 4b merged and applied on 2026-12-03; its summary changed `alr8_capture` and `thresholds` and destroyed `events`, unused since Step 25. DSH4's panels showed data, or no data where their events did not occur, and no error; DSH1's Schema drift no data and no error; the six alerts Normal. REC4's `run_finished` count against the runs in Modal's console, over the UTC day 2026-12-04, read at 2026-12-05T00:16:00Z to cover the rule's 660 s offset and 5 min window. Threshold: equal, each run counted once. It passed: 96 in REC4, 96 runs in Modal, none failed.

- **ALR18 against Cloudflare (Step 34):** on 2026-12-04, over the last 30 days, ALR18's figures in Grafana against the sum of Cloudflare's dashboard for the account's two buckets, `bikesharing-bronze` and `bikesharing-lakehouse`. Threshold: equal within R2's sampling. Every measure passed:

  | Measure | ALR18 | Cloudflare, two buckets | Difference | Result |
  | --- | --- | --- | --- | --- |
  | Storage | 3.7 GB-month | 3.83 GB, current size | −3.4% | Pass |
  | Class A operations | 364k | 331.89k | +9.7% | Pass |
  | Class B operations | 8.11M | 7.86M | +3.2% | Pass |

  Storage reads below the current size since GB-month is the mean over the range and bronze grows daily. The operations read above since ALR18 counts the whole account, as R2's free tier does, and Cloudflare's dashboard shows only existing buckets: DSH3 showed the test buckets deleted within the 30 days, such as `bikesharing-capture-spike` with 190k HeadObject and `bikesharing-t077-lakehouse-copy` with 40k GetObject, which cover the difference, and 515 account-level operations; its 157k DeleteObject are free, counted in neither class.

- **Slice 6 in production (Step 42):** PR 6 merged and applied on 2026-12-06. Its summary added DSH5 to DSH8, DSH8's share, the playlist and the groups of ALR4, ALR13 and ALR22; changed ALR3's, ALR8's two parts' and ALR18's groups; replaced `watchdog`; and destroyed `thresholds`. `events` was already destroyed in Step 26. ALR18's change follows no change in its code, likely an edit made in Grafana, which the apply reverts; the owner accepted it. Checks (R31, R32, R44, R45):
  - DSH5 to DSH8 showed data and no error.
  - ALR4, ALR13, ALR18 and ALR22 evaluated without Error. ALR13's logs query rule fired, as expected (DI22).
  - ALR12 is in Monitoring's folder, firing, and Healthchecks.io received its signal after the apply.
  - DSH7's cards showed their colours on live alerts.
  - DSH8's link opened read-only with no session.
  - The playlist showed DSH1 to DSH6 in turn.
  - DSH8's status dots, 2 high, read too small, and the Stat values of DSH7 and DSH8 too large (DI26).

- **Slice 7 in production (Step 47):** PR 7 merged and applied on 2026-12-07 at 12:38 UTC. Its summary added 6, changed 7 and destroyed 0; the extra changes follow DSH8 reusing DSH4's Run time panel, which shows ALR19's threshold, and ALR18's models dropping the `refId` Grafana stores. Checks (R31, R33):
  - In their first hour, ALR6, ALR15, ALR16, ALR19 and ALR20 were Normal, none paused, none in Error.
  - The metrics query use of the UTC day 2026-12-08, `delta(grafanacloud_instance_metrics_query_unadjusted_usage[24h])` at 2026-12-09T00:00:00Z: 0.00632 billion MQU, about 190 million a month. The hourly rise grew steadily from about 175k to 240k MQU, as REC17 filled ALR15's and ALR6's ticket windows, with one hour of 1.59 million from dashboard views. The rules alone spent about 5 million that day, about 150 million a month while their windows were still filling; the model's bound for all rules is about 456 million (DI32).

- **PR 8 in production (Step 49):** PR 8 merged and applied on 2026-12-09. Its summary changed 9, added 0 and destroyed 0: the rule groups of ALR6 (two systems, page and ticket), ALR8's pipeline rule, ALR15 and ALR16, and ALR18 and ALR20, which changed only by dropping the `refId` Grafana stores, as in Step 47; the owner accepted it. Checks (R31, R33, R60):
  - ALR6, ALR8's pipeline rule, ALR15 and ALR16 are Normal, none paused, none in Error, with their new intervals.
  - The metrics query use of the UTC day 2026-12-10, `delta(grafanacloud_instance_metrics_query_unadjusted_usage[24h])` at 2026-12-11T00:00:00Z: 0.00740 billion MQU, about 222 million a month. The hourly rise held at about 45k MQU, with 75k to 140k in the hours of the 6 h and daily groups; five hours of dashboard views, at 09:00 and from 19:00 to 23:00 UTC, spent about 6 million, 4.49 million of them in one hour. The rules alone spent about 1.4 million that day, about 43 million a month, against the model's bound of about 78 million.
  - ALR15's window held about 2.5 of its 7 days of REC17; the part still empty adds at most 6 million MQU a month by the model's bound (DI34).
  - R60's threshold: 10% of DI22's allowance, 20 billion MQU a month per 1,000 billable series, for the stack's 257, is about 514 million MQU a month. The day times 30 plus ALR15's bound, about 228 million, is about 4.4% of the allowance, below it; the rules alone, about 1%.

### 4.2 Known gaps at close

<!-- What the task leaves undone or imperfect, each with its `TODO(TNNN)` marker, which names the task that covers it (CLAUDE.md › Pending items): requirements not fully met, File layout items not delivered, TODOs citing this task. "None" is valid. -->

- Rows per dbt model, s020's need "Rows per table follow their trend", has no rule or panel, since `node_finished` carries no rows (DI13) — T084, [s021](../spikes/s021-dbt-model-rows.md)

### 4.3 Decisions taken during implementation

<!-- Decisions made after the Plan was approved, including deviations from Scope approved by the owner. Oldest first; "None" is valid.
- #: `DI1`, `DI2`… (decision during implementation).
- Applies to: anchor link(s) to the design section the decision changes, or the path of a file outside the design.
- Decision and Reason: one line each; the content goes where it applies.
- Decided at: the step where it was decided (`Step N`).
-->

| # | Applies to | Decision | Reason | Decided at |
|---|---|---|---|---|
| DI1 | [Step 1](#step-1--resources-of-one-component-in-its-file), [Step 7](#step-7--slice-1-merged-and-applied) | The check script's comment names `web.tf`, so Step 7's plan also changes the synthetic check | A documented change updates its comments in the same commit, and the comment is part of the deployed script | Step 1 |
| DI2 | [Step 2](#step-2--an-event-that-needs-action-lists-its-alert), [Step 3](#step-3--alr9-and-alr14-retired) | The test of ALR9's selection is removed in Step 2, not Step 3 | It named `stage_drained`, ALR9's only event, so it would fail on Step 2's commit, and Step 3 removes it anyway | Step 2 |
| DI3 | [Step 5](#step-5--catalog-checks-in-ci), [File layout](#23-file-layout) | The `error_budget_alert` module outputs the titles of its rule group and rules, which the catalog test reads | A test reads a module only through its outputs (HashiCorp, Standard Module Structure), so ALR6's title is read from the plan, not written by hand | Step 5 |
| DI4 | [Carried-over inputs](#carried-over-inputs), [Step 7](#step-7--slice-1-merged-and-applied) | `query_type = "instant"` is also set in `thresholds` and ALR6's module, in its own PR before slice 1 is applied | Step 7's first plan changed those three groups only to remove it, and a plan shows only real changes | Step 7 |
| DI5 | [Terraform layout](#terraform-layout), [File layout](#23-file-layout), [Step 10](#step-10--recording_rules-and-captures-rules), [Step 12](#step-12--pr-3a-merged-applied-and-backtested) | P3's root folder, `bikesharing`, is declared in a new shared file, `folders.tf`, in Step 10, and each component's folder is created inside it | No step created it, and a folder created at the top level would have to be moved later; the root is shared, so it goes in a shared file (HashiCorp's logical grouping of files) | Step 10 |
| DI6 | [Recording rule windows](#recording-rule-windows) | Capture's offset stays at 200 s, derived from one fetch's `timeoutMs`, the heartbeat's and the push's timeouts, 60 s for the writes to R2 and Loki's margin **→ DI14** | The review of Step 10 found that a pass runs its fetches in parallel, with the 403 retry inside `timeoutMs`, and sends its heartbeat before the push; its R2 writes have no timeout, so they keep a generous share | Step 10 |
| DI7 | [Backtest](#backtest) | The backtest runs the rule's expression without its `offset`, as a range query aligned to its step, evaluated at the end of each window of the day | Loki moves a range query's evaluations to multiples of the step, so the deployed expression could not read the day's windows; one instant query per interval would take 1,440 requests per query for capture | Step 12 |
| DI8 | [Backtest](#backtest) | A measure's first check reconciles by interval: the events counted per interval add up to the day's count, and each interval with an event has a sample | A pass with a slow fetch ends in the next minute, so an interval holds two events, of which the rule keeps the largest as D4 sets; one sample per event failed a correct series | Step 12 |
| DI9 | [Step 12](#step-12--pr-3a-merged-applied-and-backtested), [Step 19](#step-19--pr-3b-merged-applied-and-checked) | Steps 13 to 18 proceed with Step 12 open; its backtest runs before PR 3b is opened | The first full day to backtest is 2026-12-02, and Steps 13 to 18 reach production only in Step 19, so the rules are still checked before their alerts are created **→ DI12** | Step 12 |
| DI10 | [Dashboards as code](#dashboards-as-code), [Step 15](#step-15--dsh2-capture) | The grid's placement of panels and the draw styles move from `source.tf` to `dashboards.tf`, as one local by dashboard ID that each dashboard's rows feed | Step 14 wrote them for DSH1 alone, so each of the eight dashboards would repeat them; one definition per setting, as Dashboards as code sets | Step 15 |
| DI11 | [Step 18](#step-18--alr8-over-captures-series-and-alr5-retired), [Step 43](#step-43--alr6-over-rec1) | From Step 19 to Step 43, no alert pages on a feed that fails while capture stores the others: ALR5 is retired and ALR6 stays paused; the Capture heartbeat pages only when nothing is stored, and ALR15 tickets | ALR6 resumes over REC1 in Step 43, and keeping ALR5 until then would keep a Loki query that D5 retires (ADR-0053) | Step 18 |
| DI12 | [Step 19](#step-19--pr-3b-merged-applied-and-checked), [Step 20](#step-20--the-pipelines-rules) | Step 20 proceeds with Steps 12 and 19 open, on a branch stacked on the task branch (stacked branches, which adapt ADR-0013's one branch per task, here for this step only); it moves onto `main` after PR 3b merges, and PR 4a opens only once Step 19 is ✅ **extends DI9** | Its code does not depend on the pending backtest, and the separate branch keeps the pipeline's rules out of PR 3b and its apply | Step 19 |
| DI13 | [D4](#d4-one-event-counter-per-component-and-one-rule-per-measure), [D14](#d14-dsh4-pipeline-shows-its-runs-its-maintenance-and-its-data), [Series names](#series-names), [Step 21](#step-21--pr-4a-merged-applied-and-backtested) | REC8 and DSH4's Rows per table panel are retired until T084 makes the pipeline report each model's rows (no metric without a source) **→ [s021 › D2](../spikes/s021-dbt-model-rows.md#d2-two-shared-volume-measures-one-per-kind-of-table)** | `node_finished` always carries `rows` null (s017 F9), so REC8 would write no series and fail Step 21's backtest | Step 20 |
| DI14 | [Recording rule windows](#recording-rule-windows), [Step 19](#step-19--pr-3b-merged-applied-and-checked) | Capture's offset is 240 s, the 200 s rounded up to a whole minute, so the rules' cuts stay away from the passes' events. **refines #4** **refines DI6** | REC2 cut its windows at `:40`, where the passes write, and held 21 samples for 30 events of one feed; REC1 and REC3, which cut elsewhere, held 30. The owner accepts the 40 s of delay | Step 12 |
| DI15 | [D4](#d4-one-event-counter-per-component-and-one-rule-per-measure), [R12](#13-requirements), [Series names](#series-names), [Recording rule windows](#recording-rule-windows), [Step 20](#step-20--the-pipelines-rules), [Step 21](#step-21--pr-4a-merged-applied-and-backtested) | The pipeline's rules evaluate every 5 min, a fixed local, with the offset unchanged; a test checks that the interval is at most half the cadence, and their series end in `5m`, as Prometheus's `level:metric:operations` names the aggregation's range | A window one cadence long, placed by Grafana's evaluation minute, can hold the end of two runs and the next one none; at half the cadence it holds one at most in the normal case, where a run lasts far less than its timeout, and in every case with today's values. The cadence of 10 to 15 min keeps the interval and the names | Step 19 |
| DI16 | [D14](#d14-dsh4-pipeline-shows-its-runs-its-maintenance-and-its-data), [Step 22](#step-22--dsh4-pipeline), [Step 25](#step-25--alr21), [Step 46](#step-46--alr19-and-alr20) | DSH4 is built with ALR7's thresholds only; Step 25 adds ALR21's line to Peak memory and Step 46 ALR19's to Run time, each with its local | Every threshold has one named local, created by its alert's step; a figure written in the panel would be a second definition | Step 22 |
| DI17 | [D4](#d4-one-event-counter-per-component-and-one-rule-per-measure), [D5](#d5-each-alert-reads-a-series-with-its-threshold-of-today), [D14](#d14-dsh4-pipeline-shows-its-runs-its-maintenance-and-its-data), `contracts/log-events.registry.json` | `rule_checked` lists ALR1 and ALR2 in the registry; ALR1 selects its `status` fail or error and ALR2 its `status` warn, and DSH4's Failing rules panel the three | The pipeline writes a failed rule of severity warn with `status` warn, so "severity warn with status fail" would never fire; `status` sets the event's level, which ALR1 and ALR2 read before REC4, and the registry is each alert's only source of events | Step 23 |
| DI18 | [D5](#d5-each-alert-reads-a-series-with-its-threshold-of-today), [D12](#d12-dsh2-capture-shows-its-passes-limits-and-completeness), [R18](#13-requirements), [Infinity and the Cloudflare token](#infinity-and-the-cloudflare-token), [Step 27](#step-27--infinity-the-cloudflare-token-and-the-graphql-facts) | ALR17 and DSH2's Subrequests read the mean subrequests per invocation, the sum of subrequests over the sum of invocations, in place of the most of an invocation (USE method: use against the limit) | `workersInvocationsAdaptive` gives `sum_subrequests` and no maximum; both sums carry the same sampling factor, so the mean holds in sampled minutes, where a per-minute sum reached 10 times a pass's 4 or 5 | Step 27 |
| DI19 | [D5](#d5-each-alert-reads-a-series-with-its-threshold-of-today), [D12](#d12-dsh2-capture-shows-its-passes-limits-and-completeness), [R18](#13-requirements), [Infinity and the Cloudflare token](#infinity-and-the-cloudflare-token), [Step 27](#step-27--infinity-the-cloudflare-token-and-the-graphql-facts) | ALR17 and DSH2's Cut-off invocations read only invocations cut off for CPU, the status `exceededCpu`; the memory limit is not watched | A pass uses about 2 MB of the 128 MB limit, by the owner's figure, while its CPU time sits near its limit (D5) | Step 27 |
| DI20 | [Infinity and the Cloudflare token](#infinity-and-the-cloudflare-token) | An R2 action type that Cloudflare's pricing does not list counts as Class A; its free operations count in neither class | Conservative estimate, as the free tier taken per account: Class A has the smaller free tier, so ALR18 and ALR20 never read short; R2's operations over 30 days held two such types, at most 31 a bucket. Free operations, such as the deletes of compaction, would make ALR18 fire while the billed use is below the free tier | Step 27, Step 33 |
| DI21 | [D13](#d13-dsh3-storage-shows-r2s-use-per-bucket-per-hour) | DSH3's Write retries counts every capture event that logs `write_attempts`, taken from the registry: the feeds' and the index's, whose series shows as the system's `index` | `index_refreshed` and `index_rejected` also write an object to R2 with retries; the registry is the events' only source | Step 33 |
| DI22 | [D5](#d5-each-alert-reads-a-series-with-its-threshold-of-today), [Step 36](#step-36--dsh6-monitoring-and-alr13-extended), `docs/sources/grafana-cloud.md` | ALR13 reads each new measure as its use over its allowance, against 80%: active series over `grafanacloud_org_metrics_included_series`; logs queried over the query-to-ingest ratio times the month's logs written; metrics queried over 20 billion MQU per 1,000 of `grafanacloud_org_metrics_billable_series`. Its logs query rule fires once applied, on the queries of the alerts that read logs until 2026-12-03 | Usage against the provider's own limit (USE method); on the Free tier both query allowances' `…_included_usage` metrics are 0, so each is derived from its documented formula. The Free tier's MQU allowance may follow the 10k limit instead of the billable series, which the documentation does not settle: the billable series give the smaller allowance, so ALR13 never warns late | Step 36 |
| DI23 | [D17](#d17-dsh7-home-shows-each-components-status-and-key-figure), [D19](#d19-every-dashboard-gives-a-colour-one-meaning), [R44](#13-requirements), [Step 38](#step-38--dsh7-home) | Each DSH7 card's status is a Stat over `GRAFANA_ALERTS`, by `grafana_folder` and `urgency`, coloured by thresholds and grey when ALR12's series is missing; its key figure turns grey on its own when it has no data | The Alert list's Stat view shows its count in white with no colour option, so neither of D17's forms could colour a card; Grafana Cloud writes each alert's state to that series with its labels. Storage's and Web's key figures come from Infinity, which PromQL cannot combine with the status | Step 38 |
| DI24 | [D18](#d18-dsh8-showcase-shows-the-portfolios-visitors-how-the-project-runs), [R46](#13-requirements), [Panel sizes](#panel-sizes), [Dashboards as code](#dashboards-as-code), [Step 39](#step-39--dsh8-showcase-and-the-playlist) | DSH8 shows each component's status, DSH7's Stat over `GRAFANA_ALERTS`, as a dot 2 high and 4 wide, the six on one line above the key figures; no DSH8 panel links to a full dashboard | A status page shows each component's health at a glance. D18 left cards out because the Alert list's support in a shared dashboard is not documented; since DI23 a status reads a series, which a shared dashboard supports. A dot adds 2 units of height where a card would add 8, so the trends keep the screen; a visitor cannot open the full dashboards | Step 39 |
| DI25 | [Catalog checks](#catalog-checks), [Step 40](#step-40--runbook-check), [Step 43](#step-43--alr6-over-rec1) | The runbook check leaves out the paused alerts, `local.paused_alerts`, until Step 43 resumes ALR6 and writes its runbook | A paused alert sends no notification, so nothing links to its runbook; ALR6 is kept and paused until Step 43, which writes its runbook | Step 40 |
| DI26 | [DI24](#43-decisions-taken-during-implementation), [Panel sizes](#panel-sizes), [Step 42](#step-42--pr-6-merged-applied-and-checked) | DSH8's status dots stay 2 high, and the Stat text sizes of DSH7 and DSH8 as Grafana sets them, until after the design closes; Step 42's move of the dots to 3 high is not made | The sizes change how the dashboards read, not what they show: R31, R44 and R45 passed, so the owner adjusts them after the design closes | Step 42 |
| DI27 | [D5](#d5-each-alert-reads-a-series-with-its-threshold-of-today), [Step 43](#step-43--alr6-over-rec1) | ALR6 and ALR15 are paused until their metrics query cost fits the Free tier's allowance (contain first, then fix, as in incident response) **→ DI28** | Grafana counts 10 MQU per sample read; evaluated every minute, ALR15 reads 5 × 7 d of REC1 and ALR6's 3-day level 3 × 3 d, about 21.8 and 5.6 billion MQU a month for one series each, against 5.2 billion for the stack's 260 billable series | Step 44 |
| DI28 | [D4](#d4-one-event-counter-per-component-and-one-rule-per-measure), [D5](#d5-each-alert-reads-a-series-with-its-threshold-of-today), [D9](#d9-each-alert-is-rebuilt-in-place-and-checked-after-its-deployment), [D12](#d12-dsh2-capture-shows-its-passes-limits-and-completeness), [R33, R59, R60](#13-requirements), [Recording rule windows](#recording-rule-windows), [ALR6 over series](#alr6-over-series) | ALR6 and ALR15 read REC17, REC1 summed over 5 min; ALR6's page levels evaluate every 5 min, its ticket level, ALR15, ALR16, ALR19 and ALR20 every hour; ALR6 changes with REC17 in one apply, its ticket level reading a short window for 3 days; DSH2's Burn rate and 7-day panels read REC17 too. Grafana's guidance on metrics query cost, as [ADR-0054](../decisions/0054-monitoring-rules-bounded-by-window-and-cadence.md) sets **replaces DI27** **→ DI29** | Each evaluation reads its whole window again: at these cadences monitoring reads about 4% of the 5.2 billion MQU a month that the stack's 258 billable series give, against about 6 times that before; an alert on a monthly budget keeps its use up to 30 min late, and one apply closes the fix without a second deployment | Step 44 |
| DI29 | [Recording rule windows](#recording-rule-windows), [ALR6 over series](#alr6-over-series) | REC17 reads REC1, and ALR6's windows read REC17, 1 min behind (`offset 1m`), as REC1 reads Loki behind its events: no window is read while its last sample may still be arriving **refines DI28** | Rule groups evaluate at seconds of their own; with no margin, a sample written just before a read is lost to REC17 for good, and ALR6's 5 min window can find no sample at every evaluation and never page; the cost is 1 min more of lag per read | Step 44 |
| DI30 | [File layout](#23-file-layout), [Step 47](#step-47--pr-7-merged-applied-and-checked), `docs/observability.md` | The catalog gets a Query costs section: each metrics rule's series read, MQU per series and MQU a month, their total as an upper bound, the model against measured use, and the queries to measure them again (FinOps cost allocation per workload) | An audit of the Free tier's metrics query use started from scratch each time; with one row per rule, a new rule adds a row and an audit takes two queries. The upper bound, about 456 million MQU a month, is above DI28's 4%, mostly from ALR15 and ALR8's pipeline rule; Step 47's measured day settles it | Step 47 |
| DI31 | [Step 47](#step-47--pr-7-merged-applied-and-checked), `docs/observability.md` | Step 47 applies the rules as built; with its measured day, the owner decides how to reduce the rules that spend most MQU: ALR15 evaluated once a day, ALR8's pipeline rule over one event every 5 min, ALR16 every 6 h or once a day, ALR6's ticket level over a series with a 1 h step; within this design if the day times 30 nears R60's threshold, in a new task otherwise (measure, then optimize, as FinOps sets) **→ DI32** | Query costs' figures are an upper bound, about 3 times the measured use of the rules already deployed, and changing the rules now would reopen Steps 44 to 46 before the apply. The Free tier states no MQU allowance (`docs/sources/grafana-cloud.md`), so the allowance R60 compares against is settled then too, aiming at a use that is not abusive | Step 47 |
| DI32 | [R60](#13-requirements), [D5](#d5-each-alert-reads-a-series-with-its-threshold-of-today), [ALR6 over series](#alr6-over-series), [Step 47](#step-47--pr-7-merged-applied-and-checked), [Step 48](#step-48--cadences-by-response-time), [Step 49](#step-49--pr-8-merged-applied-and-measured), [ADR-0054](../decisions/0054-monitoring-rules-bounded-by-window-and-cadence.md) | Within this design, only the cadence of the costliest rules changes, set by how fast the owner can act: ALR6's page levels and ALR8's pipeline rule every 30 min, ALR6's ticket level and ALR16 every 6 h, ALR15 once a day; no rule paused, no window or series changed. ADR-0054's long windows hourly becomes cadence by response; R60's threshold is checked in Step 49, over a day with ALR15's window full (SRE Workbook: detection time set by response time) **refines DI31** **→ DI33** **→ DI34** | The day measured is a warm-up: the rules' use grows with REC17's windows until 2026-12-14, and one hour of dashboard views spent about a fifth of the day. No alert is acted on within minutes, so faster evaluations spend MQU for nothing; the model's bound for these rules drops from about 415 to 36 million MQU a month, leaving the dashboards free to use, with the simplest change: one interval per rule group | Step 47 |
| DI33 | [R60](#13-requirements), [ALR6 over series](#alr6-over-series), [Step 48](#step-48--cadences-by-response-time), [ADR-0054](../decisions/0054-monitoring-rules-bounded-by-window-and-cadence.md) | ALR6's 1 h level takes a short window of 30 min, the length of the other page level's, and no window of any level is shorter than its rule group's interval, which a test checks and ADR-0054 states; ALR16 stays a page at 6 h, ADR-0054 stating that 30 min is the shortest cadence worth giving a page, not the one it gets **refines DI32** | A burst that starts and ends between two evaluations is never read by a window shorter than the interval, so a 5 min window at 30 min would miss a fast burn that the earlier cadence caught; the alert is acted on within the same time and the Query costs' model grows by about 0.6 million MQU a month | Step 48 |
| DI34 | [R60](#13-requirements), [Step 49](#step-49--pr-8-merged-applied-and-measured) | R60's threshold is checked over the UTC day 2026-12-10, the first full one after the apply, plus Query costs' bound for the part of ALR15's 7-day window that REC17 had not yet filled; the day times 30 is compared with 10% of DI22's allowance, 20 billion MQU a month per 1,000 billable series (FinOps: measure, and bound what is not yet measurable with the model) **refines DI32** | Waiting for 2026-12-15 only completes ALR15's window, whose whole cost the model bounds at about 8.5 million MQU a month, against a threshold of about 520 million for the stack's 258 billable series; the bound added keeps the check conservative, and the result cannot change by waiting | Step 49 |
