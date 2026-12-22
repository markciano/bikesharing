"""Integration tests of the first load of gold.

The script lives outside the package, so it is loaded by path. The lakehouse is
that of a real run over the bronze fixtures, with more captures of AMBICI, so
that what the script loads is compared with what the runs write (d016, First
load of gold). The builds of dbt are real and slow, so each lakehouse is made
once per module, and a test that writes works on a copy.
"""

import functools
import gzip
import importlib.util
import json
import shutil
from collections.abc import Callable, Iterator, Sequence
from datetime import UTC, date, datetime, timedelta
from pathlib import Path
from types import ModuleType
from typing import Any

import duckdb
import pytest
from arro3.core import Table
from deltalake import DeltaTable, QueryBuilder, write_deltalake
from obstore.store import LocalStore

from bikesharing.core.settings import (
    LISTING_LOOKBACK,
    SYSTEMS,
    TABLE_PATHS,
    System,
    TableName,
)
from bikesharing.shell.delta import (
    ProcessedObject,
    Tables,
    ensure_tables,
    local_lakehouse,
    merge_station_stock,
    record_computed_day,
    record_processed,
)
from bikesharing.shell.run import RunConfig, _compute_day, run

REPO = Path(__file__).resolve().parents[3]
FIXTURES = REPO / "pipeline" / "tests" / "fixtures" / "bronze" / "raw"
SCRIPT = REPO / "pipeline" / "scripts" / "backfill" / "load_gold.py"
CODE_VERSION = "0123456789abcdef0123456789abcdef01234567"

AMBICI = "raw/ambici/station_status/2026-10-19/20261019T085745Z.json.gz"
# AMBICI's captures besides its fixtures of the 19th: around the local midnight
# between the 20th and the 21st, which an episode crosses, and on the 22nd, the
# day still open for both systems.
MORE_AMBICI = [
    datetime(2026, 10, 20, 21, 46, 45, tzinfo=UTC),
    datetime(2026, 10, 20, 21, 55, 45, tzinfo=UTC),
    datetime(2026, 10, 20, 21, 59, 45, tzinfo=UTC),
    datetime(2026, 10, 20, 22, 3, 45, tzinfo=UTC),
    datetime(2026, 10, 22, 8, 57, 45, tzinfo=UTC),
]
DAYS = [date(2026, 10, day) for day in (19, 20, 21, 22)]
OPEN_DAY = DAYS[-1]
# 05:00 in Europe/Madrid, when the runs start to compute the closed days.
DAILY_START = datetime(2026, 10, 23, 3, 0, tzinfo=UTC)
# The runs go on from the day after the last one computed.
COMPUTED_BEFORE = date(2026, 10, 18)

GOLD: list[TableName] = [
    "latest_station_count",
    "fct_system_capture",
    "fct_daily_fleet",
    "fct_episode",
]
DAILY_TABLES: list[TableName] = ["fct_daily_fleet", "fct_episode"]


def load_script() -> ModuleType:
    """The load's script, imported from its path."""
    spec = importlib.util.spec_from_file_location("load_gold", SCRIPT)
    assert spec is not None and spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


load_gold = load_script()


def add_capture(bronze: Path, captured_at: datetime) -> None:
    """Add a capture of AMBICI that repeats its first one at another instant."""
    body = json.loads(gzip.decompress((bronze / AMBICI).read_bytes()))
    first = datetime(2026, 10, 19, 8, 57, 45, tzinfo=UTC)
    for station in body["data"]["stations"]:
        station["last_reported"] += int((captured_at - first).total_seconds())
    utc_date = captured_at.date().isoformat()
    folder = bronze / "raw" / "ambici" / "station_status" / utc_date
    folder.mkdir(exist_ok=True)
    path = folder / f"{captured_at:%Y%m%dT%H%M%SZ}.json.gz"
    path.write_bytes(gzip.compress(json.dumps(body).encode()))


