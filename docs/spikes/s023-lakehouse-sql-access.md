# Spike: SQL access to the lakehouse from the owner's computer

- **Task:** T090
- **ADRs:** [ADR-0023](../decisions/0023-storage-security-baseline.md), [ADR-0052](../decisions/0052-delta-maintenance-and-access-pattern.md), [ADR-0056](../decisions/0056-owner-read-only-lakehouse-access.md)
- **Code:** none in `spikes/`; the spike needs no run. Its script lives in the pipeline ([D6](#d6-delivery-one-sql-script-in-the-repository-within-t090)).

## Status

- State: Concluded ✅
- Phase: [x] Questions · [x] Conclusion (no run: Method, Steps and Steps review do not apply)
- Started: — · Finished: 2026-12-23
- Current: —

## 1. Questions — what we need to know

### 1.1 Context

The lakehouse tables are Delta files on R2, with no database to connect to. This spike decides how the owner queries them with SQL from their own computer: securely, with bounded reads and nothing new to operate. Every decision is taken at framing, from documentation and arithmetic: no unknown left would change a choice, so nothing is measured.

### 1.2 Decided at framing

#### D1. Engine: DuckDB on the owner's computer, reading R2

DuckDB runs on the owner's computer and reads the Delta tables from R2 with its `delta` extension.

- **Why DuckDB:** it is the only engine reviewed with documented support for both R2 and DBeaver, with no server. The pipeline already uses it.
- **Why no test:** a date filter may not always skip files, but even a full read costs almost nothing.

**Cost of the worst case,** a full read of [`station_stock`](../lakehouse.md#station_stock) (estimate):

| Item | Value | Source |
|---|---|---|
| Files | About 500 | One per closed day over 12 months, plus the current month |
| Requests per file | About 40 | [duckdb-delta #141](https://github.com/duckdb/duckdb-delta/issues/141): 974 requests for 25 files |
| Requests per full read | About 20,000 | 500 × 40 |
| Free each month | 10 million | R2 pricing, Class B |
| Used by the pipeline each month | 1 to 2 million | [d010](../designs/d010-delta-maintenance-and-access.md): 400 to 700 per run; later tables not included |

A full read takes 0.2% of the free requests. Beyond them, it costs less than $0.01.

**How to filter:**

| Filter on the partition column | Skips files | Note |
|---|---|---|
| `BETWEEN`, or `>=` with `<` | Yes | The form to use |
| `IN`, `OR` | No | The result is correct |
| A function, e.g. `year(local_date) = 2026` | No | The result is correct |
| Only `LIMIT` | No | Open regression in DuckDB 2.0.0 ([duckdb-delta #438](https://github.com/duckdb/duckdb-delta/issues/438)) |

**What would change it:** queries with a date range that are too slow in real use. `EXPLAIN ANALYZE` shows the files read. Then, in order:

1. Use DuckDB 1.5.5, supported until 2027-03-01.
2. Open the tables with `deltalake` in Python and query them with DuckDB. This keeps SQL but loses DBeaver.

**Rejected:**

- **Query service** (e.g. MotherDuck, Trino): one more element to operate.
- **Local copy:** a download before querying, and data that ages.
- **Other local engines:** none has documented support for both needs (reviewed on 2026-12-23), so no weighted matrix was used.

| Engine | Delta on R2 | Usual SQL client with no server |
|---|---|---|
| DuckDB | Yes, with open issues | Yes, DBeaver |
| ClickHouse Local, chDB | R2 not found in its documentation | Not found |
| Polars SQL | Unconfirmed | Not found; used from Python |
| DataFusion | Not found in its command line | Only through a server |
| Spark local | R2 not found in its documentation | Not found |

#### D2. Credentials: a read-only token kept as a DuckDB persistent secret

- **Token:** its own, Object Read only, on the `bikesharing-lakehouse` bucket (least privilege, [ADR-0023](../decisions/0023-storage-security-baseline.md)).
- **Storage:** registered once as a DuckDB persistent secret, in `~/.duckdb/stored_secrets`. Every DuckDB client on the computer can use it.

**Departures from ADR-0023,** recorded in [ADR-0056](../decisions/0056-owner-read-only-lakehouse-access.md):

| ADR-0023 | This access | Reason |
|---|---|---|
| The owner has no access to the lakehouse bucket | Read only | It is what the task needs |
| Secrets live in `.env` | This key lives in DuckDB's folder | DBeaver, opened from the desktop, does not load `.env` |

The protection is similar: both are plain text on the same disk. The secret's file is readable only by its user and sits outside the repository.

**Threats:**

| # | Threat (STRIDE) | Impact | Control | Requirement |
|---|---|---|---|---|
| TH1 | The key leaks (information disclosure, denial of service) | Data is read and requests are spent | Token for one bucket, revocable on its own | [d002/R15](../designs/d002-requirements.md#requirements) |
| TH2 | A mistaken query or a leaked key changes data (tampering) | Silver and gold are damaged | Token with no write access | [d002/R15](../designs/d002-requirements.md#requirements) |
| TH3 | The key reaches the public repository (information disclosure) | As TH1 | Key outside the repository, never in a committed SQL file | [ADR-0023](../decisions/0023-storage-security-baseline.md) |

**Rejected:** the key in `.env`. DBeaver would have to be opened from a terminal with the variables loaded every time.

#### D3. Scope: every table of the lakehouse

The access covers the 12 tables of the [lakehouse catalog](../lakehouse.md#tables), in one schema per layer:

| Schema | Tables | Useful for |
|---|---|---|
| `gold` | `latest_station_count`, `fct_system_capture`, `fct_daily_fleet`, `fct_episode` | Analysis |
| `silver` | `station_stock`, `dim_station`, `dim_date`, `dim_time_of_day`, `dim_system`, `plus_p_list` | Dimensions, and the detail behind a gold figure |
| `control` | `processed_objects`, `computed_days` | What the pipeline has processed |

- **Security:** leaving a layer out protects nothing, since R2 tokens scope to a whole bucket and the three layers share one.
- **Cost:** the worst case of D1 is already a silver table.

**Rejected:**

- **Gold only:** a gold figure could not be traced to its detail.
- **Bronze:** it holds captured files, not tables, in a bucket the token cannot read.

#### D4. Guards: macros with required dates for the large tables

The large tables are read through table macros, which are saved queries with parameters. A call without its dates fails and reads nothing, so the filter cannot be forgotten. This applies the rule of [ADR-0052](../decisions/0052-delta-maintenance-and-access-pattern.md) that each read states its range.

| Tables | Access | Parameters |
|---|---|---|
| `station_stock`, `fct_system_capture`, `fct_episode` | Macro | First and last `local_date` |
| `processed_objects` | Macro | `system`, `feed`, first and last `utc_date` |
| The other 8 | View | None; they are small |

- **Where they live:** in a DuckDB file on the owner's computer, which holds definitions and no data. They affect neither R2 nor the pipeline.
- **Changes:** a macro is replaced or dropped with one statement.
- **Freshness:** each query reads the latest version of the table.
- **Cache:** DuckDB's own, in memory while the session is open. Repeated work on the same days uses a temporary table.

**Not documented, confirmed in the first real query:** the dates of a macro skip files as a written filter does ([Verdict](#53-verdict)).

**Rejected:**

- **Views for every table:** closer to a usual database, but a forgotten filter reads the whole table. DuckDB has no setting that requires one.
- **Disk cache extension:** one more element, for reads that already cost almost nothing.

#### D5. Client: DBeaver

The owner queries from DBeaver, through a connection to the local DuckDB file of D4. It is already installed and known to the owner, and DuckDB documents the connection.

| Limit | What to do |
|---|---|
| Only one program can open the file for writing | Close the connection before using another client |
| Versions before DuckDB 2.0 cannot open a 2.0 file | Use a 2.0 driver in DBeaver |
| Macros may not show in its navigator (not documented) | Call them from the editor all the same |

**Not chosen as the main client,** though both can open the same file later:

- **DuckDB's web interface:** a second tool to learn. The data stays on the computer, but its page loads from the internet.
- **Terminal:** uncomfortable for exploring large results.

#### D6. Delivery: one SQL script in the repository, within T090

One script creates the local DuckDB file's schemas, views and macros. The file can then be recreated on any computer.

| What | Where |
|---|---|
| Script with the 3 schemas, 8 views and 4 macros | `pipeline/scripts/create_lakehouse_access.sql`, since the pipeline owns the tables |
| How to connect, register the key and query | `docs/lakehouse-sql-access.md`, a guide apart from the catalog, which is a reference (Diátaxis) |
| Reminder to add each new table to the script | `docs/lakehouse.md` › Adding a table |
| `lakehouse.duckdb` | The owner's computer, outside the repository |

- **The key:** neither the script nor the instructions contain it, and registering it leaves no copy in a client's history: the command reads it from variables typed without being shown.
- **Acceptance:** the owner's first real query with a macro returns data, and `EXPLAIN ANALYZE` shows how many files it read.

**Departure from the repository's rules:** code worth keeping goes through a design. This script is built here without one, since it only defines reads of existing tables, and T090 allows a small script.

**Rejected:**

- **Script only on the owner's computer:** it would be lost with the computer, and new tables would not reach it.
- **A separate task:** another branch and PR for one small script.

## 5. Conclusion

### 5.3 Verdict

The owner queries the lakehouse with SQL from DBeaver, through a local DuckDB file that reads the Delta tables from R2 with a read-only token of its own. Macros with required dates bound the reads of the large tables, and there is nothing new to operate.

The first real query, three days of `fct_system_capture` through its macro, met D6's acceptance on 2026-12-23: it returned 8,637 rows, the same count in DBeaver, and read 3 of the table's 74 files, 107 kB in 2.6 s.

### 5.6 Records

| Output | From | Destination | Commit |
|---|---|---|---|
| ADR: the owner's read access to the lakehouse, and where its key lives | D2 | [ADR-0056](../decisions/0056-owner-read-only-lakehouse-access.md); `docs/architecture.md`, Storage security | Done |
| Access script | D3, D4, D6 | `pipeline/scripts/create_lakehouse_access.sql` | Done |
| Connection and query instructions, with the filter table of D1 | D1, D2, D4, D5 | [Querying the lakehouse with SQL](../lakehouse-sql-access.md) | Done |
| Reminder for new tables | D6 | [Lakehouse catalog › Adding a table](../lakehouse.md#adding-a-table) | Done |

## 6. Sources

Read on 2026-12-23:

- [DuckDB: Delta extension](https://duckdb.org/docs/2.0/core_extensions/delta.html), [S3 and R2 API](https://duckdb.org/docs/2.0/core_extensions/httpfs/s3api.html), [release calendar](https://duckdb.org/release_calendar) and [DBeaver guide](https://duckdb.org/docs/2.0/guides/sql_editors/dbeaver.html)
- [DuckDB discussion 24530](https://github.com/duckdb/duckdb/discussions/24530): `IN` and `OR` skip no files
- [DuckDB secrets manager](https://duckdb.org/docs/2.0/configuration/secrets_manager.html)
- [R2 pricing](https://developers.cloudflare.com/r2/pricing/) and [R2 API tokens](https://developers.cloudflare.com/r2/api/tokens/)
