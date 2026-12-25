# dim_date

## Table

- **Layer:** silver.
- **Type:** dimension.
- **Description:** the local calendar days, in `Europe/Madrid`, that the facts group by, with the attributes a question filters by: weekday, weekend, holiday and length of the day.
- **Grain:** one row per local day.
- **Keys:**
  - Primary key: `local_date`.
  - Natural key: the same.
  - Foreign keys: —
- **History:** none: the attributes of a day never change (SCD type 0).
- **Business process and questions:** Date, a conformed dimension of the [bus matrix](../data-model.md#bus-matrix), shared by every fact.
- **Sources:** — (generated from the calendar).
- **Table rules:**
  - Transformation specs: TR57.
  - Runtime rules: [DQR8](../data-quality.md#dimensions).
- **Size:** 3,683 rows, from 2025-12-01 to 2035-12-31; no growth.
- **Load:** once, full; no incremental key.
- **Partitioning:** —

## Columns

| Column | Description | Type | Nullable | Accepted values | Example | SCD | Additivity |
|---|---|---|---|---|---|---|---|
| `local_date` | The day, in Barcelona's local time | date | no | — | `2026-10-12` | 0 | — |
| `year` | The year of the day | integer | no | — | `2026` | 0 | — |
| `month` | The month of the day, from 1 to 12 | integer | no | `1`, `2`, `3`, `4`, `5`, `6`, `7`, `8`, `9`, `10`, `11`, `12` | `10` | 0 | — |
| `day` | The day of the month, from 1 to 31 | integer | no | — | `12` | 0 | — |
| `iso_weekday` | The day of the week, from 1 (Monday) to 7 (Sunday) | integer | no | `1`, `2`, `3`, `4`, `5`, `6`, `7` | `1` | 0 | — |
| `is_weekend` | Whether the day is a Saturday or a Sunday | boolean | no | — | `false` | 0 | — |
| `is_holiday` | Whether the day is a public holiday of Spain and Catalonia | boolean | no | — | `true` | 0 | — |
| `hours_in_day` | The hours the local day lasts: 23 or 25 on the days of a clock change | integer | no | `23`, `24`, `25` | `24` | 0 | — |
| `run_id` | The pipeline run that wrote the row | string | no | — | — | — | — |
| `code_version` | The version of the code that wrote the row, a Git commit | string | no | — | — | — | — |

## Mapping

### Table rules

- **TR57** `dim_date` shall hold every day from 2025-12-01, the first day of Bicing's status archive that `station_stock` takes (TR2), to 2035-12-31 ([d016 › `dim_date`, `dim_time_of_day` and `dim_system`](../designs/d016-station-stock-and-dimensions.md#dim_date-dim_time_of_day-and-dim_system)).

### Column rules

| Column | AMBici | Bicing | Rule |
|---|---|---|---|
| `local_date` | — | — | TR57 |
| `year` | — | — | **TR58** `dim_date` shall derive `year`, `month`, `day` and `iso_weekday` from `local_date`, with the weekday numbered as ISO 8601 does, 1 for Monday to 7 for Sunday ([d016 › `dim_date`, `dim_time_of_day` and `dim_system`](../designs/d016-station-stock-and-dimensions.md#dim_date-dim_time_of_day-and-dim_system)). |
| `month` | — | — | TR58 |
| `day` | — | — | TR58 |
| `iso_weekday` | — | — | TR58 |
| `is_weekend` | — | — | **TR59** `dim_date` shall mark `is_weekend` as true on Saturdays and Sundays, and false on every other day ([d016 › `dim_date`, `dim_time_of_day` and `dim_system`](../designs/d016-station-stock-and-dimensions.md#dim_date-dim_time_of_day-and-dim_system)). |
| `is_holiday` | — | — | **TR60** `dim_date` shall mark `is_holiday` as true on 1 and 6 January, 1 May, 24 June, 15 August, 11 September, 12 October, 1 November, and 6, 8, 25 and 26 December, except when one falls on a Sunday, and on Good Friday and Easter Monday; and as false on every other day, local holidays included ([d016 › `dim_date`, `dim_time_of_day` and `dim_system`](../designs/d016-station-stock-and-dimensions.md#dim_date-dim_time_of_day-and-dim_system)). |
| `hours_in_day` | — | — | **TR61** `dim_date` shall store as `hours_in_day` the hours between the start of the local day and the start of the next one in `Europe/Madrid`: 23 on the day the clock goes forward, 25 on the day it goes back, and 24 on every other day ([d016 › `dim_date`, `dim_time_of_day` and `dim_system`](../designs/d016-station-stock-and-dimensions.md#dim_date-dim_time_of_day-and-dim_system)). |
| `run_id` | The pipeline run | The pipeline run | — ([ADR-0043](../decisions/0043-lineage-at-four-levels.md)) |
| `code_version` | The pipeline run | The pipeline run | — ([ADR-0043](../decisions/0043-lineage-at-four-levels.md)) |
