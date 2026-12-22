"""One-off link of the counts already stored to their stations' versions.

``station_stock`` gains ``station_key`` and ``is_from_archive``, filled in every
count stored before the dimensions existed (d016, Counts already stored). The
owner runs it once from the project's root, with the scheduled runs paused and a
one-day R2 token in the environment; its commands are in this folder's README.
It runs in this order:

1. Notes the version of ``station_stock``, printed first, and adds the columns.
2. For each local day with counts, oldest first, starts each station's first
   version at its first count when that count came before it, and links the
   day's counts.
3. Checks every count against the noted version, and its link.
4. On a failed check, restores the noted version, which takes the columns away.

A link cut halfway never reaches its checks: ``--restore <version>`` returns the
table to the version the link printed. ``dim_station`` is never restored, since a
first version that starts at its station's first count is right either way.
"""

import argparse
import os
import subprocess
import sys
import uuid
from collections.abc import Collection, Sequence
from contextlib import closing
from datetime import date
from pathlib import Path
from tempfile import TemporaryDirectory
from typing import Final

from duckdb import DuckDBPyConnection

from bikesharing.core.read_schema import (
    STATION_FIELDS,
    STATION_INFORMATION_COLUMNS,
    STATION_STATUS_COLUMNS,
)
from bikesharing.core.settings import (
    CLOUDFLARE_ACCOUNT_ID,
    FEEDS,
    SYSTEMS,
    TABLE_PATHS,
)
from bikesharing.core.verdict import failure_cause, judge_batch
from bikesharing.shell.dbt_runner import DbtPaths, dbt_build
from bikesharing.shell.delta import (
    STATION_KEY_FIELDS,
    Lakehouse,
    Tables,
    add_columns,
    ensure_tables,
    local_lakehouse,
    merge_station_versions,
    r2_lakehouse,
    relink_station_stock,
    restore_table,
    station_stock_day,
    station_stock_day_rows,
    station_versions,
    table_columns,
    table_partitions,
    table_version,
)
from bikesharing.shell.duckdb_session import connect, write_parquet

ACCESS_KEY_ID_VARIABLE: Final = "BACKFILL_R2_ACCESS_KEY_ID"
SECRET_ACCESS_KEY_VARIABLE: Final = "BACKFILL_R2_SECRET_ACCESS_KEY"

DBT_PROJECT: Final = Path(__file__).resolve().parents[2] / "dbt"

# The checks of the link, in the order they are reported: each earlier count is
# there once with the same values and there is no other, each has its link, and
# each link is to the version in force at its capture (d016, Counts already
# stored).
CHECKS: Final = ("same_rows", "linked", "version_in_force")

# DuckDB spills to disk above it; a local day holds about a million counts.
_DUCKDB_MEMORY_LIMIT_MIB: Final = 2048

# dim_station and its parents, on empty bronze, only give the relink's SQL the
# table it reads: with no batch, they build no version (d016, run.py).
_SELECTION: Final = "+dim_station station_stock_relink"

_ADDED_COLUMNS: Final = tuple(field.name for field in STATION_KEY_FIELDS)


class LinkRefused(Exception):
    """``station_stock`` is not in the state the link starts from."""


class RestoreError(Exception):
    """The restore did not bring ``station_stock`` back to the version given."""


class _Day:
    """The work folder of one local day: its Parquet files and DuckDB database."""

    def __init__(self, folder: Path) -> None:
        self._folder = folder.resolve()
        self.counts = self._folder / "station_stock_since.parquet"
        self.versions = self._folder / "dim_station_batch.parquet"
        self.paths = DbtPaths(
            project_dir=DBT_PROJECT,
            scratch_database=self._folder / "scratch.duckdb",
            allowed_directory=self._folder,
            temp_directory=self._folder / "spill",
            duckdb_memory_limit_mib=_DUCKDB_MEMORY_LIMIT_MIB,
        )

    def file(self, name: str) -> Path:
        """Return the path of a file of the folder."""
        return self._folder / name

    def connect(self) -> closing[DuckDBPyConnection]:
        """Open the day's database; it closes on exit, since dbt opens it too."""
        return closing(
            connect(
                self.paths.scratch_database,
                allowed_directories=[self.paths.allowed_directory],
                temp_directory=self.paths.temp_directory,
                duckdb_memory_limit_mib=self.paths.duckdb_memory_limit_mib,
            )
        )


