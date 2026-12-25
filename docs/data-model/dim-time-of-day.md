# dim_time_of_day

## Table

- **Layer:** silver.
- **Type:** dimension.
- **Description:** the minutes of a local day, in `Europe/Madrid`, that the facts group by, with their hour and minute.
- **Grain:** one row per minute of the day.
- **Keys:**
  - Primary key: `local_minute`.
  - Natural key: the same.
  - Foreign keys: —
- **History:** none: the attributes of a minute never change (SCD type 0).
- **Business process and questions:** Time of day, a conformed dimension of the [bus matrix](../data-model.md#bus-matrix), shared by every fact.
- **Sources:** — (generated).
- **Table rules:**
  - Transformation specs: —
  - Runtime rules: [DQR9](../data-quality.md#dimensions).
- **Size:** 1,440 rows; no growth.
- **Load:** once, full; no incremental key.
- **Partitioning:** —

## Columns

| Column | Description | Type | Nullable | Accepted values | Example | SCD | Additivity |
|---|---|---|---|---|---|---|---|
| `local_minute` | The minute of the day in Barcelona's local time, from 0 to 1439 | integer | no | — | `582` | 0 | — |
| `hour` | The hour of the minute, from 0 to 23 | integer | no | — | `9` | 0 | — |
| `minute` | The minute within its hour, from 0 to 59 | integer | no | — | `42` | 0 | — |
| `run_id` | The pipeline run that wrote the row | string | no | — | — | — | — |
| `code_version` | The version of the code that wrote the row, a Git commit | string | no | — | — | — | — |

## Mapping

### Table rules

—

### Column rules

| Column | AMBici | Bicing | Rule |
|---|---|---|---|
| `local_minute` | — | — | — |
| `hour` | — | — | **TR62** `dim_time_of_day` shall derive `hour` as the whole number of hours in `local_minute`, and `minute` as the minutes left over ([d016 › `dim_date`, `dim_time_of_day` and `dim_system`](../designs/d016-station-stock-and-dimensions.md#dim_date-dim_time_of_day-and-dim_system)). |
| `minute` | — | — | TR62 |
| `run_id` | The pipeline run | The pipeline run | — ([ADR-0043](../decisions/0043-lineage-at-four-levels.md)) |
| `code_version` | The pipeline run | The pipeline run | — ([ADR-0043](../decisions/0043-lineage-at-four-levels.md)) |
