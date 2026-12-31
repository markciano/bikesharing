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
| The web page credits the data publishers | Legal | The licence of Bicing's historical data requires it. The other data does not, but it is credited too, as good practice |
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

The web page is static: visitors download files that the pipeline has already prepared. There is no server to maintain, and no visit touches the lakehouse, which stays private. Its code is written by hand, without a framework, and an open-source library, MapLibre, draws the map in the visitor's browser. The reasons are in [ADR-0032](decisions/0032-static-web-page-for-visualization.md) for the static page, [ADR-0058](decisions/0058-web-page-written-by-hand-without-framework.md) for its code and [ADR-0059](decisions/0059-maplibre-as-map-library.md) for the map.

TODO(T041): build the web page. Until then, only the prepared files are published.

## 5. Building block view

The platform has five parts, plus the web page that will show the results. This section says what each one is responsible for. Section 6 shows them at work, and section 7 says where each one runs.

```mermaid
flowchart LR
    capture[Capture] --> bronze[(Bronze)]
    bronze --> pipeline[Pipeline]
    pipeline -- writes --> lakehouse[(Lakehouse)]
    lakehouse -- reads --> pipeline
    pipeline --> page[Web page]
    capture -. events .-> monitoring[Monitoring]
    pipeline -. events .-> monitoring

    classDef component fill:#dbeafe,stroke:#1d4ed8,color:#1e3a8a
    classDef storage fill:#dcfce7,stroke:#15803d,color:#14532d
    classDef watch fill:#f3e8ff,stroke:#7e22ce,color:#581c87
    class capture,pipeline,page component
    class bronze,lakehouse storage
    class monitoring watch
```

| Part | What it does | Built with |
|---|---|---|
| Capture | Asks the sources for their data and saves each response in bronze | Cloudflare Workers |
| Bronze | Holds the captured files, exactly as they arrived | Files in R2 |
| Pipeline | Turns the captured files into tables and prepares the files that the web page reads | Python, dbt and DuckDB, on Modal |
| Lakehouse | Holds the silver and gold tables, for analysis and for the pipeline itself | Delta Lake tables in R2 |
| Monitoring | Receives the events of the other parts, shows them in dashboards and alerts the owner | Grafana Cloud and Healthchecks.io |
| Web page | Shows the results to the public. TODO(T041): build it | Static files on Cloudflare |

## 6. Runtime view

Two processes keep the data up to date. The capture runs every minute and saves the live data. The pipeline runs every 15 minutes and turns what was captured into tables.

### 6.1 Capture pass