def _count(con: DuckDBPyConnection, sql: str) -> int:
    """Return the one number a query returns."""
    row = con.execute(sql).fetchone()
    assert row is not None
    return row[0]


def _days(tables: Tables) -> set[date]:
    """Return the local days ``station_stock`` holds counts of."""
    return {partition.day for partition in table_partitions(tables, "station_stock")}


def _build_relink(day: _Day, *, run_id: str, code_version: str) -> None:
    """Build ``station_stock_relink`` with dbt from the day's two extracts.

    Raises
    ------
    RuntimeError
        If a node or a data test fails, such as two versions in force at once.
    """
    empty = day.file("empty.json")
    empty.touch()
    results = dbt_build(
        day.paths,
        select=_SELECTION,
        # dbt renders every source's location when it parses the project, so
        # the files that this selection does not read are named too.
        variables={
            "bronze_files": {
                feed: {system: [str(empty)] for system in SYSTEMS} for feed in FEEDS
            },
            "read_columns": {
                feed: {system: dict(columns) for system, columns in schema.items()}
                for feed, schema in (
                    ("station_information", STATION_INFORMATION_COLUMNS),
                    ("station_status", STATION_STATUS_COLUMNS),
                )
            },
            "station_fields": {
                system: sorted(fields) for system, fields in STATION_FIELDS.items()
            },
            "processed_objects_recent_file": str(day.file("processed.parquet")),
            "latest_station_count_all_file": str(day.file("latest.parquet")),
            "dim_station_current_file": str(day.file("current.parquet")),
            "dim_station_batch_file": str(day.versions),
            "station_stock_since_file": str(day.counts),
            "processed_objects_day_file": str(day.file("processed_day.parquet")),
            "station_stock_day_file": str(day.file("stock_day.parquet")),
            "fct_system_capture_day_file": str(day.file("captures_day.parquet")),
            "dim_date_days_file": str(day.file("dates.parquet")),
            "fct_episode_running_file": str(day.file("episodes.parquet")),
            "fct_system_capture_month_file": str(day.file("captures_month.parquet")),
            "fct_episode_month_file": str(day.file("episodes_month.parquet")),
            "fct_daily_fleet_all_file": str(day.file("daily_fleet.parquet")),
            "run_id": run_id,
            "code_version": code_version,
        },
        on_node=lambda _: None,
    )
    verdict = judge_batch(results)
    if not verdict.commit:
        raise RuntimeError(f"dbt failed: {failure_cause(verdict.blocking)}")


def _start_first_versions_at_first_count(
    tables: Tables,
    con: DuckDBPyConnection,
    day: _Day,
    *,
    run_id: str,
    code_version: str,
) -> None:
    """Start at its station's first count each first version that starts after it.

    Those counts were processed when ``dim_station`` did not exist, so the first
    version starts at the first ``station_information``, captured every hour.
    The version keeps its key, attributes and end. The days are linked oldest
    first, so the day's first count of such a station is its first of all (d016,
    Counts already stored).
    """
    con.execute(
        "create table moved as "
        "with first_counts as ("
        "select system, station_id, min(captured_at) as first_captured_at "
        "from read_parquet($counts) group by system, station_id"
        "), first_versions as ("
        "select * from read_parquet($versions) qualify row_number() over ("
        "partition by system, station_id order by valid_from) = 1"
        ") select first_versions.* replace (first_captured_at as valid_from), "
        "$run_id as run_id, $code_version as code_version "
        "from first_versions inner join first_counts "
        "on first_versions.system = first_counts.system "
        "and first_versions.station_id = first_counts.station_id "
        "where first_counts.first_captured_at < first_versions.valid_from",
        {
            "counts": str(day.counts),
            "versions": str(day.versions),
            "run_id": run_id,
            "code_version": code_version,
        },
    )
    moved = con.table("moved")
    if moved.limit(1).fetchall():
        merge_station_versions(tables, moved)
        write_parquet(con, station_versions(tables), day.versions)


