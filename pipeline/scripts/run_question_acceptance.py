"""Run the acceptance queries of Q1, Q2, Q3 and Q5 on the lakehouse and print
each answer (d016, Tests).

The queries are dbt analyses, in ``pipeline/dbt/analyses/``, and dbt reads the
lakehouse only through the Parquet files it is handed, so they cannot be run
alone: this script writes those files, builds the views the queries read and runs
each compiled query. It writes nothing to the lakehouse. The owner runs it with
the lakehouse's read-only token in the environment.

Usage: ``uv run --env-file ../.env python scripts/run_question_acceptance.py
[--month YYYY-MM]``, from ``pipeline/``.
"""

import argparse
import os
import sys
from collections.abc import Collection, Mapping
from contextlib import closing
from datetime import date, datetime, timedelta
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
    EPISODE_MAX_GAP,
    FEEDS,
    LOCAL_TIMEZONE,
    SYSTEMS,
    System,
)
from bikesharing.core.verdict import failure_cause, judge_batch
from bikesharing.shell.dbt_runner import DbtPaths, dbt_build, dbt_compile
from bikesharing.shell.delta import (
    Lakehouse,
    Tables,
    current_station_versions,
    daily_fleet,
    ensure_tables,
    episodes_started,
    latest_complete_day,
    latest_station_counts,
    r2_lakehouse,
    system_captures,
)
from bikesharing.shell.duckdb_session import connect, write_parquet

_DBT_PROJECT: Final = Path(__file__).resolve().parents[1] / "dbt"
_DUCKDB_MEMORY_LIMIT_MIB: Final = 1024

# The views the queries read; the queries take the rest from the extracts.
_VIEWS: Final = "published_station_count latest_fleet_use"
_QUERY_ONCE: Final = "q1_latest_station_count"
_QUERIES_PER_SYSTEM: Final = (
    "q2_feed_quality",
    "q3_empty_and_full_episodes",
    "q5_fleet_in_use",
)

# The extracts of the lakehouse the script fills, and those it leaves empty.
_FILLED: Final = (
    "latest_station_count_all",
    "dim_station_current",
    "fct_system_capture_month",
    "fct_episode_month",
    "fct_daily_fleet_all",
    "fct_system_capture_day",
)
_NOT_READ: Final = (
    "processed_objects_recent",
    "processed_objects_day",
    "dim_station_batch",
    "station_stock_since",
    "station_stock_day",
    "dim_date_days",
    "fct_episode_running",
)


def last_whole_month(today: date) -> list[date]:
    """Return the local days of the last whole local month before today.

    Parameters
    ----------
    today : date
        The current local date.

    Returns
    -------
    list[date]
        Every day of the month before that of ``today``, in order.
    """
    last = today.replace(day=1) - timedelta(days=1)
    return [last.replace(day=day) for day in range(1, last.day + 1)]


def _extract(work_folder: Path, name: str) -> Path:
    """Return the Parquet file of one extract."""
    return work_folder / f"{name}.parquet"


def _connect(paths: DbtPaths) -> closing[DuckDBPyConnection]:
    """Open the work folder's database, which dbt opens between two uses of it."""
    return closing(
        connect(
            paths.scratch_database,
            allowed_directories=[paths.allowed_directory],
            temp_directory=paths.temp_directory,
            duckdb_memory_limit_mib=paths.duckdb_memory_limit_mib,
        )
    )


def _variables(work_folder: Path) -> dict[str, object]:
    """Return dbt's variables; dbt renders every source, so each one needs a file."""
    empty = work_folder / "empty.json"
    empty.touch()
    schemas = {
        "station_information": STATION_INFORMATION_COLUMNS,
        "station_status": STATION_STATUS_COLUMNS,
    }
    return {
        "bronze_files": {
            feed: {system: [str(empty)] for system in SYSTEMS} for feed in FEEDS
        },
        "read_columns": {
            feed: {system: dict(columns) for system, columns in schema.items()}
            for feed, schema in schemas.items()
        },
        "station_fields": {
            system: sorted(fields) for system, fields in STATION_FIELDS.items()
        },
        **{f"{name}_file": str(_extract(work_folder, name)) for name in _FILLED},
        **{f"{name}_file": str(empty) for name in _NOT_READ},
        "episode_max_gap_minutes": EPISODE_MAX_GAP // timedelta(minutes=1),
        "run_id": "acceptance",
        "code_version": "acceptance",
    }


def _write_shared_extracts(
    con: DuckDBPyConnection, tables: Tables, work_folder: Path
) -> None:
    """Write the extracts that hold both systems."""
    for name, rows in (
        ("latest_station_count_all", latest_station_counts(tables)),
        ("dim_station_current", current_station_versions(tables)),
        ("fct_daily_fleet_all", daily_fleet(tables)),
    ):
        write_parquet(con, rows, _extract(work_folder, name))


def _write_system_extracts(
    con: DuckDBPyConnection,
    tables: Tables,
    work_folder: Path,
    system: System,
    month: Collection[date],
) -> None:
    """Write the extracts of one system, in place of those of the one before."""
    complete_day = latest_complete_day(tables, system)
    complete_days = [] if complete_day is None else [complete_day]
    for name, rows in (
        ("fct_system_capture_month", system_captures(tables, system, month)),
        ("fct_episode_month", episodes_started(tables, system, month)),
        ("fct_system_capture_day", system_captures(tables, system, complete_days)),
    ):
        write_parquet(con, rows, _extract(work_folder, name))


