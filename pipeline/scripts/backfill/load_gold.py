"""Load of the gold tables from the counts already stored, and its check.

The scheduled runs never go back to earlier captures, so the four tables of gold
are filled once from ``station_stock``, and again when one of them is wrong or
lost (d016, First load of gold). The owner runs the script from the project's
root, with a one-day R2 token in the environment; its commands are in this
folder's README. It does one of three things:

- **Load:** for each local day with counts, oldest first, computes the tables
  chosen with the runs' own models and MERGEs, and prints a line once the day is
  whole, from which a load cut halfway goes on.
- **Check:** compares every table with ``station_stock``, over the whole history.
- **Delete:** empties the tables chosen, before loading them again.

``station_stock`` is only read.
"""

import argparse
import os
import subprocess
import sys
import uuid
from collections.abc import Collection, Iterator, Mapping, Sequence
from contextlib import contextmanager, redirect_stdout
from datetime import date, datetime, time, timedelta
from io import StringIO
from pathlib import Path
from tempfile import TemporaryDirectory
from typing import Final

from duckdb import DuckDBPyConnection
from obstore.store import MemoryStore

from bikesharing.core.delta_maintenance import first_open_day
from bikesharing.core.settings import (
    CLOUDFLARE_ACCOUNT_ID,
    FACT_FEEDS,
    LISTING_LOOKBACK,
    LOCAL_TIMEZONE,
    SYSTEMS,
    TABLE_PATHS,
    System,
    TableName,
)
from bikesharing.core.verdict import failure_cause, judge_batch
from bikesharing.shell.delta import (
    Lakehouse,
    Tables,
    clear_gold_table,
    computed_local_dates,
    daily_fleet,
    ensure_tables,
    episodes_started,
    latest_processed,
    latest_station_counts,
    local_lakehouse,
    merge_latest_station_counts,
    merge_system_captures,
    processed_objects_recent,
    r2_lakehouse,
    station_stock_day,
    station_versions,
    system_captures,
    table_partitions,
)
from bikesharing.shell.duckdb_session import ArrowStream, write_parquet
from bikesharing.shell.run import (
    _DAILY_TABLES,
    _VOLUME_WINDOW,
    GoldBuildFailed,
    RunConfig,
    _build,
    _compute_day,
    _config,
    _connection,
    _new_run,
    _Run,
)

ACCESS_KEY_ID_VARIABLE: Final = "BACKFILL_R2_ACCESS_KEY_ID"
SECRET_ACCESS_KEY_VARIABLE: Final = "BACKFILL_R2_SECRET_ACCESS_KEY"

ROOT: Final = Path(__file__).resolve().parents[3]

# The tables of gold, in the order each day is loaded: fct_daily_fleet is
# computed from fct_system_capture (d016, First load of gold).
GOLD_TABLES: Final[tuple[TableName, ...]] = (
    "latest_station_count",
    "fct_system_capture",
    *_DAILY_TABLES,
)

# The memory a scheduled run is guaranteed, from which DuckDB's limit is taken.
_MEMORY_REQUEST_MIB: Final = 4096

_LATEST_COLUMNS: Final = (
    "system, station_id, num_vehicles_available, num_docks_available, "
    "is_renting, is_returning, last_reported, captured_at"
)
_TOTAL_COLUMNS: Final = (
    "system, captured_at, local_date, num_stations, num_vehicles_at_stations"
)

# What the check keeps of station_stock, read one local day at a time: each
# station's last count, each capture's totals, and the counts that the episodes
# do not explain.
_SOURCE_TABLES: Final = (
    (
        "create table last_counts as "
        f"select {_LATEST_COLUMNS} from latest_station_count limit 0"
    ),
    (
        "create table capture_totals (system varchar, captured_at timestamptz, "
        "local_date date, num_stations bigint, num_vehicles_at_stations bigint)"
    ),
    (
        "create table unexplained_counts (system varchar, station_id varchar, "
        "episode_type varchar, captured_at timestamptz, num_available integer)"
    ),
)

_KEEP_LAST_COUNTS: Final = f"""
create or replace table last_counts as
with candidates as (
    select {_LATEST_COLUMNS} from last_counts
    union all
    select {_LATEST_COLUMNS} from counts
)
select * from candidates
qualify
    rank() over (partition by system, station_id order by captured_at desc) = 1
"""