@pytest.fixture(scope="module")
def module_dbt(tmp_path_factory: pytest.TempPathFactory) -> Iterator[None]:
    """dbt's folders and log level for the module's fixtures.

    ``dbt_folders`` gives each test its own, but only once these are built.
    """
    folder = tmp_path_factory.mktemp("module-dbt")
    with pytest.MonkeyPatch.context() as patch:
        patch.setenv("DBT_TARGET_PATH", str(folder / "target"))
        patch.setenv("DBT_LOG_PATH", str(folder / "logs"))
        patch.setenv("DBT_LOG_LEVEL", "warn")
        yield


@pytest.fixture(scope="module")
def from_runs(module_dbt: None, tmp_path_factory: pytest.TempPathFactory) -> Path:
    """The lakehouse as a run leaves it, with gold computed by the run itself."""
    folder = tmp_path_factory.mktemp("runs")
    bronze = folder / "bronze"
    shutil.copytree(FIXTURES, bronze / "raw")
    for captured_at in MORE_AMBICI:
        add_capture(bronze, captured_at)
    lakehouse = folder / "lakehouse"
    tables = ensure_tables(local_lakehouse(lakehouse))
    for system in SYSTEMS:
        for table in DAILY_TABLES:
            record_computed_day(
                tables,
                table=table,
                system=system,
                local_date=COMPUTED_BEFORE,
                computed_at=DAILY_START,
                run_id="run-0",
                code_version=CODE_VERSION,
            )
    exclusion_list = folder / "excluded_objects.txt"
    exclusion_list.write_text("# No object is excluded.\n", encoding="utf-8")
    outcome = run(
        RunConfig(
            version=CODE_VERSION,
            bronze=LocalStore(bronze),
            lakehouse=local_lakehouse(lakehouse),
            log_store=None,
            publish=None,
            heartbeat_url=None,
            secrets=frozenset(),
            file_schema=json.loads(
                (REPO / "contracts" / "latest-station-count.schema.json").read_text()
            ),
            dbt_project_dir=REPO / "pipeline" / "dbt",
            exclusion_list=exclusion_list,
            work_dir=folder / "work",
            memory_request_mib=512,
            end_instant=None,
            max_objects=6,
            time_budget=timedelta(hours=1),
            lookback=LISTING_LOOKBACK,
            clock=lambda: DAILY_START,
            maintenance_window=None,
        )
    )
    assert outcome == "succeeded"
    return lakehouse


@pytest.fixture(scope="module")
def loaded(from_runs: Path, tmp_path_factory: pytest.TempPathFactory) -> Path:
    """The runs' lakehouse with gold emptied and loaded again by the script."""
    lakehouse = tmp_path_factory.mktemp("loaded") / "lakehouse"
    shutil.copytree(from_runs, lakehouse)
    assert load_gold.main(["--local", str(lakehouse), "--delete"]) == 0
    assert rows_of_gold(lakehouse) == {table: [] for table in GOLD}
    assert load_gold.main(["--local", str(lakehouse)]) == 0
    return lakehouse


@pytest.fixture(scope="module")
def with_whole_day(loaded: Path, tmp_path_factory: pytest.TempPathFactory) -> Path:
    """The loaded lakehouse with a complete day of BICING, loaded too.

    The fixtures cover minutes of each day, so none of their days is complete.
    """
    lakehouse = tmp_path_factory.mktemp("whole-day") / "lakehouse"
    shutil.copytree(loaded, lakehouse)
    write_whole_day(ensure_tables(local_lakehouse(lakehouse)))
    assert load_gold.main(["--local", str(lakehouse), "--delete"]) == 0
    assert load_gold.main(["--local", str(lakehouse)]) == 0
    return lakehouse


@pytest.fixture
def copy(tmp_path: Path) -> Callable[[Path], Path]:
    """Copies a lakehouse to the test's own folder, for the test to change it."""

    def copy_lakehouse(lakehouse: Path) -> Path:
        shutil.copytree(lakehouse, tmp_path / "lakehouse")
        return tmp_path / "lakehouse"

    return copy_lakehouse