def _link_day(
    tables: Tables, local_date: date, day: _Day, *, run_id: str, code_version: str
) -> int:
    """Link the counts of one local day and return how many it linked."""
    with day.connect() as con:
        write_parquet(con, station_versions(tables), day.versions)
        write_parquet(
            con, station_stock_day(tables, local_date, systems=SYSTEMS), day.counts
        )
        _start_first_versions_at_first_count(
            tables, con, day, run_id=run_id, code_version=code_version
        )
    _build_relink(day, run_id=run_id, code_version=code_version)
    with day.connect() as con:
        relink = con.table("silver.station_stock_relink")
        ((first_capture, last_capture),) = relink.aggregate(
            "min(captured_at), max(captured_at)"
        ).fetchall()
        if first_capture is None:
            return 0
        return relink_station_stock(
            tables,
            relink,
            first_capture=first_capture,
            last_capture=last_capture,
            local_dates={local_date},
            run_id=run_id,
            code_version=code_version,
        ).rows_updated


def _differing_rows(tables: Tables, local_date: date, noted: int, day: _Day) -> int:
    """Return the rows of one local day that differ from the noted version.

    ``except all`` compares every column the noted version has, the lineage
    included, and keeps duplicates apart, both ways: a row lost, changed, added
    or repeated counts. The columns the link adds have checks of their own.
    """
    before, now = day.file("before.parquet"), day.file("now.parquet")
    with day.connect() as con:
        write_parquet(
            con, station_stock_day_rows(tables, local_date, version=noted), before
        )
        write_parquet(con, station_stock_day_rows(tables, local_date), now)
        columns = ", ".join(con.read_parquet(str(before)).columns)
        earlier = f"select {columns} from read_parquet('{before}')"
        current = f"select {columns} from read_parquet('{now}')"
        return _count(
            con,
            f"select count(*) from (({earlier} except all {current}) "
            f"union all ({current} except all {earlier}))",
        )


def _check_day(
    tables: Tables,
    local_date: date,
    noted: int,
    day: _Day,
    *,
    run_id: str,
    code_version: str,
) -> dict[str, int]:
    """Return how many rows of one local day fail each check."""
    differing = _differing_rows(tables, local_date, noted, day)
    with day.connect() as con:
        write_parquet(con, station_versions(tables), day.versions)
        write_parquet(
            con, station_stock_day(tables, local_date, systems=SYSTEMS), day.counts
        )
        unlinked = _count(
            con,
            f"select count(*) from read_parquet('{day.counts}') "
            "where station_key is null or is_from_archive is null",
        )
    # The relink gives the counts whose key is not that of the version in force
    # at their capture, so after the link it gives none.
    _build_relink(day, run_id=run_id, code_version=code_version)
    with day.connect() as con:
        misplaced = _count(con, "select count(*) from silver.station_stock_relink")
    return {
        "same_rows": differing,
        "linked": unlinked,
        "version_in_force": misplaced,
    }


def restore(
    lakehouse: Lakehouse, work: Path, version: int, *, code_version: str
) -> None:
    """Restore ``station_stock`` to ``version`` and check that it is at it.

    Parameters
    ----------
    lakehouse : Lakehouse
        The lakehouse that holds the table.
    work : Path
        An existing folder for the check's temporary files.
    version : int
        The version the link printed when it started.
    code_version : str
        The code version of the script, which the commit names.

    Raises
    ------
    RestoreError
        If the restore fails, or the table then has a column the link adds or a
        row that differs from that version; the message names the version.
    """
    _restore(ensure_tables(lakehouse), work, version, code_version=code_version)