_ADD_CAPTURE_TOTALS: Final = """
insert into capture_totals
select
    system,
    captured_at,
    local_date,
    count(*),
    sum(coalesce(num_vehicles_available, 0) + coalesce(num_vehicles_disabled, 0))
from counts
group by system, captured_at, local_date
"""

# The rule of the frozen count (TR69) is written here again, and not taken from
# the models' macro: a check that shared it would share its fault (d016 DI7,
# First load of gold).
_ADD_UNEXPLAINED_COUNTS: Final = """
insert into unexplained_counts
with valid_counts as (
    select counts.*
    from counts
    inner join open_days on counts.system = open_days.system
    where
        counts.local_date < open_days.first_open_day
        and not (
            counts.system = 'bicing'
            and counts.last_reported < counts.captured_at - interval '1 hour'
        )
),
typed_counts as (
    select
        system,
        station_id,
        'Empty' as episode_type,
        captured_at,
        num_vehicles_available as num_available
    from valid_counts
    where is_renting
    union all
    select
        system,
        station_id,
        'Full' as episode_type,
        captured_at,
        num_docks_available as num_available
    from valid_counts
    where is_returning
),
day_bounds as (
    select min(captured_at) as first_capture, max(captured_at) as last_capture
    from counts
),
day_episodes as (
    select episodes.*
    from fct_episode as episodes
    inner join day_bounds
        on
            episodes.started_at <= day_bounds.last_capture
            and episodes.ended_at >= day_bounds.first_capture
),
matched as (
    select
        typed_counts.system,
        typed_counts.station_id,
        typed_counts.episode_type,
        typed_counts.captured_at,
        typed_counts.num_available,
        count(episodes.started_at) as num_episodes,
        count(episodes.started_at) filter (
            where typed_counts.captured_at < episodes.ended_at
        ) as num_episodes_not_ended
    from typed_counts
    left join day_episodes as episodes
        on
            typed_counts.system = episodes.system
            and typed_counts.station_id = episodes.station_id
            and typed_counts.episode_type = episodes.episode_type
            and typed_counts.captured_at >= episodes.started_at
            and typed_counts.captured_at <= episodes.ended_at
    group by all
)
select system, station_id, episode_type, captured_at, num_available
from matched
where
    (num_available = 0 and num_episodes <> 1)
    or (num_available > 0 and num_episodes_not_ended > 0)
"""

# The days that fct_daily_fleet and fct_episode must hold.
_CLOSED_DAYS: Final = """
create view closed_days as
select distinct capture_totals.system, capture_totals.local_date
from capture_totals
inner join open_days on capture_totals.system = open_days.system
where capture_totals.local_date < open_days.first_open_day
"""


def _differences(columns: str, one: str, other: str) -> str:
    """Return the query of the rows that only one of two tables holds."""
    return (
        f"(select {columns} from {one} except all select {columns} from {other}) "
        f"union all "
        f"(select {columns} from {other} except all select {columns} from {one})"
    )


def _duplicates(columns: str, table: str) -> str:
    """Return the query of the keys that a table holds more than once."""
    return f"select {columns} from {table} group by {columns} having count(*) > 1"