@pytest.fixture(autouse=True)
def quiet_dbt(monkeypatch: pytest.MonkeyPatch) -> None:
    """The script sets the level when missing; set here, it is undone after the test."""
    monkeypatch.setenv("DBT_LOG_LEVEL", "warn")


# BICING's complete day: a capture every 10 min of 2026-10-20 in local time.
WHOLE_DAY = date(2026, 10, 20)
WHOLE_DAY_START = datetime(2026, 10, 19, 22, 0, tzinfo=UTC)


def whole_day_capture(n: int) -> datetime:
    """The instant of the n-th capture of the complete day."""
    return WHOLE_DAY_START + n * timedelta(minutes=10)


def write_whole_day(tables: Tables) -> None:
    """Store the complete day's counts of two stations, and its captures.

    The first station is empty in captures 30 to 35; in 50 it is empty in a
    frozen count, and in 60 its number is unknown, which are no episode. The
    second is full in 40 to 42; in 43 it takes no returns, which cuts the
    episode; and it is missing from 100, a volume drop that would give the day's
    fewest vehicles.
    """
    con = duckdb.connect()
    con.from_arrow(
        QueryBuilder()
        .register("t", DeltaTable(tables.lakehouse.table_uri("silver/dim_station")))
        .execute(
            "select station_id, station_key from t "
            "where system = 'bicing' order by station_id limit 2"
        )
    ).create("stations")
    con.execute(
        "create table counts as "
        "with numbered as ("
        "select *, row_number() over (order by station_id) as station from stations"
        "), captures as ("
        "select n, $start::timestamptz + to_minutes(10 * n) as captured_at "
        "from range(144) as series(n)"
        ") select 'bicing' as system, station_id, captured_at, "
        "$day::date as local_date, (10 * n)::smallint as local_minute, "
        "case when station = 2 then 8 when n between 30 and 35 or n = 50 then 0 "
        "when n = 60 then null else 5 + n % 3 end::integer as num_vehicles_available, "
        "case when station = 2 and n between 40 and 43 then 0 else 10 end::integer "
        "as num_docks_available, "
        "case when station = 2 then 1 end::integer as num_vehicles_disabled, "
        "null::integer as num_docks_disabled, true as is_installed, "
        "true as is_renting, not (station = 2 and n = 43) as is_returning, "
        "case when station = 1 and n = 50 then captured_at - interval 2 hours "
        "else captured_at end as last_reported, captured_at as last_updated, "
        "'run-1' as run_id, 'abc123' as code_version, station_key, "
        "false as is_from_archive "
        "from numbered cross join captures where not (station = 2 and n = 100)",
        {"start": WHOLE_DAY_START, "day": WHOLE_DAY},
    )
    captures = [whole_day_capture(n) for n in range(144)]
    merge_station_stock(
        tables,
        con.table("counts"),
        first_capture=captures[0],
        last_capture=captures[-1],
        local_dates={WHOLE_DAY},
    )
    record_processed(
        tables,
        [
            ProcessedObject(
                key=f"raw/bicing/station_status/{WHOLE_DAY}/{n}.json.gz",
                system="bicing",
                feed="station_status",
                captured_at=captured_at,
                station_count=1 if n == 100 else 2,
                status="processed",
                run_id="run-1",
                code_version="abc123",
            )
            for n, captured_at in enumerate(captures)
        ],
    )


def open_table(lakehouse: Path, table: TableName) -> DeltaTable:
    """A handle of the test's own on ``table``, at its latest version."""
    return DeltaTable(str(lakehouse / TABLE_PATHS[table]))


def rows(lakehouse: Path, table: TableName, sql: str) -> list[tuple[Any, ...]]:
    """The rows ``sql`` selects from ``table``, registered as ``t``, in order."""
    reader = QueryBuilder().register("t", open_table(lakehouse, table)).execute(sql)
    return duckdb.from_arrow(reader).order("all").fetchall()


