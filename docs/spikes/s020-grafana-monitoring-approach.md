<!--
Spike doc template. A spike is a time-boxed investigation of one task: it reaches the decisions a task needs, by analysis where possible and with evidence only where an unknown would change the choice. Its output is knowledge (decisions, answers, a verdict, inputs for designs and ADRs); its code is throwaway and lives in spikes/<name>/.
Blocks: Questions (what we need to know), Method (how we find out), Steps, Findings (filled during execution), Conclusion (filled after the last step).
Sections marked Optional are kept only when they apply.
-->

# Spike: Monitoring approach on the Grafana Cloud Free tier

- **Task:** T078.1
- **ADRs:** [ADR-0036](../decisions/0036-log-convention-across-components.md), [ADR-0048](../decisions/0048-grafana-cloud-as-monitoring-tool.md), [ADR-0049](../decisions/0049-log-events-copied-to-monitoring-over-otlp.md), [ADR-0051](../decisions/0051-monitoring-configuration-as-code.md)
- **Code:** `spikes/grafana-monitoring-approach/`

## Status

<!-- State: Draft 📝 · Ready 🎬 · Running 🔄 · Concluded ✅.
Phase: the blocks and the review completed.
Started / Finished: UTC dates of the first step executed and of the Conclusion.
Current: where work resumes, with only the context the next session needs: the step being executed, or the section of the report; — when concluded. -->

- State: Draft 📝
- Phase: [ ] Questions · [ ] Method · [ ] Steps · [ ] Steps review · [ ] Conclusion
- Started: — · Finished: —
- Current: Questions › Context. Triage approved with no run: D1–D7 are decided at framing and no Q is left, so Method and Steps do not apply. ALR13 can watch the logs queried (Grafana Cloud card › Free tier), so D6 holds. Next, in this order:
  - 1.1 Context and 1.3's main question, answered by the decisions; 1.4 Exit criteria, 2. Method and 3. Steps removed, since nothing runs.
  - The closure with no run: the Conclusion, with its 5.6 Records: D6's rule in `.claude/rules/code/terraform.md`; whether D2 or D7 needs an ADR; the design task of D7.

## 1. Questions — what we need to know

### 1.1 Context

<!-- 2–4 sentences: the decisions this spike takes, which of them depend on evidence and why, and the spikes or designs it builds on. -->

This spike defines how the project monitors its components on the Grafana Cloud Free tier, and every Grafana element it uses. It derives the needs by component and signal, and turns the log events into metrics through recording rules, so alerts and dashboards read series. It sets a technique and an alert for each need, gives every artefact a catalog entry, and orders the build. Each decision rests on Grafana Cloud's and Cloudflare's documentation, the stack's measured usage and arithmetic; none depends on evidence a run would bring, so the spike runs nothing. It builds on the log convention of ADR-0036, the choice of Grafana Cloud in ADR-0048, the copy of events over OTLP in ADR-0049 and the configuration as code of ADR-0051, and evolves the monitoring that [d009](../designs/d009-monitoring.md) set up.

### 1.2 Decided at framing

<!-- In this order, so the reader finds what matters first:
1. The decision and why, in one short paragraph. If it depends on a Q, name it and what happens if its Gate fails.
2. What would change it, and what would not, each with the action to take. Only when a later event could reopen it.
3. The options rejected and how robust the result is.
4. The evaluation behind it: the table or weighted matrix (needs, cuts, anchors and scores) if one was used. A security decision lists its threats in a table: `| # | Threat (STRIDE) | Impact | Control | Requirement |`, with IDs `TH1`, `TH2`… per document. -->

#### D1. Monitoring needs by component and signal

Monitoring starts from what the project must know, not from the alerts already defined: ALR1–ALR15 are reconciled against these needs afterwards. The needs are laid out on two axes:

