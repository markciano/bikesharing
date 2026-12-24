# Data quality

This catalog lists the checks the project makes on the quality of its data, in silver, in gold and in the files it publishes. There are two kinds, because they answer different questions:

- **Runtime rules (`DQR`): is this data correct?** The pipeline checks them in every run. Each one passes or fails, and a failure can stop the data from being published.
- **Quality indicators (`DQM`): how good is the data over time?** Each one is a measurement compared with a target. It never stops the data.

For example, suppose Bicing publishes a capture with far fewer stations than usual. DQR12 fails in that run and the owner gets a warning. If captures are missing altogether, there is nothing for a rule to check: the gap shows up in DQM7, which measures how much of the month was captured.

Each check has an ID, which its test or alert cites and which is never reused. Its **dimension** is the aspect of quality it protects, as DAMA-DMBOK names them: accuracy, completeness, consistency, timeliness, validity or uniqueness.

This catalog does not explain how tables and values are built: that is in the [data contract](data-model.md#data-contract) of the data model. The reasons for this way of checking quality are in [ADR-0042](decisions/0042-data-quality-classes-and-severity.md).

## Runtime rules

The pipeline checks the data before making it visible, a pattern known as Write-Audit-Publish. Each run makes two kinds of check: the schema of every column, and the rules in the tables below.

### Schema checks

Every column of silver and gold has a type, says whether it can be null and, in some cases, lists its accepted values. The [worksheet](data-model.md#star-schemas) of each table defines them, so they have no ID and are not repeated here.

A row that fails is set apart in a quarantine table, with the check it failed and the bronze object it came from. The rest of its batch is published. When a new version of the code is deployed, the objects with quarantined rows are processed again, and only the missing rows are added.

TODO(T060.5): build the quarantine table. Until then, a row that fails halts its whole batch, which stays pending.

### Severity

What happens when a rule fails depends on who caused the failure:

- **error:** the pipeline's own logic is wrong, so the data is not published.
  - A batch that fails adds nothing to silver or gold, and is set aside until a new version of the code.
  - A file that fails is not deployed. The page keeps the last file that passed, and the run sends no failure signal.
- **warn:** the provider's data is unusual. The project cannot fix it, so the data is published anyway.

Both are logged in the run's events.

TODO(T060.5): set failed batches aside. Until then, a batch that fails stays pending and the run fails.

### Facts

These rules protect the fact tables, which hold what happened at the stations. Most of them make sure that nothing is counted twice.

| ID | Dimension | Rule | Severity |
|---|---|---|---|
| DQR1 | Uniqueness | `station_stock` has one row per station and capture. | error |
| DQR2 | Consistency | A row of `station_stock` is never updated or deleted once written. The only exception is `station_key`, a link the pipeline computes: it is corrected when a change to a station is processed late, and filled in for counts stored before the column existed. | error |
| DQR3 | Uniqueness | The stock by vehicle type has one row per station, capture and vehicle type. TODO(T060.3): build its data test. | error |
| DQR4 | Uniqueness | The stock movements have one row per station and pair of consecutive counts with departures or arrivals. TODO(T060.3): build its data test. | error |
| DQR5 | Validity | Each row of the stock movements has departures or arrivals above 0, never both. TODO(T060.3): build its data test. | error |
| DQR6 | Consistency | The stock movements match a separate calculation made from `station_stock`. For each station and day, arrivals minus departures equal the sum of the changes in vehicles between consecutive real-time counts. A rise counts only if `is_returning` is true in both counts, and a drop only if `is_renting` is. Each change belongs to the day of its later count. TODO(T060.3): build its data test, without reusing the code that builds the table. | error |
| DQR10 | Consistency | Every fact row points to an existing row in each dimension its process uses. TODO(T060.3): build its data test on the facts T060.3 builds. | error |
| DQR16 | Uniqueness | `fct_system_capture` has one row per system and capture. | error |
| DQR17 | Uniqueness | `fct_daily_fleet` has one row per system and closed local day. | error |
| DQR18 | Uniqueness | `fct_episode` has one row per station, episode type and start. | error |

### Dimensions

These rules protect the dimension tables, which describe the systems, dates, times and stations that the facts point to.

| ID | Dimension | Rule | Severity |
|---|---|---|---|
| DQR7 | Uniqueness | `dim_system` has one row per system: AMBici and Bicing. | error |
| DQR8 | Completeness | `dim_date` has one row per day. | error |
| DQR9 | Completeness | `dim_time_of_day` has one row per minute of the day. | error |
| DQR15 | Uniqueness | `dim_station` has exactly one version of each station in force at any instant, from its first `valid_from` on. Versions neither overlap nor leave gaps, and only the last one has a null `valid_to`. | error |

### Reference data

These rules protect [`plus_p_list`](data-model/plus-p-list.md), the AMBici stations where a bike can be left beside the docks when they are full. No feed publishes this list, so the owner rebuilds it by hand every 3 months.

| ID | Dimension | Rule | Severity |
|---|---|---|---|
| DQR21 | Uniqueness | Each station appears once. | error |
| DQR22 | Completeness | Every row identifies its station. | error |
| DQR23 | Completeness | Every row has a name. | error |

### Runs and published files

These rules check what enters and leaves a run: the feeds it reads, the rows it adds and the data it publishes.

| ID | Dimension | Rule | Severity |
|---|---|---|---|
| DQR11 | Validity | The [feeds the model reads](data-model.md#model-as-a-whole) keep the same fields: none is added or dropped. | warn |
| DQR12 | Completeness | A capture lists at least 95% of its system's usual number of stations: the median of its captures in the previous 7 days. With fewer than 60 captures in those days, the rule is not evaluated and the run logs it. | warn |
| DQR13 | Completeness | The rows a run adds to silver and gold match what it read from bronze: the same count or, in gold tables that aggregate, the same total. Quarantined rows count as accounted for. | error |
| DQR14 | Validity | Each published file matches its JSON Schema before it is deployed. | error |
| DQR20 | Uniqueness | `latest_station_count` has one row per station. | error |

## Quality indicators

An indicator shows a trend that a single run cannot: whether captures are being missed, or a provider's data is getting worse. Each one has a target, and is here either because the owner can act on it or because it measures a provider's quality.

Three of them have an [alert](observability.md#alerts) that warns the owner: DQM7 (ALR6), DQM10 (ALR4) and DQM11 (ALR15).

### Capture

These indicators measure how much data the project fails to capture. When one misses its target, the owner looks for the cause in capture.

| ID | Dimension | What it measures | Target |
|---|---|---|---|
| DQM7 | Completeness | Share of the minutes of a month with at least one capture of the system in `station_stock` | AMBici: 99.5% or more. Bicing: 97% or more |
| DQM11 | Completeness | Minutes of a month in which a feed was not captured, separating those missed by capture from those missed by the provider | Missed by capture: 30 minutes or fewer per feed. Missed by the provider: no target, since the project cannot act on them |

### Provider scorecard

These indicators measure the quality of what each provider publishes. The project cannot fix these problems, but it can show them.

| ID | Dimension | What it measures | Target |
|---|---|---|---|
| DQM8 | Timeliness | How old the provider's data is when it is captured | AMBici: 65 s or less in every capture. Bicing: cannot be measured |
| DQM5 | Timeliness | Bicing stations with a frozen count: the station last reported more than 1 h before the capture ([TR69](data-model.md#drill-across-service-and-timeliness)) | 15 stations or fewer in any capture |
| DQM9 | Consistency | Share of station records with more vehicles and docks than the station's `capacity` | Per month, AMBici: 3% or less. Bicing: 4% or less |
| DQM4 | Consistency | Share of station records whose vehicles by type do not add up to the station's total | Per month: 3% or less. TODO(T060.3): build it with the stock by vehicle type, and review its target |

### Station location

These indicators find stations whose location data is doubtful. Each case is a row in a review table, where the owner confirms or corrects it.

| ID | Dimension | What it measures | Target |
|---|---|---|---|
| DQM1 | Accuracy | Stations whose post code is uncertain: the 5 addresses nearest to them do not share one | TODO(T060.6): set it from the review table's first rows |
| DQM2 | Consistency | Stations whose municipality is not the one that contains their coordinates | TODO(T060.6): set it from the review table's first rows |
| DQM3 | Consistency | Bicing stations whose published district or neighbourhood is not the one that contains their coordinates | TODO(T060.6): set it from the review table's first rows |

### Published page

This indicator measures what the visitor sees. When it misses its target, the owner checks the pipeline and the page's deployment.

| ID | Dimension | What it measures | Target |
|---|---|---|---|
| DQM10 | Timeliness | How old the data is in each file the page serves | At most the time between two runs plus the time one run takes |

### Calculation details

#### Where each value is calculated

Most indicators are calculated from the lakehouse. Two are not, because the lakehouse cannot see what they measure: a page that has gone stale, or the reason a capture is missing.

| Indicator | Calculated in | From |
|---|---|---|
| DQM5, DQM7, DQM8, DQM9 | Pipeline: `pipeline/dbt/analyses/q2_feed_quality.sql`, run by the owner | The table [`fct_system_capture`](data-model/fct-system-capture.md) |
| DQM10 | Grafana: a scheduled check that opens each published file | The date of the data in the file |
| DQM11 | Grafana for the last 7 days; SQL run by the owner for the month | The logs of the capture Worker |

#### What counts and what does not

- **DQM1:** only stations whose post code comes from ICGC, the Catalan mapping agency. They are checked when they first appear and when their coordinates change.
- **DQM2:** the municipality compared is AMBici's region, or Barcelona for every Bicing station.
- **DQM3:** the published codes come from Bicing's `cross_street` field.
- **DQM4:** only real-time records with a value in `num_vehicles_available`.
- **DQM5:** only Bicing, because AMBici does not publish when each station last reported. The published files mark a frozen count, so that visitors do not take it as current.
- **DQM7:** only real-time captures, by UTC minute. Two captures in the same minute count once.
- **DQM8:** the age is the capture time minus the feed's `last_updated`. Bicing fills that field with the time of the request, so its age cannot be measured.
- **DQM9:** AMBici's +P stations are left out, because their extra spaces let them exceed their capacity by design.
- **DQM11:** the cause comes from what capture logs. A minute that was captured but is missing from `station_stock` does not count.

#### Where the targets come from

Each target starts from what was measured on real captures, and is reviewed after some weeks in production. These are the measurements behind three of them:

| Indicator | Target | October 2026, from the 14th | November 2026 |
|---|---|---|---|
| DQM5, Bicing | 15 stations or fewer | 14 | 26, above the target |
| DQM8, AMBici | 65 s or less | 65 s | 64 s |
| DQM9, AMBici | 3% or less | 1.9% | 2.2% |

For Bicing, DQM9 was 3.8% and DQM4 was 2.7% in the captures analysed in its [source card](sources/bicing.md#station_status).