def rows_of_gold(lakehouse: Path) -> dict[TableName, list[tuple[Any, ...]]]:
    """Every row of each gold table, with no lineage, which each writer sets."""
    return {
        table: rows(
            lakehouse,
            table,
            "select "
            + ", ".join(
                field.name
                for field in open_table(lakehouse, table).schema().fields
                if field.name not in {"run_id", "code_version"}
            )
            + " from t",
        )
        for table in GOLD
    }


def computed_days(lakehouse: Path) -> list[tuple[str, str, date]]:
    """The days ``computed_days`` records, but the one the runs start from."""
    return rows(
        lakehouse,
        "computed_days",
        "select table_name, system, local_date from t where run_id <> 'run-0'",
    )


def versions(lakehouse: Path) -> dict[TableName, int]:
    """The version of every table, which any commit moves."""
    return {table: open_table(lakehouse, table).version() for table in TABLE_PATHS}


def test_a_load_gives_the_same_rows_as_the_runs(from_runs: Path, loaded: Path) -> None:
    expected = rows_of_gold(from_runs)

    assert all(expected.values())
    assert rows_of_gold(loaded) == expected
    # The episode that crosses midnight is one row, so the days are not alone.
    crossing = rows(
        loaded,
        "fct_episode",
        "select station_id from t where local_date = date '2026-10-20' "
        "and ended_at >= timestamp '2026-10-20T22:03:45Z'",
    )
    assert crossing


