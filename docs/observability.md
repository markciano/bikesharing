# Observability

This document describes how the project is monitored: what is watched, how a problem is detected and how the owner finds out. One person runs the project, so the system has to report its own problems.

The monitoring lives in [Grafana Cloud](#services-and-tools) and has four kinds of piece. Each one is built on the one before:

- **Events:** the log lines that capture and the pipeline write about their own work.
- **Recording rules (`REC`):** queries that turn those events into metrics.
- **Dashboards (`DSH`):** the screens that show how each component is doing.
- **Alerts (`ALR`):** the conditions that notify the owner when something goes wrong.

For example, suppose the page's deployment fails. The pipeline writes the event `page_deploy_failed`, and REC4 (Pipeline events) counts it. DSH5 (Web) shows the failure, and ALR3 notifies the owner on the phone.

Outside Grafana, **heartbeat checks** warn the owner by email if capture, the pipeline or Grafana itself goes silent.

The reasons for this design are in these documents:

- **The monitoring as a whole:** [d009](designs/d009-monitoring.md) and [d012](designs/d012-metrics-based-monitoring.md).
- **The format of the events:** [ADR-0036](decisions/0036-log-convention-across-components.md).
- **The use of recording rules:** [ADR-0053](decisions/0053-monitoring-reads-metrics-from-recording-rules.md).
- **How often the rules run:** [ADR-0054](decisions/0054-monitoring-rules-bounded-by-window-and-cadence.md).

## What is monitored

The project has several components, and each one can fail in its own way:

| Component | What it is | What can go wrong |
|---|---|---|
| Source | The feeds that AMBici and Bicing publish | A feed fails or changes its fields |
| Capture | The [Cloudflare](#services-and-tools) Worker that stores the feeds every minute | It misses minutes or nears the limits of its plan |
| Storage | Cloudflare R2, which holds the raw data and the lakehouse | Its use exceeds the free tier |
| Pipeline | The runs on [Modal](#services-and-tools) that build the tables and the published files | A run fails, slows down or finds incorrect data |
| Web | The public page and the files it serves | A deployment fails or the data gets old |
| Monitoring | Grafana Cloud | It stops receiving events or evaluating rules |

## From event to notification

Most problems are detected in the same way. A component writes an event, a recording rule turns it into a metric, and an alert reads that metric and notifies the owner.

```mermaid
flowchart LR
  capture["Capture"] --> event["Log event"]
  pipeline["Pipeline"] --> event
  event --> loki[("Loki")]
  loki --> rec["Recording rule (REC)"]
  rec --> series[("Prometheus series")]
  probe["Synthetic check"] --> series
  series --> dsh["Dashboard panel (DSH)"]
  series --> alr["Alert (ALR)"]
  alr --> irm["Notification (IRM)"]
  alr -- "ALR12, watchdog" --> hc["Heartbeat check"]
  capture -- "signal" --> hc
  pipeline -- "signal" --> hc

  classDef watched fill:#dcfce7,stroke:#15803d,color:#14532d
  classDef data fill:#dbeafe,stroke:#1d4ed8,color:#1e3a8a
  classDef grafana fill:#f3f4f6,stroke:#6b7280,color:#111827
  classDef notice fill:#f3e8ff,stroke:#7e22ce,color:#581c87
  class capture,pipeline watched
  class event,loki,series data
  class rec,probe,dsh,alr grafana
  class irm,hc notice
```

Green is what is watched, blue is data, grey is what Grafana does with it, and purple is what warns the owner.

Not everything starts with an event:

- **Synthetic check:** Grafana opens the page's published files from several places, to confirm that they can be read and are recent.
- **Cloudflare's metrics:** the use of R2 and of the capture Worker, read directly from Cloudflare.
- **Heartbeat checks:** an external service expects a regular signal and sends an email when it stops. ALR12, the watchdog, sends the signal for Grafana itself.

### What watches each component

Each component has its own dashboard and alerts. Only capture and the pipeline write events, so only they have recording rules.

| Component | Events | Recording rules | Dashboards | Alerts | Heartbeat checks |
|---|---|---|---|---|---|
| Source | — | — | [DSH1](#dashboards) | [ALR10](#alerts) | — |
| Capture | [capture](#events) | [REC1, REC2, REC3, REC17](#recording-rules) | [DSH2](#dashboards) | [ALR6, ALR11, ALR15, ALR17](#alerts) | [Capture](#heartbeat-checks) |
| Storage | — | — | [DSH3](#dashboards) | [ALR18, ALR20](#alerts) | — |
| Pipeline | [pipeline](#events) | [REC4 to REC16, REC18, REC19](#recording-rules) | [DSH4](#dashboards) | [ALR1, ALR2, ALR7, ALR16, ALR19, ALR21](#alerts) | [Pipeline](#heartbeat-checks) |
| Web | — | — | [DSH5](#dashboards) | [ALR3, ALR4](#alerts) | — |
| Monitoring | — | — | [DSH6](#dashboards) | [ALR8, ALR12, ALR13, ALR22](#alerts) | [Watchdog](#heartbeat-checks) |

Recording rules, dashboards and alerts are defined in Terraform, in [`monitoring/`](../monitoring/), which holds their exact queries and thresholds.

## How to read the catalog

- **A dashboard** is one row of [Dashboards](#dashboards): its ID (`DSH` and a number), its summary and what it shows.
- **An alert** is one row of [Alerts](#alerts): its ID (`ALR` and a number, never reused), the kind of failure it signals, the catalog IDs it checks (`DQR` runtime rules and `DQM` quality indicators of [data-quality.md](data-quality.md)) and its urgency, `page` or `ticket`.
- **An alert reads an event** when the event lists the alert's ID in the registry.

### Worked example

The pipeline checks the runtime rule DQR12 on a capture of Bicing and finds that it lists fewer stations than 95% of the 7-day median. The run follows this path:

1. The run writes the event `rule_checked` with `rule` `DQR12`, `rule_severity` `warn` and `status` `warn`, at level `warn`. It goes to R2 and, as a copy, to Grafana.
2. REC4 counts it in its series, labelled with its `rule` and `status`. The registry entry of `rule_checked` (component `pipeline`) lists `ALR1` and `ALR2` in `alerts`; ALR2 selects its `status` `warn`, so ALR2 reads it. ALR2 is a ticket: a rule of severity warn blocks nothing.
3. Grafana raises ALR2 with the rule's ID, `DQR12`, taken from the series, groups it by alert and system, and sends it to IRM as a ticket.
4. IRM notifies the owner on the phone once, and the ticket stays in the list of alerts of the Grafana mobile app until the owner closes it. It reads:

```text
[FIRING] [ALR2] A runtime rule failed at level warn, or a feed's schema changed · DQR12
  pipeline · system: bicing · version: 3f2a9c1
  since 11:00 CET
  → rule in the catalog   → this alert   → events in Grafana
```

The first link opens `DQR12` in [data-quality.md](data-quality.md#runtime-rules), the second this alert's row in [Alerts](#alerts), the third the events that raised it in Grafana.

## Events

An event is a log line that a component writes when something happens in its work, such as a feed stored or a run finished. The project defines its own events, and only capture and the pipeline write them.

Each event goes to two places:

- **R2** keeps the complete record.
- **Grafana** receives a copy, stored in [Loki](#services-and-tools) for 14 days. The dashboards and alerts work from this copy. If sending it fails, the component carries on with its work.

### Common fields

Every event starts with the same fields, in this order, so that the events of both components can be read in the same way.

| Field | Content |
|---|---|
| `ts` | The event's time, in UTC |
| `level` | `info`, `warn` or `error` |
| `component` | The part of the system that wrote it: `capture` or `pipeline` |
| `version` | The identifier of the component's deployed code |
| `run_id` | The pass or run that wrote it |
| `event` | The event's name, a noun and a past participle in snake_case |

The level says how serious the event is:

- **info:** the work went as expected.
- **warn:** something went wrong or looks unusual, but the data is still stored or published.
- **error:** something failed, and data may be missing or late.

### Events that need action

Some events report a problem that does not go away by itself, such as a batch that fails or a field that a provider removes. The registry marks them as `needs_action`, and each one has at least one alert.

Needing action does not mean urgent. The alerts that read these events are tickets, which can wait for days.

The other failures need no action, because waiting solves them or another signal reports them:

- **`fetch_retried`:** the request is tried again. If it fails again, capture writes `feed_failed`.
- **`heartbeat_failed`:** the heartbeat service notices the missing signal by itself.
- **`log_upload_failed`:** the events are still in Grafana. If R2 keeps failing, the batches fail too.

### Event catalog

The table lists every event with its own fields, without the common ones. An event with several levels takes the one that matches its outcome.

<!-- events:start -->

| Component | Event | Levels | Fields | Needs action | Alerts | Description |
|---|---|---|---|---|---|---|
| capture | `feed_captured` | `info` | `system`, `feed`, `status`, `latency_ms`, `bytes`, `write_attempts`, `recompressed` | no | ALR6, ALR15 | A feed's response was fetched and stored in bronze. |
| capture | `feed_failed` | `error` | `system`, `feed`, `status`, `latency_ms`, `write_attempts`, `error_type`, `error` | no | ALR6, ALR11, ALR15 | A feed was not stored in the pass, because the source failed or the write to R2 did. |
| capture | `fetch_retried` | `warn` | `system`, `feed`, `status`, `latency_ms`, `headers`, `body` | no | — | A request answered with a 403 is about to be retried, with the first attempt's response. |
| capture | `heartbeat_failed` | `warn` | `status`, `latency_ms`, `error_type`, `error` | no | — | The pass's ping to the heartbeat check failed. |
| capture | `heartbeat_sent` | `info` | `status`, `latency_ms` | no | — | The pass pinged the heartbeat check. |
| capture | `index_refreshed` | `info` | `system`, `status`, `latency_ms`, `bytes`, `write_attempts`, `recompressed`, `unknown_feeds` | no | ALR10 | A system's feed index was fetched, validated and stored, with the feeds it lists that capture does not know. |
| capture | `index_rejected` | `error` | `system`, `status`, `latency_ms`, `write_attempts`, `error_type`, `error` | no | ALR11, ALR15 | A system's feed index could not be fetched, was invalid or could not be stored. |
| capture | `otlp_send_failed` | `warn` | `error_type` | no | — | The pass's copy of its events to Grafana failed; written to Workers Logs only. |
| pipeline | `batch_committed` | `info` | `batch`, `rows_inserted`, `objects` | no | — | A batch's rows were committed to the lakehouse. |
| pipeline | `batch_failed` | `error` | `batch`, `feed`, `reason`, `error_type`, `error` | yes | ALR1 | A batch failed: one of a fact feed halts the pipeline at it, one of a dimension feed skips that feed for the run. |
| pipeline | `batch_started` | `info` | `batch`, `feed`, `objects`, `first_capture`, `last_capture` | no | — | A batch of bronze objects of one feed started, with its capture range. |
| pipeline | `file_built` | `info` | `table`, `rows`, `data_instant` | no | — | The published file was built, with the instant of its data. |
| pipeline | `file_invalid` | `error` | `violations` | yes | ALR1 | The published file broke its schema and was not deployed. |
| pipeline | `fixed_table_failed` | `error` | `table`, `error_type`, `error` | yes | ALR1 | The build or write of a fixed table failed, and the run ended before its batches. |
| pipeline | `fixed_table_written` | `info` | `table`, `rows`, `duration_s` | no | — | A fixed table was written with the rows of the deployed version. |
| pipeline | `gold_day_computed` | `info` | `table`, `system`, `local_date`, `rows`, `duration_s` | no | — | A daily table of gold holds one more closed day of a system. |
| pipeline | `gold_day_failed` | `warn`, `error` | `table`, `system`, `local_date`, `status`, `error_type`, `error` | yes | ALR1 | A closed day of a daily table of gold was not computed for a system. |
| pipeline | `heartbeat_failed` | `warn` | `signal`, `attempts`, `error_type` | no | — | A ping to the heartbeat check failed after its attempts. |
| pipeline | `log_cleaned` | `info` | `table`, `duration_s` | no | — | A table's expired log files were removed. |
| pipeline | `log_upload_failed` | `warn` | `error_type` | no | — | The run's log object could not be written to R2. |
| pipeline | `maintenance_failed` | `warn` | `table`, `task`, `error_type`, `error` | no | ALR16 | A maintenance task failed on one table, and the run went on. |
| pipeline | `node_finished` | `info` | `node`, `status`, `duration_s`, `error` | no | — | One node of dbt's build finished, with its outcome. |
| pipeline | `objects_discovered` | `info` | `feed`, `ambici`, `bicing` | no | — | Discovery listed one feed in bronze, with one field per system holding its listed and pending objects and whether it swept in full. |
| pipeline | `otlp_send_failed` | `warn` | `error_type` | no | — | The run's copy of its events to Grafana failed; written to stdout only. |
| pipeline | `page_deploy_failed` | `error` | `exit_code`, `output` | yes | ALR3 | The page's deployment failed. |
| pipeline | `page_deployed` | `info` | `tag`, `deploy_peak_memory_mb` | no | ALR21 | The page was deployed with the new published file. |
| pipeline | `retention_applied` | `info` | `table`, `partitions_deleted`, `rows_deleted`, `duration_s` | no | — | Retention ran on a table, deleting the partitions outside its window, if any. |
| pipeline | `rule_checked` | `info`, `warn`, `error` | `rule`, `rule_severity`, `status`, `failures`, `error` | no | ALR1, ALR2 | A runtime data quality rule was checked, at the level its outcome sets. |
| pipeline | `run_finished` | `info`, `error` | `outcome`, `batches`, `duration_s`, `peak_memory_mb`, `error_type`, `error` | no | ALR7, ALR19, ALR20, ALR21 | The run ended, with its outcome, duration and peak memory. |
| pipeline | `run_started` | `info` | `end_instant`, `excluded_objects` | no | — | A run started, with the end instant of its stage. |
| pipeline | `schema_drift_field` | `warn` | `system`, `field`, `change` | yes | ALR2 | A field was added to or dropped from a system's feed. |
| pipeline | `stage_drained` | `warn` | `end_instant` | no | — | No object is left in bronze before the stage's end instant. |
| pipeline | `table_compacted` | `info` | `table`, `partitions`, `files_removed`, `files_added`, `duration_s` | no | — | A table's partitions due for compaction were compacted. |
| pipeline | `table_merged` | `info` | `table`, `rows` | no | — | The rows a run added to one table, counted at the run's end. |
| pipeline | `table_vacuumed` | `info` | `table`, `files_deleted`, `duration_s` | no | ALR16 | A table's data files removed from its log for longer than their retention were deleted. |
| pipeline | `volume_not_evaluated` | `info` | `system`, `captured_at`, `captures_in_window` | no | — | The volume drop rule was not evaluated for a capture, for lack of captures in its window. |

<!-- events:end -->

The table is generated from [`log-events.registry.json`](../contracts/log-events.registry.json), the single source of the events, and is never edited by hand. To update it, change the registry and run `bash monitoring/scripts/render-events.sh`.

## Recording rules

A recording rule is a query that Grafana runs at regular intervals. It reads the latest events in Loki, summarizes them as numbers and stores the result as a metric in [Prometheus](#services-and-tools).

```mermaid
flowchart LR
  loki[("Loki")] --> rec["Recording rule (REC)"]
  rec --> series[("Prometheus series")]
  series --> dsh["Dashboard panel (DSH)"]
  series --> alr["Alert (ALR)"]

  classDef data fill:#dbeafe,stroke:#1d4ed8,color:#1e3a8a
  classDef grafana fill:#f3f4f6,stroke:#6b7280,color:#111827
  class loki,series data
  class rec,dsh,alr grafana
```

They exist because the Free tier limits how many logs can be queried each month. Without them, every dashboard and alert would read the same events again. With them, each rule reads an event about once, and everything else reads the metric.

This has two effects on what the dashboards show:

- **A metric has no past.** It starts when its rule is created, and if the rule fails for a while, that gap is not filled in later.
- **Metrics are kept for 14 days.** Longer periods, such as a month's error budget, are queried with SQL over the logs in R2.

### Capture rules

These rules summarize capture's events every minute, except REC17.

| ID | Name | What it measures |
|---|---|---|
| REC1 | Capture events | Number of events, by event, system, feed, error type, write attempts, unknown feeds and version |
| REC2 | Provider latency | The provider's longest response time, by system and feed |
| REC3 | Response size | The largest response, by system and feed |
| REC17 | Capture events over 5 min | REC1's counts added up every 5 min, by event, system, feed and error type. Alerts that look at long periods read it, because it has fewer points |

### Pipeline rules

These rules summarize the pipeline's events every 5 min.

| ID | Name | What it measures |
|---|---|---|
| REC4 | Pipeline events | Number of events, by event, outcome, rule, rule severity, status, system, change, table, task and version |
| REC5 | Duration | The longest duration of the run, its dbt nodes and its maintenance tasks |
| REC6 | Run peak memory | The run's peak memory |
| REC9 | Failing rows | The rows that fail each data quality rule. A rule that could not be checked has none |
| REC10 | Pending objects | The bronze objects left to process, by system and feed |
| REC11 | Compaction files removed | The files compaction removed, by table |
| REC12 | Compaction files added | The files compaction added, by table |
| REC13 | Vacuum files deleted | The files vacuum deleted, by table |
| REC14 | Retention partitions deleted | The partitions retention deleted, by table |
| REC15 | Retention rows deleted | The rows retention deleted, by table |
| REC16 | Page deployment peak memory | The page deployment's peak memory |
| REC18 | Rows added | The rows the run added to each table that grows with each run |
| REC19 | Rows published | The rows of each published file |

### Retired rules

An ID is never reused, so a retired rule keeps its row.

| ID | Name | Reason |
|---|---|---|
| REC7 | Retired: rows the run inserted | REC18 gives them by table |
| REC8 | Retired: rows per dbt model | The pipeline's events do not carry them |

## Dashboards

A dashboard reads the series of the recording rules, and Cloudflare's own metrics of R2 and Workers through the Infinity data source; it opens on the last 24 h, and lays its panels out in one row per signal, Service before Data. DSH7, the entry point, also reads the alerts' states, and shows one card per component instead; DSH8, the public showcase, shows those states as dots above its panels.

| ID | Summary | Shows |
|---|---|---|
| DSH1 | Source | The provider as capture sees it: the minutes DQM11 gives to the provider per feed, with their total over the time range; blocked requests, response time, the feed index's rejections and unknown feeds (ALR10); and the schema drift the pipeline finds |
| DSH2 | Capture | Capture's passes, limits and completeness: its passes as its heartbeat pings show them, and the causes of a missed minute DQM11 does not classify (ALR11); its Workers limits per hour, read from Cloudflare's GraphQL Analytics API: CPU time's p50 and p99 (ALR17), the mean subrequests per invocation and the invocations cut off for CPU; its captured and missed minutes per feed, each system's error budget burn rate (ALR6), the minutes given to capture over 7 days per feed (ALR15), and the size of the provider's responses |
| DSH3 | Storage | R2's use per bucket, per hour, read from Cloudflare's GraphQL Analytics API: the storage and the Class A and Class B operations over the last 30 days; the lakehouse's operations per pipeline run, each hour's and their moving 24 h mean (ALR20); the operations by action type and by response status, the stored data, the object count and the bytes retrieved per bucket; and capture's writes to R2 that needed a retry, per feed |
| DSH4 | Pipeline | The pipeline's runs, maintenance and data: runs by outcome, each run's time with its 24 h p90 (ALR7, ALR19) and peak memory, the run's and the page deployment's (ALR7, ALR21), the dbt models' and tests' time, the discovery backlog per system and feed and the drained stage; the files compaction removes and adds, the vacuums and their deleted files (ALR16), the partitions and rows retention deletes, each maintenance task's time and failures; the failing data quality rules and batches (ALR1, ALR2) beside the failing rows per rule, then the rows each run adds to each table and the rows of each published file |
| DSH5 | Web | The page's deployment and its published files: the page's deployments by hour, those that succeeded and those that failed (ALR3); the synthetic check's response time per file and probe; and whether each probe read each published file with data within its target (ALR4) |
| DSH6 | Monitoring | The copy to Grafana and the Free tier's use: the events of capture and the pipeline that reach Grafana, by hour (ALR8); the month's use of each Free tier limit, as a share of it, and its course over time with ALR13's threshold: logs ingested, logs queried, metrics queried, active series and check executions (ALR13); and the stack's failed rule evaluations (ALR22) |
| DSH7 | Home | Each component's status and key figure, one card each, in the order of DSH1 to DSH6, linking to its dashboard: the status is green when none of the alerts of the component's folder fires, orange when a ticket does and red when a page does, read from `GRAFANA_ALERTS`, and grey when ALR12's series is missing, since the states are then unknown; the key figure is the provider's minutes, the worst system's clean minutes, the share of R2's free tier used over the last 30 days, the runs that succeeded, the published file checks that passed and the month's highest share of a Free tier limit, grey when it has no data |
| DSH8 | Showcase | How the project runs, for the portfolio's visitors, titled `Barcelona bike sharing [live]` and shared read-only with anyone who has its link, with no Grafana account: each component's status as a dot in DSH7's colours; DSH7's key figures but Storage's; the captured and missed minutes, the runs by outcome, the run time with its 24 h p90, and whether each published file was read and fresh. Each panel is its panel of origin with no link and over every system; it reads series only, so a view queries no logs and no Cloudflare API, over the last 24 h, fixed. The link is paused or revoked from its share, which keeps the dashboard |

DQM11 gives a minute with no capture of a feed to the provider when the pass logs an HTTP error status or a timeout from the provider, and to capture otherwise. Grafana keeps 14 days of events, so the month's value is queried with SQL over R2.

The playlist `Components` shows DSH1 to DSH6 in turn, one every 20 s, to present the project from a Grafana session; each dashboard shows from its top, in kiosk mode if chosen when it starts.

## Alerts

One row per alert. The urgency follows [d009 › D11](designs/d009-monitoring.md#d11-pages-for-what-waiting-makes-worse-tickets-for-the-rest): a page when waiting makes the harm worse, a ticket when the action can wait for days. A page notifies the owner on the phone from 08:00 to 23:00, Madrid time, every 5 min, up to 6 times, until acknowledged; a ticket notifies once, at any hour, without overriding the phone's Do Not Disturb. An alert that covers a class of items takes the failing item's ID from the event.

| ID | Summary | Checks | Urgency |
|---|---|---|---|
| ALR1 | A runtime rule failed at level error, or a batch failed | `DQR`, the failing rule | ticket |
| ALR2 | A runtime rule failed at level warn, or a feed's schema changed | `DQR`, the failing rule | ticket |
| ALR3 | The page's deployment failed | — | ticket |
| ALR4 | A published file is older than its target | DQM10 | page |
| ALR5 | Retired: a feed has had no clean capture for too many minutes in a row | — | — |
| ALR6 | Capture burns a system's monthly error budget at a rate that would exhaust it | DQM7 | page at a fast burn, ticket at a slow one |
| ALR7 | A run nears its time or memory limit | — | ticket |
| ALR8 | A component sends no events to Grafana | — | ticket |
| ALR9 | Retired: an actionable event that no other alert reads reached Grafana | — | — |
| ALR10 | A provider's index lists a feed capture does not know | — | ticket |
| ALR11 | A pass logged a cause of a missed minute that DQM11 does not classify | DQM11 | ticket |
| ALR12 | Grafana stopped signalling the heartbeat service (watchdog) | — | page, by email from the heartbeat service |
| ALR13 | Grafana's use nears a limit of its Free tier | — | ticket |
| ALR14 | Retired: an event the registry does not hold reached Grafana | — | — |
| ALR15 | A feed's minutes given to capture over the last 7 days exceed the 7-day share of DQM11's target | DQM11 | ticket |
| ALR16 | A table has not been vacuumed for two maintenance days | — | page |
| ALR17 | Capture nears its Workers limits | — | ticket |
| ALR18 | R2's use over the last 30 days exceeds its free tier for a month | — | ticket |
| ALR19 | The pipeline's runs grow slower | — | ticket |
| ALR20 | The pipeline's runs read more from R2 | — | ticket |
| ALR21 | A run's memory nears its request | — | ticket |
| ALR22 | Grafana's rule evaluations keep failing | — | ticket |

ALR12 never goes through Grafana's notifications or IRM, since every other alert is silent when Grafana is. The limits and costs of Cloudflare and Modal are watched by each provider's own usage and budget notifications.

An alert's window bounds what it reads and how often it is evaluated, since each evaluation reads its whole window again ([ADR-0054](decisions/0054-monitoring-rules-bounded-by-window-and-cadence.md)): an alert whose windows are 1 h or shorter may read a per-minute series, such as REC1's, and be evaluated every minute; a longer window reads a series with a step of 5 min or more, such as REC17's, and the alert is evaluated no more often than that step; an alert whose shortest window exceeds 1 h is evaluated at most every hour. Beyond that, an alert is evaluated no more often than it can be acted on: a page within 30 min, a ticket within hours, and a ticket on a 7-day target within a day. So ALR6's pages are evaluated every 30 min, and so is ALR8's pipeline rule, a ticket whose silence threshold is 30 min; ALR6's ticket and ALR16 every 6 h, ALR15 once a day, and ALR19 and ALR20 every hour. A rule that reads another rule's series reads it 1 min behind where its window must hold the latest sample, as REC17 and ALR6 do, since a sample just written may not be queryable yet. Such an alert fires later than its events by up to the step plus its evaluation interval and that minute, which its runbook states.

### Error budget alerts

ALR6 follows the multiwindow, multi-burn-rate alert of the SRE Workbook, over REC17's counts of capture's events. For each system and window:

- **Error rate:** one minus the minutes with a `feed_captured` of the feed that holds the station stock over the minutes DQM7 counts in the window in which capture's events reach Grafana. Grafana counts those passes as the largest count, among capture's dynamic feeds, of `feed_captured` and `feed_failed` events in the window: every pass writes one of the two for each dynamic feed and sends all its events in one request.
- **Minutes with no pass in Grafana:** a pass the cron never ran, a pass that wrote no event or a gap in Grafana's ingest counts in no window, since Grafana cannot tell them apart. Capture's heartbeat reports a capture that stores nothing, and DQM7's monthly value over R2 counts every minute.
- **Burn rate:** the error rate over the system's budget, one minus its DQM7 target. A burn rate of 1 spends the month's budget in exactly a month.
- **Levels:** two pages, at fast burns that would spend the month's budget in days, and a ticket, at a slow burn that would spend it within the month. Each level has a long and a short window and fires when both exceed its burn rate: the long window shows the burn is serious and the short one that it is still going on. Their burn rates and windows are set in Terraform, and DSH2 › Burn rate draws them.

ALR6 is evaluated only while capture's events reach Grafana. A capture silent altogether raises ALR8 instead, so a broken send never pages the owner for data that R2 holds. ALR15 counts a feed's minutes given to capture the same way, over 7 days. The budget left in the month is queried with SQL over R2 ([ADR-0036](decisions/0036-log-convention-across-components.md)).

### Runbooks

One entry per alert in force: what it means, how to check it and what to do. Its notification links to it.

#### ALR1. A runtime rule failed at level error, or a batch failed

- **Means:** REC4 counted a `rule_checked` with `status` `fail` (a rule of severity error found failing rows) or `error` (a rule could not be checked), a `batch_failed`, a `fixed_table_failed`, a `file_invalid` or a `gold_day_failed` with `status` `given_up` (a closed day of a daily table of gold failed on the last attempt of the day; the earlier attempts, `retrying`, do not count). The alert groups by event, so each kind notifies on its own, and its summary names the event. A failed batch of a fact feed (`station_status`) halts the pipeline at it, so no later data reaches silver until it is fixed; one of a dimension feed (`station_information`) skips that feed for the run, and the counts go on. A failed fixed table ends the run before its batches, and the next run tries it again. An invalid published file is not deployed, so the page keeps the last valid one. A daily update given up leaves that table without the day, and without any later one, for that system until an attempt on a later day succeeds; the batches and the page are not affected.
- **Check:** DSH4 › Failing rules and batches shows the rule or event and since when; DSH4 › Failing rows per rule shows each rule's failing rows. The notification's events link opens the events, whose `failures`, `reason`, `violations` or `error` hold the cause.
- **Do:** read the rule in [data-quality.md](data-quality.md#runtime-rules) and the cause. Bad data from a provider goes to a task that handles it; a fault of the pipeline's code or a rule that cannot run goes to a task that fixes it. The alert clears once a window of REC4 holds none.

#### ALR2. A runtime rule failed at level warn, or a feed's schema changed

- **Means:** REC4 counted a `rule_checked` with `status` `warn`, a rule of severity warn that found failing rows, or a `schema_drift_field`, a field added to or dropped from a system's feed. Neither blocks the run.
- **Check:** DSH4 › Failing rules and batches shows the rule and since when; DSH1 shows the schema drift by system. The notification's events link opens the events, whose `failures` or `field` and `change` hold the detail.
- **Do:** read the rule in [data-quality.md](data-quality.md#runtime-rules). If the data is wrong at the source, note it; if the rule or the model needs to change, such as for a field the provider added, open a task. The alert clears once a window of REC4 holds none.

#### ALR3. The page's deployment failed

- **Means:** REC4 counted a `page_deploy_failed`: a run wrote the page's files but their deployment to Cloudflare failed, and the run failed with it. The page keeps serving the files deployed last, so its data ages until a later run deploys; ALR4 pages once the published files are older than their target.
- **Check:** DSH5 › Deployments shows the failed deployments and whether later ones succeed; the notification's events link opens the events, whose `exit_code` and `output` hold the cause; DSH4 › Runs by outcome shows whether the runs after it fail too.
- **Do:** a failure that the next run clears needs nothing. A failure that repeats, such as a rejected Cloudflare token or a change in the deployment tool, goes to a task that fixes it. The alert clears once a window of REC4 holds none.

#### ALR4. A published file is older than its target

- **Means:** at least two of the synthetic check's three probes failed a file the page serves in their latest result: they could not read it, or its `data_instant` is older than [DQM10](data-quality.md#quality-indicators)'s target, a run's cadence plus its time budget. The page's visitors see data older than it promises. A single failing probe points to its own network, so it does not raise the alert.
- **Check:** DSH5 › Published file read and fresh shows which file and probes fail and since when; DSH5 › Deployments shows whether the page's deployments fail (ALR3), and DSH4 › Runs by outcome whether the runs fail or stopped. The check's result in Grafana's Synthetic Monitoring tells a file it cannot read from one that is stale.
- **Do:** if the runs or the deployments fail, follow their alert's runbook (ALR1, ALR3, ALR7 or ALR8); the file freshens with the next run that deploys. If the runs succeed but the file stays old or unreadable, check the page in a browser and Cloudflare's dashboard, and open a task to fix the publication. The alert clears once no more than one probe fails each file.

#### ALR7. A run nears its time or memory limit

- **Means:** REC5 shows a run whose `duration_s` passed 80% of the pipeline's timeout, or REC6 one whose `peak_memory_mb` passed 80% of the container's memory. At the limit, Modal ends the run and the data waits for the next one.
- **Check:** DSH4 › Run time shows the run and the 24 h p90, and DSH4 › Peak memory its memory, with the thresholds as lines; a long run after a stop of some hours is a catch-up, which the discovery backlog shows. The notification's events link opens the `run_finished` events.
- **Do:** a catch-up needs nothing. A run that keeps growing goes to a task that finds the cause, such as more data to read or a slower query, and fixes it or raises the limit in `run_settings.json`, which moves the thresholds with it.

#### ALR8. A component sends no events to Grafana

- **Means:** no event of the component has reached Grafana within its silence threshold: for capture, REC1 has written no series for 5 min, which it reads 240 s behind; for the pipeline, REC4 has written none for two cadences of its runs, which it reads one run's timeout and a minute behind, so one late or missed run does not raise it. The pipeline's rule is evaluated every 30 min, so it fires up to 30 min after the silence reaches its threshold. The notification states the threshold with REC4's lag added, the shortest time with no event that raises it; the silence when it arrives can be up to 30 min longer. The copy to Grafana is best-effort, so the component may still be working: capture stores its data in R2 whether or not its events reach Grafana. A recording rule that stops writing raises it too, while the component's events still reach Loki. While capture is silent, ALR6 is not evaluated, so this alert stands for it.
- **Check:** the notification's `component` label names the silent component, and its events link opens the component's last events in Explore, which shows whether they reach Loki. For capture, the [Capture heartbeat check](#heartbeat-checks) tells a capture that stores nothing from one whose events do not reach Grafana, and capture's logs in R2 hold every event, Grafana's copy or not. For the pipeline, Modal's console shows whether its runs ran and how they ended.
- **Do:** if the component is down (for capture, the heartbeat check also reports; for the pipeline, Modal shows no runs or runs that fail before they send their events), find the cause in its logs and open a task to fix it. If the events reach Loki, the recording rule (REC1 or REC4) is failing: read its state and error in Grafana's alert rules and open a task to fix it. Otherwise the send over OTLP is broken: find in the component's logs why it fails, such as a rejected credential, and open a task to fix it. The alert clears with the rule's first series.

#### ALR12. Grafana stopped signalling the heartbeat service

- **Means:** the [Watchdog check](#heartbeat-checks) received no signal from ALR12 within its period and grace. ALR12 always fires, so its signal stops only when Grafana no longer evaluates rules or sends notifications; while it is stopped, no other alert reaches the owner. The notice comes by email from the heartbeat service, never from Grafana.
- **Check:** Grafana Cloud's status page and the stack's alert rules: whether the rules are evaluated and ALR12 is firing; the watchdog's contact point and notification policy, whether a change removed them; DSH6 › Rule evaluation failures, if Grafana is up.
- **Do:** an incident of Grafana Cloud needs nothing but to wait for it to end, while checking DSH1 to DSH5 by hand. A rule, contact point or policy that changed goes back with `bash monitoring/scripts/deploy.sh`. The check clears with the next signal.

#### ALR13. Grafana's use nears a limit of its Free tier

- **Means:** a measure of the Free tier passed 80% of its limit for the month: the logs written (50 GB), the synthetic check executions (100k), the logs queried (100 times the logs written), the metrics queried (20 billion MQU per 1,000 billable series) or the active series (10k). The Free tier bills nothing, so a spent limit stops the service it measures, such as logs or series no longer stored. The logs queried and the logs written grow together through the month, so a month that started with heavier queries stays high until the writes catch up.
- **Check:** DSH6 › The month's use of the Free tier shows which measure and how far; DSH6 › The Free tier's use over time shows since when and its pace. Grafana Cloud's Cost Management and Billing shows each product's use; the Loki Query Fair Usage dashboard, in the GrafanaCloud folder, shows the logs queried per query type and rule.
- **Do:** find what spends the measure: for the logs queried, the recording rules (REC) or an Explore query over days; for the metrics queried, a dashboard with wide ranges or many views, such as DSH8's shared link, which can be paused; for the active series, a label with many values in a recording rule. Fix it, or open a task that does. A measure that only grows with the project goes to a task that reviews the Free tier. The alert clears once the share drops below 80%, or at the next month.

#### ALR10. A provider's index lists a feed capture does not know

- **Means:** a system's feed index, refreshed by capture, lists a feed that capture does not fetch: the provider added a feed, or renamed one that capture fetches. Capture keeps fetching the feeds it knows, so no data is lost yet.
- **Check:** DSH1 › Unknown feeds shows the system and the feeds; the notification's events link opens the `index_refreshed` events that list them.
- **Do:** read the provider's index and the feed. If it replaces a feed that capture fetches, or holds data the project needs, open a task to add it to capture. Otherwise, silence the alert for that system while a task records the feed as one capture leaves out.

#### ALR11. A pass logged a cause of a missed minute that DQM11 does not classify

- **Means:** a feed or the index failed with an `error_type` that [DQM11](data-quality.md#quality-indicators) gives no cause, or with none. DQM11 gives such a minute to capture, so it counts against capture's target until the cause is classified.
- **Check:** DSH2 › New causes of a missed minute shows the system, feed and error type; the notification's events link opens the failures, whose `error` holds the cause.
- **Do:** read the `error`. A fault of capture's code goes to a task that fixes it; a cause on the provider's side goes to a task that adds its error type to DQM11's causes and to the alert's classified types.

#### ALR15. A feed's minutes given to capture over the last 7 days exceed the 7-day share of DQM11's target

- **Means:** a dynamic feed has more minutes missed by capture's own fault over the last 7 days than its share of [DQM11](data-quality.md#quality-indicators)'s monthly target: failures with an error type DQM11 does not give to the provider, and passes that logged no event for the feed. It fires up to about 24 h 12 min after the minute that raises it: REC1 counts a minute up to about 6 min after it starts, REC17 sums it within 6 min, and the alert is evaluated once a day, as [Alerts](#alerts) sets.
- **Check:** DSH2 › Capture's minutes over 7 days shows which feed and since when; DSH2 › Captured and missed minutes shows the failures, and the notification's events link opens them with their `error_type`. The month's value is queried with SQL over R2, as [Error budget alerts](#error-budget-alerts) says.
- **Do:** find the cause, a failed write to R2, a new error type (which also raises ALR11) or passes cut short, and open a task to fix it. The alert clears as the bad minutes leave the 7-day window.

#### ALR16. A table has not been vacuumed for two maintenance days

- **Means:** REC4 holds, for a table, a `table_vacuumed` or a `maintenance_failed` of `task` vacuum over the last 7 days, but no `table_vacuumed` over the last 50 h: two maintenance days passed without a vacuum, because the vacuum failed or the daily maintenance did not run, such as a run that reached its timeout before it. From the third day, the files removed in that gap stay in R2 unreferenced ([d010 › Vacuum and tombstone retention](designs/d010-delta-maintenance-and-access.md#vacuum-and-tombstone-retention)), so it pages while a day is left to act. One day without a vacuum does not raise it. It fires up to about 6 h 16 min after the 50 h pass: REC4 counts an event up to 16 min after it, and the alert is evaluated every 6 h, as [Alerts](#alerts) sets. The notification's `summary` names the table.
- **Check:** DSH4 › Vacuum shows the table's vacuums and since when; DSH4's maintenance panels show whether its vacuum fails, and DSH4 › Runs by outcome whether the runs end before their maintenance. The notification's events link opens the `table_vacuumed` and `maintenance_failed` events, whose `error_type` and `error` hold the cause; Modal's console shows whether the maintenance ran.
- **Do:** fix the cause before the third day: a fault of the pipeline's code or a run that keeps reaching its timeout goes to a task that fixes it now. A table that was retired raises it until it leaves the 7-day window: silence it for that table. The alert clears with the table's next `table_vacuumed`.

#### ALR17. Capture nears its Workers limits

- **Means:** over the last 24 h, read from Cloudflare's GraphQL Analytics API, capture's Worker had an invocation cut off for exceeding its CPU time (status `exceededCpu`), or its CPU time's p50 passed 8 ms, or its mean subrequests per invocation passed 40: 80% of the Free plan's 10 ms of CPU time and 50 subrequests per invocation. A cut-off invocation is a pass lost, whose minute ALR6 counts; the other two warn before passes are cut off. Cloudflare tolerates infrequent overruns of the CPU limit and cuts an invocation off only when they are consistent, and passes with a static feed sit above 10 ms by design, so p90 and p99 above it are expected. The notification's `summary` names which measure passed.
- **Check:** DSH2 › CPU time, Subrequests and Cut-off invocations show each measure by hour, with the thresholds as lines, and since when it rose; capture's deployment annotations show whether a release preceded it. Cloudflare's dashboard shows the Worker's CPU time and errors by invocation.
- **Do:** a rise that follows a capture release goes to a task that finds the slower code or the added subrequests and fixes it. A rise with no release, such as a shift of CPU time on Cloudflare's side or a provider's larger feeds, goes to a task that measures it again and reduces the work per pass, or moves capture to a plan with higher limits. The alert clears once the last 24 h hold no cut-off invocation and both measures fall back below their thresholds.

#### ALR18. R2's use over the last 30 days exceeds its free tier for a month

- **Means:** over the last 30 days, read from Cloudflare's GraphQL Analytics API and summed over the account's buckets, R2's mean storage passed 10 GB-month, its Class A operations 1,000,000 or its Class B operations 10,000,000: the free tier R2 gives an account each month. At this pace the month's use is billed above the free tier. R2's free operations, such as `DeleteObject`, count in neither class; an action type that R2's pricing does not list counts as Class A, so the alert never reads short. The notification's `summary` names which measure passed.
- **Check:** DSH3's three stats over 30 days show each measure against its free tier; DSH3 › Operations by action type and Stored data show which bucket and action grew and since when, and DSH3 › Operations per run whether the pipeline's runs read more. Cloudflare's dashboard shows R2's use and the month's bill.
- **Do:** a rise that follows a release of capture or the pipeline goes to a task that finds the added operations or data and reduces them. A steady growth of stored data goes to a task that reviews retention or compaction. If the use is expected to stay, record its cost in a task. The alert clears once the last 30 days fall back below the free tier.

#### ALR19. The pipeline's runs grow slower

- **Means:** over the last 24 h, the p90 of the runs' `duration_s` in REC5 passed 108 s, 1.2 times its baseline: a run grew slower, long before it nears the timeout that ALR7 watches. The baseline, a p90 of 90 s with most runs between 50 s and 65 s since the night of 2026-12-23, was read over the 24 h up to 2026-12-24, at 4 runs an hour. That p90 holds some hours of slower runs with no more work, so twice it would only report runs about three times slower. Over 24 h, one long run, such as the daily maintenance, does not move the p90, but a catch-up after a stop of some hours can. It fires up to about 1 h 16 min after the run that raises it: REC5 writes a run up to 16 min after it, and the alert is evaluated every hour, as [Alerts](#alerts) sets.
- **Check:** DSH4 › Run time shows each run and the 24 h p90 with the threshold as a line, and since when it rose; the pipeline's deployment annotations show whether a release preceded it, the discovery backlog whether it is a catch-up, and the dbt models' time which model grew. The notification's events link opens the `run_finished` events.
- **Do:** a catch-up needs nothing; the alert clears as it leaves the window. A rise after a release that adds models or tables, as the project grows, is a new baseline: re-baseline. Any other rise goes to a task that finds the cause, such as a slower query or more data read, and fixes it. The alert clears once the 24 h p90 falls back below its threshold.
- **Re-baseline:** after the change's deployment, let some days of runs pass; read the runs' p50 and p90 of their time in Modal's console, or on DSH4 › Run time, over those days; set `alr19_duration_s` in `monitoring/locals.tf` to 1.2 times the p90, with the new baseline and its dates in its comment, and apply it with `bash monitoring/scripts/deploy.sh`.

#### ALR20. The pipeline's runs read more from R2

- **Means:** over the last 24 h, the operations on `bikesharing-lakehouse` read from Cloudflare's GraphQL Analytics API, divided by REC4's `run_finished` count, passed 160 Class A or 1,540 Class B operations per run, twice their baseline: a run reads or writes more objects, such as the growth of GetObject that [d010](designs/d010-delta-maintenance-and-access.md) fixed, long before it nears R2's free tier that ALR18 watches. The baseline, about 80 Class A and 770 Class B operations per run at 4 runs an hour, was read over the 24 h up to 2026-12-24. R2's operation metrics are sampled, so only totals over a day compare. The classes are counted as ALR18 counts them. It fires up to about 1 h 16 min after the runs that raise it, plus the delay with which Cloudflare's analytics show R2's operations, which Cloudflare does not document: REC4 counts a run up to 16 min after it, and the alert is evaluated every hour, as [Alerts](#alerts) sets. The two reads lag by different times, so the latest hour can hold runs without their operations, or the reverse; near a threshold, this moves the 24 h mean by a fraction of an hour's operations and can delay or raise a ticket by an evaluation. The notification's `summary` names the class.
- **Check:** DSH3 › Operations per run shows each hour's operations per run and the 24 h mean, and since when it rose; DSH3 › Operations by action type shows which action grew on the lakehouse; the pipeline's deployment annotations show whether a release preceded it, and DSH4's maintenance panels whether compaction or vacuum stopped.
- **Do:** a rise after a release that adds models or tables, as the project grows, is a new baseline: re-baseline. Any other rise goes to a task that finds the added operations, such as a table that is no longer compacted or a query that reads more files, and fixes it. The alert clears once the 24 h mean falls back below its threshold.
- **Re-baseline:** after the change's deployment, let some days of runs pass; read the lakehouse's Class A and Class B operations an hour in Cloudflare's dashboard, or on DSH3 › Operations per run, over those days, and the runs an hour in Modal's console; set each class in `alr20_operations_per_run` in `monitoring/locals.tf` to twice its operations per run, with the new baseline and its dates in its comment, and apply it with `bash monitoring/scripts/deploy.sh`.

#### ALR21. A run's memory nears its request

- **Means:** REC6 shows a run whose `peak_memory_mb`, or REC16 a page deployment whose `deploy_peak_memory_mb`, passed 2,792 MB, 80% of the run's memory request of 3328 MiB. Each peak is compared on its own, since the two do not add up to the container's memory. Above the request, Modal bills the extra memory and grants it only when the worker has memory free, so the run may run short before it reaches the hard limit that ALR7 watches. One-off runs set DuckDB's limit from the same request, so they raise it too.
- **Check:** DSH4 › Peak memory shows the run's and the page deployment's peaks with the thresholds as lines, and whether the peaks keep growing or one run stands out, such as a catch-up after a stop. The notification's `summary` names which peak passed, and its events link opens that peak's events, `run_finished` or `page_deployed`.
- **Do:** a single catch-up needs nothing. Peaks that keep growing go to a task that finds the cause, such as more data per run, and fixes it or raises the request in `pipeline/modal_image.py` and this alert's threshold with it.

#### ALR22. Rule evaluations keep failing

- **Means:** Grafana Cloud counted failed evaluations of the stack's rules, alert or recording, for 30 min, two of the pipeline's cadences, so a single failed evaluation does not raise it. A recording rule that fails writes no series for the intervals it misses, and they are not filled in later: its alerts read no series and stay Normal, and its panels show a gap. An alert rule that fails also notifies as DatasourceError with its own urgency. The metric counts per stack, so the notification does not name the rule.
- **Check:** DSH6 › Rule evaluation failures shows since when and how many per second. Grafana's list of alert rules shows each rule's health: the failing one shows Error, and its details the query's error, such as a parse error, a timeout or a query limit of Loki.
- **Do:** a rule that a recent deployment broke goes to a task that fixes it and deploys the fix with `bash monitoring/scripts/deploy.sh`; a query that hits a limit of Loki or Grafana Cloud, or a change on their side, goes to a task that fixes the query. A failing REC1 or REC4 also raises ALR8, whose runbook applies. The alert clears once the failures stop.

#### ALR6. Capture burns a system's monthly error budget at a rate that would exhaust it

- **Means:** a system's capture misses the minutes DQM7 counts faster than its target allows, by [Error budget alerts](#error-budget-alerts): its passes that reached Grafana logged no `feed_captured` for the feed that holds the station stock, because the provider failed or capture did. A page is a fast burn, which spends the month's budget in days if it goes on; the ticket is a slow one, which spends it before the month ends. The notification's `value` and `threshold` give the error rate and the level's limit. A page fires up to about 43 min after the minutes that raise it, and the ticket up to about 6 h 13 min: REC1 counts a minute up to about 6 min after it starts, REC17 sums it within 6 min, and ALR6 reads REC17 1 min behind, its pages every 30 min and its ticket every 6 h, as [Alerts](#alerts) sets. A capture that sends no events raises ALR8 instead.
- **Check:** DSH2 › Burn rate shows which system and level and since when; DSH2 › Captured and missed minutes shows which feeds fail. The notification's events link opens the system's `feed_captured` and `feed_failed` events, whose `error_type` and `error` hold the cause. DSH1 › Provider's minutes (DQM11) shows whether the provider fails; ALR11 and ALR15 report the minutes that are capture's own. The budget left in the month is queried with SQL over R2.
- **Do:** a provider's outage needs nothing in capture: note it, since its minutes still spend DQM7's budget, and wait for it to end. A fault of capture, such as failed writes to R2 or passes cut short, goes to a task that fixes it. The alert clears once either window of its level drops below the level's burn rate.

## Checks

### Heartbeat checks

Each check is a dead man's switch of Healthchecks.io ([ADR-0031](decisions/0031-heartbeat-alerts-for-the-pipeline.md)): the component, or Grafana, signals it, and the service emails the owner at any hour when no signal arrives within the period plus the grace. Their period and grace are set in Healthchecks.io's console, outside Terraform; a change of the pipeline's cadence also changes its check there.

| Check | Signalled by | Period | Grace | Reports |
|---|---|---|---|---|
| Capture | Capture's pass whose scheduled minute is a multiple of 5, when it stored all three dynamic feeds | 10 min | 10 min | A capture that stores nothing, in about 20 min (R43) |
| Pipeline | The run: `/start` when it starts, then success or `/fail` as its last action | 15 min | 15 min | A run that never starts, ends in failure or is killed |
| Watchdog | ALR12, which always fires and signals every 5 min | 5 min | 10 min | A Grafana that no longer evaluates rules or sends notifications (R20) |

## Notifications

Every notification uses one message template, managed by Terraform, that reads only the alert's labels and annotations, never an event's body, so it carries no credentials and no visitor data:

```text
[FIRING] [ALR15] A feed's minutes given to capture over 7d are above the target's share · checks: DQM11
  capture · system: bicing · feed: station_status
  9 minutes in 7d · threshold: over 7 minutes · since 11:12 CET
  → rule in the catalog   → this alert   → events in Grafana
```

- **First line:** the state, the alert's ID and summary, and the catalog IDs it checks, when it checks any.
- **Second line:** where it happens: the component, system, feed and version, those the alert carries.
- **Third line:** the value that raised the alert and its threshold, when it has one, and since when, in Madrid's local time with its zone (`CET` or `CEST`); stored times stay in UTC.
- **Links:** the section of [data-quality.md](data-quality.md) that holds the checked item (Runtime rules for a `DQR`, Quality indicators for a `DQM`), the alert's entry in [Runbooks](#runbooks), or its row in [Alerts](#alerts) when it has none, and Grafana's Explore on the events that raised it, filtered by their labels and time.

The rule's text is not copied into the notification: the summary names the kind of failure and the item is one link away.

## Query costs

What the monitoring's rules spend of Grafana Cloud's metrics query allowance each month, so that a new rule or an audit starts from these figures. The allowance is in [Grafana Cloud › Free tier](sources/grafana-cloud.md#free-tier), and how an alert's window bounds its cadence in [Alerts](#alerts).

### Cost model

Grafana meters every query that reads metrics in metrics query units (MQU), 10 per sample read, and each evaluation of a rule reads its whole window again. A rule's cost a month is:

```text
MQU a month = series read × MQU per series a month
MQU per series a month = 10 × samples per series in its windows × evaluations a month
```

- **Series read:** the series its selectors match, counted by metric and event over the last 7 days.
- **MQU per series a month:** derived from the rule's windows, the step of the series it reads and its cadence, as Terraform sets them: 43,200 evaluations a month at 1 min, 8,640 at 5 min, 1,440 at 30 min, 720 at 1 h, 120 at 6 h, 30 a day. A rule with several queries or windows adds them up.

The figures are an upper bound: a series counts as if it had a sample at every step, while the series of rare events have few. A `~` marks a count taken from the events the rule most likely selects.

### Cost per rule

Series counted on 2026-12-07, in millions of MQU, most costly first. ALR6, ALR8's pipeline rule, ALR15 and ALR16 are at the cadences of [Alerts](#alerts); the others are unchanged.

| Rule | Reads | Series read | MQU per series a month | MQU a month |
|---|---|---|---|---|
| ALR8, capture | REC1 | 8 | 2.2 | 17 |
| ALR6, page levels | REC17 | 8 | 1.4 | 11.1 |
| ALR6, ticket level | REC17 | 8 | 1.1 | 8.9 |
| ALR15 | REC17 | ~14 | 0.6 | ~8.5 |
| ALR16 | REC4 | 2 | 3.1 | 6.3 |
| ALR11 | REC1 | 2 | 2.2 | 4.3 |
| REC17 | REC1 | 8 | 0.4 | 3.5 |
| ALR1 | REC4 | ≤ 6 | 0.4 | 2.6 |
| ALR2 | REC4 | ≤ 6 | 0.4 | 2.6 |
| ALR4 | `probe_success` | ~3 | 0.9 | ~2.6 |
| ALR10 | REC1 | 1 | 2.2 | 2.2 |
| ALR19 | REC5 | 1 | 2.1 | 2.1 |
| ALR20 | REC4 | 1 | 2.1 | 2.1 |
| ALR8, pipeline | REC4 | 22 | 0.09 | 1.9 |
| ALR7 | REC5, REC6 | ~2 | 0.4 | ~0.9 |
| ALR3 | REC4 | 1 | 0.4 | 0.4 |
| ALR21 | REC6 | 1 | 0.4 | 0.4 |
| ALR22 | Grafana's rule evaluation failures | 1 | 0.4 | 0.4 |
| **Total** | | | | **≈ 78** |

ALR17 and ALR18 read Cloudflare's API through Infinity, not metrics. ALR12 reads no series, and ALR13 reads `grafanacloud-usage`, whose cost in MQU is not documented. Dashboards also spend MQU each time a panel loads, which this table does not count.

### Model against measured use

| Date | Rules deployed | Model, MQU a month | Measured, MQU a month |
|---|---|---|---|
| 2026-12-07 | All but REC17, ALR6, ALR15, ALR16, ALR19 and ALR20 | ≈ 90 M | ≈ 29 M, from the rise over 1 h |
| 2026-12-08 | All, REC17's windows still filling | ≈ 456 M | ≈ 190 M over the UTC day, of which ≈ 150 M the rules and one hour of dashboard views the rest |
| 2026-12-10 | All, at the cadences of [Alerts](#alerts); ALR15's window 2.5 of 7 days full | ≈ 78 M | ≈ 222 M over the UTC day, of which ≈ 43 M the rules and five hours of dashboard views the rest; ALR15's full window adds at most 6 M |

### Measuring it again

1. Series read, on the stack's Prometheus, as an instant query; each rule's series are those of the events it selects:

   ```text
   count by (name, event) (count_over_time(label_replace({__name__=~"capture:.*|pipeline:.*"}, "name", "$1", "__name__", "(.+)")[7d:5m]))
   ```

2. Measured use, on `grafanacloud-usage`, over one full UTC day, times 30 for a month:

   ```text
   delta(grafanacloud_instance_metrics_query_unadjusted_usage[24h])
   ```

## Level and field names

Every component writes `warn` for a failure that does not affect the data and `system` for the bike sharing system, as the pipeline does ([d009 › Warning level and Field mapping](designs/d009-monitoring.md#warning-level)). Capture's code and bronze keys keep `source`.

Logs are append-only, so capture's logs in R2 written before the change keep `warning` and `source`. Capture writes `warn` and `system` from its Worker version `2f68178a-be4f-4bfc-99d7-a29ce8f9d544`, deployed on 2026-11-23. A query over both periods accepts `warn` or `warning` and `system` or `source`.

Capture writes `write_attempts`, the writes of an object to R2, in `feed_captured`, `feed_failed`, `index_refreshed` and `index_rejected`, from its Worker version `af31c3c4-82ba-4686-bf78-d8c091639b5f`, deployed on 2026-12-01. Its logs written before the change keep the name `attempts`, and a query over both periods accepts `write_attempts` or `attempts`.

The pipeline's `rule_checked` writes the rule's configured severity as `rule_severity`, since Loki reads an attribute named `severity` as the log level ([d009 › DI10](designs/d009-monitoring.md#43-decisions-taken-during-implementation)). The pipeline writes `rule_severity` from version `8b20ef7ca29e0cebdacf07fcb59b0fa598c01874`, deployed on 2026-11-23. Its logs written before that keep `severity`, and a query over both periods accepts `rule_severity` or `severity`.

The pipeline's `node_finished` writes `node`, `status`, `duration_s` and `error`, dbt's message when its `status` is `error`; the failing rows of a rule are in its `rule_checked` ([s021 › D4](spikes/s021-dbt-model-rows.md#d4-node_finished-records-a-nodes-run-and-rule_checked-its-failing-rows)), as `failures`, null when its `status` is `error`, with the cause in `error`. `file_built` writes the published file's `table` and `rows`. The pipeline writes these fields from version `f88bc3b31120b34551de2e9a4578453d870ac094`, deployed on 2026-12-11. Logs written before the change differ:

- `node_finished` has no `error`, and carries `rows`, always null, and `num_failures`, the failing rows of a test, null for a model.
- `rule_checked` has no `error`, and its `failures` is 0 when its `status` is `error`.
- `file_built` writes the file's rows as `stations`, and no `table`.

## Services and tools

The external services and tools this document names, and what the project uses them for.

| Name | What it is | Used here for |
|---|---|---|
| [Grafana Cloud](https://grafana.com/products/cloud/) | A hosted monitoring platform | Metrics, logs, dashboards and alerts |
| [Loki](https://grafana.com/oss/loki/) | Grafana's log database | Storing the events |
| [Prometheus](https://prometheus.io/) | A metrics database and its query language | Storing the metrics that the recording rules write |
| [Grafana IRM](https://grafana.com/products/cloud/irm/) | Grafana's incident response service | Sending the alerts to the owner's phone |
| [Healthchecks.io](https://healthchecks.io/) | A service that warns when an expected signal does not arrive | The heartbeat checks |
| [Cloudflare](https://www.cloudflare.com/) | A cloud platform | Running capture (Workers), storing the data (R2) and serving the page |
| [Modal](https://modal.com/) | A platform that runs code on demand | Running the pipeline |
