# fct_episode

## Table

- **Layer:** gold.
- **Type:** fact: accumulating snapshot.
- **Description:** each run of consecutive counts in which a station was empty or full, with its duration. It measures only what was observed: an episode is cut where the counts stop telling the station's state, and its duration is then a minimum. An episode still running at the end of a day keeps its row, which the next daily update extends.
- **Grain:** one row per station, episode type and start.
- **Keys:**
  - Primary key: `system`, `station_id`, `episode_type`, `started_at`.
  - Natural key: the same.
  - Foreign keys: `local_date` to [`dim_date`](dim-date.md), `local_minute` to [`dim_time_of_day`](dim-time-of-day.md), `system` to [`dim_system`](dim-system.md), `station_key` to [`dim_station`](dim-station.md).
- **History:** —
- **Business process and questions:** [Station stock](../data-model.md#business-processes); it answers [Q3](../designs/d002-requirements.md#guiding-questions).
- **Sources:** [`station_stock`](station-stock.md) and [`dim_station`](dim-station.md).
- **Table rules:**
  - Transformation specs: [TR51](../data-model.md#dimensions), [TR69](../data-model.md#drill-across-service-and-timeliness).
  - Runtime rules: [DQR10, DQR18](../data-quality.md#facts).
- **Size:** not estimated, since no episode has been computed from real counts yet; measured at the first load.
- **Load:** once a day, in the daily update, one closed local day at a time, the oldest first ([d016 › When gold is updated](../designs/d016-station-stock-and-dimensions.md#when-gold-is-updated)); a MERGE on the primary key adds the episodes that start that day and updates those with `is_running` true. Incremental key: the local date of the counts. The history from October 2026 is loaded once ([d016 › First load of gold](../designs/d016-station-stock-and-dimensions.md#first-load-of-gold)).
- **Partitioning:** `local_date`, the local day of `started_at` ([d016 › Storage of the new tables](../designs/d016-station-stock-and-dimensions.md#storage-of-the-new-tables)).

## Columns

| Column | Description | Type | Nullable | Accepted values | Example | SCD | Additivity |
|---|---|---|---|---|---|---|---|
| `system` | The bike sharing system | string | no | `ambici`, `bicing` | `bicing` | — | — |
| `station_id` | The station's ID in its system; both systems can use the same ID | string | no | — | — | — | — |
| `episode_type` | Whether the station had no vehicles or no free docks | string | no | `Empty`, `Full` | — | — | — |
| `started_at` | The capture of the episode's first count | timestamp in UTC | no | — | — | — | — |
| `station_key` | The version of the station in force at the start | string | no | — | — | — | — |
| `local_date` | The date of the start in Barcelona's local time | date | no | — | — | — | — |
| `local_minute` | The minute of the day of the start in Barcelona's local time, from 0 to 1439 | integer | no | — | — | — | — |
| `ended_at` | The capture of the count that ends the episode or, if it was cut or is still running, of its last count | timestamp in UTC | no | — | — | — | — |
| `duration_minutes` | The minutes from `started_at` to `ended_at` | double | no | — | — | — | additive |
| `is_start_seen` | Whether the start of the episode was seen, with the station's previous count showing a vehicle or a free dock; it never changes | boolean | no | — | — | — | — |
| `is_duration_minimum` | Whether the episode may have lasted longer than its duration, since its start or its end was not seen | boolean | no | — | — | — | — |
| `is_running` | Whether the episode was still running at the last count computed | boolean | no | — | — | — | — |
| `run_id` | The pipeline run that wrote the row | string | no | — | — | — | — |
| `code_version` | The version of the code that wrote the row, a Git commit | string | no | — | — | — | — |

## Mapping

### Table rules

—

### Column rules

| Column | AMBici | Bicing | Rule |
|---|---|---|---|
| `system` | [`station_stock`](station-stock.md) › `system` | [`station_stock`](station-stock.md) › `system` | — |
| `station_id` | [`station_stock`](station-stock.md) › `station_id` | [`station_stock`](station-stock.md) › `station_id` | — |
| `episode_type` | [`station_stock`](station-stock.md) › `num_vehicles_available`, `num_docks_available`, `is_renting`, `is_returning`, `last_reported`, `captured_at` | [`station_stock`](station-stock.md) › `num_vehicles_available`, `num_docks_available`, `is_renting`, `is_returning`, `last_reported`, `captured_at` | **TR83** `fct_episode` shall record as an `Empty` episode each run of consecutive counts of a station with `num_vehicles_available` 0, `is_renting` true and not frozen ([TR69](../data-model.md#drill-across-service-and-timeliness)), and as a `Full` episode each run with `num_docks_available` 0, `is_returning` true and not frozen; a count can be in both ([d016 › `fct_episode`](../designs/d016-station-stock-and-dimensions.md#fct_episode)). |
| `started_at` | [`station_stock`](station-stock.md) › `captured_at` | [`station_stock`](station-stock.md) › `captured_at` | TR83. **TR84** When a station is still empty or full at the first count after a cut that has the service flag the episode needs and is not frozen, `fct_episode` shall start a new episode at that count ([d016 › `fct_episode`](../designs/d016-station-stock-and-dimensions.md#fct_episode)). |
| `station_key` | From [`dim_station`](dim-station.md) | From [`dim_station`](dim-station.md) | **TR85** Each row of `fct_episode` shall store as `station_key` the key of the version of its station in force at its `started_at` ([d016 › `fct_episode`](../designs/d016-station-stock-and-dimensions.md#fct_episode)). |
| `local_date` | From `started_at` | From `started_at` | [TR51](../data-model.md#dimensions) |
| `local_minute` | From `started_at` | From `started_at` | [TR51](../data-model.md#dimensions) |
| `ended_at` | [`station_stock`](station-stock.md) › `captured_at` | [`station_stock`](station-stock.md) › `captured_at` | **TR86** When the count that follows an episode's last one shows a vehicle available, for an `Empty` episode, or a dock available, for a `Full` one, and does not cut it, `fct_episode` shall end the episode at that count. If the following count comes more than 10 min after the last one, lacks the service flag the episode needs or is frozen, or no count of the station follows within 10 min while later counts of its system have been computed, then `fct_episode` shall cut the episode at its last count; a gap of 10 min or less is not by itself a cut ([d016 › `fct_episode`](../designs/d016-station-stock-and-dimensions.md#fct_episode)). |
| `duration_minutes` | Computed | Computed | **TR87** `fct_episode` shall store as `duration_minutes` the minutes from `started_at` to `ended_at` ([d016 › `fct_episode`](../designs/d016-station-stock-and-dimensions.md#fct_episode)). |
| `is_start_seen` | Computed | Computed | **TR94** `fct_episode` shall mark `is_start_seen` as true only when the station's previous count came 10 min or less before `started_at`, had the service flag the episode needs, was not frozen and showed a vehicle available, for an `Empty` episode, or a dock available, for a `Full` one, and shall keep that value when a later day extends the episode ([d016 › `fct_episode`](../designs/d016-station-stock-and-dimensions.md#fct_episode)). |
| `is_duration_minimum` | Computed | Computed | **TR88** `fct_episode` shall mark `is_duration_minimum` as false only when a count ended the episode (TR86) and its start was seen (TR94), and as true otherwise ([d016 › `fct_episode`](../designs/d016-station-stock-and-dimensions.md#fct_episode)). |
| `is_running` | Computed | Computed | **TR89** `fct_episode` shall mark `is_running` as true while the episode's last count is within 10 min of the end of the counts computed and no count has ended or cut it, and as false otherwise ([d016 › `fct_episode`](../designs/d016-station-stock-and-dimensions.md#fct_episode)). |
| `run_id` | The pipeline run | The pipeline run | — ([ADR-0043](../decisions/0043-lineage-at-four-levels.md)) |
| `code_version` | The pipeline run | The pipeline run | — ([ADR-0043](../decisions/0043-lineage-at-four-levels.md)) |
