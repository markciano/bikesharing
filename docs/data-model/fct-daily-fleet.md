# fct_daily_fleet

## Table

- **Layer:** gold.
- **Type:** fact: periodic snapshot.
- **Description:** the estimated fleet of each system and closed local day, with the moment of most use. An incomplete day keeps its row with no measures; the answer to Q5 takes the latest complete day when yesterday is not ([d016 › `fct_daily_fleet`](../designs/d016-station-stock-and-dimensions.md#fct_daily_fleet)). The use at each capture is computed when queried, joining [`fct_system_capture`](fct-system-capture.md) by system and day.
- **Grain:** one row per system and closed local day.
- **Keys:**
  - Primary key: `system`, `local_date`.
  - Natural key: the same.
  - Foreign keys: `local_date` to [`dim_date`](dim-date.md), `system` to [`dim_system`](dim-system.md).
- **History:** —
- **Business process and questions:** [Station stock](../data-model.md#business-processes); it answers [Q5](../designs/d002-requirements.md#guiding-questions).
- **Sources:** [`fct_system_capture`](fct-system-capture.md) and [`dim_date`](dim-date.md).
- **Table rules:**
  - Transformation specs: —
  - Runtime rules: [DQR10, DQR17](../data-quality.md#facts).
- **Size:** 2 rows per day, one per system; about 730 rows a year, all kept ([ADR-0021](../decisions/0021-retention-per-layer.md)).
- **Load:** once a day, in the daily update, every closed local day still missing, the oldest first ([d016 › When gold is updated](../designs/d016-station-stock-and-dimensions.md#when-gold-is-updated)); a day already computed is not computed again. Incremental key: `local_date`. The history from October 2026 is loaded once, after `fct_system_capture` ([d016 › First load of gold](../designs/d016-station-stock-and-dimensions.md#first-load-of-gold)).
- **Partitioning:** —

## Columns

| Column | Description | Type | Nullable | Accepted values | Example | SCD | Additivity |
|---|---|---|---|---|---|---|---|
| `system` | The bike sharing system | string | no | `ambici`, `bicing` | `bicing` | — | — |
| `local_date` | The day, in Barcelona's local time | date | no | — | `2026-10-22` | — | — |
| `is_complete` | Whether every hour of the day has a capture that can be trusted | boolean | no | — | — | — | — |
| `estimated_fleet` | The estimated vehicles of the system that day | integer | yes | — | — | — | semi-additive: across systems, not over time |
| `peak_use_captured_at` | The capture with the most vehicles in use that day | timestamp in UTC | yes | — | — | — | — |
| `peak_num_vehicles_in_use` | The vehicles in use at that capture | integer | yes | — | — | — | semi-additive: across systems, not over time |
| `run_id` | The pipeline run that wrote the row | string | no | — | — | — | — |
| `code_version` | The version of the code that wrote the row, a Git commit | string | no | — | — | — | — |

## Mapping

### Table rules

—

### Column rules

| Column | AMBici | Bicing | Rule |
|---|---|---|---|
| `system` | [`fct_system_capture`](fct-system-capture.md) › `system` | [`fct_system_capture`](fct-system-capture.md) › `system` | — |
| `local_date` | [`fct_system_capture`](fct-system-capture.md) › `local_date` | [`fct_system_capture`](fct-system-capture.md) › `local_date` | — |
| `is_complete` | [`fct_system_capture`](fct-system-capture.md) › `captured_at`, `has_volume_drop`; [`dim_date`](dim-date.md) › `hours_in_day` | [`fct_system_capture`](fct-system-capture.md) › `captured_at`, `has_volume_drop`; [`dim_date`](dim-date.md) › `hours_in_day` | **TR77** `fct_daily_fleet` shall mark a day as complete only when the day has ended and each of its hours, as many as its `hours_in_day`, has at least one capture of the system without a volume drop ([d016 › `fct_daily_fleet`](../designs/d016-station-stock-and-dimensions.md#fct_daily_fleet)). |
| `estimated_fleet` | [`fct_system_capture`](fct-system-capture.md) › `num_vehicles_at_stations` | [`fct_system_capture`](fct-system-capture.md) › `num_vehicles_at_stations` | **TR78** `fct_daily_fleet` shall store as `estimated_fleet` of a complete day the most `num_vehicles_at_stations` in one capture of the system that day, over the captures without a volume drop ([d016 › `fct_daily_fleet`](../designs/d016-station-stock-and-dimensions.md#fct_daily_fleet)). **TR79** If a day is not complete, then `fct_daily_fleet` shall store null as its `estimated_fleet`, `peak_use_captured_at` and `peak_num_vehicles_in_use` ([d016 › `fct_daily_fleet`](../designs/d016-station-stock-and-dimensions.md#fct_daily_fleet)). |
| `peak_use_captured_at` | [`fct_system_capture`](fct-system-capture.md) › `captured_at`, `num_vehicles_at_stations` | [`fct_system_capture`](fct-system-capture.md) › `captured_at`, `num_vehicles_at_stations` | **TR80** `fct_daily_fleet` shall store as `peak_use_captured_at` of a complete day the capture without a volume drop with the fewest `num_vehicles_at_stations` that day, the earliest one if several tie ([d016 › `fct_daily_fleet`](../designs/d016-station-stock-and-dimensions.md#fct_daily_fleet)). TR79. |
| `peak_num_vehicles_in_use` | Computed | Computed | **TR81** `fct_daily_fleet` shall store as `peak_num_vehicles_in_use` of a complete day its `estimated_fleet` minus the `num_vehicles_at_stations` of its `peak_use_captured_at` ([d016 › `fct_daily_fleet`](../designs/d016-station-stock-and-dimensions.md#fct_daily_fleet)). TR79. |
| `run_id` | The pipeline run | The pipeline run | — ([ADR-0043](../decisions/0043-lineage-at-four-levels.md)) |
| `code_version` | The pipeline run | The pipeline run | — ([ADR-0043](../decisions/0043-lineage-at-four-levels.md)) |