def _restore(tables: Tables, work: Path, version: int, *, code_version: str) -> None:
    """Restore ``station_stock`` to ``version`` through the script's handle."""
    failure = f"station_stock is not back at version {version}"
    try:
        days: Collection[date] = _days(tables)
        restore_table(tables, "station_stock", version, code_version=code_version)
        added = [
            column
            for column in table_columns(tables, "station_stock")
            if column in _ADDED_COLUMNS
        ]
        differing = 0
        for local_date in sorted(_days(tables) | set(days)):
            with TemporaryDirectory(dir=work) as folder:
                differing += _differing_rows(
                    tables, local_date, version, _Day(Path(folder))
                )
    # Whatever fails, the owner needs the version to restore, not a traceback.
    except Exception as error:
        raise RestoreError(f"{failure}: {error}") from error
    if added:
        raise RestoreError(f"{failure}: it has the columns {', '.join(added)}")
    if differing:
        raise RestoreError(f"{failure}: {differing} rows differ")


def link(
    lakehouse: Lakehouse,
    work: Path,
    *,
    code_version: str,
    inject_failure: str | None = None,
) -> list[str]:
    """Link every stored count, check the link, and undo it if a check fails.

    Parameters
    ----------
    lakehouse : Lakehouse
        The lakehouse that holds the tables.
    work : Path
        An existing folder for each day's temporary files.
    code_version : str
        The code version of the script, which each commit to ``station_stock``
        and each row it writes to ``dim_station`` name.
    inject_failure : str or None
        One of ``CHECKS``, reported as failed whatever it finds, to rehearse the
        restore.

    Returns
    -------
    list[str]
        The checks that failed, in the order of ``CHECKS``, after which the
        table is back at the noted version; empty when the link passed.

    Raises
    ------
    LinkRefused
        If ``station_stock`` already has a column the link adds, before any
        commit: it is linked, or a link was cut halfway.
    RestoreError
        If a failed link could not be undone.
    """
    tables = ensure_tables(lakehouse)
    present = set(_ADDED_COLUMNS) & set(table_columns(tables, "station_stock"))
    if present:
        raise LinkRefused(
            f"station_stock already has {', '.join(sorted(present))}: it is linked, "
            "or a link was cut halfway and must be undone with --restore <version>, "
            "the version that link printed"
        )
    noted = table_version(tables, "station_stock")
    print(f"station_stock is at version {noted}: note it, to restore it", flush=True)

    run_id = str(uuid.uuid7())
    add_columns(tables, "station_stock", STATION_KEY_FIELDS, code_version=code_version)
    days = sorted(_days(tables))
    counts = 0
    for local_date in days:
        with TemporaryDirectory(dir=work) as folder:
            linked = _link_day(
                tables,
                local_date,
                _Day(Path(folder)),
                run_id=run_id,
                code_version=code_version,
            )
        counts += linked
        print(f"{local_date}: {linked} counts linked", flush=True)
    print(f"{len(days)} days, {counts} counts linked; checking them", flush=True)

    failing = dict.fromkeys(CHECKS, 0)
    # A day only one of the two versions holds is compared too.
    for local_date in sorted(_days(tables) | set(days)):
        with TemporaryDirectory(dir=work) as folder:
            found = _check_day(
                tables,
                local_date,
                noted,
                _Day(Path(folder)),
                run_id=run_id,
                code_version=code_version,
            )
        for check, rows in found.items():
            failing[check] += rows
    for check, rows in failing.items():
        injected = " (failure injected)" if check == inject_failure else ""
        print(f"check {check}: {rows} rows fail it{injected}", flush=True)
    failed = [
        check for check, rows in failing.items() if rows or check == inject_failure
    ]
    if failed:
        _restore(tables, work, noted, code_version=code_version)
        print(f"station_stock restored to version {noted}", flush=True)
    return failed


def _git(*args: str) -> str:
    """Return a git command's output, run in this script's repository."""
    return subprocess.run(
        ["git", *args],
        cwd=Path(__file__).parent,
        check=True,
        capture_output=True,
        text=True,
    ).stdout.strip()