# Each query returns the rows that break it, and is named after the table to
# load again. The days with no row, the duplicates and the shape of the episodes
# are read from gold alone; the rest, against station_stock (d016, First load of
# gold).
CHECKS: Final[Mapping[str, str]] = {
    "latest_station_count.duplicates": _duplicates(
        "system, station_id", "latest_station_count"
    ),
    "latest_station_count.last_counts": _differences(
        _LATEST_COLUMNS, "last_counts", "latest_station_count"
    ),
    "fct_system_capture.days": (
        "select system, local_date from capture_totals "
        "except select system, local_date from fct_system_capture"
    ),
    "fct_system_capture.duplicates": _duplicates(
        "system, captured_at", "fct_system_capture"
    ),
    "fct_system_capture.totals": _differences(
        _TOTAL_COLUMNS, "capture_totals", "fct_system_capture"
    ),
    "fct_daily_fleet.days": (
        "select system, local_date from closed_days "
        "except select system, local_date from fct_daily_fleet"
    ),
    "fct_daily_fleet.duplicates": _duplicates("system, local_date", "fct_daily_fleet"),
    # The mark of a volume drop is the one thing taken from fct_system_capture,
    # since station_stock does not hold it.
    "fct_daily_fleet.totals": """
        with trusted_captures as (
            select totals.*
            from capture_totals as totals
            left join fct_system_capture as captures
                on
                    totals.system = captures.system
                    and totals.captured_at = captures.captured_at
            where not coalesce(captures.has_volume_drop, false)
        ),
        days as (
            select
                system,
                local_date,
                max(num_vehicles_at_stations) as estimated_fleet,
                max(num_vehicles_at_stations) - min(num_vehicles_at_stations)
                    as peak_num_vehicles_in_use,
                first(captured_at order by num_vehicles_at_stations, captured_at)
                    as peak_use_captured_at
            from trusted_captures
            group by system, local_date
        )
        select fleet.system, fleet.local_date
        from fct_daily_fleet as fleet
        left join days
            on
                fleet.system = days.system
                and fleet.local_date = days.local_date
        where
            fleet.is_complete
            and (
                fleet.estimated_fleet is distinct from days.estimated_fleet
                or fleet.peak_num_vehicles_in_use
                is distinct from days.peak_num_vehicles_in_use
                or fleet.peak_use_captured_at
                is distinct from days.peak_use_captured_at
            )
    """,
    # A day may have no episode, so only its record tells that it was computed.
    "computed_days.days": (
        f"select unnest({list(_DAILY_TABLES)}) as table_name, system, local_date "
        "from closed_days "
        "except select table_name, system, local_date from computed_days"
    ),
    "fct_episode.duplicates": _duplicates(
        "system, station_id, episode_type, started_at", "fct_episode"
    ),
    "fct_episode.durations": (
        "select * from fct_episode where ended_at < started_at or duration_minutes < 0"
    ),
    # One count cannot both end an episode and start the next, so two episodes
    # of a station never share an instant.
    "fct_episode.overlaps": """
        select *
        from fct_episode
        qualify
            started_at <= max(ended_at) over (
                partition by system, station_id, episode_type
                order by started_at, ended_at
                rows between unbounded preceding and 1 preceding
            )
    """,
    "fct_episode.counts_in_state": (
        "select * from unexplained_counts where num_available = 0"
    ),
    "fct_episode.counts_out_of_state": (
        "select * from unexplained_counts where num_available > 0"
    ),
}


class LoadRefused(Exception):
    """The days chosen cannot be loaded; nothing was written."""


class LoadFailed(Exception):
    """A day was not loaded whole; the message names it and its table."""


def _days(tables: Tables, table: TableName) -> list[date]:
    """Return the local days a table partitioned by them holds, oldest first."""
    return sorted({partition.day for partition in table_partitions(tables, table)})


def _open_days(tables: Tables) -> dict[System, date]:
    """Return each system's first day still open, by the rule of the daily update.

    A day recorded in ``computed_days`` is not computed again, so the daily
    tables take only the days before it (d016, When gold is updated).
    """
    return {
        system: first_open_day(
            latest, lookback=LISTING_LOOKBACK, timezone=LOCAL_TIMEZONE
        )
        for (system, feed), latest in latest_processed(tables).items()
        if feed in FACT_FEEDS
    }


def _run_config(
    lakehouse: Lakehouse, work: Path, code_version: str, secrets: Collection[str]
) -> RunConfig:
    """Return the configuration of a run that only computes: it reads no bronze,
    and publishes, uploads and sends nothing.
    """
    return _config(
        root=ROOT,
        memory_request_mib=_MEMORY_REQUEST_MIB,
        work_dir=work.resolve(),
        version=code_version,
        bronze=MemoryStore(),
        lakehouse=lakehouse,
        log_store=None,
        publish=None,
        heartbeat_url=None,
        otlp=None,
        secrets=frozenset(secrets),
        maintenance_window=None,
    )


@contextmanager
def _new_work(config: RunConfig) -> Iterator[_Run]:
    """Give the state of a run on a folder of its own, removed on exit."""
    with TemporaryDirectory(dir=config.work_dir) as folder:
        # The run's log keeps the stream it is created with: its events, several
        # per build, would bury the line of each day.
        with redirect_stdout(StringIO()):
            state = _new_run(config, str(uuid.uuid7()), Path(folder))
        state.inputs.empty.touch()
        yield state


@contextmanager
def _naming(local_date: date, table: str) -> Iterator[None]:
    """Turn any failure into one that names the day and the table."""
    try:
        yield
    except Exception as error:
        raise LoadFailed(f"{local_date}: {table} was not loaded: {error}") from error


