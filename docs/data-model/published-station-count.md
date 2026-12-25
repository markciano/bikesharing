# published_station_count

## Table

- **Layer:** gold.
- **Type:** current state, as a view: it is computed when read and not stored.
- **Description:** the rows of the published file: each station's last count with the attributes of its version in force in [`dim_station`](dim-station.md) and the frozen mark, with only the fields the file publishes. The pipeline splits them into the stations of the latest capture and the absent ones, and leaves out those absent for 30 days or more ([d016 › Published file](../designs/d016-station-stock-and-dimensions.md#published-file)).
- **Grain:** one row per station, as in [`latest_station_count`](latest-station-count.md).
- **Keys:**
  - Primary key: `system`, `station_id`.
  - Natural key: the same.
  - Foreign keys: `system` to [`dim_system`](dim-system.md).
- **History:** —
- **Business process and questions:** [Station stock](../data-model.md#business-processes); it answers [Q1](../designs/d002-requirements.md#guiding-questions).
- **Sources:** [`latest_station_count`](latest-station-count.md), [`dim_station`](dim-station.md).
- **Table rules:**
  - Transformation specs: TR90.
  - Runtime rules: —
- **Size:** about 785 rows, one per row of `latest_station_count`.
- **Load:** none: a view, read by each run when it builds the published file.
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
| `name` | The station's public name, in its version in force | string | no | — | `GRAN VIA CORTS CATALANES, 760` | — | — |
| `latitude` | The station's latitude, in WGS 84 degrees, in its version in force | double | yes | — | `41.3979779` | — | — |
| `longitude` | The station's longitude, in WGS 84 degrees, in its version in force | double | yes | — | `2.1801069` | — | — |
| `capacity` | The station's docks, as its system counts them, in its version in force | integer | yes | — | `46` | — | — |
| `has_plus_p` | Whether the station is in `plus_p_list` | boolean | no | — | `false` | — | — |
| `is_frozen` | Whether the last count is frozen; always false for AMBici | boolean | no | — | `false` | — | — |

## Mapping

### Table rules

- **TR90** `published_station_count` shall take, for each station of `latest_station_count`, the name, latitude, longitude, capacity and +P mark of the station's version whose `valid_to` is null in `dim_station`, and no surrogate key, validity date or lineage column ([d016 › `latest_station_count`](../designs/d016-station-stock-and-dimensions.md#latest_station_count)).

### Column rules

| Column | AMBici | Bicing | Rule |
|---|---|---|---|
| `system` | [`latest_station_count`](latest-station-count.md) › `system` | [`latest_station_count`](latest-station-count.md) › `system` | — |
| `station_id` | [`latest_station_count`](latest-station-count.md) › `station_id` | [`latest_station_count`](latest-station-count.md) › `station_id` | — |
| `num_vehicles_available` | [`latest_station_count`](latest-station-count.md) › `num_vehicles_available` | [`latest_station_count`](latest-station-count.md) › `num_vehicles_available` | — |
| `num_docks_available` | [`latest_station_count`](latest-station-count.md) › `num_docks_available` | [`latest_station_count`](latest-station-count.md) › `num_docks_available` | — |
| `is_renting` | [`latest_station_count`](latest-station-count.md) › `is_renting` | [`latest_station_count`](latest-station-count.md) › `is_renting` | — |
| `is_returning` | [`latest_station_count`](latest-station-count.md) › `is_returning` | [`latest_station_count`](latest-station-count.md) › `is_returning` | — |
| `last_reported` | [`latest_station_count`](latest-station-count.md) › `last_reported` | [`latest_station_count`](latest-station-count.md) › `last_reported` | — |
| `captured_at` | [`latest_station_count`](latest-station-count.md) › `captured_at` | [`latest_station_count`](latest-station-count.md) › `captured_at` | — |
| `name` | [`dim_station`](dim-station.md) › `name` | [`dim_station`](dim-station.md) › `name` | TR90 |
| `latitude` | [`dim_station`](dim-station.md) › `latitude` | [`dim_station`](dim-station.md) › `latitude` | TR90 |
| `longitude` | [`dim_station`](dim-station.md) › `longitude` | [`dim_station`](dim-station.md) › `longitude` | TR90 |
| `capacity` | [`dim_station`](dim-station.md) › `capacity` | [`dim_station`](dim-station.md) › `capacity` | TR90 |
| `has_plus_p` | [`dim_station`](dim-station.md) › `has_plus_p` | [`dim_station`](dim-station.md) › `has_plus_p` | TR90 |
| `is_frozen` | Computed from `last_reported` and `captured_at` | Computed from `last_reported` and `captured_at` | [TR69](../data-model.md#drill-across-service-and-timeliness) |