def _production_failures() -> list[str]:
    """Return why the script may not write to production.

    It runs only reviewed code, a commit on ``main`` whose PR's checks passed,
    with a token of its own (d016 D11, Security threats).
    """
    failures = []
    try:
        _git("fetch", "--quiet", "origin", "main")
        status = _git("status", "--porcelain", "--untracked-files=all").splitlines()
        head = _git("rev-parse", "HEAD")
        # The fetched tip, not the `origin/main` ref, as deploy.sh reads it.
        main_tip = _git("rev-parse", "FETCH_HEAD")
    except subprocess.CalledProcessError as error:
        return [f"git failed: {error.stderr.strip()}"]
    if any(not line.startswith("??") for line in status):
        failures.append("the working tree has uncommitted changes")
    if any(line.startswith("??") for line in status):
        failures.append("the working tree has untracked files")
    if head != main_tip:
        failures.append(f"HEAD ({head}) is not origin/main ({main_tip})")
    failures += [
        f"{name} is not set"
        for name in (ACCESS_KEY_ID_VARIABLE, SECRET_ACCESS_KEY_VARIABLE)
        if not os.environ.get(name)
    ]
    return failures


def _local_failures(folder: Path) -> list[str]:
    """Return why ``folder`` is not a copy of the lakehouse.

    The tables are created when missing, so a mistyped folder would otherwise
    become an empty lakehouse whose link passes.
    """
    if (folder / TABLE_PATHS["station_stock"] / "_delta_log").is_dir():
        return []
    return [f"{folder} holds no station_stock table"]


def _arguments(argv: Sequence[str] | None) -> argparse.Namespace:
    """Parse the command line."""
    parser = argparse.ArgumentParser(
        description="Link the counts already stored to their stations' versions."
    )
    parser.add_argument(
        "--local",
        type=Path,
        metavar="FOLDER",
        help="work on a local copy of the lakehouse instead of production",
    )
    action = parser.add_mutually_exclusive_group()
    action.add_argument(
        "--inject-failure",
        choices=CHECKS,
        help="make a check fail, to rehearse the restore; only with --local",
    )
    action.add_argument(
        "--restore",
        type=int,
        metavar="VERSION",
        help="undo a link cut halfway: restore the version it printed, link nothing",
    )
    arguments = parser.parse_args(argv)
    if arguments.inject_failure and arguments.local is None:
        parser.error("--inject-failure is accepted only with --local")
    return arguments


def main(argv: Sequence[str] | None = None) -> int:
    """Check the code and the credentials, then link or restore ``station_stock``.

    Parameters
    ----------
    argv : Sequence[str] or None
        The command line's arguments; those of the process when None.

    Returns
    -------
    int
        0 if the link or the restore passed; 1 if it was refused, a check
        failed, or the restore did.
    """
    arguments = _arguments(argv)
    failures = (
        _production_failures()
        if arguments.local is None
        else _local_failures(arguments.local)
    )
    # Found out by dbt only after the first commit, it would cut the link.
    if not (DBT_PROJECT / "dbt_packages").is_dir():
        failures.append("dbt's packages are not installed; see the README")
    if failures:
        for failure in failures:
            print(f"error: refusing to run: {failure}", file=sys.stderr)
        return 1
    lakehouse = (
        r2_lakehouse(
            account_id=CLOUDFLARE_ACCOUNT_ID,
            access_key_id=os.environ[ACCESS_KEY_ID_VARIABLE],
            secret_access_key=os.environ[SECRET_ACCESS_KEY_VARIABLE],
        )
        if arguments.local is None
        else local_lakehouse(arguments.local)
    )
    code_version = _git("rev-parse", "HEAD")
    # Each day builds dbt twice: its progress would bury the noted version.
    os.environ.setdefault("DBT_LOG_LEVEL", "warn")
    print(f"working on {lakehouse.uri} with code version {code_version}", flush=True)
    with TemporaryDirectory() as folder:
        work = Path(folder)
        try:
            if arguments.restore is not None:
                restore(lakehouse, work, arguments.restore, code_version=code_version)
                print(f"station_stock restored to version {arguments.restore}")
                return 0
            failed = link(
                lakehouse,
                work,
                code_version=code_version,
                inject_failure=arguments.inject_failure,
            )
        except (LinkRefused, RestoreError) as error:
            print(f"error: {error}", file=sys.stderr)
            return 1
    if failed:
        print(
            f"error: the link failed the checks: {', '.join(failed)}", file=sys.stderr
        )
        return 1
    print("the link passed its checks")
    return 0


if __name__ == "__main__":
    sys.exit(main())