def _build_counts(
    state: _Run, tables: Tables, chosen: Sequence[TableName], local_date: date
) -> None:
    """Build the tables of captures of one day from the counts already stored.

    The bronze files are empty, so the models read only the extracts written
    here, which a run leaves empty instead (d016, First load of gold).
    """
    day_start = datetime.combine(local_date, time(0), tzinfo=LOCAL_TIMEZONE)
    day_end = datetime.combine(
        local_date + timedelta(days=1), time(0), tzinfo=LOCAL_TIMEZONE
    )
    feeds = [(system, feed) for system in SYSTEMS for feed in FACT_FEEDS]
    inputs = state.inputs
    with _connection(state.paths) as con:
        write_parquet(
            con,
            station_stock_day(tables, local_date, systems=SYSTEMS),
            inputs.station_stock_day,
        )
        write_parquet(
            con,
            processed_objects_recent(
                tables, feeds=feeds, since=day_start, until=day_end
            ),
            inputs.processed_objects_day,
        )
        write_parquet(
            con,
            processed_objects_recent(
                tables, feeds=feeds, since=day_start - _VOLUME_WINDOW, until=day_start
            ),
            inputs.processed_objects_recent,
        )
        write_parquet(con, station_versions(tables), inputs.dim_station_batch)
    verdict = judge_batch(_build(state, " ".join(f"+{table}" for table in chosen)))
    if not verdict.commit:
        raise GoldBuildFailed(f"the build failed on {failure_cause(verdict.blocking)}")


def _merge_counts(
    state: _Run, tables: Tables, table: TableName, local_date: date
) -> int:
    """Merge the day's rows of one table of captures; return how many it wrote."""
    with _connection(state.paths) as con:
        rows = con.table(f"gold.{table}")
        ((first_capture, last_capture),) = rows.aggregate(
            "min(captured_at), max(captured_at)"
        ).fetchall()
        # A table for which dbt returns no row gets no commit (d016, Storage of
        # the new tables).
        if first_capture is None:
            return 0
        if table == "latest_station_count":
            metrics = merge_latest_station_counts(tables, rows)
        else:
            metrics = merge_system_captures(
                tables,
                rows,
                first_capture=first_capture,
                last_capture=last_capture,
                local_dates={local_date},
            )
        return metrics.rows_inserted + metrics.rows_updated


def _load_day(
    state: _Run,
    tables: Tables,
    chosen: Sequence[TableName],
    local_date: date,
    closed: Sequence[System],
) -> dict[TableName, int]:
    """Load one local day into the tables chosen; return the rows of each."""
    rows: dict[TableName, int] = {}
    of_captures = [table for table in chosen if table not in _DAILY_TABLES]
    if of_captures:
        with _naming(local_date, " and ".join(of_captures)):
            _build_counts(state, tables, of_captures, local_date)
    for table in chosen:
        with _naming(local_date, table):
            rows[table] = (
                sum(
                    _compute_day(state, tables, table, system, local_date)
                    for system in closed
                )
                if table in _DAILY_TABLES
                else _merge_counts(state, tables, table, local_date)
            )
    return rows


def _refuse_cut_episodes(
    tables: Tables, first_day: date | None, last_day: date | None
) -> None:
    """Refuse the days that would leave the episodes that cross midnight cut.

    A day's episodes go on from those running at the end of the day before, so a
    reload of ``fct_episode`` runs to its last computed day and skips none after
    it (d016, First load of gold).
    """
    for system in SYSTEMS:
        computed = computed_local_dates(tables, "fct_episode", system)
        if not computed:
            continue
        last_computed = max(computed)
        if last_day is not None and last_day < last_computed:
            raise LoadRefused(
                f"fct_episode is computed to {last_computed} for {system}, so a "
                f"load that ends on {last_day} would cut its episodes there"
            )
        if first_day is not None and first_day > last_computed + timedelta(days=1):
            raise LoadRefused(
                f"fct_episode is computed to {last_computed} for {system}, so a "
                f"load that starts on {first_day} would skip the days between"
            )