def _compiled_queries(
    paths: DbtPaths, variables: Mapping[str, object]
) -> dict[str, str]:
    """Build the views and return each query's SQL, which reads them."""
    verdict = judge_batch(
        dbt_build(paths, select=_VIEWS, variables=variables, on_node=lambda _: None)
    )
    if not verdict.commit:
        raise RuntimeError(f"the build failed on {failure_cause(verdict.blocking)}")
    return dbt_compile(
        paths,
        select=" ".join((_QUERY_ONCE, *_QUERIES_PER_SYSTEM)),
        variables=variables,
    )


def answer_questions(
    lakehouse: Lakehouse, work_folder: Path, *, today: date
) -> dict[str, list[tuple[object, ...]]]:
    """Answer each question in ``work_folder``.

    It reads what each query needs into Parquet files, builds the views the
    queries read, compiles the queries and runs them. Q1 is answered once, and
    Q2, Q3 and Q5 once per system. The views and the compiled queries name the
    files, not their rows, so one build serves both systems.

    Parameters
    ----------
    lakehouse : Lakehouse
        The lakehouse read; its tables exist, so nothing is written to it.
    work_folder : Path
        An existing folder for the files and dbt's database.
    today : date
        The current local date: Q2 and Q3 are answered for the last whole month
        before it.

    Returns
    -------
    dict[str, list[tuple[object, ...]]]
        Each answer's rows, keyed by query and then system, e.g.
        ``"q5_fleet_in_use[bicing]"``.

    Raises
    ------
    RuntimeError
        If a view fails to build.
    """
    work_folder = work_folder.resolve()
    paths = DbtPaths(
        project_dir=_DBT_PROJECT,
        scratch_database=work_folder / "scratch.duckdb",
        allowed_directory=work_folder,
        temp_directory=work_folder / "spill",
        duckdb_memory_limit_mib=_DUCKDB_MEMORY_LIMIT_MIB,
    )
    tables = ensure_tables(lakehouse)
    month = last_whole_month(today)
    answers: dict[str, list[tuple[object, ...]]] = {}
    queries: dict[str, str] = {}
    with _connect(paths) as con:
        _write_shared_extracts(con, tables, work_folder)
    for system in SYSTEMS:
        with _connect(paths) as con:
            _write_system_extracts(con, tables, work_folder, system, month)
        # The views take their columns from the files, so the first system's
        # must exist before the build.
        if not queries:
            queries = _compiled_queries(paths, _variables(work_folder))
        with _connect(paths) as con:
            if _QUERY_ONCE not in answers:
                answers[_QUERY_ONCE] = con.execute(queries[_QUERY_ONCE]).fetchall()
            for name in _QUERIES_PER_SYSTEM:
                answers[f"{name}[{system}]"] = con.execute(queries[name]).fetchall()
    return answers


def _month(value: str) -> date:
    """Return the first day of a month given as YYYY-MM."""
    return datetime.strptime(value, "%Y-%m").date()


def _today() -> date:
    """Return the current local date."""
    return datetime.now(LOCAL_TIMEZONE).date()


def main() -> int:
    """Answer the questions on production's lakehouse and print each answer.

    The account ID and the lakehouse's read-only key pair come from the
    environment. With ``--month YYYY-MM`` it answers for that whole local month,
    passing the first day of the month after as today; without it, for the last
    whole month.

    Returns
    -------
    int
        0 if every query returned rows, 1 otherwise.
    """
    parser = argparse.ArgumentParser(
        description="Answer Q1, Q2, Q3 and Q5 on the lakehouse's data."
    )
    parser.add_argument(
        "--month",
        type=_month,
        metavar="YYYY-MM",
        help="the local month of Q2 and Q3; the last whole one by default",
    )
    month: date | None = parser.parse_args().month
    today = _today()
    if month is not None:
        # Any month ends within the 31 days after its first one.
        next_month = (month + timedelta(days=31)).replace(day=1)
        # The share of minutes captured would count the days still to come as lost.
        if next_month > today:
            parser.error(f"{month:%Y-%m} has not ended yet")
        today = next_month
    names = (
        "CLOUDFLARE_ACCOUNT_ID",
        "LAKEHOUSE_READ_R2_ACCESS_KEY_ID",
        "LAKEHOUSE_READ_R2_SECRET_ACCESS_KEY",
    )
    missing = [name for name in names if not os.environ.get(name)]
    if missing:
        print(f"error: not set: {', '.join(missing)}", file=sys.stderr)
        return 1
    account_id, access_key_id, secret_access_key = (os.environ[name] for name in names)
    # dbt's progress would bury the answers.
    os.environ.setdefault("DBT_LOG_LEVEL", "warn")
    days = last_whole_month(today)
    print(f"Q2 and Q3 from {days[0]} to {days[-1]}", flush=True)
    with TemporaryDirectory() as folder:
        answers = answer_questions(
            r2_lakehouse(
                account_id=account_id,
                access_key_id=access_key_id,
                secret_access_key=secret_access_key,
            ),
            Path(folder),
            today=today,
        )
    for name, rows in answers.items():
        print(f"\n== {name}: {len(rows)} rows")
        for row in rows:
            print(*row, sep=" | ")
    unanswered = [name for name, rows in answers.items() if not rows]
    if unanswered:
        print(f"error: no rows from {', '.join(unanswered)}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
