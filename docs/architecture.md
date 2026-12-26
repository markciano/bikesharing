# Architecture

This document explains how the Barcelona bike sharing data platform works: what it is for, which parts it has, and how data moves through them.

It follows [arc42](https://arc42.org/overview), a standard template for architecture documents:

- **Sections 1 to 3** say what the platform must achieve, within which limits, and what surrounds it.
- **Sections 4 to 8** explain how it is built and how it runs.
- **Sections 9 to 12** hold the decisions, the quality checks, the risks and the glossary.

## 1. Introduction and goals

Two public bike sharing services run in the Barcelona area: AMBici and Bicing. Both publish open data about their stations, such as how many bikes each one has right now. The platform captures that data every minute and keeps it. It then brings both services into one common model, ready for analysis and for a public web page.

It is a portfolio project that shows data engineering skills on real data. The reasons for the sources and the common model are in [ADR-0002](decisions/0002-data-sources-ambici-and-bicing.md) and [ADR-0040](decisions/0040-model-vocabulary-from-gbfs-3-0.md).

### 1.1 Requirements overview

The platform exists to answer eight guiding questions. Each one can be compared between AMBici and Bicing. They come from [d002 › Guiding questions](designs/d002-requirements.md#guiding-questions).

| Priority | # | Question | Grain | Window | Freshness |
|---|---|---|---|---|---|
| Must | Q1 | How many bikes and free docks does each station have right now? | Snapshot | Latest | Pipeline cadence + run |
| Must | Q2 | Do the feeds arrive on time and complete? | Minute | 30 days | Pipeline cadence + run |
| Must | Q3 | When is each station full or empty, and for how long? | Hour | 12 months | 1 hour |
| Should | Q4 | How many trips are made per day, by municipality and post code? | Day | 12 months | 1 hour |
| Should | Q5 | What share of the fleet is in use right now? | Snapshot | Latest | Pipeline cadence + run |
| Should | Q6 | Which stations are used most and least? | Day | 12 months | 1 day |
| Could | Q7 | Which stations and zones act as sources or sinks by time band? | Hour | 12 months | 1 hour |
| Could | Q8 | How has the station network changed over time? | Change event | Since the earliest archive loaded | 1 day |

How to read the columns:

- **Priority:** Must questions are the minimum, Should questions come next, and Could questions come last.
- **Grain:** the level of detail of the answer.
- **Window:** the period the answer must cover.
- **Freshness:** how old the answer may be. "Pipeline cadence + run" is the time between two pipeline runs plus the time one run takes.

To answer them, the platform must do three things:

- **Capture the live data.** The feeds that change all the time, such as the bikes at each station, are captured every minute. The rest are captured every hour or every day. Each response is stored exactly as it arrived.
- **Load Bicing's history.** Bicing publishes monthly archives. Those of the 12 months before the first load are loaded once.
- **Show the results to anyone.** The web page is public and read-only, and needs no login.

#### Possible extensions

These ideas are outside the current scope and could be developed later:

- **Operations:** detect when bikes are moved by van between stations (rebalancing), service outages and anomalies.
- **Trips:** estimate how many trips go from each area to each other area. AMBici's battery levels could make the estimate more precise.
- **Mobility patterns:** find the areas that generate or attract trips, and why. For example, trips from homes to offices, or downhill from the mountains to the sea.
- **Territory:** measure which areas have a station within 300 m, and compare the two services where they meet.
- **Long term:** show the trend since 2019.

### 1.2 Quality goals

These are the four qualities that matter most, in order of priority. The scenarios in §10 make each one measurable. The requirements are defined in [d002 › Requirements](designs/d002-requirements.md#requirements).

| Priority | Quality goal | Why it matters | Characteristic | Requirement |
|---|---|---|---|---|
| 1 | The current status of the stations is recent, and old data is never shown as current | It is the main view of the web page | Currentness (ISO/IEC 25012) | R3, R7 |
| 2 | Every processed table can be rebuilt from the captured data, and the pipeline catches up after a stop | A stop or a change in the model must not lose data | Recoverability (ISO/IEC 25010) | R11, R13 |
| 3 | Each component and user can reach only what its role needs, and nobody can delete or alter data that cannot be rebuilt | Everything runs in the cloud, and the web page is open to the public | Confidentiality, Integrity (ISO/IEC 25010) | R1, R15–R22 |
| 4 | When data is missing, the gap and its cause are recorded | Trips are estimated by comparing consecutive counts of a station, so an unnoticed gap would give wrong figures | Completeness (ISO/IEC 25012) | R9, R14 |

### 1.3 Stakeholders

These are the people and organisations with an interest in the platform, and what each one expects from it. The licence of each data publisher is in its source card: [AMBici](sources/ambici.md) and [Bicing](sources/bicing.md).

| Role | Expectations | Requirement |
|---|---|---|
| Owner | Builds and operates the platform. Is alerted when the capture stops, when a pipeline run fails or when the cost is forecast to exceed the budget | R8, R10, R23 |
| Portfolio reviewers | See data engineering skills in practice: near-real-time capture, batch loading of archives, medallion layers and industry standards | |
| Public visitors | See current and historical station data, without login | R1 |
| Data publishers | Are credited as their licence requires | R2 |

## 2. Constraints

These are the limits that every decision had to respect. The cost and licence limits are requirements, defined in [d002 › Requirements](designs/d002-requirements.md#requirements). The reasons for the budget shares are in [ADR-0026](decisions/0026-budget-shares-per-component.md).

| Constraint | Type | Why |
|---|---|---|
| The platform costs less than €10 per month to run | Organisational | The owner pays for it. When two options are equally good, the one with a free plan wins |
| Each component has its share of that budget: capture €0, storage €2, pipeline €4, web page €2, and €2 in reserve | Organisational | A component that needs more than its share means reviewing the whole split |
| The web page credits the data publishers | Legal | Each source's licence requires it |
| The data is processed on a single machine | Technical | The volume is small (§3), so engines that spread the work over many machines, such as Spark, would be oversized |
| The results are about stations and zones, never about single bikes | Technical | A bike's ID changes after each trip, so a bike cannot be followed |

**Cost so far:** €0. The captured data is never deleted and grows by about 33 GB a year, so R2 will start to charge for its storage. That is expected to be less than €1 a month during the first year.

## 3. Context and scope

This section shows what surrounds the platform: where its data comes from and who uses the results. The reasons for the choice of sources are in [ADR-0002](decisions/0002-data-sources-ambici-and-bicing.md).

```mermaid
flowchart LR
    ambici[AMBici<br>live feeds] --> platform
    bicing[Bicing<br>live feeds and<br>monthly archives] --> platform
    platform[Bike sharing<br>data platform]
    platform -- web page --> visitors([Public visitors])
    platform -- alerts --> owner([Owner])

    classDef external fill:#f3f4f6,stroke:#6b7280,color:#111827
    classDef system fill:#dbeafe,stroke:#1d4ed8,color:#1e3a8a
    class ambici,bicing,visitors,owner external
    class platform system
```

- **Sources:** both services publish their live data as GBFS feeds. GBFS is the open standard for bike sharing data. Only Bicing also publishes its history, so any AMBici data that is not captured live is lost.
- **Consumers:** public visitors use the web page, and the owner receives the alerts.
- **Volume:** the capture adds about 90 MB of compressed data a day, in about 5,700 files. That is about 33 GB a year. It was measured from 2026-10-14 to 2026-10-24.

## 4. Solution strategy

This section presents the main choices that shape the platform: the technologies, how the data and the code are organised, and how the results reach the public. Two ideas guide them all: keep the original data, so that everything else can be rebuilt, and use managed services, so that there is no server to maintain.

### 4.1 Technology

Each part of the platform uses one main tool. This is what each tool does and why it was chosen.

#### Capture: Cloudflare Workers

A small program, called a Worker, runs every minute on Cloudflare and saves the live data. Cloudflare starts it on schedule, so no machine has to stay on. The reasons are in [ADR-0011](decisions/0011-cloudflare-workers-r2-for-realtime-capture.md).

#### Storage: Cloudflare R2

All the data is stored as files in R2, Cloudflare's object storage. The files use open formats, so any tool can read them. R2 does not charge for reading data from outside Cloudflare, so the pipeline can run on another provider. The reasons are in [ADR-0019](decisions/0019-own-lakehouse-on-cloudflare-r2.md).

#### Table format: Delta Lake

The processed data is stored as Delta Lake tables. Delta Lake adds to plain files what a database table offers: a write is either complete or has no effect, and the versions of the last 7 days can be recovered. The reasons are in [ADR-0022](decisions/0022-delta-lake-for-silver-and-gold.md).

#### Processing engine: DuckDB

DuckDB runs the SQL that turns the captured data into tables. It works inside the pipeline's own process, so there is no database server to maintain. The `deltalake` library then writes the results to R2. The reasons are in [ADR-0024](decisions/0024-duckdb-as-processing-engine.md).

#### Transformations: SQL and dbt

The transformations are written in SQL, and dbt builds them and checks the result. Python directs the process: it chooses the data to process, calls dbt, and writes the result only if it passes the checks. The reasons are in [ADR-0025](decisions/0025-sql-models-directed-by-python.md) and [ADR-0047](decisions/0047-dbt-builds-and-audits-the-pipeline-sql.md).

#### Execution: Modal

The pipeline runs on Modal, a service that starts a container for each run and stops it at the end. Modal's own scheduler starts the runs, so no other tool is needed. The use stays within the credit that Modal gives each month. The reasons are in [ADR-0027](decisions/0027-modal-as-execution-platform.md) and [ADR-0028](decisions/0028-modal-cron-as-pipeline-scheduler.md).

#### Monitoring: Grafana Cloud

Grafana Cloud receives the events that every component logs. It shows them in dashboards and alerts the owner on their phone when something needs attention. The reasons are in [ADR-0048](decisions/0048-grafana-cloud-as-monitoring-tool.md).

### 4.2 Data organisation

The data moves through three layers, from the original files to the tables that answer the guiding questions. This is known as the medallion architecture. The reasons are in [ADR-0018](decisions/0018-medallion-architecture.md) for the layers, [ADR-0006](decisions/0006-raw-layer-keeps-source-responses-untouched.md) and [ADR-0020](decisions/0020-bronze-as-captured-objects.md) for bronze, and [ADR-0012](decisions/0012-collectors-decoupled-by-output-contract.md) for the agreement between capture and pipeline.

| Layer | What it holds |
|---|---|
| Bronze | The files exactly as they arrived from the sources |
| Silver | The data of both services, cleaned and in one common model |
| Gold | The tables prepared to answer the guiding questions |

- **Bronze is never changed or deleted.** Silver and gold can therefore be rebuilt from it at any time, for example after a change in the model.
- **Capture and pipeline are independent.** They share only an agreement on how the files are named and what they contain. Either one can change its tool or language without affecting the other.

### 4.3 Data model

Both services share one model, described in full in the [data model](data-model.md). The names and definitions of its measures come from version 3.0 of GBFS. The reasons are in [ADR-0040](decisions/0040-model-vocabulary-from-gbfs-3-0.md).

The model treats the service like a shop's inventory, a classic case in Kimball's dimensional modelling: the stations are the shops and the bikes are the stock. Every measure comes from two kinds of data:

- **Stock:** how many bikes and free docks a station has at each capture.
- **Movements:** how many bikes left or arrived, found by comparing one capture with the next. TODO(T060.3): build the movements. Until then, the questions about trips cannot be answered.

### 4.4 Pipeline code

The pipeline's code follows a pattern called functional core, imperative shell. The reasons and the detailed rules are in [ADR-0046](decisions/0046-functional-core-imperative-shell-for-the-pipeline.md).

- **The core** makes the decisions, such as which files to process next. It never reads or writes anything outside, so it can be tested without a network or a database.
- **The shell** does everything else: it reads files, runs DuckDB, writes tables and calls the core for each decision.

Neither part depends on Modal. A separate module connects them to it, so the pipeline could move to another platform.

### 4.5 Web page

The web page is static: visitors download files that the pipeline has already prepared. There is no server to maintain, and no visit touches the lakehouse, which stays private. The reasons are in [ADR-0032](decisions/0032-static-web-page-for-visualization.md).

TODO(T041): build the web page. Until then, only the prepared files are published.

## 5. Building block view

| Block | Responsibility | State | Source |
|---|---|---|---|
| Capture | Fetches the feeds and writes them to the landing zone | Built on Cloudflare Workers + R2 | [ADR-0011](decisions/0011-cloudflare-workers-r2-for-realtime-capture.md); [ADR-0019](decisions/0019-own-lakehouse-on-cloudflare-r2.md) |
| Landing zone (bronze) | Holds raw responses under the output contract, and the history archives as downloaded | Bronze bucket in R2 | [ADR-0012](decisions/0012-collectors-decoupled-by-output-contract.md); [ADR-0020](decisions/0020-bronze-as-captured-objects.md); [ADR-0023](decisions/0023-storage-security-baseline.md) |
| Processing | Turns raw responses into the common model and its tables, and publishes the page's prepared files | DuckDB as the engine, with SQL models directed by Python and built by dbt, running on Modal | [ADR-0040](decisions/0040-model-vocabulary-from-gbfs-3-0.md); [ADR-0024](decisions/0024-duckdb-as-processing-engine.md); [ADR-0025](decisions/0025-sql-models-directed-by-python.md); [ADR-0047](decisions/0047-dbt-builds-and-audits-the-pipeline-sql.md); [ADR-0027](decisions/0027-modal-as-execution-platform.md); [ADR-0033](decisions/0033-data-published-by-redeploying-static-assets.md) |
| Lakehouse | Silver and gold tables, read by analysis and by the pipeline to prepare the page's files | Delta tables in the lakehouse bucket in R2; built by the pipeline | [ADR-0019](decisions/0019-own-lakehouse-on-cloudflare-r2.md); [ADR-0022](decisions/0022-delta-lake-for-silver-and-gold.md); [ADR-0023](decisions/0023-storage-security-baseline.md); [ADR-0033](decisions/0033-data-published-by-redeploying-static-assets.md) |
| Monitoring | Receives every component's log events, turns them into series, shows them in dashboards, alerts the owner and watches its own alerting | Grafana Cloud, configured as code with Terraform from `monitoring/`; a watchdog alert signals a check in Healthchecks.io | [ADR-0048](decisions/0048-grafana-cloud-as-monitoring-tool.md); [ADR-0053](decisions/0053-monitoring-reads-metrics-from-recording-rules.md); [ADR-0051](decisions/0051-monitoring-configuration-as-code.md); [d009 › D13](designs/d009-monitoring.md#d13-a-watchdog-outside-grafana-watches-its-alerting) |
| Visualization | Presents the data | Static web page with JavaScript that downloads prepared files | [d002 › R1, R2](designs/d002-requirements.md#requirements); [ADR-0032](decisions/0032-static-web-page-for-visualization.md) |

## 6. Runtime view

### 6.1 Capture pass

| Step | What happens | Source |
|---|---|---|
| 1 | A Cron Trigger starts the Worker every minute | [ADR-0011](decisions/0011-cloudflare-workers-r2-for-realtime-capture.md); [d004 › D3](designs/d004-bronze-data-capture.md#d3-feed-cadence) |
| 2 | The pass reads each source's last valid index from `state/`; a source without one fetches only its index in this pass | [d004 › D5, D8](designs/d004-bronze-data-capture.md#d5-hourly-index-refresh) |
| 3 | The Worker fetches the dynamic feeds of each source, asking for gzip, and stores each response unchanged in the bronze bucket, under the output contract's key; an existing key is never overwritten | [ADR-0006](decisions/0006-raw-layer-keeps-source-responses-untouched.md); [ADR-0012](decisions/0012-collectors-decoupled-by-output-contract.md); [d004 › D3](designs/d004-bronze-data-capture.md#d3-feed-cadence); [d004 › Write-once](designs/d004-bronze-data-capture.md#write-once) |
| 4 | At fixed minutes the pass makes at most one extra fetch: a source's index, refreshed hourly and kept in `state/` when valid, or a static feed, hourly or daily | [d004 › D4, D5](designs/d004-bronze-data-capture.md#d4-static-feeds-spread-across-passes) |
| 5 | At the heartbeat minute, the pass signals Healthchecks.io only if every dynamic feed of every source was stored | [d004 › D10](designs/d004-bronze-data-capture.md#d10-capture-heartbeat) |
| 6 | The pass writes its log object to `logs/` last, whatever happened before; a failure at any step is logged and does not stop the rest of the pass | [ADR-0036](decisions/0036-log-convention-across-components.md); [d004 › D8, D9](designs/d004-bronze-data-capture.md#d8-capture-failure-behaviour) |

```mermaid
flowchart TD
    cron([Cron trigger,<br>every minute]) --> read[Read each<br>source's last<br>valid index<br>from state/]
    read --> valid

    subgraph each [For each source]
        valid{Index in<br>state/?}
        valid -- no --> refresh[Fetch and store<br>its index;<br>if valid, update<br>state/]
        valid -- yes --> dyn[Fetch and store<br>its dynamic<br>feeds]
        dyn --> extra{Extra fetch<br>for this source<br>at this minute?}
        extra -- index --> refresh
        extra -- static feed --> stat[Fetch and store<br>the static feed]
        extra -- none --> next([Source done])
    end

    refresh --> hbmin
    stat --> hbmin
    next --> hbmin
    hbmin{Heartbeat<br>minute?}
    hbmin -- no --> log
    hbmin -- yes --> hb{Every dynamic<br>feed of every<br>source stored?}
    hb -- yes --> signal[Send the<br>heartbeat to<br>Healthchecks.io]
    hb -- no --> skip[No signal]
    signal --> log
    skip --> log
    log[Write the<br>pass's log<br>object to logs/]

    classDef decision fill:#f3f4f6,stroke:#6b7280,color:#111827
    classDef r2 fill:#dbeafe,stroke:#1d4ed8,color:#1e3a8a
    classDef source fill:#dcfce7,stroke:#15803d,color:#14532d
    classDef external fill:#f3e8ff,stroke:#7e22ce,color:#581c87
    class cron,valid,extra,next,hbmin,hb,skip decision
    class read,log r2
    class refresh,dyn,stat source
    class signal external
```

Colours show what each box touches: grey, no I/O; blue, R2 only; green, a source fetch stored in R2; purple, Healthchecks.io. [d004 › Architecture](designs/d004-bronze-data-capture.md#23-architecture).

### 6.2 Pipeline run

| Step | What happens | Source |
|---|---|---|
| 1 | Modal's `Cron` starts a container from the pinned image, with credentials as environment variables | [ADR-0027](decisions/0027-modal-as-execution-platform.md); [ADR-0028](decisions/0028-modal-cron-as-pipeline-scheduler.md); [ADR-0046](decisions/0046-functional-core-imperative-shell-for-the-pipeline.md) |
| 2 | The platform module calls the package's entry point, which signals the start to the monitor | [ADR-0046](decisions/0046-functional-core-imperative-shell-for-the-pipeline.md); [ADR-0031](decisions/0031-heartbeat-alerts-for-the-pipeline.md) |
| 3 | In the first run of a new code version, dbt builds the fixed dimensions and `plus_p_list` and the run overwrites them; a failure ends the run before any batch, and the next run tries again | [d016 › Storage of the new tables](designs/d016-station-stock-and-dimensions.md#storage-of-the-new-tables); [d016 › `run.py`](designs/d016-station-stock-and-dimensions.md#runpy) |
| 4 | The run takes the bronze objects no run has processed yet, oldest first, in batches of one feed bounded in objects and bytes, those of `station_information` before those of `station_status`, one after another until none is left or its time budget is spent, leaving the rest for the next run; a run never starts while another is running, and a batch whose processing fails stays pending for the next run: a failed batch of `station_information` skips the rest of its feed, one of `station_status` ends the batches and the run does not publish | [ADR-0045](decisions/0045-catch-up-in-bounded-batches.md); [d016 › Reading `station_information`](designs/d016-station-stock-and-dimensions.md#reading-station_information) |
| 5 | For each batch, Python invokes dbt, which builds the batch's SQL models over bronze on DuckDB in a scratch database and runs the runtime rules on them as data tests | [ADR-0024](decisions/0024-duckdb-as-processing-engine.md); [ADR-0025](decisions/0025-sql-models-directed-by-python.md); [ADR-0047](decisions/0047-dbt-builds-and-audits-the-pipeline-sql.md) |
| 6 | Each batch is audited before it publishes: a row that fails its column's schema is quarantined, a failed rule of severity warn is logged, and a batch that fails a rule of severity error publishes nothing and is set aside until a new code version is deployed; Python hands an audited batch to `deltalake`, which writes the lakehouse tables, `dim_station` before the counts that reference it and `station_stock` before the gold tables of each batch, `fct_system_capture` and `latest_station_count`, and then compacts what the batch left over their rule | [ADR-0042](decisions/0042-data-quality-classes-and-severity.md); [ADR-0045](decisions/0045-catch-up-in-bounded-batches.md); [ADR-0047](decisions/0047-dbt-builds-and-audits-the-pipeline-sql.md); [ADR-0052](decisions/0052-delta-maintenance-and-access-pattern.md); [d010 › Compaction](designs/d010-delta-maintenance-and-access.md#compaction); [d016 › `run.py`](designs/d016-station-stock-and-dimensions.md#runpy) |
| 7 | The one run a day that starts at the maintenance time, after its last batch, applies silver's retention, vacuums the removed data files and cleans the tables' logs; a failed task is logged and leaves the run's outcome, and the next day's maintenance does what it left | [ADR-0021](decisions/0021-retention-per-layer.md); [ADR-0052](decisions/0052-delta-maintenance-and-access-pattern.md); [d010 › Daily maintenance](designs/d010-delta-maintenance-and-access.md#daily-maintenance) |
| 8 | The runs that start from 05:00 to 05:45 local time compute `fct_daily_fleet` and `fct_episode` for each closed local day a system still misses, the oldest first, and record it in `computed_days`; a failed day stops only its table and system, and the next of the day's four attempts takes it: only a failure of the last one fails the run | [d016 › When gold is updated](designs/d016-station-stock-and-dimensions.md#when-gold-is-updated) |
| 9 | The run generates the page's prepared files from an explicit list, audits each against its JSON Schema, and deploys a new version on Workers Static Assets only if all pass, tagged with the run's code version; a failed audit or deployment keeps the last version and does not fail the run's data | [ADR-0033](decisions/0033-data-published-by-redeploying-static-assets.md); [ADR-0042](decisions/0042-data-quality-classes-and-severity.md); [d007 › #9](designs/d007-pipeline-design.md#22-decision-summary); [ADR-0044](decisions/0044-deployments-tagged-with-their-commit.md); [s013 › P8](spikes/s013-visualization-tool.md#55-production-inputs) |
| 10 | The run writes its events to stdout and uploads them to R2 as one object | [ADR-0036](decisions/0036-log-convention-across-components.md) |
| 11 | The run signals its result; on a failure signal, or if no signal arrives in time, the monitor emails the owner | [ADR-0031](decisions/0031-heartbeat-alerts-for-the-pipeline.md); [d002 › R23](designs/d002-requirements.md#requirements) |

## 7. Deployment view

- **Capture:** Cloudflare Workers with Cron Triggers, writing to the bronze bucket in R2. [ADR-0011](decisions/0011-cloudflare-workers-r2-for-realtime-capture.md); [ADR-0019](decisions/0019-own-lakehouse-on-cloudflare-r2.md).
- **Storage:** two R2 buckets: bronze, and lakehouse for silver and gold. [ADR-0019](decisions/0019-own-lakehouse-on-cloudflare-r2.md); [ADR-0023](decisions/0023-storage-security-baseline.md).
- **Processing:** Modal Functions on the Starter plan, in containers from a pinned image, started by Modal's `Cron`, reading bronze and writing the lakehouse bucket in R2. [ADR-0027](decisions/0027-modal-as-execution-platform.md); [ADR-0028](decisions/0028-modal-cron-as-pipeline-scheduler.md).
- **Monitoring:**
  - **Grafana Cloud:** on its Free tier, receives every component's log events, turns them into series with recording rules, shows them in dashboards, one of them shared read-only by a public link, and alerts the owner in its mobile app. [ADR-0048](decisions/0048-grafana-cloud-as-monitoring-tool.md); [ADR-0053](decisions/0053-monitoring-reads-metrics-from-recording-rules.md); [d012 › D18](designs/d012-metrics-based-monitoring.md#d18-dsh8-showcase-shows-the-portfolios-visitors-how-the-project-runs).
  - **Healthchecks.io:** on its free plan, outside the execution platform and the monitoring tool, receives the heartbeats and the watchdog's signals and emails the owner. [ADR-0031](decisions/0031-heartbeat-alerts-for-the-pipeline.md); [s018 › D7](spikes/s018-monitoring-tool.md#d7-the-heartbeat-stays-on-healthchecksio).
  - **Configuration:** Grafana's configuration is declared in `monitoring/` and applied by the owner from the owner's machine, with Terraform's state kept locally and ignored by Git. [ADR-0051](decisions/0051-monitoring-configuration-as-code.md).
  - **Watchdog:** an alert that always fires and signals a Healthchecks.io check every few minutes, so a silent Grafana reaches the owner. [d009 › D13](designs/d009-monitoring.md#d13-a-watchdog-outside-grafana-watches-its-alerting).
- **Visualization:** Cloudflare Workers Static Assets serves the page and its prepared files; at each refresh the pipeline deploys a new version. [ADR-0033](decisions/0033-data-published-by-redeploying-static-assets.md).
- **Pipeline documentation:** GitHub Pages serves the pipeline's dbt docs as a public site; a GitHub Actions workflow generates and publishes it on every merge to `main`, and GitHub records the commit of each publication. [ADR-0055](decisions/0055-dbt-docs-published-on-github-pages.md); [d015 › Publishing workflow](designs/d015-dbt-docs-site.md#publishing-workflow).

## 8. Cross-cutting concepts

- **Time:** every stored timestamp, file name and partition is in UTC; fact rows also carry local calendar keys in Europe/Madrid, so the model groups by local day and hour. [ADR-0041](decisions/0041-utc-timestamps-local-calendar-keys.md); [d002 › R12](designs/d002-requirements.md#requirements).
- **Test data:** real source responses trimmed by a committed script, plus hand-written edge cases. [ADR-0037](decisions/0037-test-fixtures-per-component.md).
- **Pipeline code architecture:** a functional core with an imperative shell, with the Dependency Rule, Humble Object and Twelve-Factor configuration; eight rules, five of them checked in CI; a driven port only where external I/O must happen mid-flow. [ADR-0046](decisions/0046-functional-core-imperative-shell-for-the-pipeline.md).
- **Logs:** one convention for every component: JSON Lines, one object per run, and common fields that include the component and its deployed version; capture's logs stay in bronze under the lock, the pipeline's in R2 for 30 days; R2 is the record, and each component also sends its events to the monitoring tool over OTLP/HTTP with JSON. [ADR-0036](decisions/0036-log-convention-across-components.md); [ADR-0049](decisions/0049-log-events-copied-to-monitoring-over-otlp.md).
- **Event registry:** one file in `contracts/`, owned by no component, lists every event of every component with its levels, fields, whether it needs an action from the owner and the alerts that read it; a JSON Schema fixes its shape, capture and the pipeline check that every event they write is registered, and Terraform builds from it each alert's link to the events it counts. It is reference data, so it has no test vectors. [d009 › Observability catalog](designs/d009-monitoring.md#observability-catalog); [ADR-0050](decisions/0050-contract-tests-by-contract-kind-with-native-schemas.md); [d012 › #7](designs/d012-metrics-based-monitoring.md#22-decision-summary).
- **Monitoring signals:** recording rules count each component's events and measure their numeric fields every interval; alerts and dashboards read only those series, never the logs, which the owner opens from a notification's link. [ADR-0053](decisions/0053-monitoring-reads-metrics-from-recording-rules.md).
- **Lineage:** at four levels: tables and columns in the model's bus matrix, worksheets and source field dictionary; runs in their log events; rows by the run ID and code version each silver and gold row carries, and by the bronze object a silver row's system, feed and capture instant identify. The dbt docs site shows the lineage of the tables as a graph, from bronze to the published file. [ADR-0043](decisions/0043-lineage-at-four-levels.md); [ADR-0055](decisions/0055-dbt-docs-published-on-github-pages.md); [d015 › D1](designs/d015-dbt-docs-site.md#d1-the-lineage-graph-runs-unbroken-from-bronze-to-the-published-file).
- **Data quality:** four classes, each verified its own way: transformation specs by tests in CI, runtime rules by dbt data tests in every run, quality indicators by gold tables or observability, documentation by inspection; a column's schema is checked in every run and a row that fails it is quarantined; a rule on the pipeline's own logic fails with severity error and its batch publishes nothing (Write-Audit-Publish), a rule on a provider's data fails with severity warn and the run publishes. The rules and indicators live in the [quality catalog](data-quality.md). [ADR-0042](decisions/0042-data-quality-classes-and-severity.md); [d007 › #1](designs/d007-pipeline-design.md#22-decision-summary); [ADR-0047](decisions/0047-dbt-builds-and-audits-the-pipeline-sql.md).
- **Pipeline alerts:** a heartbeat to a monitor outside the platform and the monitoring tool detects a run that fails, is killed or never starts. [ADR-0031](decisions/0031-heartbeat-alerts-for-the-pipeline.md); [s018 › D7](spikes/s018-monitoring-tool.md#d7-the-heartbeat-stays-on-healthchecksio).
- **Quality alerts:** failed runtime rules of either severity and quality indicators off target reach the owner through the monitoring tool; indicators arrive in the pipeline's events, and the age of the published files is measured from outside by a synthetic check. [ADR-0048](decisions/0048-grafana-cloud-as-monitoring-tool.md); [s018 › D6](spikes/s018-monitoring-tool.md#d6-quality-indicators-reach-the-tool-by-push); [d007 › D4](designs/d007-pipeline-design.md#d4-data-quality-in-four-classes).
- **Versions and dependencies:** runtimes pinned in each component's native version file; dependencies locked per component. [ADR-0016](decisions/0016-runtime-versions-pinned-per-component.md); [ADR-0017](decisions/0017-dependencies-locked-per-component.md).
- **Deployments:** every production deployment is tagged with the commit it deploys, by its component's deploy script, which deploys only a clean working tree at the latest commit of `main`; the page is tagged with the code version of the run that deploys it. Capture's script also refuses unless its credentials are set and its active deployment is a single version, waits for the first pass of the new version and checks that pass's log and objects in bronze; when the check fails it rolls back to the previous version, and when it cannot confirm which version is active it prints the command to roll back by hand. [ADR-0044](decisions/0044-deployments-tagged-with-their-commit.md); [d013 › D1](designs/d013-capture-deploy-script.md#d1-deploy-script-verified-by-the-first-pass).
- **Delta tables:** each pipeline table is opened once per run, partitioned by the range its readers filter by, read and merged only within that range, compacted inside the run without merging files within a range a reader prunes by, and vacuumed within its history in a daily maintenance; each table's settings live in one module, and the [lakehouse catalog](lakehouse.md) explains them per table. [ADR-0052](decisions/0052-delta-maintenance-and-access-pattern.md); [d010 › Table settings and catalog](designs/d010-delta-maintenance-and-access.md#table-settings-and-catalog).
- **Retention:** bronze and gold kept indefinitely; silver in a rolling window covering the longest gold window (§1.1); Delta tables keep 7 days of history. [ADR-0021](decisions/0021-retention-per-layer.md).
- **Storage security:** one token per component with least privilege; bronze in its own bucket, read-only for the pipeline; append-only bronze prefixes under a bucket lock; buckets private; the Admin token held by the owner, who queries the lakehouse from their own computer with a separate read-only token. [ADR-0023](decisions/0023-storage-security-baseline.md); [ADR-0056](decisions/0056-owner-read-only-lakehouse-access.md); [d002 › R15–R18](designs/d002-requirements.md#requirements).
- **Pipeline security:** two-factor authentication on the accounts that can deploy or run the pipeline; credentials only from the platform's secret store; deployed only from a commit on `main`; no inbound endpoint; runs stop when the platform's spend reaches its limit. [d002 › R24–R28](designs/d002-requirements.md#requirements).
- **Visualization security:** its own deployment token, limited to what publishing needs; two-factor authentication on the accounts that can publish; only the files on an explicit list are published; code loaded only from the page's own address, with pinned dependencies; feed data displayed as text, never as HTML. [d002 › R30–R34](designs/d002-requirements.md#requirements).
- **dbt docs site security:** generated only in CI, from the test fixtures and with no secrets, by a job with read-only permission and locked dependencies; published by a separate job that runs no code of the project, and only from `main`; dbt's telemetry stays off, so the page loads no third party's tracking script. [ADR-0055](decisions/0055-dbt-docs-published-on-github-pages.md); [d015 › D13](designs/d015-dbt-docs-site.md#d13-security-threats-of-the-site).
- **Monitoring security:** two-factor authentication on the monitoring account, with the owner as its only user; one write token per emitter, limited to sending logs and kept in the platform's secret store; one public dashboard, shared read-only, of saved panels over series with a fixed 24 h range and no logs; a read-only Cloudflare token for Account Analytics, limited to the project's account, kept in the data source's secure fields and sent to `api.cloudflare.com` only; no payment method, so the free tier cannot bill. [s018 › D8](spikes/s018-monitoring-tool.md#d8-monitoring-tool-security-threats); [d012 › D24](designs/d012-metrics-based-monitoring.md#d24-security-of-the-shared-dashboard-the-cloudflare-token-and-the-deploy-script).

## 9. Architecture decisions

Decisions in force are the ADRs in [decisions/](decisions/); retired ones are in `decisions/archive/`. Open decisions are tasks in [GitHub Issues](https://github.com/markciano/bikesharing/issues), with `blocked-by` showing their order.

## 10. Quality requirements

Quality scenarios that make the goals in §1.2 measurable, grouped by goal in its priority order, then the cost constraint of §2. The data quality rules and indicators, with their targets, are in the [quality catalog](data-quality.md).

### 10.1 Currentness

| ID | Stimulus | Response | Source |
|---|---|---|---|
| QS1 | Normal operation | Station status (Q1) is shown no more than one pipeline cadence plus one run after capture: a 15-minute cadence, lowered to no less than 10 min when measured runs fit Modal's monthly credit | [d002 › R3](designs/d002-requirements.md#requirements); [d007 › D3](designs/d007-pipeline-design.md#d3-continuous-mode-with-a-15-minute-cadence) |
| QS2 | A feed stops updating | The visualization shows the age of the latest data instead of presenting it as current | [d002 › R7](designs/d002-requirements.md#requirements) |

### 10.2 Recoverability

| ID | Stimulus | Response | Source |
|---|---|---|---|
| QS6 | Processing resumes after a stop | All data captured since the last run is processed, at each question's grain | [d002 › R11](designs/d002-requirements.md#requirements) |
| QS7 | Silver or gold must be rebuilt | They are rebuilt from bronze | [d002 › R13](designs/d002-requirements.md#requirements) |

### 10.3 Confidentiality and integrity

| ID | Quality | Stimulus | Response | Source |
|---|---|---|---|---|
| QS9 | Confidentiality | A component's token leaks | It reaches only that component's buckets and access | [d002 › R15](designs/d002-requirements.md#requirements) |
| QS10 | Integrity | A locked bronze object is deleted or overwritten | The store refuses it | [d002 › R16](designs/d002-requirements.md#requirements) |
| QS11 | Integrity | The pipeline writes to bronze | The store refuses it | [d002 › R17](designs/d002-requirements.md#requirements) |
| QS12 | Confidentiality | Data is requested without credentials | It is denied, except what the visualization publishes | [d002 › R18](designs/d002-requirements.md#requirements) |
| QS13 | Integrity | Captured data holds text that looks like SQL | It is handled as a value and never executed | [d002 › R19](designs/d002-requirements.md#requirements) |
| QS14 | Integrity | The pipeline starts a run | It uses only pinned code installed ahead of the run, with no downloads | [d002 › R20](designs/d002-requirements.md#requirements) |
| QS15 | Integrity | A history archive exceeds the size limit or holds a path outside its folder | It is rejected, the gap is recorded and the other months keep loading | [d002 › R21](designs/d002-requirements.md#requirements) |
| QS16 | Confidentiality | A pipeline run writes logs and engine files | They hold no storage credentials | [d002 › R22](designs/d002-requirements.md#requirements) |

### 10.4 Completeness

| ID | Stimulus | Response | Source |
|---|---|---|---|
| QS3 | The capture is interrupted | The owner is alerted | [d002 › R8](designs/d002-requirements.md#requirements) |
| QS4 | A monthly archive is missing or has gaps | The gap is recorded and the other months keep loading | [d002 › R9](designs/d002-requirements.md#requirements) |
| QS5 | Data is missing for a period | The gap is attributed to the platform's own capture or to the provider's feed | [d002 › R14](designs/d002-requirements.md#requirements) |
| QS18 | Normal operation | Each dynamic feed has a clean capture in at least 99.5% of the minutes of each month | [d004 › D6](designs/d004-bronze-data-capture.md#d6-capture-completeness-target) |

### 10.5 Cost

| ID | Stimulus | Response | Source |
|---|---|---|---|
| QS8 | The monthly cost is forecast to exceed €10 | The owner is alerted | [d002 › R10](designs/d002-requirements.md#requirements) |
| QS17 | A pipeline run fails or exceeds its time limit | It stops after a limited number of retries and the owner is alerted | [d002 › R23](designs/d002-requirements.md#requirements) |

## 11. Risks and technical debt

- **Unexpected R2 bill:** R2 bills storage and operations, and the cost model is estimated, not measured; how often the pipeline commits weighs on operations. Mitigated by the cost alert (QS8) and the recalibration with R2's metrics in production (T060.1). [ADR-0019](decisions/0019-own-lakehouse-on-cloudflare-r2.md); [s010 › Not verified](spikes/s010-storage-table-format.md#not-verified).
- **One vendor:** storage, capture and visualization all depend on Cloudflare. [ADR-0019](decisions/0019-own-lakehouse-on-cloudflare-r2.md); [ADR-0033](decisions/0033-data-published-by-redeploying-static-assets.md).
- **Delta concurrency limits (low):** with no managed service coordinating commits, conflicting MERGEs are not resolved automatically, and concurrent table creation or schema merge can race; unlikely here, since tables are created and schemas changed rarely. The pipeline design handles them. [s010 › D4](spikes/s010-storage-table-format.md#decisions-to-record).
- **Engine not exercised on real volumes:** the hand-off from DuckDB to `deltalake` and its memory use rest on documentation; T060.1 checks both, with Polars as the fallback. [ADR-0024](decisions/0024-duckdb-as-processing-engine.md); [s011 › Not verified](spikes/s011-engine-pipeline-language.md#23-not-verified).
- **Dependence on Modal's credit:** without the monthly credit, or with runs longer than estimated, the pipeline's platform cost exceeds its share; run time is not measured until T060.1, and Oracle Cloud Always Free is the fallback. [ADR-0027](decisions/0027-modal-as-execution-platform.md).
- **Deployments not confirmed by Cloudflare:** publishing relies on 4,300–8,600 deployments a month being accepted and on a token limited to one Worker being able to upload assets, and no page confirms either. If they fail, the page stays up with its last data and shows its age; the fallbacks are a Worker with the Cache API in front of private R2, and a separate Cloudflare account for the page. [ADR-0033](decisions/0033-data-published-by-redeploying-static-assets.md); [s013 › Not verified](spikes/s013-visualization-tool.md#54-not-verified).
- **Cadence not measured:** the 15-minute cadence rests on an estimated run time; T060.1 measures the runs and lowers it to 10 min if Modal's monthly credit covers them. [d007 › D3](designs/d007-pipeline-design.md#d3-continuous-mode-with-a-15-minute-cadence); [s012 › D1](spikes/s012-execution-target.md#d1-execution-platform).
- **Undocumented Worker behaviour:** capture relies on `encodeResponseBody: 'manual'` and on the Free plan's CPU enforcement, neither documented. [ADR-0011](decisions/0011-cloudflare-workers-r2-for-realtime-capture.md).

## 12. Glossary

| Term | Meaning | Source |
|---|---|---|
| Bronze, silver, gold | Medallion layers: data as captured; cleaned and conformed common model; tables modelled for the guiding questions | [ADR-0018](decisions/0018-medallion-architecture.md) |
| Bucket lock | An R2 rule that blocks delete and overwrite of the objects under a prefix | [ADR-0023](decisions/0023-storage-security-baseline.md) |
| Empty or full episode | A continuous period in which a station has no bikes, or no free docks | [d002 › Q3](designs/d002-requirements.md#guiding-questions) |
| Estimated trips | Trips inferred from movements; a lower bound, since changes that cancel out between two snapshots are not seen | [d002 › Q4](designs/d002-requirements.md#guiding-questions) |
| Frozen station | A station whose reported status stops changing while its feed keeps updating | [d002 › Q2](designs/d002-requirements.md#guiding-questions) |
| Guiding question | One of the questions Q1–Q8 the platform is sized to answer (§1.1) | [d002 › Guiding questions](designs/d002-requirements.md#guiding-questions) |
| Lakehouse | Silver and gold, stored as Delta tables in their own R2 bucket | [ADR-0019](decisions/0019-own-lakehouse-on-cloudflare-r2.md); [ADR-0022](decisions/0022-delta-lake-for-silver-and-gold.md) |
| Movement | A pick-up or return derived from two consecutive snapshots of a station | [d002 › Guiding questions](designs/d002-requirements.md#guiding-questions) |
| Recording rule | A query that Grafana evaluates on a schedule over a component's log events, writing each result as a point of a series | [ADR-0053](decisions/0053-monitoring-reads-metrics-from-recording-rules.md) |
| Series | A metric with one combination of labels, holding one value per evaluation; what alerts and dashboards read | [ADR-0053](decisions/0053-monitoring-reads-metrics-from-recording-rules.md) |
| Service | One of the two bike sharing systems: AMBici or Bicing | [ADR-0002](decisions/0002-data-sources-ambici-and-bicing.md) |
| Shared dashboard | A dashboard that anyone with its public link can view, read-only, with no login | [d012 › D18](designs/d012-metrics-based-monitoring.md#d18-dsh8-showcase-shows-the-portfolios-visitors-how-the-project-runs) |
| Snapshot | One capture of a station's status (bikes by type, docks available): a periodic stock count | [d002 › Guiding questions](designs/d002-requirements.md#guiding-questions) |
| SQL model | A `.sql` file holding one transformation, a dbt model that the engine executes | [ADR-0025](decisions/0025-sql-models-directed-by-python.md); [ADR-0047](decisions/0047-dbt-builds-and-audits-the-pipeline-sql.md) |