def load(
    lakehouse: Lakehouse,
    work: Path,
    *,
    code_version: str,
    chosen: Sequence[TableName] = GOLD_TABLES,
    first_day: date | None = None,
    last_day: date | None = None,
    secrets: Collection[str] = (),
) -> None:
    """Load the tables chosen from the stored counts, one local day at a time.

    A day loaded twice gives the same rows, so a load cut halfway goes on from
    the last day printed. The daily tables take only the days closed for each
    system, and record them in ``computed_days``.

    Parameters
    ----------
    lakehouse : Lakehouse
        The lakehouse that holds the tables.
    work : Path
        An existing folder for each day's temporary files.
    code_version : str
        The code version of the script, which each row names.
    chosen : Sequence[TableName]
        The tables loaded, in the order of ``GOLD_TABLES``.
    first_day, last_day : date or None
        The first and last local days loaded; None sets no bound.
    secrets : Collection[str]
        The secrets the script holds, redacted from the run's events.

    Raises
    ------
    LoadRefused
        If the range holds no day with counts, or would cut the episodes already
        stored, before any row is written.
    LoadFailed
        If a day fails; the days before it are loaded.
    """
    tables = ensure_tables(lakehouse)
    days = [
        day
        for day in _days(tables, "station_stock")
        if (first_day is None or day >= first_day)
        and (last_day is None or day <= last_day)
    ]
    if not days:
        raise LoadRefused("the range holds no day with counts")
    if "fct_episode" in chosen:
        _refuse_cut_episodes(tables, first_day, last_day)
    open_days = _open_days(tables)
    config = _run_config(lakehouse, work, code_version, secrets)
    # One folder for every day: with the same paths, dbt parses the project once.
    with _new_work(config) as state:
        for local_date in days:
            closed = [
                system
                for system in SYSTEMS
                if system in open_days and local_date < open_days[system]
            ]
            rows = _load_day(state, tables, chosen, local_date, closed)
            written = ", ".join(f"{table} {count}" for table, count in rows.items())
            print(f"{local_date}: {written} rows", flush=True)


def _store(con: DuckDBPyConnection, name: str, streams: Sequence[ArrowStream]) -> None:
    """Create a table of the check's database with the rows of the streams."""
    first, *others = streams
    con.execute(f"drop table if exists {name}")
    con.from_arrow(first).create(name)
    for stream in others:
        con.from_arrow(stream).insert_into(name)


def _store_gold(con: DuckDBPyConnection, tables: Tables) -> None:
    """Copy every table of gold, and the days computed, to the check's database."""
    captures_days = _days(tables, "fct_system_capture")
    episodes_days = _days(tables, "fct_episode")
    _store(con, "latest_station_count", [latest_station_counts(tables)])
    _store(con, "fct_daily_fleet", [daily_fleet(tables)])
    _store(
        con,
        "fct_system_capture",
        [system_captures(tables, system, captures_days) for system in SYSTEMS],
    )
    _store(
        con,
        "fct_episode",
        [episodes_started(tables, system, episodes_days) for system in SYSTEMS],
    )
    con.execute(
        "create table computed_days (table_name varchar, system varchar, "
        "local_date date)"
    )
    con.execute("create table open_days (system varchar, first_open_day date)")
    for table in _DAILY_TABLES:
        for system in SYSTEMS:
            for local_date in computed_local_dates(tables, table, system):
                con.execute(
                    "insert into computed_days values (?, ?, ?)",
                    [table, system, local_date],
                )
    for system, open_day in _open_days(tables).items():
        con.execute("insert into open_days values (?, ?)", [system, open_day])


def check(lakehouse: Lakehouse, work: Path, *, code_version: str) -> list[str]:
    """Run the automatic queries of the whole history over every table of gold.

    ``station_stock`` is read one local day at a time, so that its size never
    reaches the machine's memory. It writes nothing.

    Parameters
    ----------
    lakehouse : Lakehouse
        The lakehouse that holds the tables.
    work : Path
        An existing folder for the check's temporary files.
    code_version : str
        The code version of the script.

    Returns
    -------
    list[str]
        The names of the queries that found a row, in the order of ``CHECKS``;
        empty when gold passed.
    """
    tables = ensure_tables(lakehouse)
    config = _run_config(lakehouse, work, code_version, ())
    failed = []
    with (
        _new_work(config) as state,
        _connection(state.paths) as con,
    ):
        _store_gold(con, tables)
        for statement in _SOURCE_TABLES:
            con.execute(statement)
        for local_date in _days(tables, "station_stock"):
            _store(
                con, "counts", [station_stock_day(tables, local_date, systems=SYSTEMS)]
            )
            for statement in (
                _KEEP_LAST_COUNTS,
                _ADD_CAPTURE_TOTALS,
                _ADD_UNEXPLAINED_COUNTS,
            ):
                con.execute(statement)
        con.execute(_CLOSED_DAYS)
        for name, query in CHECKS.items():
            ((found,),) = con.execute(
                f"with failing as ({query}) select count(*) from failing"
            ).fetchall()
            print(f"check {name}: {found} rows fail it", flush=True)
            if found:
                failed.append(name)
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
    """Return why the script may not reach production.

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
    become an empty lakehouse.
    """
    if (folder / TABLE_PATHS["station_stock"] / "_delta_log").is_dir():
        return []
    return [f"{folder} holds no station_stock table"]


