# Backfill scripts

Scripts that write to the lakehouse's tables outside the scheduled runs, on demand. The owner runs them from the project's root, following [the rollout's runbook](../../../docs/designs/d016-production-rollout.md#reload-of-a-gold-table), which says when.

| Script | What it does | When |
|---|---|---|
| `load_gold.py` | Loads the four tables of gold from the counts of `station_stock`, checks them against it, or empties them | When a table of gold is wrong or lost |

## Before running

- **dbt's packages are installed.** `bash pipeline/scripts/check-pipeline.sh` installs them; without them the script refuses to run.
- **In production:** the working tree is clean, untracked files included, and HEAD is the latest `origin/main`. The script checks the code, not whether a scheduled run can start meanwhile, which the runbook sets for each case.
- **On a local copy** (`--local <folder>`): `<folder>` is an absolute path, since `uv run --directory pipeline` reads a relative one from `pipeline/`, and holds the lakehouse's prefixes `silver/` and `control/`. Any commit will do, and no credential is read.

## Credentials

Production needs the key pair of an R2 API token that writes only to `bikesharing-lakehouse` and expires after one day, exported in the shell and never saved in `.env`:

- `BACKFILL_R2_ACCESS_KEY_ID`
- `BACKFILL_R2_SECRET_ACCESS_KEY`

## `load_gold.py`

It loads one local day at a time, oldest first, with the same models and writes as the scheduled runs, and prints a line once each day is whole. `station_stock` is only read. `latest_station_count` and `fct_system_capture` take every day with counts; `fct_daily_fleet` and `fct_episode`, only the days closed for each system, and the first daily update after the load takes the rest.

| Command, after `uv run --directory pipeline python scripts/backfill/load_gold.py` | What it does |
|---|---|
| (none) | Loads the four tables, for every day with counts |
| `--tables <table> <table>` | Loads only those tables |
| `--from <day> --to <day>` | Loads only those local days, as `YYYY-MM-DD`, both included; either may be left out |
| `check` | Runs the automatic queries over every table and day, and writes nothing |
| `--delete` | Empties the four tables, or those of `--tables`, and the days recorded for them in `computed_days`; it loads nothing and takes no days |

Each works on production, or on a local copy with `--local <folder>`.

- **`fct_daily_fleet` is computed from `fct_system_capture`,** so a reload of the second names both.
- **A load of `fct_episode` runs to its last computed day** and skips none after it, since each day goes on from the episodes of the one before; any other range is refused.
- **A table with wrong rows is emptied before it is loaded again:** a load over them would keep them in `fct_system_capture` and `latest_station_count`.

### Checks of gold

Each check is named after the table to load again.

| Check | It fails when |
|---|---|
| `<table>.duplicates` | A key is there more than once |
| `latest_station_count.last_counts` | A station's row is missing or is not its last count |
| `fct_system_capture.days`, `fct_daily_fleet.days` | A system's day with counts has no row; in `fct_daily_fleet`, a closed day |
| `computed_days.days` | A closed day with counts is not recorded for `fct_daily_fleet` or `fct_episode` |
| `fct_system_capture.totals` | A capture is missing, or its stations or vehicles are not those of its counts |
| `fct_daily_fleet.totals` | The estimated fleet or the peak use of a complete day is not that of its counts, without the captures with a volume drop |
| `fct_episode.durations` | An episode lasts less than 0 min or ends before it starts |
| `fct_episode.overlaps` | Two episodes of a station and type share an instant |
| `fct_episode.counts_in_state` | A valid count with no vehicles, or no free docks, is not in one episode of its type |
| `fct_episode.counts_out_of_state` | An episode holds, before its end, a valid count with some |

### How the load ends

- **Exit 0:** every day of the range is loaded, every check passed, or the tables are empty.
- **Exit 1, `refusing to run`, `no day with counts` or `is computed to`:** no row was written.
- **Exit 1, `was not loaded`, naming the day and the table:** the days printed are whole and that one may be half written. If the cause has passed, such as a lost connection, the load goes on with `--from <last day printed>`, or is repeated if it printed none; a day loaded twice gives the same rows.
- **Exit 1, naming the checks that failed:** the cause is fixed, and the tables are emptied with `--delete` and loaded again.
- **An interruption:** as `was not loaded`.
