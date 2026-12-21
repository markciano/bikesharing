# Backfill scripts

Scripts that write to the lakehouse's tables outside the scheduled runs, once or on demand. The owner runs them from the project's root, following [the rollout's runbook](../../../docs/designs/d016-production-rollout.md), which says when.

| Script | What it does | When |
|---|---|---|
| `link_station_stock.py` | Links the counts of `station_stock` stored before the dimensions existed to their stations' versions in `dim_station` | Once, with the scheduled runs paused; it is removed when the link has passed |

## Before running

- **dbt's packages are installed.** `bash pipeline/scripts/check-pipeline.sh` installs them; without them the script refuses to run.
- **In production:** the working tree is clean, untracked files included, HEAD is the latest `origin/main`, and no scheduled run can start until the script ends. The script checks the code, not the pause.
- **On a local copy** (`--local <folder>`): `<folder>` is an absolute path, since `uv run --directory pipeline` reads a relative one from `pipeline/`, and holds the lakehouse's prefixes `silver/` and `control/`. Any commit will do, and no credential is read.

## Credentials

Production needs the key pair of an R2 API token that writes only to `bikesharing-lakehouse` and expires after one day, exported in the shell and never saved in `.env`:

- `BACKFILL_R2_ACCESS_KEY_ID`
- `BACKFILL_R2_SECRET_ACCESS_KEY`

## `link_station_stock.py`

It prints the version of `station_stock` before its first commit, **which must be noted**: a link cut halfway is undone with it. Then it adds the columns `station_key` and `is_from_archive`, links the counts one local day at a time, and checks every count.

A station counted before its first `station_information` arrived has a first version that starts after those counts; the script makes it start at the station's first count.

| Command, after `uv run --directory pipeline python scripts/backfill/link_station_stock.py` | What it does |
|---|---|
| (none) | Links production |
| `--local <folder>` | Links a local copy |
| `--local <folder> --inject-failure <check>` | Links a local copy and makes `<check>` fail, to rehearse the restore |
| `--restore <version>` | Undoes a link cut halfway, in production or with `--local`: restores `station_stock` to `<version>` and links nothing |

### Checks

| Check | It fails when |
|---|---|
| `same_rows` | A count of the noted version is missing, repeated or has a different value in any column, its lineage included, or there is a new one |
| `linked` | A count has no `station_key` or no `is_from_archive` |
| `version_in_force` | The key of a count is not that of its station's version in force at its capture |

### How it ends

- **Exit 0:** every check passed, or the restore did.
- **Exit 1, naming the checks that failed:** `station_stock` is back at the noted version, without the two columns, and the link can be run again.
- **Exit 1, `is not back at version`:** the restore failed. The table's state is reviewed before anything else is run; Delta keeps the noted version for 7 days.
- **Exit 1, `refusing to run`, or `already has station_key`:** nothing was written. In the second case the table is already linked, or a link was cut halfway and is undone with `--restore`.
- **A traceback or an interruption:** the link was cut before its checks, so `station_stock` may be half linked. It is undone with `--restore <version>` and the version the link printed, never another: an earlier one would also take away the counts written after it.

`dim_station` is not restored in any case: a first version that starts at its station's first count is right with or without the link.