def test_a_day_still_open_is_loaded_only_in_the_tables_of_captures(
    loaded: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    for table in ("latest_station_count", "fct_system_capture"):
        found = rows(
            loaded,
            table,
            "select distinct system from t "
            "where captured_at >= timestamp '2026-10-21T22:00:00Z'",
        )
        assert found == [("ambici",), ("bicing",)]
    for table in DAILY_TABLES:
        assert OPEN_DAY not in {
            day for (day,) in rows(loaded, table, "select local_date from t")
        }
    assert computed_days(loaded) == [
        (table, system, day)
        for table in DAILY_TABLES
        for system in SYSTEMS
        for day in DAYS[:-1]
    ]

    assert load_gold.main(["--local", str(loaded), "check"]) == 0
    assert "passed" in capsys.readouterr().out


def test_a_load_repeated_gives_the_same_rows(
    loaded: Path, copy: Callable[[Path], Path]
) -> None:
    lakehouse = copy(loaded)

    status = load_gold.main(["--local", str(lakehouse)])

    assert status == 0
    assert rows_of_gold(lakehouse) == rows_of_gold(loaded)
    assert computed_days(lakehouse) == computed_days(loaded)


def test_a_table_emptied_and_loaded_alone_gives_the_same_rows(
    loaded: Path, copy: Callable[[Path], Path]
) -> None:
    lakehouse = copy(loaded)
    arguments = ["--local", str(lakehouse), "--tables", "fct_episode"]

    assert load_gold.main([*arguments, "--delete"]) == 0
    emptied = rows_of_gold(lakehouse)
    assert load_gold.main(arguments) == 0

    expected = rows_of_gold(loaded)
    assert emptied == {**expected, "fct_episode": []}
    assert rows_of_gold(lakehouse) == expected
    assert computed_days(lakehouse) == computed_days(loaded)


def test_a_load_cut_between_two_tables_goes_on_from_the_last_day_printed(
    loaded: Path,
    copy: Callable[[Path], Path],
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
) -> None:
    lakehouse = copy(loaded)
    load_gold.main(["--local", str(lakehouse), "--delete"])
    capsys.readouterr()

    def cut(
        state: Any, tables: Tables, table: TableName, system: System, day: date
    ) -> int:
        if (table, day) == ("fct_episode", DAYS[1]):
            raise ConnectionError("the connection was lost")
        return _compute_day(state, tables, table, system, day)

    with monkeypatch.context() as patch:
        patch.setattr(load_gold, "_compute_day", cut)
        status = load_gold.main(["--local", str(lakehouse)])
    output = capsys.readouterr()
    # The day was cut with its first tables written.
    assert (status, DAYS[1] in days_of(lakehouse, "fct_system_capture")) == (1, True)
    assert "2026-10-20" in output.err
    assert "fct_episode" in output.err
    # Only the line of each day tells where to go on from: no event is printed.
    printed = [line for line in output.out.splitlines() if line.startswith("2026-")]
    assert [line.split(":")[0] for line in printed] == ["2026-10-19"]
    assert '"event"' not in output.out

    assert load_gold.main(["--local", str(lakehouse), "--from", "2026-10-19"]) == 0

    assert rows_of_gold(lakehouse) == rows_of_gold(loaded)
    assert computed_days(lakehouse) == computed_days(loaded)


def days_of(lakehouse: Path, table: TableName) -> set[date]:
    """The local days a table holds rows of."""
    return {day for (day,) in rows(lakehouse, table, "select local_date from t")}


def test_a_day_that_fails_to_build_ends_the_load_naming_the_day_and_the_table(
    loaded: Path, copy: Callable[[Path], Path], capsys: pytest.CaptureFixture[str]
) -> None:
    lakehouse = copy(loaded)
    load_gold.main(["--local", str(lakehouse), "--delete"])
    # A count that was not linked breaks the contract of fct_system_capture.
    open_table(lakehouse, "station_stock").update(
        updates={"is_from_archive": "null"}, predicate="local_date = '2026-10-19'"
    )

    status = load_gold.main(["--local", str(lakehouse)])

    error = capsys.readouterr().err
    assert status == 1
    assert "2026-10-19" in error
    assert "fct_system_capture" in error
    assert rows_of_gold(lakehouse) == {table: [] for table in GOLD}


@pytest.mark.parametrize(
    ("arguments", "message"),
    [
        # Each system's last day of episodes is the 21st, or the 19th once the
        # days after it are taken away.
        (["--to", "2026-10-20"], "2026-10-21"),
        (["--tables", "fct_episode", "--to", "2026-10-20"], "2026-10-21"),
        (["--from", "2026-10-21"], "2026-10-19"),
        (["--from", "2026-11-01"], "no day with counts"),
        (["--tables", "fct_system_capture", "--to", "2026-10-01"], "no day with"),
    ],
    ids=["ends-before", "ends-before-alone", "skips-a-day", "after", "before"],
)
def test_a_load_refuses_its_range_before_any_write(
    loaded: Path,
    copy: Callable[[Path], Path],
    capsys: pytest.CaptureFixture[str],
    arguments: list[str],
    message: str,
) -> None:
    lakehouse = copy(loaded)
    if message == "2026-10-19":
        open_table(lakehouse, "computed_days").delete(
            "table_name = 'fct_episode' and local_date > '2026-10-19'"
        )
    before = versions(lakehouse)

    status = load_gold.main(["--local", str(lakehouse), *arguments])

    assert status == 1
    assert message in capsys.readouterr().err
    assert versions(lakehouse) == before


def test_a_table_other_than_the_episodes_takes_any_range(
    loaded: Path, copy: Callable[[Path], Path]
) -> None:
    lakehouse = copy(loaded)
    arguments = ["--local", str(lakehouse), "--tables", "fct_system_capture"]
    load_gold.main([*arguments, "--delete"])

    status = load_gold.main([*arguments, "--from", "2026-10-20", "--to", "2026-10-21"])

    assert status == 0
    assert days_of(lakehouse, "fct_system_capture") == set(DAYS[1:3])


def test_the_complete_day_leaves_out_its_volume_drop_and_passes_the_check(
    with_whole_day: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    fleet = rows(
        with_whole_day,
        "fct_daily_fleet",
        "select estimated_fleet, peak_num_vehicles_in_use, peak_use_captured_at "
        "from t where is_complete",
    )
    # At most 7 + 8 + 1 vehicles; at least 8 + 1, first in capture 30.
    assert [(most, use, at.astimezone(UTC)) for most, use, at in fleet] == [
        (16, 7, whole_day_capture(30))
    ]

    status = load_gold.main(["--local", str(with_whole_day), "check"])

    assert (status, capsys.readouterr().err) == (0, "")


type Alter = Callable[[Path], None]


def delete(table: TableName, predicate: str) -> Alter:
    """Take rows away from a table."""

    def alter(lakehouse: Path) -> None:
        deleted = open_table(lakehouse, table).delete(predicate)
        assert deleted["num_deleted_rows"]

    return alter


def update(table: TableName, updates: dict[str, str], predicate: str) -> Alter:
    """Change values of rows of a table."""

    def alter(lakehouse: Path) -> None:
        updated = open_table(lakehouse, table).update(
            updates=updates, predicate=predicate
        )
        assert updated["num_updated_rows"]

    return alter


def repeat(table: TableName, predicate: str) -> Alter:
    """Write rows of a table a second time."""

    def alter(lakehouse: Path) -> None:
        handle = open_table(lakehouse, table)
        repeated = Table.from_arrow(
            QueryBuilder()
            .register("t", handle)
            .execute(f"select * from t where {predicate}")
        )
        assert repeated.num_rows
        write_deltalake(handle, repeated, mode="append")

    return alter


FIRST_AMBICI_DAY = "system = 'ambici' and local_date = date '2026-10-19'"
# The empty episode of the complete day's first station, captures 30 to 35.
EMPTY = (
    "system = 'bicing' and episode_type = 'Empty' "
    "and local_date = date '2026-10-20' and duration_minutes > 0"
)


@pytest.mark.parametrize(
    ("alter", "expected"),
    [
        (
            delete("latest_station_count", "system = 'ambici'"),
            ["latest_station_count.last_counts"],
        ),
        (
            update(
                "latest_station_count",
                {"num_docks_available": "num_docks_available + 1"},
                "system = 'bicing'",
            ),
            ["latest_station_count.last_counts"],
        ),
        (
            repeat("latest_station_count", "system = 'ambici'"),
            ["latest_station_count.duplicates", "latest_station_count.last_counts"],
        ),
        (
            delete("fct_system_capture", FIRST_AMBICI_DAY),
            ["fct_system_capture.days", "fct_system_capture.totals"],
        ),
        (
            repeat("fct_system_capture", FIRST_AMBICI_DAY),
            ["fct_system_capture.duplicates", "fct_system_capture.totals"],
        ),
        (
            update("fct_system_capture", {"num_stations": "1000"}, "system = 'ambici'"),
            ["fct_system_capture.totals"],
        ),
        (
            update(
                "fct_system_capture",
                {"num_vehicles_at_stations": "num_vehicles_at_stations + 1"},
                "system = 'ambici'",
            ),
            ["fct_system_capture.totals"],
        ),
        (delete("fct_daily_fleet", FIRST_AMBICI_DAY), ["fct_daily_fleet.days"]),
        (repeat("fct_daily_fleet", FIRST_AMBICI_DAY), ["fct_daily_fleet.duplicates"]),
        (
            update(
                "fct_daily_fleet",
                {"estimated_fleet": "estimated_fleet + 1"},
                "is_complete",
            ),
            ["fct_daily_fleet.totals"],
        ),
        (
            update(
                "fct_daily_fleet",
                {"peak_num_vehicles_in_use": "peak_num_vehicles_in_use + 1"},
                "is_complete",
            ),
            ["fct_daily_fleet.totals"],
        ),
        (
            delete(
                "computed_days", f"table_name = 'fct_episode' and {FIRST_AMBICI_DAY}"
            ),
            ["computed_days.days"],
        ),
        (
            repeat("fct_episode", EMPTY),
            [
                "fct_episode.duplicates",
                "fct_episode.overlaps",
                "fct_episode.counts_in_state",
            ],
        ),
        (
            update("fct_episode", {"duration_minutes": "-1"}, EMPTY),
            ["fct_episode.durations"],
        ),
        # An episode missing leaves no wrong row: only its source shows it.
        (delete("fct_episode", EMPTY), ["fct_episode.counts_in_state"]),
        (
            update("fct_episode", {"ended_at": "ended_at + interval '1 hour'"}, EMPTY),
            ["fct_episode.counts_out_of_state"],
        ),
    ],
    ids=[
        "latest-lost",
        "latest-changed",
        "latest-repeated",
        "captures-day-lost",
        "captures-repeated",
        "captures-stations",
        "captures-vehicles",
        "fleet-day-lost",
        "fleet-repeated",
        "fleet-estimated",
        "fleet-peak",
        "computed-day-lost",
        "episode-repeated",
        "episode-negative",
        "episode-lost",
        "episode-too-long",
    ],
)
def test_check_names_the_queries_an_altered_table_fails(
    with_whole_day: Path,
    copy: Callable[[Path], Path],
    capsys: pytest.CaptureFixture[str],
    alter: Alter,
    expected: Sequence[str],
) -> None:
    lakehouse = copy(with_whole_day)
    alter(lakehouse)

    status = load_gold.main(["--local", str(lakehouse), "check"])

    assert status == 1
    assert capsys.readouterr().err == (
        f"error: gold failed the checks: {', '.join(expected)}\n"
    )


def test_main_refuses_a_folder_with_no_station_stock(
    tmp_path: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    status = load_gold.main(["--local", str(tmp_path / "nowhere")])

    assert status == 1
    assert "station_stock" in capsys.readouterr().err
    assert not (tmp_path / "nowhere").exists()


@pytest.mark.parametrize(
    "arguments",
    [
        ["--tables", "station_stock", "--delete"],
        ["--tables", "computed_days"],
        ["--delete", "--from", "2026-10-19"],
        ["--delete", "--to", "2026-10-19"],
        ["check", "--delete"],
        ["check", "--tables", "fct_episode"],
        ["check", "--from", "2026-10-19"],
        ["--from", "19/10/2026"],
    ],
    ids=" ".join,
)
def test_main_rejects_arguments_that_do_not_go_together(arguments: list[str]) -> None:
    with pytest.raises(SystemExit) as exit_info:
        load_gold.main(arguments)

    assert exit_info.value.code == 2


def fake_git(answers: dict[str, str], *args: str) -> str:
    """Git answering each subcommand, given with its first argument, from ``answers``."""
    return answers.get(" ".join(args[:2]), "")


# Verifies d016 TH4: production is written only by the merged main, with a token.
@pytest.mark.parametrize("action", [[], ["--delete"], ["check"]], ids=str)
@pytest.mark.parametrize(
    ("answers", "message"),
    [
        ({"status --porcelain": " M pipeline/x.py"}, "uncommitted changes"),
        ({"status --porcelain": "?? pipeline/x.py"}, "untracked files"),
        ({"rev-parse HEAD": "aaa", "rev-parse FETCH_HEAD": "bbb"}, "origin/main"),
        ({}, "BACKFILL_R2_ACCESS_KEY_ID is not set"),
    ],
    ids=["changes", "untracked", "not_main", "no_token"],
)
def test_main_refuses_production_before_opening_the_lakehouse(
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
    answers: dict[str, str],
    message: str,
    action: list[str],
) -> None:
    monkeypatch.delenv("BACKFILL_R2_ACCESS_KEY_ID", raising=False)
    monkeypatch.delenv("BACKFILL_R2_SECRET_ACCESS_KEY", raising=False)
    monkeypatch.setattr(load_gold, "_git", functools.partial(fake_git, answers))
    opened: list[object] = []
    monkeypatch.setattr(load_gold, "ensure_tables", opened.append)

    status = load_gold.main(action)

    assert status == 1
    assert message in capsys.readouterr().err
    assert opened == []
