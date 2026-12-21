# Lakehouse catalog

This catalog lists the Delta tables the pipeline keeps in the `bikesharing-lakehouse` bucket, and how each applies the Delta maintenance and access pattern of [ADR-0052](decisions/0052-delta-maintenance-and-access-pattern.md): it is opened once per run, partitioned by the range its readers filter by, read and merged only within that range, compacted without merging files within a range a reader prunes by, and vacuumed within its history. It is the reference for changing a table's settings and for adding a table.

Each table's settings have one source, `pipeline/src/bikesharing/core/settings.py`, and `bikesharing.shell.delta` is the only module that reads or writes the tables. This catalog explains how each value is chosen and names the constant that holds it, never the value itself, so the code stays the one place to read it.

## How to read an entry

[Tables](#tables) opens with a summary table, one row per table, that names the constant behind each setting. Each entry below it is headed by the table's name, the key of `TABLE_PATHS` in `settings.py` that maps it to its path in the bucket. It has five parts, always in this order:

- **Partitions:** the partition columns, in order, held in `PARTITION_COLUMNS` in `bikesharing.shell.delta`, and why each one.
- **Readers:** each call of `bikesharing.shell.delta` that reads or merges the table, and the range it states. A call that states no range reads the whole table.
- **Compaction:** what is compacted after each batch, for active partitions (those a later batch can still write to) and closed ones.
- **Retention:** which rows the daily maintenance deletes, if any.
- **Log and vacuum:** the checkpoint interval, vacuum and log cleanup, and how each value is computed.

## Worked example

`processed_objects` through one scheduled run:

1. **Opening:** the run opens the table once, creating it if missing with the properties of [`processed_objects` › Log and vacuum](#processed_objects). Every later call of the run reuses this handle, refreshed after the run's own writes.
2. **Discovery:** the run reads each system and feed's latest capture from the file statistics in the log, with no data read, then the keys recorded from that instant minus `LISTING_LOOKBACK`: only the `utc_date` partitions from that instant's date are read.
3. **Each batch:** dbt's capture volume reads the batch's system and feed over the window before the batch. The batch's objects are then recorded with a MERGE whose predicate names the batch's systems, feeds, `utc_date` partitions and `captured_at` range, so it rewrites no file outside them.
4. **After each batch:** the run compacts every partition the batch left over its rule: an active one at or over `COMPACTION_THRESHOLD["processed_objects"]` data files, and every closed one with more than one file. Each compaction writes a `table_compacted` event.
5. **Daily maintenance:** if the run starts within one schedule interval after `MAINTENANCE_LOCAL_TIME`, it vacuums the table and cleans its log after its last batch, writing `table_vacuumed` and `log_cleaned`. `processed_objects` has no retention, so it deletes no rows.

A run thus reads a number of files that depends on its window and on the commits since the last checkpoint, not on the table's history.

## Adding a table

A new table follows these steps, in order. Each names what checks it; where nothing does, the run's events and R2's request counts are the only signal.

1. **Name and path:** add the name to `TableName` and its path to `TABLE_PATHS` in `settings.py`. `TABLE_PATHS`' keys are the pipeline's tables, and every module and test takes a table's path from it.
2. **Entry:** add the table's row to the summary table and its entry under [Tables](#tables), following [How to read an entry](#how-to-read-an-entry). Checked by `tests/integration/test_lakehouse_catalog.py`, which fails when the catalog's table headings and `TABLE_PATHS`' keys differ, or when an entry lacks one of its five parts or has them out of order.
3. **Schema and partitions:** add the schema to `TABLE_SCHEMAS`, and the partition columns to `PARTITION_COLUMNS` and `DATE_PARTITION` in `bikesharing.shell.delta`, chosen from the ranges its readers filter by, as in [`processed_objects` › Partitions](#processed_objects). `ensure_tables` creates the table from them, so a missing entry fails its test of the table properties; no test checks the choice of columns.
4. **Readers:** add each read and MERGE to `bikesharing.shell.delta`, stating the table's range and naming the columns it returns, as in [`processed_objects` › Readers](#processed_objects). Import-linter checks that no other module of the package imports `deltalake`; no test checks that a call states its range.
5. **Checkpoint interval:** add the table to `CHECKPOINT_INTERVAL`, computed as in [`processed_objects` › Log and vacuum](#processed_objects). `ensure_tables`' test of the table properties runs once per key of `TABLE_PATHS`, so a table with no interval fails it; no test checks the formula.
6. **Compaction:** add the table to `COMPACTION_THRESHOLD` only if its readers read its active partitions whole, as in [`processed_objects` › Compaction](#processed_objects); a table with no entry compacts only its closed partitions. No test checks the choice.
7. **Retention:** add the table to `RETENTION_MONTHS` only if its layer's retention ([ADR-0021](decisions/0021-retention-per-layer.md)) bounds its rows, as in [`station_stock` › Retention](#station_stock); a table with no entry keeps all its rows. No test checks the choice.

## Tables

| Table | Layer | Partitions | Active partitions | Retention | Checkpoint |
|---|---|---|---|---|---|
| [`station_stock`](#station_stock) | Silver | `local_date` | Never compacted | `RETENTION_MONTHS` | `CHECKPOINT_INTERVAL` |
| [`processed_objects`](#processed_objects) | Control | `system`, `feed`, `utc_date` | `COMPACTION_THRESHOLD` | None | `CHECKPOINT_INTERVAL` |
| [`dim_station`](#dim_station) | Silver | None | `COMPACTION_THRESHOLD` | None | `CHECKPOINT_INTERVAL` |
| [`dim_date`](#dim_date) | Silver | None | Never compacted | None | `CHECKPOINT_INTERVAL` |
| [`dim_time_of_day`](#dim_time_of_day) | Silver | None | Never compacted | None | `CHECKPOINT_INTERVAL` |
| [`dim_system`](#dim_system) | Silver | None | Never compacted | None | `CHECKPOINT_INTERVAL` |
| [`plus_p_list`](#plus_p_list) | Silver | None | Never compacted | None | `CHECKPOINT_INTERVAL` |
| [`latest_station_count`](#latest_station_count) | Gold | None | `COMPACTION_THRESHOLD` | None | `CHECKPOINT_INTERVAL` |
| [`fct_system_capture`](#fct_system_capture) | Gold | `local_date` | Never compacted | None | `CHECKPOINT_INTERVAL` |
| [`fct_daily_fleet`](#fct_daily_fleet) | Gold | None | `COMPACTION_THRESHOLD` | None | `CHECKPOINT_INTERVAL` |
| [`fct_episode`](#fct_episode) | Gold | `local_date` | Never compacted | None | `CHECKPOINT_INTERVAL` |
| [`computed_days`](#computed_days) | Control | None | `COMPACTION_THRESHOLD` | None | `CHECKPOINT_INTERVAL` |

### `station_stock`

Silver table: one row per station and capture, the input of every gold model.

- **Partitions:** `local_date`, the Europe/Madrid date of `captured_at`, the fact row's local calendar key ([ADR-0041](decisions/0041-utc-timestamps-local-calendar-keys.md)). Its writers and readers both work by capture range, and retention deletes whole local months.
- **Readers:**
  - `merge_station_stock`: the batch's `local_date` partitions and its `captured_at` range, which the MERGE also prunes its target files by, through the source's statistics.
  - `station_stock_latest`: the `local_date` partition of each system's latest capture, and that `captured_at`.
- **Compaction:**
  - Active partitions are never compacted: both readers prune within the day by `captured_at`, which one file spanning the day would defeat. The table has no `COMPACTION_THRESHOLD` entry.
  - A partition is closed once its date is before the local date of the batch's latest capture minus `LISTING_LOOKBACK`, since no later batch writes to it. Every closed partition with more than one data file is compacted into one, found from the log, so a run that fails before compacting is caught up by the next.
- **Retention:** the daily maintenance deletes every partition whose local date is before the first day of the current local month minus `RETENTION_MONTHS["station_stock"]` months. The value is the number of whole months the longest gold window needs, so silver keeps the current month and those before it ([ADR-0021](decisions/0021-retention-per-layer.md)). With no partition to delete, it writes no commit.
- **Log and vacuum:** as for [`processed_objects`](#processed_objects), with the same inputs, so `CHECKPOINT_INTERVAL["station_stock"]` comes from the same formula.

### `processed_objects`

Control table: one row per bronze object the pipeline has processed, with its system, feed, capture instant, run ID and code version. Discovery reads it to skip what is already processed, and dbt reads it for the capture volume.

- **Partitions:** `system`, `feed` and `utc_date`, in that order:
  - `system` and `feed`: each feed reads only its own rows, and a new feed adds its own partitions.
  - `utc_date`: the UTC date of `captured_at`, the date in the bronze key. Every reader filters by UTC instants, so each range maps to whole partitions with no time-zone conversion.
- **Readers:**
  - `latest_processed`: no data read; per system and feed, the maximum of `captured_at`'s statistics over the files of its latest `utc_date` partition, from the log.
  - `processed_keys`: per system and feed, the `utc_date` partitions from its latest capture minus `LISTING_LOOKBACK`, and `captured_at` at or after that instant. A feed with no partition lists bronze from its start.
  - `processed_objects_recent`: the batch's system and feed, with `utc_date` and `captured_at` within the window of dbt's capture volume before the batch, `_VOLUME_WINDOW` in `bikesharing.shell.run`.
  - `record_processed`: a MERGE on `key` whose predicate adds the batch's systems, feeds, `utc_date` partitions and `captured_at` range, so it reads and rewrites only those files.
- **Compaction:**
  - Every reader reads a partition whole, so an active partition is compacted when a batch leaves it at or over `COMPACTION_THRESHOLD["processed_objects"]` data files. The value is the highest that keeps a run within the GetObject budget of [d010 › Done when](designs/d010-delta-maintenance-and-access.md#14-done-when), by the request arithmetic of [s019 › Verdict](spikes/s019-pipeline-run-time-r2-reads.md#53-verdict); a lower one saves under a second per run. The `table_compacted` events show whether another value runs better.
  - Closed partitions, as for `station_stock` but by UTC date, are compacted into one file each, so the table adds about one file per system, feed and day.
- **Retention:** none. The table has no `RETENTION_MONTHS` entry and keeps every row, since bronze keeps every object ([ADR-0021](decisions/0021-retention-per-layer.md)).
- **Log and vacuum:**
  - **Checkpoint interval:** `CHECKPOINT_INTERVAL["processed_objects"]`, the table's `delta.checkpointInterval`, is the N that minimizes the table's R2 requests per run, N = √(2 · c · a · w / o), rounded: `c` the commits per run (the MERGE, and a compaction now and then), `a` the Class A requests a checkpoint costs, `w` the weight of a Class A request against a Class B one in R2's free allowance, and `o` the opens per run that replay the log. N stays at or below the commits of 3 h of runs, so that any 3-hour window includes a checkpoint. The inputs and their sources are in [d010 › Checkpoint interval](designs/d010-delta-maintenance-and-access.md#checkpoint-interval); a change in them means computing N again.
  - **Vacuum:** the daily maintenance deletes the data files the log removed more than `VACUUM_RETENTION` ago, the table history of [ADR-0021](decisions/0021-retention-per-layer.md). It finds them from the log's tombstones, which each checkpoint drops after `TOMBSTONE_RETENTION`, the table's `delta.deletedFileRetentionDuration`. `TOMBSTONE_RETENTION` is longer than `VACUUM_RETENTION` by the number of daily vacuums that see each file, so vacuum catches up after missed days up to that number less one; a file whose tombstone is gone stays in R2 until a full vacuum. `tests/unit/core/test_settings.py` checks that `VACUUM_RETENTION` is the table history and below `TOMBSTONE_RETENTION`.
  - **Log cleanup:** the daily maintenance removes the log files older than the log's retention, `deltalake`'s default. `delta.enableExpiredLogCleanup` is off, so no commit lists `_delta_log/` to clean it.
  - **When:** the daily maintenance runs after the last batch of the run that starts within one schedule interval after `MAINTENANCE_LOCAL_TIME`, Europe/Madrid, an off-peak hour outside the slow hours of [s019 › Not verified](spikes/s019-pipeline-run-time-r2-reads.md#54-not-verified). Each task acts on the table's state, not on the date, so the next day does what a missed one left.

### `dim_station`

Silver dimension: one row per version of a station, with its validity period and the surrogate key, `station_key`, that each count stores ([d016 › `dim_station`](designs/d016-station-stock-and-dimensions.md#dim_station)).

- **Partitions:** none. The table grows with the versions of the stations, not with the captures, so it stays small, and the run cannot know a batch's stations before dbt reads its bronze files: a filter by station would read the same file.
- **Readers:**
  - `station_versions`: the whole table, for a batch of either feed, since a version ends where the next one starts and a change processed late takes its place in the history.
  - `current_station_versions`: the whole table, of which it returns the versions in force, those with no `valid_to`.
  - `merge_station_versions`: a MERGE on `station_key` over the whole table.
  - `table_files`: no data read; the table's data files, from the log.
- **Compaction:** any batch may write the table, so it is one partition always open: after each batch, `compact_table` compacts it whole when it holds at least `COMPACTION_THRESHOLD["dim_station"]` data files. Every reader reads it whole, so the value is that of `processed_objects`, for the same reason: each extra file is one more GetObject per read.
- **Retention:** none. The table has no `RETENTION_MONTHS` entry: it does not grow with the captures, and gold, kept indefinitely, joins its old rows to the old versions ([ADR-0021](decisions/0021-retention-per-layer.md)).
- **Log and vacuum:** as for [`processed_objects`](#processed_objects). The table is opened in every run but written only when a station changes, far below one commit per open, so the formula gives `CHECKPOINT_INTERVAL["dim_station"]` its lowest value; it rounds there below about 3.6 commits a day, so the value does not depend on how often stations change.

### `dim_date`

Silver dimension: one row per local calendar day, with its calendar attributes. It changes only with the code deployed, so it is one of `FIXED_TABLES` in `bikesharing.shell.delta`.

- **Partitions:** none: the table is small and read whole.
- **Readers:**
  - `stale_fixed_tables`: no data read; whether the run's code version wrote the table, from the minimum and maximum of `code_version` in the log.
  - `overwrite_fixed_table`: the whole table, replaced in one commit by the first run after a deployment.
  - `dates`: the whole table, of which it returns the rows of the days given.
- **Compaction:** never. The table is written whole, in one file, and has no `COMPACTION_THRESHOLD` entry.
- **Retention:** none. The table has no `RETENTION_MONTHS` entry: its rows are rewritten whole with each deployment.
- **Log and vacuum:** as for [`processed_objects`](#processed_objects). The table is opened in every run but written only after a deployment, far below one commit per open, so the formula gives `CHECKPOINT_INTERVAL["dim_date"]` its lowest value.

### `dim_time_of_day`

Silver dimension: one row per local minute of the day. One of `FIXED_TABLES`.

- **Partitions:** none, as for [`dim_date`](#dim_date).
- **Readers:** `stale_fixed_tables` and `overwrite_fixed_table`, as for [`dim_date`](#dim_date).
- **Compaction:** never, as for [`dim_date`](#dim_date).
- **Retention:** none, as for [`dim_date`](#dim_date).
- **Log and vacuum:** as for [`dim_date`](#dim_date), with `CHECKPOINT_INTERVAL["dim_time_of_day"]`.

### `dim_system`

Silver dimension: one row per bike sharing system, with its name. One of `FIXED_TABLES`.

- **Partitions:** none, as for [`dim_date`](#dim_date).
- **Readers:** `stale_fixed_tables` and `overwrite_fixed_table`, as for [`dim_date`](#dim_date).
- **Compaction:** never, as for [`dim_date`](#dim_date).
- **Retention:** none, as for [`dim_date`](#dim_date).
- **Log and vacuum:** as for [`dim_date`](#dim_date), with `CHECKPOINT_INTERVAL["dim_system"]`.

### `plus_p_list`

Silver reference table: one row per AMBici station of the project's +P list, which `dim_station` reads for `has_plus_p`. One of `FIXED_TABLES`: the list changes only with a rebuild deployed.

- **Partitions:** none, as for [`dim_date`](#dim_date).
- **Readers:** `stale_fixed_tables` and `overwrite_fixed_table`, as for [`dim_date`](#dim_date).
- **Compaction:** never, as for [`dim_date`](#dim_date).
- **Retention:** none, as for [`dim_date`](#dim_date).
- **Log and vacuum:** as for [`dim_date`](#dim_date), with `CHECKPOINT_INTERVAL["plus_p_list"]`.

### `latest_station_count`

Gold table: one row per station, with its latest count, which the published file shows.

- **Partitions:** none: one row per station, so the table stays small and is read whole.
- **Readers:**
  - `latest_station_counts`: the whole table.
  - `merge_latest_station_counts`: a MERGE on `system` and `station_id` over the whole table, which replaces a row only when the incoming `captured_at` is later.
- **Compaction:** as for [`dim_station`](#dim_station), with `COMPACTION_THRESHOLD["latest_station_count"]`: any batch may write the table, and its readers read it whole.
- **Retention:** none. The table has no `RETENTION_MONTHS` entry: gold is kept indefinitely ([ADR-0021](decisions/0021-retention-per-layer.md)).
- **Log and vacuum:** as for [`processed_objects`](#processed_objects). Each batch writes the table once, about one commit per open, as in [`station_stock`](#station_stock), so `CHECKPOINT_INTERVAL["latest_station_count"]` comes from the same formula and inputs.

### `fct_system_capture`

Gold fact table: one row per system and capture, with the measures of the whole system and of the quality of its feed.

- **Partitions:** `local_date`, as for [`station_stock`](#station_stock): its readers filter by whole local days.
- **Readers:**
  - `system_captures`: one system, in the `local_date` partitions of the days given.
  - `merge_system_captures`: the batch's `local_date` partitions and its `captured_at` range; insert only.
- **Compaction:** as for [`station_stock`](#station_stock): closed partitions only, into one file each. Its readers read closed days, so active partitions are never compacted and the table has no `COMPACTION_THRESHOLD` entry.
- **Retention:** none, as for [`latest_station_count`](#latest_station_count).
- **Log and vacuum:** as for [`latest_station_count`](#latest_station_count), with `CHECKPOINT_INTERVAL["fct_system_capture"]`.

### `fct_daily_fleet`

Gold fact table: one row per system and closed local day, with its estimated fleet and its moment of most use.

- **Partitions:** none: the table gains one row per system and day, so it stays small.
- **Readers:**
  - `daily_fleet`: the whole table.
  - `latest_complete_day`: one system's complete days.
  - `merge_daily_fleet`: a MERGE on `system` and `local_date` whose predicate names the one system and day it writes, whose row it replaces.
- **Compaction:** as for [`dim_station`](#dim_station), with `COMPACTION_THRESHOLD["fct_daily_fleet"]`, after the daily update that writes it.
- **Retention:** none, as for [`latest_station_count`](#latest_station_count).
- **Log and vacuum:** as for [`processed_objects`](#processed_objects). Only the runs of the daily update and of the daily maintenance use the table, and each update writes its day, about one commit per use, so `CHECKPOINT_INTERVAL["fct_daily_fleet"]` comes from the same formula.

### `fct_episode`

Gold fact table: one row per period in which a station was empty or full. An episode that crosses midnight keeps its row, which the daily update extends.

- **Partitions:** `local_date`, the local day the episode started, the one date of its row that never changes: the end moves while the episode runs, and would move the row between partitions.
- **Readers:**
  - `running_episodes`: one system, in the partitions before the day computed whose files may hold an episode that was running when that day began. They are found from the statistics of `is_running` and `ended_at` in the log, with no data read, since `deltalake`'s query engine skips no file by a boolean's statistics.
  - `episodes_started`: one system, in the `local_date` partitions of the days given.
  - `merge_episodes`: a MERGE on `system`, `station_id`, `episode_type` and `started_at`, whose predicate names the system and the start days of the rows it writes.
- **Compaction:** the daily update, the table's one writer, compacts into one file each partition it leaves with more than one. The table has no `COMPACTION_THRESHOLD` entry.
- **Retention:** none, as for [`latest_station_count`](#latest_station_count).
- **Log and vacuum:** as for [`fct_daily_fleet`](#fct_daily_fleet), with `CHECKPOINT_INTERVAL["fct_episode"]`.

### `computed_days`

Control table: one row per daily table of gold, system and closed local day it holds, with the run and the code version that computed it. The daily update reads it to know which days are missing; removing a day's rows makes it compute the day again.

- **Partitions:** none: the table gains one row per daily table, system and day, so it stays small.
- **Readers:**
  - `computed_local_dates`: the days of one daily table and system.
  - `record_computed_day`: a MERGE on `table_name`, `system` and `local_date` over the whole table; insert only.
- **Compaction:** as for [`fct_daily_fleet`](#fct_daily_fleet), with `COMPACTION_THRESHOLD["computed_days"]`.
- **Retention:** none. The table has no `RETENTION_MONTHS` entry: the daily update looks for missing days from the earliest one recorded, so deleting rows would move that start.
- **Log and vacuum:** as for [`fct_daily_fleet`](#fct_daily_fleet), with `CHECKPOINT_INTERVAL["computed_days"]`.
