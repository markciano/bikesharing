# plus_p_list

## Table

- **Layer:** silver.
- **Type:** reference data (a dbt seed).
- **Description:** the AMBici stations with +P parking, where a bike can be left beside the docks when they are full, which no GBFS feed publishes.
- **Grain:** one row per AMBici station with +P.
- **Keys:**
  - Primary key: `station_id`.
  - Natural key: the same.
  - Foreign keys: —
- **History:** none: the list holds the current state, and [`dim_station`](dim-station.md) keeps its history as versions of each station.
- **Business process and questions:** feeds `has_plus_p` of [`dim_station`](dim-station.md), which DQM9 and the published answers read.
- **Sources:** [`nextbike-live.json`](../sources/ambici.md#nextbike-livejson) and [`station_information`](../sources/ambici.md#station_information) of AMBici, read when the list is rebuilt by hand every 3 months, with the [script of the spike](../../spikes/d005-data-model/README.md#11-plus-p), never by the pipeline ([d005 › D18](../designs/d005-data-model.md#d18-ambicis-p-stations), [d016 › D7](../designs/d016-station-stock-and-dimensions.md#d7-upkeep-of-the-p-list)).
- **Table rules:**
  - Transformation specs: TR45.
  - Runtime rules: —
- **Size:** 57 rows, as the AMBici FAQ states and nextbike's feed showed on 2026-11-12; it changes only when a rebuild finds stations that gained or lost +P.
- **Load:** every run, full, from the CSV; no incremental key.
- **Partitioning:** —

## Columns

| Column | Description | Type | Nullable | Accepted values | Example | SCD | Additivity |
|---|---|---|---|---|---|---|---|
| `station_id` | The station's ID in AMBici | string | no | — | `150867939` | — | — |
| `name` | The station's name, which only lets a reader check the list | string | no | — | `AMB - Diagonal I` | — | — |

## Mapping

### Table rules

- **TR45** `plus_p_list` shall hold one row per +P station, sorted by `station_id` ([d005 › D18](../designs/d005-data-model.md#d18-ambicis-p-stations)).

### Column rules

| Column | AMBici | Bicing | Rule |
|---|---|---|---|
| `station_id` | [`nextbike-live.json`](../sources/ambici.md#nextbike-livejson) › a place's `uid` | — | **TR68** `plus_p_list` shall hold each AMBici station whose place in `nextbike-live.json` has `place_type` 27 or 33, taking the place's `uid` as its `station_id` ([d005 › D18](../designs/d005-data-model.md#d18-ambicis-p-stations)). |
| `name` | [`station_information`](../sources/ambici.md#field-dictionary-1) › `data.stations[].name` | — | **TR46** `plus_p_list` shall hold each station's name from `station_information`, and no check date ([d005 › D18](../designs/d005-data-model.md#d18-ambicis-p-stations)). |