Each execution of the capture is called a pass. The full design is in [d004 › Architecture](designs/d004-bronze-data-capture.md#23-architecture).

1. **Start.** Cloudflare starts a pass every minute.
2. **Find the feeds.** Each source publishes an index with the address of its feeds. The pass uses the last valid copy it saved.
3. **Save the live data.** The pass asks each source for the feeds that change all the time and saves each response in bronze. It never overwrites a file.
4. **Save one extra feed, at certain minutes.** The index and the feeds that rarely change are spread over the hour and the day, so that a pass never has much to do.
5. **Signal that all is well.** At certain minutes, the pass signals Healthchecks.io, but only if it saved all the live data. If the signals stop, the owner receives an alert.
6. **Save the log.** This is always the last step, whatever happened before.

A failure in one step is logged and does not stop the rest of the pass.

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

Colours show what each box touches: grey, nothing outside the pass; blue, R2 only; green, a source, with the response saved in R2; purple, Healthchecks.io.

### 6.2 Pipeline run

A run takes what the capture has saved since the last one and brings the tables and the published files up to date. Two runs never overlap. The reasons for working in batches are in [ADR-0045](decisions/0045-catch-up-in-bounded-batches.md), and those for the daily tasks are in [d010](designs/d010-delta-maintenance-and-access.md#daily-maintenance) and [d016](designs/d016-station-stock-and-dimensions.md#when-gold-is-updated).

```mermaid
flowchart LR
    start([Start]) --> batches[Process<br>new data]
    batches --> daily[Daily tasks,<br>once a day]
    daily --> publish[Publish the<br>page's files]
    publish --> report([Report<br>the result])

    classDef step fill:#dbeafe,stroke:#1d4ed8,color:#1e3a8a
    classDef edge fill:#f3f4f6,stroke:#6b7280,color:#111827
    class batches,daily,publish step
    class start,report edge
```

1. **Start.** Modal starts a run every 15 minutes.
2. **Process new data.** The run takes the captured files that no run has processed yet, oldest first, in small groups called batches. Each batch is transformed, checked and only then written to the lakehouse. If there is too much data for one run, the next one continues.
3. **Daily tasks.** Early in the morning, one run cleans up the tables, and a later one calculates the figures of the day that has just ended.
4. **Publish the page's files.** The run prepares the files that the web page reads, checks them and publishes them.
5. **Report the result.** The run saves its log and signals to Healthchecks.io whether it went well.

#### When something fails

Trying a batch again is always safe: it adds only the rows that are still missing. What happens after a failure depends on what failed:

| What fails | What happens |
|---|---|
| A batch has an error or breaks a serious quality rule | The run counts as failed, and the next one tries the batch again |
| The batch that fails holds station counts | The run also stops processing batches, and the page keeps its last version |
| A daily task | The failure is logged, and a later run tries the task again |
| The check or the publication of the page's files | The run counts as failed, and the page keeps its last version |
| The whole run, or it never starts | The owner receives an email |

TODO(T060.5): set failed batches and rows aside. Until then, a batch that always fails is tried again in every run.

## 7. Deployment view

This section says where each part runs and how a new version reaches production. Every part runs on a managed service. The reasons are in [ADR-0033](decisions/0033-data-published-by-redeploying-static-assets.md) for the page's files, [ADR-0051](decisions/0051-monitoring-configuration-as-code.md) for monitoring and [ADR-0055](decisions/0055-dbt-docs-published-on-github-pages.md) for the pipeline's documentation.

| Part | Where it runs | How a new version is deployed |
|---|---|---|
| Capture | Cloudflare Workers | The owner runs its deploy script |
| Bronze and lakehouse | Two separate R2 buckets | Not applicable: they only hold data |
| Pipeline | Modal, in Europe | The owner runs its deploy script |
| Page's files | Cloudflare Workers Static Assets | Each pipeline run publishes them |
| Dashboards and alerts | Grafana Cloud | The owner applies the configuration in `monitoring/` with Terraform |
| Pipeline's documentation | GitHub Pages, as a public site | GitHub Actions publishes it on every merge to `main` |

**Healthchecks.io** watches from outside the other services, so that a failure of one of them cannot go unnoticed. It expects regular signals from the capture, the pipeline and Grafana, and emails the owner when they stop.

## 8. Cross-cutting concepts

Some rules apply to several parts of the platform at once, so they are explained here only once. They follow the path of the data: how it is stored, checked and watched, how the code reaches production, and how everything is protected.

### 8.1 Data and storage

These rules say how the data is dated, how long it is kept, and how any figure can be traced back to its origin.

#### Time

Every stored date and time is in UTC, so there is no doubt when the clocks change. The tables also carry the local date and hour in Barcelona, because people move by local time. The reasons are in [ADR-0041](decisions/0041-utc-timestamps-local-calendar-keys.md).

#### Retention

The reasons for how long each kind of data is kept are in [ADR-0021](decisions/0021-retention-per-layer.md).

| Data | How long it is kept |
|---|---|
| Bronze | Forever |
| Silver | The last 12 months, the longest period that the questions of §1.1 need |
| Gold | Forever |
| Earlier versions of the silver and gold tables | 7 days |

#### Delta tables

The tables grow every day, but a run should not take longer because of it. Each table is therefore divided by date, and a run reads only the part it needs. The pipeline also joins small files together and deletes the ones no longer in use. The reasons are in [ADR-0052](decisions/0052-delta-maintenance-and-access-pattern.md).

The [lakehouse catalog](lakehouse.md) describes each table and its settings.

#### Lineage

Lineage is the ability to follow a figure back to the data it came from. The reasons for how it is kept are in [ADR-0043](decisions/0043-lineage-at-four-levels.md).

- **Tables and columns:** the [data model](data-model.md) says which source field each column comes from. The pipeline's documentation site shows the path as a graph.
- **Runs:** each run logs what it did.
- **Rows:** each silver and gold row carries the run and the code version that wrote it. A silver row also identifies the captured file it came from.

### 8.2 Data quality

The data is checked before it is published, not after. The pipeline builds each batch in a temporary database, checks it there, and writes it to the lakehouse only if it passes. This pattern is called Write-Audit-Publish. The reasons are in [ADR-0042](decisions/0042-data-quality-classes-and-severity.md).

What happens when a check fails depends on whose problem it is:

- **An error of the pipeline** stops the batch, because its results would be wrong.
- **An error in a provider's data** gives a warning and the batch goes on, because the platform cannot correct the source.

Some aspects of quality are measured over time instead, such as how complete each month's capture is. The [quality catalog](data-quality.md) lists every rule and every measure.

### 8.3 Observability

Observability lets the owner know what the platform is doing without looking inside it. Every part follows the same path, from an event in a log to an alert on the owner's phone. The [observability document](observability.md) explains it in full.

#### Logs and events

The capture and the pipeline write their logs in the same format, as a list of events. Each event says which component wrote it and which version was running. The logs are saved in R2, which is the official record, and a copy goes to Grafana. The reasons are in [ADR-0036](decisions/0036-log-convention-across-components.md) and [ADR-0049](decisions/0049-log-events-copied-to-monitoring-over-otlp.md).

One file in `contracts/` lists every event that exists and what it contains. The tests fail if a component writes an event that is not on the list.

#### Metrics

Grafana turns the events into figures at regular intervals, such as how many captures failed. Dashboards and alerts read those figures and not the logs, because the free plan limits how much can be read from the logs each month. The reasons are in [ADR-0053](decisions/0053-monitoring-reads-metrics-from-recording-rules.md).

#### Alerts

The owner is alerted in two independent ways, so that a failure of one does not hide a problem. The reasons are in [ADR-0048](decisions/0048-grafana-cloud-as-monitoring-tool.md) and [ADR-0031](decisions/0031-heartbeat-alerts-for-the-pipeline.md).

- **Grafana warns when something goes wrong:** a failed capture, a broken quality rule or published files that are too old.
- **Healthchecks.io warns when something goes silent:** it expects regular signals from the capture, the pipeline and Grafana itself, and emails the owner if they stop.

### 8.4 Code and deployment

These rules make each version of the code repeatable: the same code gives the same result on any machine, and it is always known which version is running.

#### Test data

The tests use real responses from the sources, cut down to a small size, and some cases written by hand for unusual situations. No test needs the network. The reasons are in [ADR-0037](decisions/0037-test-fixtures-per-component.md), and the [testing strategy](testing-strategy.md) explains how each component is tested.

#### Versions and dependencies

Each component fixes the exact version of its language and of every library it uses. An update is therefore always a deliberate change. The reasons are in [ADR-0016](decisions/0016-runtime-versions-pinned-per-component.md), [ADR-0017](decisions/0017-dependencies-locked-per-component.md) and [ADR-0057](decisions/0057-dependency-updates-with-dependabot.md).

**Dependabot**, GitHub's update service, looks for new versions of the libraries and proposes each update as a pull request. The tests run on it, and the owner decides whether to merge it. There are two kinds:

- **Security updates** arrive as soon as a known vulnerability has a fix.
- **Routine updates** arrive once a month, grouped by component. They include only versions that are at least 7 days old, in case a new one turns out to be faulty or malicious.

The versions of the languages and the dbt packages are updated by hand.

#### Deployments

The capture, the pipeline and the monitoring each have a deploy script, which accepts only the latest code on `main`. Every deployment is tagged with its commit, so a problem can be traced to the exact code that was running. The reasons are in [ADR-0044](decisions/0044-deployments-tagged-with-their-commit.md).

The capture's script takes extra care, because a minute that is not captured cannot be recovered. It checks the first pass of the new version and goes back to the previous one if something is wrong.

### 8.5 Security

The data is public, so the main concern is not keeping it secret. What matters is not losing it, not letting anyone take control of the services, and not harming the visitors of the web page. The protections are defined as requirements in [d002 › Requirements](designs/d002-requirements.md#requirements), and those of the storage are explained in [ADR-0023](decisions/0023-storage-security-baseline.md) and [ADR-0056](decisions/0056-owner-read-only-lakehouse-access.md).

These are the most relevant threats, chosen because they could really happen here and would do serious harm:

| Threat | Where | Protection |
|---|---|---|
| The captured data is deleted or changed, and cannot be captured again | Bronze | R2 refuses to delete or overwrite it, and the pipeline can only read it |
| The credential of a component leaks | All the components | Each credential gives access only to what its component needs, and is never kept in the code |
| Someone gets into an account that can deploy or publish | Cloudflare, Modal, GitHub and Grafana | Two-factor authentication |
| Malicious code arrives inside a library | All the components | The versions are fixed, and the pipeline downloads nothing while it runs |
| A source sends malicious text in its data | Pipeline and web page | The text is always treated as data. The pipeline never runs it as SQL, and the web page must never show it as HTML |
| Something private is published by mistake | Page's files, public dashboard and documentation site | Only the files on a fixed list are published. The public dashboard shows no logs, and the documentation is generated without any credential |

TODO(T073): link the full catalog of threats. Until then, each design lists its own.

## 9. Architecture decisions

Each important decision has its own short document, called an ADR (architecture decision record). It explains the problem, the options that were compared and the reason for the choice. The ADRs in force are in [decisions/](decisions/), and the ones that no longer apply are in `decisions/archive/`.

## 10. Quality requirements

The quality goals of §1.2 are only useful if they can be checked. Each quality scenario (QS) below describes a situation and what the platform must do in it. They follow the order of the goals, and end with the cost limit of §2. The requirements are defined in [d002 › Requirements](designs/d002-requirements.md#requirements).

The checks on the data itself are in the [quality catalog](data-quality.md).

### 10.1 Currentness

The visitor must see recent data, or know how old it is.

| ID | Situation | What the platform must do | Requirement |
|---|---|---|---|
| QS1 | Normal operation | Show the status of a station at most 15 minutes, plus the time of one run, after it was captured | R3 |
| QS2 | A feed stops updating | Show the age of the latest data on the web page, instead of presenting it as current | R7 |

### 10.2 Recoverability

A stop or a mistake must not lose data.

| ID | Situation | What the platform must do | Requirement |
|---|---|---|---|
| QS6 | The pipeline starts again after a stop | Process everything captured since the last run, with no loss of detail | R11 |
| QS7 | The silver or gold tables must be rebuilt | Rebuild them from bronze | R13 |

### 10.3 Confidentiality and integrity

These scenarios check the protections against the threats of [§8.5](#85-security), among others.

| ID | Quality | Situation | What the platform must do | Requirement |
|---|---|---|---|---|
| QS9 | Confidentiality | The credential of a component leaks | Limit it to the data and access of that component | R15 |
| QS10 | Integrity | Someone tries to delete or overwrite a protected file in bronze | Refuse it | R16 |
| QS11 | Integrity | The pipeline tries to write to bronze | Refuse it | R17 |
| QS12 | Confidentiality | Someone asks for data without a credential | Refuse it, except for what the web page publishes | R18 |
| QS13 | Integrity | The captured data holds text that looks like SQL | Treat it as text and never run it | R19 |
| QS14 | Integrity | A pipeline run starts | Use only code of a fixed version, installed beforehand, and download nothing | R20 |
| QS15 | Integrity | A history archive is too large, or tries to write outside its folder | Reject it, record the gap and keep loading the other months | R21 |
| QS16 | Confidentiality | The pipeline writes logs and temporary files | Leave no storage credential in them | R22 |

### 10.4 Completeness

Every gap in the data must be known, and so must its cause. The reasons for the 99.5% target are in [d004 › D6](designs/d004-bronze-data-capture.md#d6-capture-completeness-target).

| ID | Situation | What the platform must do | Requirement |
|---|---|---|---|
| QS3 | The capture stops | Alert the owner | R8 |
| QS4 | A monthly archive is missing or has gaps | Record the gap and keep loading the other months | R9 |
| QS5 | Data is missing for a period | Say whether the cause was the platform's own capture or the provider | R14 |
| QS18 | Normal operation | Capture each live feed correctly in at least 99.5% of the minutes of each month | |

### 10.5 Cost

The platform must stay within its budget, even when something goes wrong. As a last barrier, Modal has a spending limit and stops the pipeline when it is reached.

| ID | Situation | What the platform must do | Requirement |
|---|---|---|---|
| QS8 | The cost of the month is forecast to exceed €10 | Alert the owner | R10 |
| QS17 | A pipeline run fails or takes too long | Stop it after a limited number of retries and alert the owner | R23 |

## 11. Risks

These are the problems that could still affect the platform. They are known and accepted, because removing them would cost more than it is worth in a project of this size. The reasons for relying on Cloudflare are in [ADR-0011](decisions/0011-cloudflare-workers-r2-for-realtime-capture.md) and [ADR-0019](decisions/0019-own-lakehouse-on-cloudflare-r2.md).

| Risk | What would happen | What reduces it |
|---|---|---|
| The capture stops | The live data of those minutes is lost for good, because AMBici publishes no history | The owner is alerted when the capture stops |
| Cloudflare fails or closes the account | The capture, the storage and the web page depend on it, so all of them would stop at once | The files use open formats, so they can be moved to another provider |
| A free plan changes its conditions | Cloudflare, Modal or Grafana could start to cost money, or offer less | The ADR of each tool names the alternatives that were compared |
| Cloudflare changes something it does not document | The capture relies on two such behaviours: how a response is kept compressed, and how strictly the CPU limit of the free plan is applied | The capture detects a response that is not compressed, compresses it and logs it |

## 12. Glossary

These are the terms with a particular meaning in this project, used here and in the other documents.

| Term | Meaning |
|---|---|
| ADR | Architecture decision record: a short document that explains one decision, the options compared and the reason for the choice |
| Batch | A small group of captured files that the pipeline processes, checks and writes together |
| Bronze, silver, gold | The three layers of the data: as captured; cleaned and in one common model; prepared to answer the guiding questions |
| Dock | The place at a station where a bike is parked. A free dock can receive a bike |
| Empty or full episode | A continuous period in which a station has no bikes, or no free docks |
| Estimated trips | Trips calculated from the movements. The real number can be higher, because a bike that leaves and another that arrives between two snapshots cancel out |
| Feed | A file that a service publishes and updates, such as the current status of its stations |
| Frozen station | A station whose reported status stops changing while its feed keeps updating |
| GBFS | General Bikeshare Feed Specification: the open standard that both services use to publish their live data |
| Guiding question | One of the questions Q1–Q8 that the platform exists to answer (§1.1) |
| Heartbeat | A regular signal that says a process is working. Its absence raises an alert |
| Lakehouse | The silver and gold tables, stored as files in R2 that can be used like the tables of a database |
| Lineage | The path that connects a figure with the data it came from |
| Movement | The bikes that left or arrived at a station between two consecutive snapshots |
| Pass | One execution of the capture, every minute |
| Pipeline cadence | The time between the start of two pipeline runs: 15 minutes |
| Recording rule | A calculation that Grafana repeats at regular intervals to turn log events into a series |
| Run | One execution of the pipeline |
| Series | The values of one metric over time. It is what dashboards and alerts read |
| Service | One of the two bike sharing systems: AMBici or Bicing |
| Snapshot | One capture of a station's status: how many bikes and free docks it has at that moment |
| Source or sink | A station or zone that more bikes leave than arrive at, or the opposite |
| Watchdog | An alert in Grafana that is always active and sends a heartbeat. If the heartbeat stops, Grafana itself has failed |
