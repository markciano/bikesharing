# dim_station

## Table

- **Layer:** silver.
- **Type:** dimension.
- **Description:** the stations of both systems, one row for each version of their attributes, so that each count reads its station as it was at the capture.
- **Grain:** one row per station and version.
- **Keys:**
  - Primary key: `station_key`.
  - Natural key: `system`, `station_id`, `valid_from`.
  - Foreign keys: `system` to [`dim_system`](dim-system.md).
- **History:** SCD type 2: a change of any attribute adds a version with its validity period, and the earlier one is kept.
- **Business process and questions:** Station, a conformed dimension of the [bus matrix](../data-model.md#bus-matrix), shared by every fact.
- **Sources:** `station_information` of [AMBici](../sources/ambici.md#station_information) and of [Bicing](../sources/bicing.md#station_information); `station_status` of [AMBici](../sources/ambici.md#station_status) and of [Bicing](../sources/bicing.md#station_status), for a station whose attributes have not arrived; and [`plus_p_list`](plus-p-list.md).
- **Table rules:**
  - Transformation specs: TR28, TR30.
  - Runtime rules: [DQR15](../data-quality.md#dimensions).
- **Size:** about 785 rows at the first load, one per station: 238 of AMBici and 547 of Bicing. At most about 2,100 versions a year, if each change of `station_information` seen in October 2026 (4 of AMBici and 68 of Bicing in 12.5 days) changed one of its five attributes in one station; corrected when the table is built.
- **Load:** every run, incremental, the batches of `station_information` before those of `station_status` ([d016 › Reading `station_information`](../designs/d016-station-stock-and-dimensions.md#reading-station_information)); a version is added, completed or closed, and never deleted. Incremental key: the capture time of the bronze object, which becomes `valid_from`.
- **Partitioning:** —

## Columns

| Column | Description | Type | Nullable | Accepted values | Example | SCD | Additivity |
|---|---|---|---|---|---|---|---|
| `station_key` | The version's key, which each count stores | string | no | — | — | — | — |
| `system` | The bike sharing system | string | no | `ambici`, `bicing` | `bicing` | 0 | — |
| `station_id` | The station's ID in its system; both systems can use the same ID | string | no | — | `1` | 0 | — |
| `name` | The station's public name | string | no | — | `GRAN VIA CORTS CATALANES, 760` | 2 | — |
| `latitude` | The station's latitude, in WGS 84 degrees | double | yes | — | `41.3979779` | 2 | — |
| `longitude` | The station's longitude, in WGS 84 degrees | double | yes | — | `2.1801069` | 2 | — |
| `capacity` | The station's docks, as its system counts them | integer | yes | — | `46` | 2 | — |
| `has_plus_p` | Whether the station is in `plus_p_list` | boolean | no | — | `false` | 2 | — |
| `is_inferred` | Whether the version was created before the station's attributes arrived, which have not arrived yet | boolean | no | — | `false` | — | — |
| `valid_from` | The capture from which the version is in force | timestamp in UTC | no | — | — | — | — |
| `valid_to` | The capture from which the next version is in force; null in the version in force | timestamp in UTC | yes | — | — | — | — |
| `run_id` | The pipeline run that last wrote the row | string | no | — | — | — | — |
| `code_version` | The version of the code that last wrote the row, a Git commit | string | no | — | — | — | — |

## Mapping

### Table rules

- **TR28** When any attribute of a station changes, `dim_station` shall add a new version of the station with its validity period, keeping the earlier one (SCD type 2) ([d005 › D5](../designs/d005-data-model.md#d5-conformed-dimensions)).
- **TR30** If a station in the archive's stock is absent from real-time `station_information`, then `dim_station` shall hold one inferred member for its `station_id`, never completed afterwards ([d005 › D30](../designs/d005-data-model.md#d30-archive-stations-with-no-attributes)).

### Column rules

| Column | AMBici | Bicing | Rule |
|---|---|---|---|
| `station_key` | Computed | Computed | **TR64** `dim_station` shall compute each version's `station_key` once, when the version is created, as the MD5 of its `system`, `station_id` and `valid_from` joined by `-`, with `valid_from` written in UTC as ISO 8601 with microseconds ([d016 › `dim_station`](../designs/d016-station-stock-and-dimensions.md#dim_station)). |
| `system` | The bronze object's key | The bronze object's key | — |
| `station_id` | [`station_information`](../sources/ambici.md#field-dictionary-1) › `data.stations[].station_id`, or [`station_status`](../sources/ambici.md#field-dictionary) › `data.stations[].station_id` before the attributes arrive | [`station_information`](../sources/bicing.md#field-dictionary-1) › `data.stations[].station_id`, or [`station_status`](../sources/bicing.md#field-dictionary) › `data.stations[].station_id` before the attributes arrive | — |
| `name` | [`station_information`](../sources/ambici.md#field-dictionary-1) › `data.stations[].name` | [`station_information`](../sources/bicing.md#field-dictionary-1) › `data.stations[].name[].text`, where `language` is `ca` | **TR32** `dim_station` shall keep a station's name as published, trimmed of leading and trailing spaces, taking the `ca` entry of Bicing's localised `name` ([d005 › D12](../designs/d005-data-model.md#d12-station-names)). **TR31** While a station's attributes have not arrived, `dim_station` shall store `Unknown` as its name and null as its latitude, longitude and capacity ([d005 › D30](../designs/d005-data-model.md#d30-archive-stations-with-no-attributes), [d016 › `dim_station`](../designs/d016-station-stock-and-dimensions.md#dim_station)). |
| `latitude` | [`station_information`](../sources/ambici.md#field-dictionary-1) › `data.stations[].lat` | [`station_information`](../sources/bicing.md#field-dictionary-1) › `data.stations[].lat` | **TR65** `dim_station` shall keep a station's latitude, longitude and capacity as each source publishes them, and null when a source omits its optional `capacity` ([d016 › `dim_station`](../designs/d016-station-stock-and-dimensions.md#dim_station)). TR31. |
| `longitude` | [`station_information`](../sources/ambici.md#field-dictionary-1) › `data.stations[].lon` | [`station_information`](../sources/bicing.md#field-dictionary-1) › `data.stations[].lon` | TR65, TR31 |
| `capacity` | [`station_information`](../sources/ambici.md#field-dictionary-1) › `data.stations[].capacity` | [`station_information`](../sources/bicing.md#field-dictionary-1) › `data.stations[].capacity` | TR65, TR31 |
| `has_plus_p` | [`plus_p_list`](plus-p-list.md) › `station_id` | — | **TR44** `dim_station` shall mark +P as true for a station in `plus_p_list` and false for every other, never null ([d005 › D18](../designs/d005-data-model.md#d18-ambicis-p-stations)). |
| `is_inferred` | Computed | Computed | **TR66** `dim_station` shall mark `is_inferred` as true in a version created from `station_status` before the station's attributes arrived, until they arrive, and as false in every other version ([d016 › `dim_station`](../designs/d016-station-stock-and-dimensions.md#dim_station)). |
| `valid_from` | The capture time of the bronze object | The capture time of the bronze object | **TR67** `dim_station` shall start a station's first version at the first capture in which the station appears, in `station_status` or `station_information`, and each later version at the capture of the `station_information` in which an attribute changed; and shall end each version at the start of the next one, with `valid_to` null in the version in force, whatever the order in which the captures are processed ([d016 › `dim_station`](../designs/d016-station-stock-and-dimensions.md#dim_station)). |
| `valid_to` | Computed | Computed | TR67 |
| `run_id` | The pipeline run | The pipeline run | — ([ADR-0043](../decisions/0043-lineage-at-four-levels.md)) |
| `code_version` | The pipeline run | The pipeline run | — ([ADR-0043](../decisions/0043-lineage-at-four-levels.md)) |
