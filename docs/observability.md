# Observability

This document describes how the project is monitored: what is watched, how a problem is detected and how the owner finds out. One person runs the project, so the system has to report its own problems.

The monitoring lives in [Grafana Cloud](#services-and-tools) and has four kinds of piece. Events become metrics, and the dashboards and alerts read those metrics:

- **Events:** the log lines that capture and the pipeline write about their own work.
- **Recording rules (`REC`):** queries that turn those events into metrics.
- **Dashboards (`DSH`):** the screens that show how each component is doing.
- **Alerts (`ALR`):** the conditions that notify the owner when something goes wrong.

For example, suppose the page's deployment fails. The pipeline writes the event `page_deploy_failed`, and REC4 (Pipeline events) counts it. DSH5 (Web) shows the failure, and ALR3 (Failed page deployments) notifies the owner on the phone.

Outside Grafana, **heartbeat checks** warn the owner by email if capture, the pipeline or Grafana itself goes silent.

The reasons for this design are in these documents:

- **The monitoring as a whole:** [d009](designs/d009-monitoring.md) and [d012](designs/d012-metrics-based-monitoring.md).
- **The format of the events:** [ADR-0036](decisions/0036-log-convention-across-components.md).
- **The use of recording rules:** [ADR-0053](decisions/0053-monitoring-reads-metrics-from-recording-rules.md).
- **How often the rules run:** [ADR-0054](decisions/0054-monitoring-rules-bounded-by-window-and-cadence.md).
- **The heartbeat checks:** [ADR-0031](decisions/0031-heartbeat-alerts-for-the-pipeline.md).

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
- **Heartbeat checks:** an external service expects a regular signal and sends an email when it stops. ALR12 (Watchdog) sends the signal for Grafana itself.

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

## Events

An event is a log line that a component writes when something happens in its work, such as a feed stored or a run finished. The project defines its own events, and only capture and the pipeline write them.

Each event goes to two places:

- **R2** keeps the complete record: capture's with no time limit, and the pipeline's for 30 days.
- **Grafana** receives a copy, stored in [Loki](#services-and-tools) for 14 days. The dashboards and alerts work from this copy. If sending it fails, the component carries on with its work.

The events use some of the project's own terms:

- **Pass:** one execution of capture, every minute.
- **Run:** one execution of the pipeline.
- **Batch:** a group of captured files of one feed that a run processes together.
- **Bronze, silver and gold:** the layers of the data. Bronze holds it as captured, silver cleaned, and gold as the tables that answer the project's questions.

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

A dashboard is a screen in Grafana with charts about one subject. The project has one for each component, so a problem can be followed in the place where it happens. Two more give an overall view.

The charts take their data from three places:

- **The recording rules,** for what capture and the pipeline do.
- **Cloudflare,** for the use of R2 and of the capture Worker. Grafana reads it directly from Cloudflare's API.
- **Grafana itself,** for the synthetic check of the published files and its own use of the Free tier.

### One dashboard per component

They all follow the same layout. They open on the last 24 h, with one row per topic: first how the service is working, then its data.

| ID | Name | What it shows |
|---|---|---|
| DSH1 | Source | Whether the providers' feeds respond, how fast, and whether their content has changed |
| DSH2 | Capture | Whether every minute is captured, and how close the Worker is to its limits |
| DSH3 | Storage | How much of R2 is used, compared with its free tier, and which operations use it |
| DSH4 | Pipeline | Whether the runs succeed, how long they take, and what they add, clean up or reject |
| DSH5 | Web | Whether the page is deployed, and whether its files can be read and are recent |
| DSH6 | Monitoring | Whether the events reach Grafana, and how much of its Free tier is used |

DSH1 (Source) and DSH2 (Capture) share out the missed minutes between them. A minute counts as the provider's if the provider returned an error or did not answer in time, and as capture's otherwise ([DQM11](data-quality.md#capture)).

### Overall view

| ID | Name | What it shows |
|---|---|---|
| DSH7 | Home | The entry point: one card per component, with its status and its key figure, linked to its dashboard |
| DSH8 | Showcase | A public version for the portfolio's visitors, which anyone with the link can open without a Grafana account |

The colour of each component in both dashboards comes from its alerts:

- **Green:** no alert is firing.
- **Orange:** a [ticket](#alerts) is firing.
- **Red:** a [page](#alerts) is firing.
- **Grey:** the status is unknown, because ALR12 (Watchdog) has no data.

DSH8 always shows the last 24 h. It only reads metrics, so its visits do not use up the allowance for querying logs. Its link can be paused or revoked without deleting the dashboard.

The playlist `Components` shows DSH1 to DSH6 in turn, 20 s each, to present the project.

## Alerts

An alert is a condition that Grafana checks at regular intervals, such as "a run failed" or "the published data is too old". When the condition is met, the alert fires, and [Grafana IRM](#services-and-tools) notifies the owner on the phone. When it is no longer met, the alert clears by itself.

Each alert has a [runbook](observability-runbooks.md): a guide that says what has happened, where to look for the cause and what to do. The notification links to it.

### Urgency

The urgency depends on what happens if the owner does not act:

| Urgency | When it is used | How it notifies |
|---|---|---|
| **page** | Waiting makes the problem worse | Every 5 min, up to 6 times, until the owner acknowledges it. Only from 08:00 to 23:00, Madrid time |
| **ticket** | The problem can wait for days | Once, at any hour, respecting the phone's Do Not Disturb |

### Alert catalog

The alerts are grouped by component. Their numbers only identify them and follow no order.

Some alerts watch a check of the [data quality catalog](data-quality.md): a runtime rule (`DQR`) or a quality indicator (`DQM`). The column **Data check** says which one. ALR1 and ALR2 cover all the runtime rules, and their notification names the one that failed.

| ID | Name | Component | What it warns about | Data check | Urgency |
|---|---|---|---|---|---|
| ALR10 | Unknown feeds | Source | A provider's index lists a feed capture does not know | — | ticket |
| ALR6 | Error budget burn | Capture | Capture burns a system's monthly error budget at a rate that would exhaust it | DQM7 | page if fast, ticket if slow |
| ALR11 | New causes of a missed minute | Capture | A pass logged a cause of a missed minute that DQM11 does not classify | DQM11 | ticket |
| ALR15 | Capture's minutes over 7 days | Capture | Capture missed more minutes of a feed through its own fault than 7 days of DQM11's target allow | DQM11 | ticket |
| ALR17 | Capture nears its Workers limits | Capture | The Worker's CPU time or requests per pass come close to what Cloudflare's Free plan allows | — | ticket |
| ALR18 | R2's use exceeds its free tier | Storage | R2's use over the last 30 days is more than its free tier gives for a month | — | ticket |
| ALR20 | Runs read more | Storage | The pipeline's runs read or write many more objects in R2 than usual | — | ticket |
| ALR1 | Failed rules and batches | Pipeline | A runtime rule failed at level error, or a batch failed | Any `DQR` | ticket |
| ALR2 | Rules failed at warn and schema drift | Pipeline | A runtime rule failed at level warn, or a feed's schema changed | Any `DQR` | ticket |
| ALR7 | Run limits | Pipeline | A run nears its time or memory limit | — | ticket |
| ALR16 | A table not vacuumed for two days | Pipeline | The files a table no longer uses have not been deleted for two maintenance days | — | page |
| ALR19 | Runs grow slower | Pipeline | The pipeline's runs take longer than usual | — | ticket |
| ALR21 | Memory near the request | Pipeline | A run nears the memory it requests from Modal | — | ticket |
| ALR3 | Failed page deployments | Web | The page's deployment failed | — | ticket |
| ALR4 | Stale or unreadable published files | Web | A published file is older than its target, or cannot be read | DQM10 | page |
| ALR8 | Component sends no events | Monitoring | No events from capture or from the pipeline reach Grafana | — | ticket |
| ALR12 | Watchdog | Monitoring | Grafana stopped signalling the heartbeat service | — | page, by email |
| ALR13 | Free tier use | Monitoring | Grafana's use nears a limit of its Free tier | — | ticket |
| ALR22 | Rule evaluations fail | Monitoring | Grafana cannot evaluate some of its rules | — | ticket |

Two kinds of problem are reported by other services:

- **Grafana itself failing (ALR12):** its email comes from the [heartbeat service](#heartbeat-checks), since a stopped Grafana cannot notify anyone.
- **The cost of Cloudflare and Modal:** each provider sends its own usage and budget notices.

#### Retired alerts

An ID is never reused, so a retired alert keeps its row.

| ID | What it warned about |
|---|---|
| ALR5 | Retired: a feed has had no clean capture for too many minutes in a row |
| ALR9 | Retired: an actionable event that no other alert reads reached Grafana |
| ALR14 | Retired: an event the registry does not hold reached Grafana |

### Error budget alerts

No system captures every minute, so each one has a target: the share of the month's minutes that must be captured ([DQM7](data-quality.md#capture)). The **error budget** is what the target allows to miss. In a 30-day month:

| System | Target | Error budget |
|---|---|---|
| AMBici | 99.5% | 216 min |
| Bicing | 97% | 1,296 min |

ALR6 (Error budget burn) does not warn about each missed minute. It warns when the budget is being spent too fast, a method from Google's Site Reliability Engineering (SRE).

The speed is called the **burn rate**. At a burn rate of 1, the budget lasts exactly one month. The higher it is, the sooner the budget runs out:

- **Fast burn, a page:** the budget would be gone in days. There are two levels.
- **Slow burn, a ticket:** the budget would be gone before the month ends.

Each level measures the burn rate over a long period and a short one, and fires only if both are too high. The long one shows that the problem is serious, and the short one that it is still happening. DSH2 (Capture) draws the burn rate and its limits.

#### What the calculation counts

- **A captured minute** has a `feed_captured` event for `station_status`, the feed with the station counts.
- **A minute with no events in Grafana does not count,** because Grafana cannot tell whether capture stopped or only its copy of the events did. ALR8 (Component sends no events) and the heartbeat check cover that case.
- **The month's exact figure** is calculated with SQL over the logs in R2, which hold every minute.

ALR15 (Capture's minutes over 7 days) counts the minutes missed by capture in the same way.

### How often alerts are evaluated

Each time Grafana evaluates an alert, it reads all the data of the period the alert looks at. An alert that looks at 7 days every minute would read the same week over and over, and its [cost](#query-costs) would soar.

So the frequency depends on how long that period is and how soon the owner would act:

| Evaluated | Alerts |
|---|---|
| Once a day | ALR15 |
| Every 6 h | ALR6 (its ticket) and ALR16 |
| Every hour | ALR17, ALR18, ALR19 and ALR20 |
| Every 30 min | ALR6 (its pages) and ALR8 (for the pipeline) |
| Every minute | All the others |

An alert can therefore fire some time after the problem starts. When that delay is long, its runbook gives it.

#### Rules for a new alert

- **It looks at 1 h or less:** it can read metrics with one point per minute, such as REC1, and be evaluated every minute.
- **It looks at more than 1 h:** it reads metrics with a point every 5 min or more, such as REC17, and is evaluated no more often than that.
- **Its shortest period is over 1 h:** it is evaluated every hour at most.
- **It reads a metric that was just written:** it reads it 1 min behind, because the last point may not be available yet.

## Notifications

One person runs the project and is not watching the dashboards all day. So the alerts go to the owner's phone, through the mobile app of [Grafana IRM](#services-and-tools). IRM repeats a page until the owner acknowledges it, which an email cannot do.

### Notification layout

All the alerts use the same message, written for this project. This one is from ALR15 (Capture's minutes over 7 days):

```text
[FIRING] [ALR15] A feed's minutes given to capture over 7d are above the target's share · checks: DQM11
  capture · system: bicing · feed: station_status
  9 minutes in 7d · threshold: over 7 minutes · since 11:12 CET
  → rule: https://github.com/…/docs/data-quality.md#quality-indicators
  → this alert: https://github.com/…/docs/observability-runbooks.md#alr15-…
  → events: https://….grafana.net/explore?…
```

- **First line:** what happened. It has the alert's ID and, if it watches a data check, the check's ID.
- **Second line:** where. It has the component and, if they apply, the system, the feed and the version.
- **Third line:** how much and since when. The time is Madrid's local time.
- **Links:** the data check, the alert's runbook and the events that raised it.

The message only contains data about the alert, never the content of an event. This way, it cannot reveal a credential or a visitor's data.

### Example from start to end

Suppose the pipeline processes a capture of Bicing with far fewer stations than usual:

1. **Event.** The rule DQR12 fails, and the run writes the event `rule_checked` at level `warn`.
2. **Recording rule.** REC4 (Pipeline events) counts it, with the rule's ID and its status.
3. **Alert.** ALR2 (Rules failed at warn and schema drift) reads that count and fires. It is a ticket, because the data is published anyway.
4. **Notification.** The owner's phone receives it once:

   ```text
   [FIRING] [ALR2] A runtime rule failed at level warn, or a feed's schema changed · checks: DQR12
     pipeline · version: 3f2a9c1…
     since 11:00 CET
     → rule: …
     → this alert: …
     → events: …
   ```

5. **Action.** The owner follows the links to read what DQR12 checks, what to do and which events raised the alert.

## Heartbeat checks

A heartbeat check watches for silence. The component sends a signal each time it works, and [Healthchecks.io](#services-and-tools), a service outside Grafana, emails the owner when the signal stops arriving. This pattern is known as a dead man's switch.

It covers what an alert cannot see: a component that has stopped writes no events, and a stopped Grafana sends no alerts.

| Check | Who sends the signal | Expected every | Extra wait | What an email means |
|---|---|---|---|---|
| Capture | Capture, every 5 min, if it stored the three feeds that change every minute | 10 min | 10 min | Capture has stored nothing for about 20 min |
| Pipeline | Each run, when it starts and when it ends | 15 min | 15 min | A run did not start, failed or was cut off |
| Watchdog | Grafana, through ALR12, an alert that always fires | 5 min | 10 min | Grafana no longer evaluates rules or sends notifications |

These times are set in the Healthchecks.io console, not in Terraform. If the pipeline runs at a different frequency, its check must be changed there too.

## Query costs

Every time a rule or a dashboard reads metrics, it uses part of what Grafana Cloud measures as consumption. This section shows how much each rule spends, so that the project stays within its limits and a new rule can be compared with the others.

Grafana measures this use in **metrics query units (MQU)**: 10 for each data point read. The paid plan includes 20 billion a month for every 1,000 billable series. Grafana publishes no figure for the [Free tier](sources/grafana-cloud.md#free-tier), so the project uses that one as its reference, and ALR13 (Free tier use) warns when the use reaches 80% of it.

All the rules together spend about 78 million a month, by the calculation below.

### How the cost is calculated

A rule reads its whole period again each time it is evaluated. So its cost depends on three things: how many series it reads, how long its period is and how often it runs.

```text
MQU a month = series read × MQU per series a month
MQU per series a month = 10 × data points per series in its period × evaluations a month
```

The result is a maximum. It assumes that every series has a data point at every step, and those of rare events have few.

### Cost per rule

The series were counted on 2026-12-07. The costs are in millions of MQU, from highest to lowest. A `~` marks an estimated count.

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

These costs are not in the table:

- **ALR17 and ALR18** read Cloudflare's API, not metrics.
- **ALR12** reads no data.
- **ALR13** reads Grafana's own usage data, whose cost is not documented.
- **Dashboards** spend MQU each time they are opened.

### Calculated and real use

The calculation was compared with the use Grafana measured on three dates. The rules spent less than calculated each time.

| Date | Rules in place | Calculated, a month | Measured, a month |
|---|---|---|---|
| 2026-12-07 | Before REC17, ALR6, ALR15, ALR16, ALR19 and ALR20 | 90 M | 29 M, measured over 1 h |
| 2026-12-08 | All, evaluated more often than now | 456 M | 190 M, of which 150 M from the rules |
| 2026-12-10 | All, as they are now | 78 M | 222 M, of which 43 M from the rules |

On the last two dates, the rest came from having the dashboards open, for one hour and for five. On 2026-12-10, ALR15 did not have its 7 days of data yet. With them, it adds at most 6 M.

### Measuring it again

1. Count the series each rule reads, with an instant query on the stack's Prometheus. The series of a rule are those of the events it selects:

   ```text
   count by (name, event) (count_over_time(label_replace({__name__=~"capture:.*|pipeline:.*"}, "name", "$1", "__name__", "(.+)")[7d:5m]))
   ```

2. Measure the real use of one full UTC day, on the data source `grafanacloud-usage`, and multiply it by 30:

   ```text
   delta(grafanacloud_instance_metrics_query_unadjusted_usage[24h])
   ```

## Changes in older logs

The logs in R2 are never rewritten. When an event changes, those stored before the change keep the old names, so a query that covers both periods must accept both.

| Component | Since | Events | Now | Before |
|---|---|---|---|---|
| Capture | 2026-11-23 | All | Level `warn`, field `system` | Level `warning`, field `source` |
| Capture | 2026-12-01 | `feed_captured`, `feed_failed`, `index_refreshed`, `index_rejected` | `write_attempts` | `attempts` |
| Pipeline | 2026-11-23 | `rule_checked` | `rule_severity` | `severity` |
| Pipeline | 2026-12-11 | `rule_checked` | `error` added; `failures` is null if the rule could not be checked | No `error`; `failures` was 0 |
| Pipeline | 2026-12-11 | `node_finished` | `error` added | `rows`, always null, and `num_failures`, the failing rows of a test |
| Pipeline | 2026-12-11 | `file_built` | `table` and `rows` | `stations`, with the number of rows |

The exact version that brought each change:

- **Capture, 2026-11-23:** `2f68178a-be4f-4bfc-99d7-a29ce8f9d544`
- **Capture, 2026-12-01:** `af31c3c4-82ba-4686-bf78-d8c091639b5f`
- **Pipeline, 2026-11-23:** `8b20ef7ca29e0cebdacf07fcb59b0fa598c01874`
- **Pipeline, 2026-12-11:** `f88bc3b31120b34551de2e9a4578453d870ac094`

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