- **Component:** the source (AMBici, Bicing), capture, the pipeline, storage in R2, the public web (named Web, so it never reads as the page urgency), and monitoring itself.
- **Signal:** service health, following Google SRE's four golden signals as the SRE Workbook adapts them to data processing pipelines (a run ends, on time, away from its limits); and data, following the data observability pillars (freshness, volume, completeness, schema, validity), where the DQM of [`docs/data-quality.md`](../data-quality.md) are the indicators and the DQR the rules that check them.

Each need names its SLI and, only where a user would notice the failure, an SLO, as SRE sets. A need with an SLO can alert on a threshold (the target is broken) or on a burn rate (the error budget would run out before the period ends); one without an SLO alerts on a threshold or an event, or is only shown on a dashboard. Two needs have an SLO: capture completeness (DQM7, DQM11) and the web's data age (DQM10). Pipeline run success has none, as D4 sets.

DQM1–DQM3 are left out: they fill a review table the owner works through, not a monitoring signal.

| Cell | Need | SLI | SLO | Source of the signal | Covered today |
|---|---|---|---|---|---|
| Source · Service | The provider publishes its feeds | Minutes given to the provider (DQM11) | — | `feed_failed`, `index_rejected` | Explore query (d009 R40) |
| Source · Service | The provider answers fast and without blocking | `latency_ms` per feed; retries after a 403 | — | `feed_captured`, `fetch_retried` | — |
| Source · Service | The provider adds a feed | Feeds the index lists and capture does not know | — | `index_refreshed` | ALR10 |
| Source · Data | The provider's data quality (scorecard) | DQM4, DQM5, DQM8, DQM9 | Their monthly targets | The model | — |
| Source · Data | The provider changes its schema | DQR11 | — | `schema_drift_field` | ALR2 |
| Capture · Service | A pass runs every minute | Heartbeat; events received | — | `heartbeat_sent`, any event | Heartbeat check (d009 R43), ALR8 |
| Capture · Service | A new cause of a missed minute | Cause outside DQM11's classification | — | `feed_failed`, `index_rejected` | ALR11 |
| Capture · Service | Passes stay away from their limits | CPU time per invocation, in the statistic the plan enforces, and subrequests, against the plan's limits; invocations cut off | — | Cloudflare, no event | — |
| Capture · Data | The month's completeness | DQM7 | At least 99.5% of the month's minutes for AMBici, 97% for Bicing | `feed_captured`, `feed_failed` | ALR6, burn rate (paused) |
| Capture · Data | Capture's own missed minutes | DQM11, minutes given to capture | At most 30 min per feed and month | `feed_captured`, `feed_failed` | ALR15 (paused) |
| Capture · Data | A sustained outage | Minutes in a row with no clean capture | — | `feed_captured`, `feed_failed` | ALR5 |
| Capture · Data | The response size follows its trend | `bytes` per feed | — | `feed_captured` | — |
| Pipeline · Service | Runs succeed | Share of runs ending with a successful outcome | — | `run_finished` | In part, by ALR1 |
| Pipeline · Service | Runs stay away from their limits | `duration_s` and `peak_memory_mb` against the limit | — | `run_finished` | ALR7 |
| Pipeline · Service | Runs report | Events received | — | Any event | ALR8 |
| Pipeline · Service | Discovery keeps up with bronze | Pending objects per system; whether the sweep was full | — | `objects_discovered` | — |
| Pipeline · Service | Compaction works | Files removed against files added; duration | — | `table_compacted` | — |
| Pipeline · Service | Vacuum and retention run | Files deleted; partitions and rows deleted | — | `table_vacuumed`, `retention_applied` | — |
| Pipeline · Service | A maintenance task fails | Failures per table and task | — | `maintenance_failed` | — |
| Pipeline · Service | The stage drains bronze | Stage drained | — | `stage_drained` | ALR9 |
| Pipeline · Data | A rule of severity error fails | DQR1–DQR10, DQR13, DQR14 | — | `rule_checked`, `batch_failed`, `file_invalid` | ALR1 |
| Pipeline · Data | A rule of severity warn fails | DQR12 | — | `rule_checked` | ALR2 |
| Pipeline · Data | Rows per table follow their trend | Rows per dbt model and run | — | `node_finished` | — |
| Pipeline · Data | Rows per run follow their trend | `rows_inserted` | — | `run_finished` | — |
| Storage · Service | R2 use stays within its quota | Class A and B operations, GB stored, per month | The provider's quota | Cloudflare, no event | — |
| Storage · Service | Writes to R2 need retries | `attempts` | — | `feed_captured`, `feed_failed` | — |
| Web · Service | The deployment succeeds | Failed deployment | — | `page_deploy_failed` | ALR3 |
| Web · Service | The published file can be read | Synthetic check result | — | Synthetic Monitoring | Within ALR4 |
| Web · Service | The public web serves its visitors | Set by the web's design, once it is built | — | — | — |
| Web · Data | The published data is fresh | DQM10 | At most one cadence plus one run | Synthetic Monitoring | ALR4 |
| Monitoring · Service | Grafana evaluates rules and notifies | Watchdog signal | — | ALR12 | Heartbeat service |
| Monitoring · Service | Grafana's use stays within the Free tier | Logs a month, check executions, queries | The Free tier's limits | `grafanacloud-usage` | ALR13 |
| Monitoring · Service | The event registry is up to date | Unregistered or actionable events | — | Any event | ALR9, ALR14 |
| Monitoring · Service | The copy to Grafana fails | `otlp_send_failed`, written only to Workers Logs or stdout | — | — | ALR8, by silence |

