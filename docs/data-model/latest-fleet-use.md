# latest_fleet_use

## Table

- **Layer:** gold.
- **Type:** fact: periodic snapshot, as a view: it is computed when read and not stored.
- **Description:** the use of the fleet at each capture of each system's latest complete day, the day that stands in for yesterday when yesterday is not complete. It gives the day's date, so the answer to Q5 says which day it is ([d016 › `latest_fleet_use`](../designs/d016-station-stock-and-dimensions.md#latest_fleet_use)).
- **Grain:** one row per capture without a volume drop of each system's latest complete day.
- **Keys:**
  - Primary key: `system`, `captured_at`.
  - Natural key: the same.
  - Foreign keys: `local_date` to [`dim_date`](dim-date.md), `system` to [`dim_system`](dim-system.md).
- **History:** —
- **Business process and questions:** [Station stock](../data-model.md#business-processes); it answers [Q5](../designs/d002-requirements.md#guiding-questions).
- **Sources:** [`fct_daily_fleet`](fct-daily-fleet.md), [`fct_system_capture`](fct-system-capture.md).
- **Table rules:**
  - Transformation specs: TR91.
  - Runtime rules: —
- **Size:** about 2,880 rows, one per minute of the day for each of the two systems; it does not grow.
- **Load:** none: a view, built and read only by the acceptance script ([d016 › Tests](../designs/d016-station-stock-and-dimensions.md#tests)).
- **Partitioning:** —

## Columns

| Column | Description | Type | Nullable | Accepted values | Example | SCD | Additivity |
|---|---|---|---|---|---|---|---|
| `system` | The bike sharing system | string | no | `ambici`, `bicing` | `bicing` | — | — |
| `captured_at` | The instant of the capture | timestamp in UTC | no | — | `2026-10-22T07:42:19Z` | — | — |
| `local_date` | The system's latest complete day, in Barcelona's local time | date | no | — | `2026-10-22` | — | — |
| `estimated_fleet` | The estimated vehicles of the system that day | integer | no | — | — | — | semi-additive: across systems, not over time |
| `num_vehicles_in_use` | The vehicles in use at the capture | integer | no | — | — | — | semi-additive: across systems, not over time |
| `share_in_use` | The share of the estimated fleet in use at the capture | decimal | no | — | — | — | non-additive |

## Mapping

### Table rules

- **TR91** `latest_fleet_use` shall hold, for each system, one row per capture without a volume drop of the system's latest `local_date` with `is_complete` true in `fct_daily_fleet`, with that day's `estimated_fleet` ([d016 › `latest_fleet_use`](../designs/d016-station-stock-and-dimensions.md#latest_fleet_use)).

### Column rules

| Column | AMBici | Bicing | Rule |
|---|---|---|---|
| `system` | [`fct_system_capture`](fct-system-capture.md) › `system` | [`fct_system_capture`](fct-system-capture.md) › `system` | TR91 |
| `captured_at` | [`fct_system_capture`](fct-system-capture.md) › `captured_at`, `has_volume_drop` | [`fct_system_capture`](fct-system-capture.md) › `captured_at`, `has_volume_drop` | TR91 |
| `local_date` | [`fct_daily_fleet`](fct-daily-fleet.md) › `local_date`, `is_complete` | [`fct_daily_fleet`](fct-daily-fleet.md) › `local_date`, `is_complete` | TR91 |
| `estimated_fleet` | [`fct_daily_fleet`](fct-daily-fleet.md) › `estimated_fleet` | [`fct_daily_fleet`](fct-daily-fleet.md) › `estimated_fleet` | TR91 |
| `num_vehicles_in_use` | Computed | Computed | **TR92** `latest_fleet_use` shall give as `num_vehicles_in_use` of a capture its day's `estimated_fleet` minus the capture's `num_vehicles_at_stations` in `fct_system_capture` ([d016 › `latest_fleet_use`](../designs/d016-station-stock-and-dimensions.md#latest_fleet_use)). |
| `share_in_use` | Computed | Computed | **TR93** `latest_fleet_use` shall give as `share_in_use` of a capture its `num_vehicles_in_use` over its `estimated_fleet` ([d016 › `latest_fleet_use`](../designs/d016-station-stock-and-dimensions.md#latest_fleet_use)). |
