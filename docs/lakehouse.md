# Lakehouse catalog

This catalog lists the Delta tables the pipeline keeps in the `bikesharing-lakehouse` bucket: what each one holds, who reads it and how it is maintained. It is the reference for changing a table's settings and for adding a table. The pattern all of them follow is decided in [ADR-0052](decisions/0052-delta-maintenance-and-access-pattern.md).

The numbers behind the settings, such as how many months are kept, live only in `pipeline/src/bikesharing/core/settings.py`; the catalog names the constant that holds each one. `bikesharing.shell.delta` is the only module that reads or writes the tables; the owner also reads them with SQL ([Querying the lakehouse with SQL](lakehouse-sql-access.md)).

## How to read an entry

[Tables](#tables) opens with a summary, one row per table. Each table then has an entry, headed by its name in `settings.py`, with what one row is and five parts:

- **Partitions:** the columns that split the table into folders, so that a reader opens only the ones it needs.
- **Readers:** the functions of `bikesharing.shell.delta` that read or write the table, and which part of it each one reads.
- **Compaction:** when its small files are merged into one.
- **Retention:** which rows are deleted with time, if any.
- **Checkpoint:** how often Delta summarizes the table's log.

[Maintenance](#maintenance) explains how compaction, checkpoints and the daily maintenance work.

## Worked example

`processed_objects` through one scheduled run:

1. **Opening:** the run opens the table once and uses it until it ends. Delta reads the last checkpoint and the few log files after it.
2. **Finding what is new:** the run looks up each feed's latest capture in the log, then reads the objects recorded since shortly before it. Older days are not opened.
3. **Each batch:** once a batch is processed, its objects are added to the table, touching only the partitions of the batch.
4. **Compaction:** if the current day has reached `COMPACTION_THRESHOLD` files, they are merged into one. So are those of any past day that still has several.
5. **Daily maintenance:** in one run a day, the files that compaction replaced days ago are deleted, and so are the old log files.

A run therefore reads about the same number of files however long the table's history is.

## Tables

| Table | Layer | Partitions | Compaction | Retention | Checkpoint |
|---|---|---|---|---|---|
| [`station_stock`](#station_stock) | Silver | `local_date` | Closed days | `RETENTION_MONTHS` | Every several commits |
| [`processed_objects`](#processed_objects) | Control | `system`, `feed`, `utc_date` | Closed days, and the current one at the threshold | None | Every several commits |
| [`dim_station`](#dim_station) | Silver | None | Whole table, at the threshold | None | Every commit |
| [`dim_date`](#dim_date) | Silver | None | Never | None | Every commit |
| [`dim_time_of_day`](#dim_time_of_day) | Silver | None | Never | None | Every commit |
| [`dim_system`](#dim_system) | Silver | None | Never | None | Every commit |
| [`plus_p_list`](#plus_p_list) | Silver | None | Never | None | Every commit |
| [`latest_station_count`](#latest_station_count) | Gold | None | Whole table, at the threshold | None | Every several commits |
| [`fct_system_capture`](#fct_system_capture) | Gold | `local_date` | Closed days | None | Every several commits |
| [`fct_daily_fleet`](#fct_daily_fleet) | Gold | None | Whole table, at the threshold | None | Every several commits |
| [`fct_episode`](#fct_episode) | Gold | `local_date` | Every day the update writes | None | Every several commits |
| [`computed_days`](#computed_days) | Control | None | Whole table, at the threshold | None | Every several commits |

### `station_stock`

Silver table: one row per station and capture, the input of every gold model.

- **Partitions:** `local_date`, the capture's date in Barcelona, since the table is read by range of captures and deleted by whole months.
- **Readers:**
  - `merge_station_stock`: adds a batch's counts, reading only the days and the capture range of the batch.
- **Compaction:** closed days only, into one file each. The current day keeps its small files, since its readers need only a few captures of it.
- **Retention:** the current month and the `RETENTION_MONTHS` before it, which is what the longest gold calculation needs ([ADR-0021](decisions/0021-retention-per-layer.md)).
- **Checkpoint:** every several commits, since each batch writes the table.

### `processed_objects`

Control table: one row per bronze object the pipeline has processed. Each run reads it to skip what is already processed, and dbt reads it to check the volume of captures.

- **Partitions:** `system`, `feed` and `utc_date`, since every reader asks for one feed of one system over a range of UTC instants.
- **Readers:**
  - `latest_processed`: finds each feed's latest capture from the log, with no data read.
  - `processed_keys`: reads each feed's objects from its latest capture minus `LISTING_LOOKBACK`.
  - `processed_objects_recent`: reads one feed's captures over the window before the batch, for dbt's check.
  - `record_processed`: adds a batch's objects, reading only the partitions and the capture range of the batch.
- **Compaction:** closed days into one file each, and the current day when it reaches `COMPACTION_THRESHOLD` files, since its readers need the whole partition.
- **Retention:** none; bronze keeps every object, so the table keeps every row.
- **Checkpoint:** every several commits, since each batch writes the table.

### `dim_station`

Silver dimension: one row per version of a station, with the period it was valid. Each count stores the key of its version, `station_key`.

- **Partitions:** none; the table grows only when a station changes, so it stays small.
- **Readers:**
  - `station_versions`: reads the whole table, since a change that arrives late takes its place in the station's history.
  - `current_station_versions`: reads the whole table and returns the versions in force.
  - `merge_station_versions`: adds the new versions and closes the ones they replace.
  - `table_files`: lists the table's data files from the log, with no data read.
- **Compaction:** the whole table, when it reaches `COMPACTION_THRESHOLD` files.
- **Retention:** none; gold is kept indefinitely, and its old rows need the old versions.
- **Checkpoint:** every commit, since every run opens the table but only a change in a station writes it.

### `dim_date`

Silver dimension: one row per local calendar day, with its calendar attributes. Its content comes from the code, so only a deployment changes it.

- **Partitions:** none; the table is small and read whole.
- **Readers:**
  - `stale_fixed_tables`: finds from the log whether an earlier code version wrote the table, with no data read.
  - `overwrite_fixed_table`: replaces the whole table, in the first run after a deployment.
  - `dates`: reads the whole table and returns the days asked for.
- **Compaction:** never; the table is always written whole, in one file.
- **Retention:** none; each deployment replaces its rows.
- **Checkpoint:** every commit, since every run opens the table but only a deployment writes it.

### `dim_time_of_day`

Silver dimension: one row per local minute of the day. Its content comes from the code, so only a deployment changes it.

- **Partitions:** none; the table is small and read whole.
- **Readers:**
  - `stale_fixed_tables`: finds from the log whether an earlier code version wrote the table, with no data read.
  - `overwrite_fixed_table`: replaces the whole table, in the first run after a deployment.
- **Compaction:** never; the table is always written whole, in one file.
- **Retention:** none; each deployment replaces its rows.
- **Checkpoint:** every commit, since every run opens the table but only a deployment writes it.

### `dim_system`

Silver dimension: one row per bike sharing system, with its name. Its content comes from the code, so only a deployment changes it.

- **Partitions:** none; the table is small and read whole.
- **Readers:**
  - `stale_fixed_tables`: finds from the log whether an earlier code version wrote the table, with no data read.
  - `overwrite_fixed_table`: replaces the whole table, in the first run after a deployment.
- **Compaction:** never; the table is always written whole, in one file.
- **Retention:** none; each deployment replaces its rows.
- **Checkpoint:** every commit, since every run opens the table but only a deployment writes it.

### `plus_p_list`

Silver reference table: one row per AMBici station of the project's +P list, which `dim_station` reads for `has_plus_p`. The list is part of the code, so only a deployment changes it.

- **Partitions:** none; the table is small and read whole.
- **Readers:**
  - `stale_fixed_tables`: finds from the log whether an earlier code version wrote the table, with no data read.
  - `overwrite_fixed_table`: replaces the whole table, in the first run after a deployment.
- **Compaction:** never; the table is always written whole, in one file.
- **Retention:** none; each deployment replaces its rows.
- **Checkpoint:** every commit, since every run opens the table but only a deployment writes it.

### `latest_station_count`

Gold table: one row per station, with its latest count, which the published file shows.

- **Partitions:** none; with one row per station, the table is small and read whole.
- **Readers:**
  - `latest_station_counts`: reads the whole table.
  - `merge_latest_station_counts`: replaces a station's row only when the new count is later.
- **Compaction:** the whole table, when it reaches `COMPACTION_THRESHOLD` files.
- **Retention:** none; a station keeps its row even when its counts stop arriving.
- **Checkpoint:** every several commits, since each batch writes the table.

### `fct_system_capture`

Gold fact table: one row per system and capture, with the measures of the whole system and of the quality of its feed.

- **Partitions:** `local_date`, since its readers ask for whole local days.
- **Readers:**
  - `system_captures`: reads the days given of one system.
  - `merge_system_captures`: adds a batch's captures, reading only the days and the capture range of the batch.
- **Compaction:** closed days only, into one file each, since only closed days are read.
- **Retention:** none; gold is kept indefinitely ([ADR-0021](decisions/0021-retention-per-layer.md)).
- **Checkpoint:** every several commits, since each batch writes the table.

### `fct_daily_fleet`

Gold fact table: one row per system and closed local day, with its estimated fleet and its moment of most use.

- **Partitions:** none; the table gains one row per system and day, so it stays small.
- **Readers:**
  - `daily_fleet`: reads the whole table.
  - `latest_complete_day`: reads one system's complete days.
  - `merge_daily_fleet`: writes the row of one system and day, replacing it if the day is computed again.
- **Compaction:** the whole table, when it reaches `COMPACTION_THRESHOLD` files.
- **Retention:** none; gold is kept indefinitely ([ADR-0021](decisions/0021-retention-per-layer.md)).
- **Checkpoint:** every several commits, since the daily update writes the table almost every time it is opened.

### `fct_episode`

Gold fact table: one row per period in which a station was empty or full. An episode that crosses midnight keeps its row, which the daily update extends.

- **Partitions:** `local_date`, the day the episode started. The day it ends would not work: it changes while the episode goes on.
- **Readers:**
  - `running_episodes`: reads one system's episodes that were still running when a day began, to go on with them. It finds from the log which earlier days may hold one, and opens only those.
  - `episodes_started`: reads one system's episodes that started on the days given.
  - `merge_episodes`: adds the new episodes and replaces the ones that went on, reading only the days they started.
- **Compaction:** every day the daily update writes, into one file. It needs no threshold, since the table is written only once a day.
- **Retention:** none; gold is kept indefinitely ([ADR-0021](decisions/0021-retention-per-layer.md)).
- **Checkpoint:** every several commits, since the daily update writes the table almost every time it is opened.

### `computed_days`

Control table: one row per daily table of gold, system and closed local day computed. The daily update reads it to know which days are missing; removing a day's row makes it compute the day again. For `fct_episode`, the rows of every later day are removed too: each day goes on from the episodes of the one before, so computing one day alone would cut the episodes that cross its midnight.

- **Partitions:** none; the table gains a few rows a day, so it stays small.
- **Readers:**
  - `computed_local_dates`: reads the days of one daily table and system.
  - `record_computed_day`: adds the day just computed, or nothing if it is already there.
- **Compaction:** the whole table, when it reaches `COMPACTION_THRESHOLD` files.
- **Retention:** none; the daily update looks for missing days from the earliest one recorded, so deleting rows would move that start.
- **Checkpoint:** every several commits, since the daily update writes the table almost every time it is opened.

## Maintenance

### Compaction

Each write adds small data files, and every file is one more request for whoever reads the table. After writing a table, the run merges the files of a partition into one:

- **Closed partitions,** those of a day no later batch can write to, are merged whenever they have more than one file.
- **Active partitions,** those still being written, are merged when they reach `COMPACTION_THRESHOLD` files, and only in tables whose readers need the whole partition. A reader that needs a few minutes of a day is faster with the small files, since it skips the others.
- **A table with no partitions** is treated as one active partition.

### Checkpoints

Delta writes one log file per commit, and opening a table reads every log file since the last checkpoint, a summary of all the earlier ones. Frequent checkpoints make a table cheaper to open, but each one costs writes to R2. `CHECKPOINT_INTERVAL` sets how many commits go between two checkpoints of each table:

- **A table written about every time it is opened** gets one every several commits, the number that costs the least in R2 requests.
- **A table opened in every run but rarely written** gets one at every commit: there are few, and every run then opens the table from the checkpoint alone.

The formula and its inputs are in [d010 › Checkpoint interval](designs/d010-delta-maintenance-and-access.md#checkpoint-interval).

### Daily maintenance

Once a day, at `MAINTENANCE_LOCAL_TIME`, a run does three more tasks after its last batch. If a day is missed, the next one does what is left.

- **Retention:** deletes the rows older than `RETENTION_MONTHS`, in the tables that have a limit.
- **Vacuum:** deletes the data files replaced more than `VACUUM_RETENTION` ago. Until then, the table can still be read as it was before ([d010 › Vacuum and tombstone retention](designs/d010-delta-maintenance-and-access.md#vacuum-and-tombstone-retention)).
- **Log cleanup:** deletes the log files older than the log's retention, `deltalake`'s default.

## Adding a table

The first six steps apply to every table; the last two, only to some.

1. **Name and path:** add the table to `TableName` and `TABLE_PATHS` in `settings.py`.
2. **Entry:** add its row to the summary and its entry under [Tables](#tables), with the five parts in order. `tests/integration/test_lakehouse_catalog.py` fails if the entry or a part is missing.
3. **Schema and partitions:** add its schema to `TABLE_SCHEMAS` in `bikesharing.shell.delta`, and its partition columns to `PARTITION_COLUMNS` and `DATE_PARTITION`. Partition only by what the readers filter by, and leave a small table without partitions.
4. **Readers:** add each read and MERGE to `bikesharing.shell.delta`, limited to the part of the table it needs and naming the columns it returns. No test checks that limit.
5. **Checkpoint:** add the table to `CHECKPOINT_INTERVAL`, choosing between the two cases of [Checkpoints](#checkpoints). The test of the table properties fails if it is missing.
6. **SQL access:** add the table to `pipeline/scripts/create_lakehouse_access.sql`, as a view if it has no partitions or as a macro with its partition columns if it does. Once the table exists in production, the owner runs the script again ([Setting up the access](lakehouse-sql-access.md#setting-up-the-access)). No test checks this step.
7. **Compaction:** add the table to `COMPACTION_THRESHOLD` only if its readers need whole the partitions still being written.
8. **Retention:** add the table to `RETENTION_MONTHS` only if [ADR-0021](decisions/0021-retention-per-layer.md) limits how long its layer is kept.