#### D2. Signals come from the events through recording rules

The signals of D1 come from the log events capture and the pipeline already send. Grafana-managed recording rules turn them into metrics: each rule runs a LogQL metric query over its last interval only and writes the result as a Prometheus series. Alerts and dashboards read those series, and logs are kept for investigation. This is the standard use of recording rules, precomputing an expensive expression once so that every reader queries its result. A rule reads each log line once, so N rules over the same streams read about N times the bytes written, against the 630 times that querying logs reaches today (below). A metric a component emits directly over OTLP is kept for a signal no event carries.

Three options were compared:

- **Alerts and dashboards over logs, as today:** rejected. Every evaluation reads its whole window, so the cost grows with window × frequency. In the stack's usage on 2026-11-28, five days after the first events, the logs written averaged about 6.5 MiB a day and the logs queried about 4 GiB a day, about 630 times. That is about 6 times the 100× allowance, with ALR6 and ALR15 paused.
- **Metrics emitted by capture and the pipeline over OTLP:** rejected. Cloudflare's built-in OTLP export of Workers carries traces and logs only ([Exporting OpenTelemetry data](https://developers.cloudflare.com/workers/observability/exporting-opentelemetry-data)). Capture could send metrics with its own sender, as it sends logs, but every pass starts from zero, so a cumulative counter cannot be kept and each pass would send per-pass values: the events as metrics again. It changes code in two components, needs their deployments, and keeps the same 14-day metric retention, so it gains nothing on long windows.
- **Recording rules over the events:** chosen. It needs no change to the components. On the Free tier a Grafana-managed recording rule accepts the Loki data source and writes to Prometheus ([Grafana Cloud › Free tier](../sources/grafana-cloud.md#free-tier)).

Storage in R2 is measured by Cloudflare and reaches no event, so neither option covers it.

A design that builds on this decision meets these conditions:

- **Retention:** metrics are kept 14 days on the Free tier, so a rule or alert window is at most 14 days. The monthly error budget of DQM7 and DQM11 stays a SQL query over R2, as [`docs/observability.md` › Error budget alerts](../observability.md#error-budget-alerts) sets.
- **Late events:** a rule counts what has arrived by its evaluation. The pipeline sends its copy when the run ends, so a rule over pipeline events reads with an offset, or at an interval no shorter than the cadence, that covers that delay.
- **No backfill:** a series starts when its rule is created, and a missed evaluation leaves a gap. The figures of record stay those computed over R2.
- **No data and zero:** a count over no matching line returns no series, not 0, so a rule counts over a selector that always matches, and an alert on silence (ALR8) tells no events apart from no failures.
- **Events as a contract:** a renamed event or field leaves a rule counting nothing with no error, so a rule names only events and fields of the registry, and a change follows [`docs/observability.md` › Level and field names](../observability.md#level-and-field-names).

#### D3. Every Grafana artefact has a catalog entry

Every artefact the project creates in Grafana has an entry in [`docs/observability.md`](../observability.md), so the catalog shows the whole monitoring system and not only its alerts. Each kind of artefact has its own section and ID prefix, following the project's three-letter prefixes per type with no namespace (DQR, DQM, ALR):

| Artefact | Prefix | Note |
|---|---|---|
| Recording rule | `REC` | The rule that computes a series in Grafana; a DQM stays the indicator's definition, so "REC*n* computes DQM7" reads with no ambiguity |
| Dashboard | `DSH` | Grafana's dashboards only; the views the public web shows its visitors take the prefix the web's design sets |
| Alert | `ALR` | As today |
| Check (synthetic, heartbeat) | — | Its current section, [Heartbeat checks](../observability.md#heartbeat-checks) |

Rejected: a common `OBS-` prefix, which breaks the project's pattern and avoids no collision; `MET`, which reads as DQM's "metric"; and `MON`, which fits every kind of artefact above. The form of each section is set by the design that rewrites the catalog.

#### D4. A technique per need

Each need of D1 takes one technique. The urgency follows [d009 › D11](../designs/d009-monitoring.md#d11-pages-for-what-waiting-makes-worse-tickets-for-the-rest), extended with Google SRE's rule that every alert is actionable:

- **Page:** an alert, when waiting makes the harm worse.
- **Ticket:** an alert, when there is an action and it can wait for days.
- **Dashboard:** when the signal serves diagnosis or trend but prompts no action of its own.
- **None in Grafana:** when the signal is built elsewhere (a gold table, Cloudflare's console) or its window exceeds the 14 days metrics are kept (D2).

Every signal an alert reads is also shown on a dashboard, linked from the alert, so the first step of a page or a ticket is to see how its signal evolved. The panel reads the same series as the alert and costs nothing more.

Annotations mark on the panels the moments that explain a change in them:

- **Deployments of capture and the pipeline:** the recording rules count each component's events by `version`, the common field that identifies its deployed code, and an annotation marks the first interval of a new version. It shows on every panel of the dashboards whose signals the component produces: capture's on Source, Capture and Storage; the pipeline's on Pipeline and Storage.
- **Alerts:** an alert linked to its panel shows its state changes on that panel alone, with no recording rule.

The page's deployments are not marked: they happen in every run, so they explain no change.

The technique also sets the cost. An alert or a panel over events reads the series of a recording rule (D2), so it adds a rule. One over existing metrics (Synthetic Monitoring, `grafanacloud-usage`, the watchdog) adds none, and None in Grafana adds nothing. One recording rule can serve several alerts and panels.

| Cell | Need | Technique | Reason |
|---|---|---|---|
| Source · Service | The provider publishes its feeds | Dashboard | The failure is the provider's and prompts no action; its effect on the data is covered by Capture · Data (ALR5, ALR6) |
| Source · Service | The provider answers fast and without blocking | Dashboard | Diagnosis; a sustained block ends in `feed_failed`, which ALR5 reads |
| Source · Service | The provider adds a feed | Ticket (ALR10) | The action, adding the feed to capture, can wait |
| Source · Data | The provider's data quality (scorecard) | None in Grafana | Built in the provider scorecard, a gold table, from the model and not from events; its targets are monthly; it measures a provider's quality and prompts no action |
| Source · Data | The provider changes its schema | Ticket (ALR2) | The action, adapting the model, can wait |
| Capture · Service | A pass runs every minute | Page (heartbeat check Capture) | A missed minute is lost for good; the check runs outside Grafana and needs no recording rule. The copy's silence (ALR8) belongs to Monitoring · Service |
| Capture · Service | A new cause of a missed minute | Ticket (ALR11) | The action, classifying the cause in DQM11, can wait |
| Capture · Service | Passes stay away from their limits | Ticket | The action, making the pass lighter, can wait; a pass cut off already counts as a missed minute (ALR5, ALR6). The ticket reads the statistic the plan enforces, since capture's p99 CPU time exceeds the limit and its p50 does not; the dashboard shows both |
| Capture · Data | The month's completeness | Page at a fast burn, ticket at a slow one (ALR6) | SRE's pattern for an SLO; its windows (1 h, 6 h, 3 d) fit the 14 days. The budget left in the month stays a SQL query over R2 |
| Capture · Data | Capture's own missed minutes | Ticket (ALR15) | A 7-day window stands in for the monthly target; the action, fixing capture, can wait |
| Capture · Data | A sustained outage | Page (heartbeat check Capture, ALR6's fast burn) | Waiting makes the harm worse. The heartbeat check reports an outage of any dynamic feed in about 20 min, from outside Grafana; ALR6's fast burn reports it first on AMBici, in about 5 min. A threshold alert on the same symptom would add a page per incident, so ALR5 is retired (D5) |
| Capture · Data | The response size follows its trend | Dashboard | Diagnosis; a schema change is covered by DQR11 |
| Storage · Service | R2 use stays within its quota | Ticket | Usage has come close to the allowance before, and use beyond it is billed; the action, fixing maintenance or the write pattern, can wait. Cloudflare offers no R2 usage notification: its Usage Based Billing notification is for Professional plans or higher and names no R2 product ([Available notifications](https://developers.cloudflare.com/notifications/notification-available/)) |
| Storage · Service | Writes to R2 need retries | Dashboard | Diagnosis; a write that exhausts its retries ends in `feed_failed`, which ALR5 and ALR6 read |
| Pipeline · Service | Runs succeed | Dashboard | A failed run is not what a user notices: stale data is, and DQM10 has the SLO and ALR4 the page, so the candidate SLO is dropped. The next run catches up, and the heartbeat check Pipeline already reports a run that fails or never starts |
| Pipeline · Service | Runs stay away from their limits | Ticket (ALR7) | The action, sizing the run, can wait |
| Pipeline · Service | Runs report | Ticket (ALR8) | The copy's silence, which belongs to Monitoring · Service; a run that never starts is reported by the heartbeat check |
| Pipeline · Service | Discovery keeps up with bronze | Dashboard | Diagnosis; a growing backlog shows as stale data, which ALR4 reads |
| Pipeline · Service | Compaction works | Dashboard | Diagnosis, beside Storage's object count |
| Pipeline · Service | Vacuum and retention run | Dashboard | Diagnosis |
| Pipeline · Service | A maintenance task fails | Ticket, when the same table and task fail in every run over some hours | One failure is retried by the next run; a sustained one grows small files and R2 operations, which the quota ticket of Storage would report only once the month is spent. Alerting on a sustained failure, not a transient one, follows SRE's rule against noisy alerts |
| Pipeline · Service | The stage drains bronze | Dashboard | After a stop of some hours, the pipeline catches up with bronze in stages up to an end instant ([d008](../designs/d008-pipeline-platform-and-walking-skeleton.md)) and goes on by itself once a stage drains, so the event prompts no action: its `needs_action` becomes false, which the design that rebuilds the alerts (D7) changes in the registry. The panel shows when the catch-up ended |
| Pipeline · Data | A rule of severity error fails | Ticket (ALR1) | The batch is set aside and the run goes on; the action, fixing the data or the rule, can wait. Stale data from a batch set aside is paged by ALR4 |
| Pipeline · Data | A rule of severity warn fails | Ticket (ALR2) | It blocks nothing; the action, reviewing it, can wait |
| Pipeline · Data | Rows per table follow their trend | Dashboard, one series per dbt model from one recording rule | Diagnosis. An alert on volume needs a threshold per model or weeks of history, beyond the 14 days metrics are kept; its likely causes are alerted already (ALR1, ALR4, ALR5, ALR6) |
| Pipeline · Data | Rows per run follow their trend | Dashboard | Diagnosis, as above; a run that loads nothing shows as stale data, which ALR4 reads |
| Web · Service | The deployment succeeds | Ticket (ALR3) | The previous file stays published; the action, fixing the deployment, can wait. Stale data it causes is paged by ALR4 |
| Web · Service | The published file can be read | Page (within ALR4) | A visitor sees nothing, and waiting makes it worse. Synthetic Monitoring writes metrics and needs no recording rule; its check executions count against the Free tier (ALR13) |
| Web · Service | The public web serves its visitors | Set by the web's design | The web is not built yet; Workers' invocations in the GraphQL Analytics API will give its requests, errors and CPU time without reading Loki |
| Web · Data | The published data is fresh | Page (ALR4) | What a user notices. Its SLO is a threshold, one cadence plus one run, not a monthly budget, so it alerts on the threshold and not on a burn rate |
| Monitoring · Service | Grafana evaluates rules and notifies | Page (ALR12, by email from the heartbeat service) | A stopped Grafana reports nothing else, so the notice comes from outside it; no recording rule |
| Monitoring · Service | Grafana's use stays within the Free tier | Ticket (ALR13) | The action, cutting queries or windows, can wait; it reads `grafanacloud-usage`, already metrics |
| Monitoring · Service | The event registry is up to date | None in Grafana: prevented in CI | Both gaps are prevented in CI instead of detected in production (shift-left). An unregistered event: the pipeline's registry test reads its events from `core/events.py` and requires an exact match, and capture's, which reads them from its test vectors, is changed to read them from its code. An actionable event with no alert: the registry test fails when an event with `needs_action` lists no alert, so each one gets its own alert in the change that adds it. ALR9 and ALR14 are then retired (D5); the design that rebuilds the alerts (D7) makes the change |
| Monitoring · Service | The copy to Grafana fails | Ticket (ALR8, by silence) | The events stay in R2, the record, so nothing is lost; the action, fixing the sending, can wait |

Every need of Capture over events reads one recording rule, clean and failed captures per feed and minute; the retries of Storage add a series to it.

Storage's use and capture's limits reach Grafana through the Infinity data source over Cloudflare's GraphQL Analytics API, which holds R2's operations and storage per bucket for at least 31 days on every plan ([R2 › Metrics and analytics](https://developers.cloudflare.com/r2/platform/metrics-analytics/)), and Workers' invocations per script. It needs no recording rule and reads nothing from Loki. Infinity is available on the Free tier, and an alert rule reads it through a backend parser, with one alert instance per row ([Grafana Cloud › Free tier](../sources/grafana-cloud.md#free-tier), [Alerting](../sources/grafana-cloud.md#alerting)); whether a row's text columns, such as the bucket, become the instance's labels is checked first by the design that builds it, with one rule per bucket as the fallback. One dashboard shows, besides use against the quota: object count, as a check on compaction; operations by action type, which tells what spends the Class A allowance; bytes retrieved; and operations by response status, which tells R2's failures from capture's. The design that builds it sets the exact fields.

Pipeline · Data reads `node_finished`, whose `node` names the DQR of a test node (`test*`) and the table or schema drift check of a model node (`model*`). One recording rule over it gives three series per node: rows per model, failing rows per rule (`num_failures`), which tells a spike from a growing failure when ALR1 or ALR2 fires, and duration, which tells what slows a run when ALR7 fires. None adds an alert.

#### D5. The alerts, reconciled with the needs

The alert catalog is kept and reconciled with D4, not rebuilt from zero: the needs were already derived without the alerts (D1), so each alert that survives keeps its ID and what it checks, and only its query changes. Each alert takes one action:

- **Kept:** it already reads metrics, so it needs no change.
- **Rebuilt:** it reads logs today; it is rewritten over the series of a recording rule (D2), with the same meaning.
- **Retired:** another technique covers its need; its row stays in the catalog, marked retired.
- **New:** a need of D4 with an alert technique that no alert covers.

A retired alert's ID is not reused, as the catalog's rules set: the IDs are cited in the registry, in d009's requirements and tests, and in the notifications already sent, so a reused ID would carry two meanings in that history. The gaps cost nothing.

| ALR | Need (D1 cell) | Action | Reason |
|---|---|---|---|
| ALR1 | A rule of severity error fails (Pipeline · Data) | Rebuilt | Reads `batch_failed` and `file_invalid` |
| ALR2 | A rule of severity warn fails; the provider changes its schema (Pipeline · Data, Source · Data) | Rebuilt | Reads `rule_checked` and `schema_drift_field` |
| ALR3 | The deployment succeeds (Web · Service) | Rebuilt | Reads `page_deploy_failed` |
| ALR4 | The published data is fresh; the published file can be read (Web · Data, Web · Service) | Kept | Reads Synthetic Monitoring's metrics |
| ALR5 | A sustained outage (Capture · Data) | Retired | The heartbeat check Capture and ALR6's fast burn page it (D4) |
| ALR6 | The month's completeness (Capture · Data) | Rebuilt, and resumed | Its windows, up to 3 d, fit the 14 days; over the series, an evaluation no longer reads days of logs |
| ALR7 | Runs stay away from their limits (Pipeline · Service) | Rebuilt | Reads `run_finished` |
| ALR8 | Runs report; the copy to Grafana fails (Pipeline · Service, Monitoring · Service) | Rebuilt | Reads any event per component; the series tells no events from no failures (D2) |
| ALR9 | The event registry is up to date (Monitoring · Service) | Retired | The registry tests require every event with `needs_action` to list an alert, so no event is left for it to read (D4) |
| ALR10 | The provider adds a feed (Source · Service) | Rebuilt | Reads `index_refreshed` |
| ALR11 | A new cause of a missed minute (Capture · Service) | Rebuilt | Reads `feed_failed` and `index_rejected` |
| ALR12 | Grafana evaluates rules and notifies (Monitoring · Service) | Kept | Its condition always holds; it reads no logs |
| ALR13 | Grafana's use stays within the Free tier (Monitoring · Service) | Kept | Reads `grafanacloud-usage` |
| ALR14 | The event registry is up to date (Monitoring · Service) | Retired | The registry tests prevent an unregistered event in CI (D4) |
| ALR15 | Capture's own missed minutes (Capture · Data) | Rebuilt, and resumed | Its 7-day window fits the 14 days |
| ALR16 | A maintenance task fails (Pipeline · Service) | New, ticket | The same table and task fail in every run over some hours; ALR9 cannot read it, since `maintenance_failed` has no `needs_action` |
| ALR17 | Passes stay away from their limits (Capture · Service) | New, ticket | Reads Workers' invocations through the Infinity data source (D4) |
| ALR18 | R2 use stays within its quota (Storage · Service) | New, ticket | Reads R2's operations and storage through the Infinity data source (D4) |

ALR6 and ALR15 are paused today for their cost; rebuilt over the recording rule of capture, they are resumed, which settles `TODO(T078)` in [`docs/observability.md` › Alerts](../observability.md#alerts).

#### D6. Alerts and panels never read logs

An alert, a dashboard panel or an annotation reads the series of a recording rule or an existing metric, never logs: a query over logs costs its window times its frequency, which is what spent the query allowance (D2), and a panel or an annotation runs again each time its dashboard is opened. Only Explore reads logs, for investigation. The rule lives in [`.claude/rules/code/terraform.md`](../../.claude/rules/code/terraform.md), which applies to `monitoring/`, where every alert and panel is defined; it is added when the spike closes.

With that rule, the cost no longer grows with the number of alerts and panels. In the figures of D2 and [Grafana Cloud › Free tier](../sources/grafana-cloud.md#free-tier), about 195 MiB of logs written a month gives an allowance of about 19 GiB queried; ten recording rules that each read every log line would query about 1.9 GiB, 10% of it. The largest source of series, `node_finished` at three per dbt node, stays far below the 10k active series.

Rejected: a usage budget that every monitoring design states against each Free tier limit (logs queried, active series, check executions). At these figures it adds work to every design and changes none. The decision is reversible: ALR13 warns at 80% of each limit from the stack's real use, and a firing ALR13 reopens it.

#### D7. One design, built in vertical slices

The work these decisions leave is built by one design: it is one monitoring system with one catalog, and the changes outside `monitoring/`, in `contracts/` and `capture/`, are small and exist only for what monitoring reads. The design ships in the three PRs a build task's design takes.

Its order follows dependencies first, so the event contract comes before what reads it, and then vertical slices: each component is built end to end (recording rule, dashboard, alerts) and checked in production before the next, so the first slice tests D2's conditions (late events, no data and zero) on real data before the others repeat its pattern. Within a slice, the dashboard comes before the alerts, since an alert links to its panel. Each slice updates [`docs/observability.md`](../observability.md) in the same commit as its artefacts.

| Order | Slice | Content | Why here |
|---|---|---|---|
| 1 | Registry and CI | Capture's registry test reads its events from its code; the registry test fails when an event with `needs_action` lists no alert; `stage_drained`'s `needs_action` set to false; ALR9 and ALR14 retired | The contract every rule names (D2); ALR9 and ALR14 are retired in the change that adds the checks replacing them, so nothing is left uncovered |
| 2 | Capture's `attempts` renamed | The field counts writes to R2, not requests to the provider; the rename is recorded as [`docs/observability.md` › Level and field names](../observability.md#level-and-field-names) sets, and capture is deployed | Before capture's recording rule, which reads only its last interval and so needs only the new name |
| 3 | Capture | Recording rule; Source and Capture dashboards with deployment annotations; ALR6 and ALR15 rebuilt and resumed, ALR8's capture part, ALR10 and ALR11 rebuilt; ALR5 retired. The catalog's REC and DSH sections first appear, with its opening: how the catalog is built (needs by component and signal, D1; a technique per need, D4; the resulting artefacts, linking here), and the page's component named Web | The riskiest slice, with the largest volume, the SLO's page and ALR8's hold on the alerts, and the one of most value |
| 4 | Pipeline | Recording rules over the run's events and `node_finished`; Pipeline dashboard with deployment annotations; ALR1, ALR2, ALR3, ALR7 and ALR8's pipeline part rebuilt; ALR16 | Repeats the pattern slice 3 tested, with events that arrive when the run ends |
| 5 | Cloudflare | Infinity data source over the GraphQL Analytics API; Storage dashboard and capture's limits; ALR17 and ALR18 | Independent of the rest and needs the owner's API token; it first checks whether a row's text columns become labels (D4) |
| 6 | Web and Monitoring | Panels of ALR4 and of the Free tier's use (ALR13); the kept alerts linked to their panels | Reads existing metrics only and depends on nothing earlier; it completes the catalog |

### 1.3 Questions

<!-- The main question, answered by the Verdict. Then Q1..Qn, each answerable with evidence.
"Observe only": things to note during the run with no dedicated effort. -->

Main question: how does the project monitor its components through metrics on the Grafana Cloud Free tier, and which Grafana elements does it define for each need?

No Q is left: triage decided every choice at framing (1.2).

### 1.4 Exit criteria

<!-- Fixed before the first run; a later change is recorded in the Decision log.
Derived from the standard that applies to this kind of question, named in the first line: e.g. DAMA data quality dimensions for a data source, a weighted decision matrix for a technology choice.
Each criterion is measurable and says whether it is a hard cut or a guide. The timebox says what ends the run. State whether one variant meeting the criteria is enough. -->

- **Standard:** `<standard or pattern applied>`
- **Timebox:** `<window, and what ends it>`
- `<criterion>` — `<threshold>` — hard cut | guide

### 1.5 Out of scope

<!-- Optional. What someone could expect this spike to answer and it will not, each item pointing to the task that covers it. -->

- Running capture from an EU location, which the latency panel of Source · Service shows after the deployment — T065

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
