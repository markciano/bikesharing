# dim_system

## Table

- **Layer:** silver.
- **Type:** dimension.
- **Description:** the two bike sharing systems the project follows, AMBici and Bicing, which every question compares.
- **Grain:** one row per system.
- **Keys:**
  - Primary key: `system`.
  - Natural key: the same.
  - Foreign keys: —
- **History:** none: the attributes of a system never change (SCD type 0).
- **Business process and questions:** System, a conformed dimension of the [bus matrix](../data-model.md#bus-matrix), shared by every fact.
- **Sources:** — (fixed values).
- **Table rules:**
  - Transformation specs: —
  - Runtime rules: [DQR7](../data-quality.md#dimensions).
- **Size:** 2 rows; no growth.
- **Load:** once, full; no incremental key.
- **Partitioning:** —

## Columns

| Column | Description | Type | Nullable | Accepted values | Example | SCD | Additivity |
|---|---|---|---|---|---|---|---|
| `system` | The system's ID, as the bronze keys and every fact hold it | string | no | `ambici`, `bicing` | `bicing` | 0 | — |
| `name` | The system's name, as its operator writes it | string | no | `AMBici`, `Bicing` | `Bicing` | 0 | — |
| `run_id` | The pipeline run that wrote the row | string | no | — | — | — | — |
| `code_version` | The version of the code that wrote the row, a Git commit | string | no | — | — | — | — |

## Mapping

### Table rules

—

### Column rules

| Column | AMBici | Bicing | Rule |
|---|---|---|---|
| `system` | `ambici` | `bicing` | — |
| `name` | `AMBici` | `Bicing` | **TR63** `dim_system` shall name each system as its operator writes it: `AMBici` for `ambici` and `Bicing` for `bicing` ([d016 › `dim_date`, `dim_time_of_day` and `dim_system`](../designs/d016-station-stock-and-dimensions.md#dim_date-dim_time_of_day-and-dim_system)). |
| `run_id` | The pipeline run | The pipeline run | — ([ADR-0043](../decisions/0043-lineage-at-four-levels.md)) |
| `code_version` | The pipeline run | The pipeline run | — ([ADR-0043](../decisions/0043-lineage-at-four-levels.md)) |
