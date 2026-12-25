# fct_system_capture

## Table

- **Layer:** gold.
- **Type:** fact: periodic snapshot.
- **Description:** each capture of a system summed from `station_stock`, an aggregate fact table in Kimball's terms. It holds counts, not shares: the share of a period is the sum of one count over the sum of the other.
- **Grain:** one row per system and capture.
- **Keys:**
  - Primary key: `system`, `captured_at`.
  - Natural key: the same.
  - Foreign keys: `local_date` to [`dim_date`](dim-date.md), `local_minute` to [`dim_time_of_day`](dim-time-of-day.md), `system` to [`dim_system`](dim-system.md).
- **History:** —
- **Business process and questions:** [Station stock](../data-model.md#business-processes); it answers [Q2](../designs/d002-requirements.md#guiding-questions) with the indicators [DQM5, DQM7, DQM8 and DQM9](../data-quality.md#quality-indicators), and gives Q5 the vehicles at stations of each capture through [`fct_daily_fleet`](fct-daily-fleet.md).
- **Sources:** [`station_stock`](station-stock.md) and [`dim_station`](dim-station.md).
- **Table rules:**
  - Transformation specs: [TR51](../data-model.md#dimensions), [TR54, TR69](../data-model.md#drill-across-service-and-timeliness).
  - Runtime rules: [DQR10, DQR16](../data-quality.md#facts), [DQR13](../data-quality.md#runs-and-published-files).
- **Size:** about 2,880 rows per day, one per minute for each of the two systems; about 1.05 million rows a year, all kept ([ADR-0021](../decisions/0021-retention-per-layer.md)). A minute with no capture has no row.
- **Load:** every run, incremental, one batch of `station_stock` at a time; a MERGE on the primary key adds only the captures the table does not hold. Incremental key: `captured_at`. The history from October 2026 is loaded once ([d016 › First load of gold](../designs/d016-station-stock-and-dimensions.md#first-load-of-gold)).
- **Partitioning:** `local_date`, as `station_stock` ([d016 › Storage of the new tables](../designs/d016-station-stock-and-dimensions.md#storage-of-the-new-tables)).

## Columns

| Column | Description | Type | Nullable | Accepted values | Example | SCD | Additivity |
|---|---|---|---|---|---|---|---|
| `system` | The bike sharing system | string | no | `ambici`, `bicing` | `bicing` | — | — |
| `captured_at` | The instant of the capture | timestamp in UTC | no | — | `2026-10-22T07:42:19Z` | — | — |
| `local_date` | The date of the capture in Barcelona's local time | date | no | — | `2026-10-22` | — | — |
| `local_minute` | The minute of the day of the capture in Barcelona's local time, from 0 to 1439 | integer | no | — | `582` | — | — |
| `num_stations` | The stations the capture lists | integer | no | — | — | — | additive |
| `num_stations_frozen` | The stations of the capture whose count is frozen | integer | yes | — | — | — | additive |
| `num_stations_compared` | The stations of the capture whose count can be compared with their capacity | integer | no | — | — | — | additive |
| `num_stations_over_capacity` | Of the stations compared, those whose vehicles and docks exceed their capacity | integer | no | — | — | — | additive |
| `lateness_seconds` | The seconds between the system's publication of the response and its capture | double | no | — | — | — | non-additive |
| `num_vehicles_at_stations` | The vehicles at the stations of the capture | integer | no | — | — | — | semi-additive: across systems, not over time |
| `has_volume_drop` | Whether the capture lists too few stations to be trusted | boolean | no | — | — | — | — |
| `is_from_archive` | Whether the capture comes from Bicing's status archive or from real-time capture | boolean | no | — | `false` | — | — |
| `run_id` | The pipeline run that wrote the row | string | no | — | — | — | — |
| `code_version` | The version of the code that wrote the row, a Git commit | string | no | — | — | — | — |

## Mapping

### Table rules

—

### Column rules

| Column | AMBici | Bicing | Rule |
|---|---|---|---|
| `system` | [`station_stock`](station-stock.md) › `system` | [`station_stock`](station-stock.md) › `system` | — |
| `captured_at` | [`station_stock`](station-stock.md) › `captured_at` | [`station_stock`](station-stock.md) › `captured_at` | — |
| `local_date` | From `captured_at` | From `captured_at` | [TR51](../data-model.md#dimensions) |
| `local_minute` | From `captured_at` | From `captured_at` | [TR51](../data-model.md#dimensions) |
| `num_stations` | [`station_stock`](station-stock.md) › `station_id` | [`station_stock`](station-stock.md) › `station_id` | **TR70** Each row of `fct_system_capture` shall store as `num_stations` the number of rows of its capture in `station_stock` ([d016 › `fct_system_capture`](../designs/d016-station-stock-and-dimensions.md#fct_system_capture)). |
| `num_stations_frozen` | — | [`station_stock`](station-stock.md) › `last_reported`, `captured_at` | **TR71** `fct_system_capture` shall store as `num_stations_frozen` the number of counts of the capture that [TR69](../data-model.md#drill-across-service-and-timeliness) takes as frozen in a Bicing capture, and null in an AMBici one ([TR54](../data-model.md#drill-across-service-and-timeliness), [d016 › `fct_system_capture`](../designs/d016-station-stock-and-dimensions.md#fct_system_capture)). |
| `num_stations_compared` | [`station_stock`](station-stock.md) › `num_vehicles_available`; [`dim_station`](dim-station.md) › `capacity`, `has_plus_p` | [`station_stock`](station-stock.md) › `num_vehicles_available`; [`dim_station`](dim-station.md) › `capacity`, `has_plus_p` | **TR72** `fct_system_capture` shall count as compared each count of the capture whose station, in the version in force at the capture, has no +P and a known capacity, and whose `num_vehicles_available` is known; and as over capacity each compared count whose `num_vehicles_available`, `num_docks_available`, `num_vehicles_disabled` and `num_docks_disabled` add up to more than that capacity, an unknown disabled count adding nothing ([d016 › `fct_system_capture`](../designs/d016-station-stock-and-dimensions.md#fct_system_capture)). |
| `num_stations_over_capacity` | [`station_stock`](station-stock.md) › `num_vehicles_available`, `num_docks_available`; [`dim_station`](dim-station.md) › `capacity` | [`station_stock`](station-stock.md) › `num_vehicles_available`, `num_docks_available`, `num_vehicles_disabled`, `num_docks_disabled`; [`dim_station`](dim-station.md) › `capacity` | TR72 |
| `lateness_seconds` | [`station_stock`](station-stock.md) › `captured_at`, `last_updated` | [`station_stock`](station-stock.md) › `captured_at`, `last_updated` | **TR73** `fct_system_capture` shall store as `lateness_seconds` the seconds from the capture's `last_updated` to its `captured_at` ([d016 › `fct_system_capture`](../designs/d016-station-stock-and-dimensions.md#fct_system_capture)). |
| `num_vehicles_at_stations` | [`station_stock`](station-stock.md) › `num_vehicles_available` | [`station_stock`](station-stock.md) › `num_vehicles_available`, `num_vehicles_disabled` | **TR74** `fct_system_capture` shall store as `num_vehicles_at_stations` the sum, over the counts of the capture, of `num_vehicles_available` and `num_vehicles_disabled`, frozen counts included and an unknown value adding nothing ([d016 › `fct_system_capture`](../designs/d016-station-stock-and-dimensions.md#fct_system_capture)). |
| `has_volume_drop` | The verdict of [DQR12](../data-quality.md#runs-and-published-files) on the capture | The verdict of [DQR12](../data-quality.md#runs-and-published-files) on the capture | **TR75** `fct_system_capture` shall mark `has_volume_drop` as true when DQR12 finds a volume drop in the capture, and as false when it finds none or does not evaluate the capture; a mark is not computed again when an earlier capture arrives later ([d016 › Captures with a volume drop](../designs/d016-station-stock-and-dimensions.md#captures-with-a-volume-drop)). |
| `is_from_archive` | [`station_stock`](station-stock.md) › `is_from_archive` | [`station_stock`](station-stock.md) › `is_from_archive` | **TR76** `fct_system_capture` shall keep the `is_from_archive` of its capture's counts in `station_stock` ([d016 › `fct_system_capture`](../designs/d016-station-stock-and-dimensions.md#fct_system_capture)). |
| `run_id` | The pipeline run | The pipeline run | — ([ADR-0043](../decisions/0043-lineage-at-four-levels.md)) |
| `code_version` | The pipeline run | The pipeline run | — ([ADR-0043](../decisions/0043-lineage-at-four-levels.md)) |
