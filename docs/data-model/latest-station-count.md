# latest_station_count

## Table

- **Layer:** gold.
- **Type:** current state.
- **Description:** the last count seen of each station, from which the published file is built. A station missing from its system's latest capture keeps its row, which tells when it was last seen: it is absent when its `captured_at` is earlier than that capture. The station's attributes and the frozen mark are not stored: the file reads the attributes from the version in force in [`dim_station`](dim-station.md), and computes the mark by [TR69](../data-model.md#drill-across-service-and-timeliness).
- **Grain:** one row per station.
- **Keys:**
  - Primary key: `system`, `station_id`.
  - Natural key: the same.
  - Foreign keys: `system` to [`dim_system`](dim-system.md).
- **History:** —
- **Business process and questions:** [Station stock](../data-model.md#business-processes); it answers [Q1](../designs/d002-requirements.md#guiding-questions), and [`fct_network_change`](fct-network-change.md) reads it to know how long a station has been absent.
- **Sources:** [`station_stock`](station-stock.md).
- **Table rules:**
  - Transformation specs: —
  - Runtime rules: [DQR20](../data-quality.md#runs-and-published-files).
- **Size:** about 785 rows, one per station seen: 238 of AMBici and 547 of Bicing; it grows only with the stations added, and a removed one keeps its row.
- **Load:** every run, incremental, one batch of the station stock at a time, before the batch is recorded as processed; a MERGE on the primary key updates a station only with a later count. Incremental key: `captured_at`. The first load reads the whole station stock once, and the table can be built again in the same way ([d016 › Latest station count](../designs/d016-station-stock-and-dimensions.md#latest-station-count)).
- **Partitioning:** —

## Columns

| Column | Description | Type | Nullable | Accepted values | Example | SCD | Additivity |
|---|---|---|---|---|---|---|---|
| `system` | The bike sharing system | string | no | `ambici`, `bicing` | `bicing` | — | — |
| `station_id` | The station's ID in its system; both systems can use the same ID | string | no | — | `1` | — | — |
| `num_vehicles_available` | Vehicles available to rent at the last count | integer | yes | — | `10` | — | semi-additive: across stations, not over time |
| `num_docks_available` | Docks available to return a vehicle at the last count | integer | no | — | `34` | — | semi-additive: across stations, not over time |
| `is_renting` | Whether the station rented vehicles at the last count, as published | boolean | no | — | `true` | — | — |
| `is_returning` | Whether the station accepted returns at the last count, as published | boolean | no | — | `true` | — | — |
| `last_reported` | When the station last reported its state before the last count, as published | timestamp in UTC | no | — | `2026-10-22T07:41:04.255Z` | — | non-additive |
| `captured_at` | The instant of the capture of the last count | timestamp in UTC | no | — | `2026-10-22T07:42:19Z` | — | — |
| `run_id` | The pipeline run that wrote the row | string | no | — | — | — | — |
| `code_version` | The version of the code that wrote the row, a Git commit | string | no | — | — | — | — |

## Mapping

| Column | AMBici | Bicing | Rule |
|---|---|---|---|
| `system` | [`station_stock`](station-stock.md) › `system` | [`station_stock`](station-stock.md) › `system` | — |
| `station_id` | [`station_stock`](station-stock.md) › `station_id` | [`station_stock`](station-stock.md) › `station_id` | — |
| `num_vehicles_available` | [`station_stock`](station-stock.md) › `num_vehicles_available` | [`station_stock`](station-stock.md) › `num_vehicles_available` | **TR82** Latest station count shall hold, for each station of the station stock, the values of its count with the latest `captured_at`, whatever the order in which the batches are processed, so that a count never replaces one captured later ([d016 › Latest station count](../designs/d016-station-stock-and-dimensions.md#latest-station-count)). |
| `num_docks_available` | [`station_stock`](station-stock.md) › `num_docks_available` | [`station_stock`](station-stock.md) › `num_docks_available` | TR82 |
| `is_renting` | [`station_stock`](station-stock.md) › `is_renting` | [`station_stock`](station-stock.md) › `is_renting` | TR82 |
| `is_returning` | [`station_stock`](station-stock.md) › `is_returning` | [`station_stock`](station-stock.md) › `is_returning` | TR82 |
| `last_reported` | [`station_stock`](station-stock.md) › `last_reported` | [`station_stock`](station-stock.md) › `last_reported` | TR82 |
| `captured_at` | [`station_stock`](station-stock.md) › `captured_at` | [`station_stock`](station-stock.md) › `captured_at` | TR82 |
| `run_id` | The pipeline run | The pipeline run | — ([ADR-0043](../decisions/0043-lineage-at-four-levels.md)) |
| `code_version` | The pipeline run | The pipeline run | — ([ADR-0043](../decisions/0043-lineage-at-four-levels.md)) |
