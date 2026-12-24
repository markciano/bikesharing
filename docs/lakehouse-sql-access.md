# Querying the lakehouse with SQL

This guide explains how the owner queries the lakehouse tables from their own computer: how to set up the access once, and how to run queries. What each table holds is in the [lakehouse catalog](lakehouse.md#tables).

DuckDB reads the tables from R2 with a read-only token ([ADR-0056](decisions/0056-owner-read-only-lakehouse-access.md)). A local file, `~/lakehouse.duckdb`, holds the definitions and no data, so each query reads the latest version of the table. The reasons and the cost are in [s023 › Decided at framing](spikes/s023-lakehouse-sql-access.md#12-decided-at-framing).

## Setting up the access

1. **Token:** in Cloudflare's dashboard, create an R2 API token with Object Read only on `bikesharing-lakehouse` alone.
2. **Key:** register it as a DuckDB persistent secret. The command asks for the key without showing it, and leaves no copy in the history of the terminal or of DuckDB. Run it in `zsh`, never from DBeaver, which keeps the statements it runs:

   ```bash
   (
     read -r "R2_ACCOUNT_ID?Account ID: "
     read -rs "R2_KEY_ID?Access Key ID: "; echo
     read -rs "R2_SECRET?Secret Access Key: "; echo
     export R2_ACCOUNT_ID R2_KEY_ID R2_SECRET
     duckdb -c "create or replace persistent secret lakehouse (
       type r2,
       account_id getenv('R2_ACCOUNT_ID'),
       key_id getenv('R2_KEY_ID'),
       secret getenv('R2_SECRET'),
       scope 'r2://bikesharing-lakehouse'
     )"
   )
   ```

3. **Definitions:** create the local file, from the project root. It can live in any folder outside the repository; this guide uses `~/lakehouse.duckdb`:

   ```bash
   duckdb -bail ~/lakehouse.duckdb < pipeline/scripts/create_lakehouse_access.sql
   ```

4. **DBeaver:** create a DuckDB connection to `~/lakehouse.duckdb`, written as a full path. Its driver must be version 2.0 or later: an earlier one fails with `Trying to read a database file with version number`. To update it, open Driver Manager › DuckDB › Edit › Libraries › Download/Update, and restart DBeaver.

Only one program at a time can open the file for writing: close DBeaver's connection before running the script again or using another client.

Run the script again when a table is added or its columns change.

To replace the key, repeat steps 1 and 2 and revoke the old token. To remove it, run `duckdb -c "drop persistent secret lakehouse"` and revoke the token.

## Running queries

Each layer is a schema: `gold`, `silver` and `control`. A small table is a view, read by its name. A large one is a macro, called with the first and last day to read, both included; without them it fails and reads nothing.

| Tables | How to read them |
|---|---|
| `fct_system_capture`, `fct_episode`, `station_stock` | Macro: first and last `local_date` |
| `processed_objects` | Macro: system, feed, first and last `utc_date` |
| The others | View |

```sql
select * from silver.dim_station;

select * from gold.fct_system_capture('2026-12-01', '2026-12-07');

select * from control.processed_objects('ambici', 'station_status', '2026-12-01', '2026-12-07');
```

- **Narrow the read with the macro's dates,** not only with `limit` or `where`. A query that reads a table with `delta_scan` directly must filter its partition column with `between`, or `>=` with `<`: `in`, `or`, a function over the column and a `limit` alone give a correct result, but read every file.
- **To see how many files a query reads,** put `explain analyze` before it and look for `Scanning Files`.
- **To work several times on the same days,** save them first in a temporary table: `create temp table week as select * from gold.fct_system_capture('2026-12-01', '2026-12-07')`.
