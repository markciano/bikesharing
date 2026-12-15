# fct_network_change

## Table

- **Layer:** gold.
- **Type:** fact: transaction.
- **Description:** each change to the station network that the feed shows with a clear signal: a station added, removed, reopened or relocated. A row is never corrected by a later change: a station that comes back adds its `Reopened` row and keeps the `Removed` one. The stations of each system's first capture are the starting point and have no row.
- **Grain:** one row per station, change type and date of the change.
- **Keys:**
  - Primary key: `system`, `station_id`, `change_type`, `changed_at`.
  - Natural key: the same.
  - Foreign keys: `local_date` to [`dim_date`](dim-date.md), `local_minute` to [`dim_time_of_day`](dim-time-of-day.md), `system` to [`dim_system`](dim-system.md), `station_key` to [`dim_station`](dim-station.md).
- **History:** —
- **Business process and questions:** [Station stock](../data-model.md#business-processes); it answers [Q8](../designs/d002-requirements.md#guiding-questions).
- **Sources:** [`station_stock`](station-stock.md), [`dim_station`](dim-station.md), [`latest_station_count`](latest-station-count.md) and [`fct_system_capture`](fct-system-capture.md).
- **Table rules:**
  - Transformation specs: [TR51](../data-model.md#dimensions).
  - Runtime rules: [DQR19](../data-quality.md#facts).
- **Size:** a few rows per month. Bicing's archive of March to June 2026 shows 5 stations that disappeared, 2 of which came back, and 3 moves of 50 m or more ([d016 › D6](../designs/d016-station-stock-and-dimensions.md#d6-changes-to-the-station-network)). A removal is written 90 days after its date, so the first ones can appear in January 2027.
- **Load:** once a day, in the daily update, one closed local day at a time, the oldest first ([d016 › When gold is updated](../designs/d016-station-stock-and-dimensions.md#when-gold-is-updated)); a MERGE on the primary key adds only the changes the table does not hold, and never updates a row. Incremental key: the local date of the counts. The history from October 2026 is loaded once ([d016 › First load of gold](../designs/d016-station-stock-and-dimensions.md#first-load-of-gold)).
- **Partitioning:** —

## Columns

| Column | Description | Type | Nullable | Accepted values | Example | SCD | Additivity |
|---|---|---|---|---|---|---|---|
| `system` | The bike sharing system | string | no | `ambici`, `bicing` | `bicing` | — | — |
| `station_id` | The station's ID in its system; both systems can use the same ID | string | no | — | — | — | — |
| `change_type` | Whether the station joined the network, left it, came back or moved | string | no | `Added`, `Removed`, `Reopened`, `Relocated` | — | — | — |
| `changed_at` | The date of the change, as its change type sets | timestamp in UTC | no | — | — | — | — |
| `station_key` | The version of the station in force at `changed_at`; for a relocation, the one with the new location | string | no | — | — | — | — |
| `local_date` | The date of the change in Barcelona's local time | date | no | — | — | — | — |
| `local_minute` | The minute of the day of the change in Barcelona's local time, from 0 to 1439 | integer | no | — | — | — | — |
| `previous_latitude` | The latitude of the reference location before a relocation, in WGS 84 degrees; null in the other changes | double | yes | — | — | — | — |
| `previous_longitude` | The longitude of the reference location before a relocation, in WGS 84 degrees; null in the other changes | double | yes | — | — | — | — |
| `distance_m` | The metres between the reference location before a relocation and the new one; null in the other changes | double | yes | — | — | — | non-additive |
| `run_id` | The pipeline run that wrote the row | string | no | — | — | — | — |
| `code_version` | The version of the code that wrote the row, a Git commit | string | no | — | — | — | — |

## Mapping

| Column | AMBici | Bicing | Rule |
|---|---|---|---|
| `system` | [`station_stock`](station-stock.md) › `system`; [`dim_station`](dim-station.md) › `system` | [`station_stock`](station-stock.md) › `system`; [`dim_station`](dim-station.md) › `system` | — |
| `station_id` | [`station_stock`](station-stock.md) › `station_id`; [`dim_station`](dim-station.md) › `station_id` | [`station_stock`](station-stock.md) › `station_id`; [`dim_station`](dim-station.md) › `station_id` | — |
| `change_type` | [`station_stock`](station-stock.md) › `is_installed`, `captured_at`; [`latest_station_count`](latest-station-count.md) › `captured_at`; [`fct_system_capture`](fct-system-capture.md) › `captured_at`, `local_date`; [`dim_station`](dim-station.md) › `latitude`, `longitude`, `valid_from` | [`station_stock`](station-stock.md) › `is_installed`, `captured_at`; [`latest_station_count`](latest-station-count.md) › `captured_at`; [`fct_system_capture`](fct-system-capture.md) › `captured_at`, `local_date`; [`dim_station`](dim-station.md) › `latitude`, `longitude`, `valid_from` | **TR90** When a station that its system's first capture does not list has its first count with `is_installed` true, Network changes shall record an `Added` change with that count's `captured_at` as `changed_at` ([d016 › Network changes](../designs/d016-station-stock-and-dimensions.md#network-changes)). **TR91** When the system of a station has been captured on 90 local dates after the local date of the station's last count, and no count of the station has come since, Network changes shall record a `Removed` change with that last count's `captured_at` as `changed_at` ([d016 › Network changes](../designs/d016-station-stock-and-dimensions.md#network-changes)). **TR92** When a station with a `Removed` change has its first count with `is_installed` true after that change's `changed_at`, Network changes shall record a `Reopened` change with that count's `captured_at` as `changed_at`, and keep the `Removed` change ([d016 › Network changes](../designs/d016-station-stock-and-dimensions.md#network-changes)). **TR93** When the latitude and longitude of a version of a station are 50 m or more from the station's reference location, Network changes shall record a `Relocated` change with that version's `valid_from` as `changed_at`, store the reference location in `previous_latitude` and `previous_longitude`, and take the version's location as the new reference location; the first reference location is that of the station's first version with a latitude and longitude, and a version without them is skipped ([d016 › Network changes](../designs/d016-station-stock-and-dimensions.md#network-changes)). |
| `changed_at` | [`station_stock`](station-stock.md) › `captured_at`; [`latest_station_count`](latest-station-count.md) › `captured_at`; [`dim_station`](dim-station.md) › `valid_from` | [`station_stock`](station-stock.md) › `captured_at`; [`latest_station_count`](latest-station-count.md) › `captured_at`; [`dim_station`](dim-station.md) › `valid_from` | TR90, TR91, TR92, TR93 |
| `station_key` | From [`dim_station`](dim-station.md) | From [`dim_station`](dim-station.md) | **TR94** Each row of Network changes shall store as `station_key` the key of the version of its station in force at its `changed_at` ([d016 › Network changes](../designs/d016-station-stock-and-dimensions.md#network-changes)). |
| `local_date` | From `changed_at` | From `changed_at` | [TR51](../data-model.md#dimensions) |
| `local_minute` | From `changed_at` | From `changed_at` | [TR51](../data-model.md#dimensions) |
| `previous_latitude` | [`dim_station`](dim-station.md) › `latitude` | [`dim_station`](dim-station.md) › `latitude` | TR93. In the other change types it is null. |
| `previous_longitude` | [`dim_station`](dim-station.md) › `longitude` | [`dim_station`](dim-station.md) › `longitude` | TR93. In the other change types it is null. |
| `distance_m` | Computed | Computed | **TR95** Network changes shall store as `distance_m` of a `Relocated` change the great-circle distance (haversine), in metres, between its previous and its new location in WGS 84, and null in the other change types ([d016 › Network changes](../designs/d016-station-stock-and-dimensions.md#network-changes)). |
| `run_id` | The pipeline run | The pipeline run | — ([ADR-0043](../decisions/0043-lineage-at-four-levels.md)) |
| `code_version` | The pipeline run | The pipeline run | — ([ADR-0043](../decisions/0043-lineage-at-four-levels.md)) |