def _arguments(argv: Sequence[str] | None) -> argparse.Namespace:
    """Parse the command line."""
    parser = argparse.ArgumentParser(
        description="Load the gold tables from the counts already stored."
    )
    parser.add_argument(
        "action",
        nargs="?",
        choices=("check",),
        help="compare every gold table with station_stock instead of loading",
    )
    parser.add_argument(
        "--local",
        type=Path,
        metavar="FOLDER",
        help="work on a local copy of the lakehouse instead of production",
    )
    parser.add_argument(
        "--tables",
        nargs="+",
        choices=GOLD_TABLES,
        metavar="TABLE",
        help=f"the tables loaded or emptied, all by default: {', '.join(GOLD_TABLES)}",
    )
    parser.add_argument(
        "--from",
        dest="first_day",
        type=date.fromisoformat,
        metavar="DAY",
        help="the first local day loaded, as YYYY-MM-DD",
    )
    parser.add_argument(
        "--to",
        dest="last_day",
        type=date.fromisoformat,
        metavar="DAY",
        help="the last local day loaded, as YYYY-MM-DD",
    )
    parser.add_argument(
        "--delete",
        action="store_true",
        help="empty the tables instead of loading them",
    )
    arguments = parser.parse_args(argv)
    has_range = arguments.first_day is not None or arguments.last_day is not None
    if arguments.delete and has_range:
        parser.error("--delete empties whole tables: it takes no --from or --to")
    if arguments.action == "check" and (
        arguments.delete or arguments.tables or has_range
    ):
        parser.error("check reads every table and day: it takes only --local")
    return arguments


def main(argv: Sequence[str] | None = None) -> int:
    """Check the code and the credentials, then load, check or empty gold.

    Parameters
    ----------
    argv : Sequence[str] or None
        The command line's arguments; those of the process when None.

    Returns
    -------
    int
        0 if the load, the check or the delete ended well; 1 if it was refused,
        a day failed, or a query found a row.
    """
    arguments = _arguments(argv)
    failures = (
        _production_failures()
        if arguments.local is None
        else _local_failures(arguments.local)
    )
    if not (ROOT / "pipeline" / "dbt" / "dbt_packages").is_dir():
        failures.append("dbt's packages are not installed; see the README")
    if failures:
        for failure in failures:
            print(f"error: refusing to run: {failure}", file=sys.stderr)
        return 1
    secrets: tuple[str, ...] = ()
    if arguments.local is None:
        access_key_id, secret_access_key = secrets = (
            os.environ[ACCESS_KEY_ID_VARIABLE],
            os.environ[SECRET_ACCESS_KEY_VARIABLE],
        )
        lakehouse = r2_lakehouse(
            account_id=CLOUDFLARE_ACCOUNT_ID,
            access_key_id=access_key_id,
            secret_access_key=secret_access_key,
        )
    else:
        lakehouse = local_lakehouse(arguments.local)
    chosen = [table for table in GOLD_TABLES if table in (arguments.tables or [table])]
    code_version = _git("rev-parse", "HEAD")
    # Each day builds dbt several times: its progress would bury the day's line.
    os.environ.setdefault("DBT_LOG_LEVEL", "warn")
    print(f"working on {lakehouse.uri} with code version {code_version}", flush=True)
    if arguments.delete:
        tables = ensure_tables(lakehouse)
        for table in chosen:
            clear_gold_table(tables, table)
            print(f"{table} emptied", flush=True)
        return 0
    with TemporaryDirectory() as folder:
        work = Path(folder)
        if arguments.action == "check":
            failed = check(lakehouse, work, code_version=code_version)
            if failed:
                print(
                    f"error: gold failed the checks: {', '.join(failed)}",
                    file=sys.stderr,
                )
                return 1
            print("gold passed its checks")
            return 0
        try:
            load(
                lakehouse,
                work,
                code_version=code_version,
                chosen=chosen,
                first_day=arguments.first_day,
                last_day=arguments.last_day,
                secrets=secrets,
            )
        except (LoadRefused, LoadFailed) as error:
            print(f"error: {error}", file=sys.stderr)
            return 1
    print("every day of the range is loaded")
    return 0


if __name__ == "__main__":
    sys.exit(main())
