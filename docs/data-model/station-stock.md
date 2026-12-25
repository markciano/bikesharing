# station_stock

## Table

- **Layer:** silver.
- **Type:** fact: periodic snapshot.
- **Description:** the count of vehicles and docks of every station in every capture of both systems, the stock of Kimball's inventory case. Every table of gold derives from it.
- **Grain:** one row per station and capture.
- **Keys:**
  - Primary key: `system`, `station_id`, `captured_at`.
  - Natural key: the same.
  - Foreign keys: `local_date` to [`dim_date`](dim-date.md), `local_minute` to [`dim_time_of_day`](dim-time-of-day.md), `system` to [`dim_system`](dim-system.md), `station_key` to [`dim_station`](dim-station.md).
- **History:** —
- **Business process and questions:** [Station stock](../data-model.md#business-processes); it feeds the gold tables that answer [Q1, Q2, Q3 and Q5](../designs/d002-requirements.md#guiding-questions).
- **Sources:** `station_status` of [AMBici](../sources/ambici.md#station_status) and of [Bicing](../sources/bicing.md#station_status).
- **Table rules:**
  - Transformation specs: TR1, TR2, TR4, TR11, [TR51](../data-model.md#local-time), [RDM1](../data-model.md#bus-matrix).
  - Runtime rules: [DQR1, DQR2, DQR10](../data-quality.md#facts).
- **Size:** about 1.13 million rows per day, from 238 AMBici and 547 Bicing stations captured every minute; about 412 million rows a year, of which silver keeps the current local month and the 12 before it ([ADR-0021](../decisions/0021-retention-per-layer.md)).
- **Load:** every run, incremental, one batch of bronze objects at a time ([ADR-0045](../decisions/0045-catch-up-in-bounded-batches.md)); a MERGE on the primary key adds only the rows the table does not hold. Incremental key: `captured_at`.
- **Partitioning:** `local_date` ([lakehouse › `station_stock`](../lakehouse.md#station_stock)).

## Columns

| Column | Description | Type | Nullable | Accepted values | Example | SCD | Additivity |
|---|---|---|---|---|---|---|---|
| `system` | The bike sharing system | string | no | `ambici`, `bicing` | `bicing` | — | — |
| `station_id` | The station's ID in its system; both systems can use the same ID | string | no | — | `1` | — | — |
| `captured_at` | The instant of the capture | timestamp in UTC | no | — | `2026-10-22T07:42:19Z` | — | — |
| `local_date` | The date of the capture in Barcelona's local time | date | no | — | `2026-10-22` | — | — |
| `local_minute` | The minute of the day of the capture in Barcelona's local time, from 0 to 1439 | integer | no | — | `582` | — | — |
| `station_key` | The version of the station in force at the capture | string | no | — | — | — | — |
| `num_vehicles_available` | Vehicles available to rent | integer | yes | — | `10` | — | semi-additive: across stations, not over time |
| `num_docks_available` | Docks available to return a vehicle | integer | no | — | `34` | — | semi-additive: across stations, not over time |
| `num_vehicles_disabled` | Vehicles at the station that cannot be rented | integer | yes | — | `2` | — | semi-additive: across stations, not over time |
| `num_docks_disabled` | Docks at the station that cannot be used | integer | yes | — | `0` | — | semi-additive: across stations, not over time |
| `is_installed` | Whether the station is installed, as published | boolean | no | — | `true` | — | — |
| `is_renting` | Whether the station rents vehicles, as published | boolean | no | — | `true` | — | — |
| `is_returning` | Whether the station accepts returns, as published | boolean | no | — | `true` | — | — |
| `last_reported` | When the station last reported its state, as published | timestamp in UTC | no | — | `2026-10-22T07:41:04.255Z` | — | non-additive |
| `last_updated` | When the system published the response | timestamp in UTC | no | — | `2026-10-22T07:42:19Z` | — | — |
| `is_from_archive` | Whether the count comes from Bicing's status archive or from real-time capture | boolean | no | — | `false` | — | — |
| `run_id` | The pipeline run that wrote the row | string | no | — | — | — | — |
| `code_version` | The version of the code that wrote the row, a Git commit | string | no | — | — | — | — |

## Mapping

### Table rules

- **TR1** When a capture is stored, `station_stock` shall add a row for every station the capture lists, whether or not the station changed ([d005 › D4](../designs/d005-data-model.md#d4-business-processes-and-the-grain-of-the-stock)).
- **TR2** `station_stock` shall take Bicing's rows before the cutover from the status archive, from its December 2025 month on, and every other row from real-time capture; the cutover is the start of the first local day (`Europe/Madrid`) that begins after Bicing's first real-time `station_status` capture in bronze ([d005 › D3](../designs/d005-data-model.md#d3-feeds-that-enter-the-model)). TODO(T060.4): load the archive. Until then, every row comes from real-time capture.
- **TR4** If the archive holds more than one row for a station and snapshot, then `station_stock` shall keep the one with the latest `last_updated`, and on a tie the first in the archive ([d005 › D31](../designs/d005-data-model.md#d31-duplicate-rows-in-the-archive)).
- **TR11** `station_stock` shall store no occupancy, only its two terms, `num_vehicles_available` and `num_docks_available` ([d005 › D17](../designs/d005-data-model.md#d17-occupancy)).

### Column rules

| Column | AMBici | Bicing | Rule |
|---|---|---|---|
| `system` | The bronze object's key | The bronze object's key | — |
| `station_id` | [`station_status`](../sources/ambici.md#field-dictionary) › `data.stations[].station_id` | [`station_status`](../sources/bicing.md#field-dictionary) › `data.stations[].station_id` | — |
| `captured_at` | The bronze object's key | The bronze object's key | — |
| `local_date` | From `captured_at` | From `captured_at` | [TR51](../data-model.md#local-time) |
| `local_minute` | From `captured_at` | From `captured_at` | [TR51](../data-model.md#local-time) |
| `station_key` | From [`dim_station`](dim-station.md) | From [`dim_station`](dim-station.md) | **TR55** Each row of `station_stock` shall store as `station_key` the key of the version of its station in force at its `captured_at` ([d016 › `dim_station`](../designs/d016-station-stock-and-dimensions.md#dim_station)). |
| `num_vehicles_available` | [`station_status`](../sources/ambici.md#field-dictionary) › `data.stations[].num_bikes_available` | [`station_status`](../sources/bicing.md#field-dictionary) › `data.stations[].num_vehicles_available` | **TR5** `station_stock` shall name each measure taken from a GBFS field as GBFS 3.0 names it, with AMBici's `num_bikes_available` as `num_vehicles_available` ([d005 › D14](../designs/d005-data-model.md#d14-vocabulary-of-the-measures)). **TR10** `station_stock` shall keep `num_vehicles_available` and `num_docks_available` as each source publishes them, in service or not, except where TR9 stores null ([d005 › D16](../designs/d005-data-model.md#d16-vehicles-at-an-out-of-service-station)). **TR9** While a Bicing station is out of service, with `is_renting` and `is_returning` false, `station_stock` shall store null as its `num_vehicles_available` ([d005 › D16](../designs/d005-data-model.md#d16-vehicles-at-an-out-of-service-station)). |
| `num_docks_available` | [`station_status`](../sources/ambici.md#field-dictionary) › `data.stations[].num_docks_available` | [`station_status`](../sources/bicing.md#field-dictionary) › `data.stations[].num_docks_available` | TR5, TR10 |
| `num_vehicles_disabled` | — | [`station_status`](../sources/bicing.md#field-dictionary) › `data.stations[].num_vehicles_disabled` | **TR8** `station_stock` shall keep Bicing's `num_vehicles_disabled` and `num_docks_disabled` as published, and store null as AMBici's ([d005 › D15](../designs/d005-data-model.md#d15-disabled-vehicles-and-docks)). |
| `num_docks_disabled` | — | [`station_status`](../sources/bicing.md#field-dictionary) › `data.stations[].num_docks_disabled` | TR8 |
| `is_installed` | [`station_status`](../sources/ambici.md#field-dictionary) › `data.stations[].is_installed` | [`station_status`](../sources/bicing.md#field-dictionary) › `data.stations[].is_installed` | **TR6** `station_stock` shall keep `is_installed`, `is_renting` and `is_returning` as each source publishes them ([d005 › D7](../designs/d005-data-model.md#d7-station-status-flags)). |
| `is_renting` | [`station_status`](../sources/ambici.md#field-dictionary) › `data.stations[].is_renting` | [`station_status`](../sources/bicing.md#field-dictionary) › `data.stations[].is_renting` | TR6 |
| `is_returning` | [`station_status`](../sources/ambici.md#field-dictionary) › `data.stations[].is_returning` | [`station_status`](../sources/bicing.md#field-dictionary) › `data.stations[].is_returning` | TR6 |
| `last_reported` | [`station_status`](../sources/ambici.md#field-dictionary) › `data.stations[].last_reported` | [`station_status`](../sources/bicing.md#field-dictionary) › `data.stations[].last_reported` | **TR7** `station_stock` shall keep `last_reported` as each source publishes it ([d005 › D19](../designs/d005-data-model.md#d19-last-reported-time-in-the-stock)). |
| `last_updated` | [`station_status`](../sources/ambici.md#field-dictionary) › `last_updated` | [`station_status`](../sources/bicing.md#field-dictionary) › `last_updated` | **TR53** Each row of `station_stock` shall keep the `last_updated` of the response it comes from ([d005 › D26](../designs/d005-data-model.md#d26-timeliness-and-completeness-of-the-feeds)). |
| `is_from_archive` | — | — | **TR3** Each row of `station_stock` shall record whether it comes from the archive or from real-time capture ([d005 › D3](../designs/d005-data-model.md#d3-feeds-that-enter-the-model)). |
| `run_id` | The pipeline run | The pipeline run | — ([ADR-0043](../decisions/0043-lineage-at-four-levels.md)) |
| `code_version` | The pipeline run | The pipeline run | — ([ADR-0043](../decisions/0043-lineage-at-four-levels.md)) |
