"""Integration tests of the link of the counts already stored.

The script lives outside the package, so it is loaded by path. Each test writes
a local lakehouse as production has it before the link: ``station_stock`` with
no ``station_key`` nor ``is_from_archive``, and ``dim_station`` with the versions
the first deployment loaded (d016, Counts already stored). The builds of dbt are
real, so a test links one local day unless it is about several.
"""

import importlib.util
from collections.abc import Callable, Sequence
from datetime import UTC, date, datetime
from pathlib import Path
from types import ModuleType
from typing import Any

import duckdb
import pytest
from deltalake import DeltaTable, QueryBuilder, Schema

from bikesharing.core.settings import LOCAL_TIMEZONE, TABLE_PATHS, System, TableName
from bikesharing.core.verdict import MergeMetrics
from bikesharing.shell.delta import (
    STATION_KEY_FIELDS,
    STATION_STOCK_SCHEMA,
    Lakehouse,
    Tables,
    add_columns,
    ensure_tables,
    local_lakehouse,
    merge_station_stock,
    merge_station_versions,
    relink_station_stock,
    table_version,
)

SCRIPT = (
    Path(__file__).resolve().parents[2]
    / "scripts"
    / "backfill"
    / "link_station_stock.py"
)
CODE_VERSION = "0123456789abcdef0123456789abcdef01234567"

DAY = date(2026, 10, 14)
# Bicing's station 1 is counted before its first station_information, and its
# second version starts at a capture of the next local day.
FIRST_COUNT = datetime(2026, 10, 14, 10, 51, tzinfo=UTC)
FIRST_INFORMATION = datetime(2026, 10, 14, 11, 17, tzinfo=UTC)
CHANGE = datetime(2026, 10, 15, 9, 0, tzinfo=UTC)
BEFORE_CHANGE = datetime(2026, 10, 15, 8, 59, tzinfo=UTC)

# A count: its system, station, capture and vehicles available.
type Count = tuple[System, str, datetime, int]

FIRST_DAY_COUNTS: list[Count] = [
    ("ambici", "1", FIRST_INFORMATION, 4),
    ("bicing", "1", FIRST_COUNT, 5),
    ("bicing", "1", FIRST_INFORMATION, 6),
]
SECOND_DAY_COUNTS: list[Count] = [
    ("bicing", "1", BEFORE_CHANGE, 7),
    ("bicing", "1", CHANGE, 8),
]

# A version: its key, system, station, capacity and validity period.
type Version = tuple[str, System, str, int, datetime, datetime | None]

VERSIONS: list[Version] = [
    ("ambici-1", "ambici", "1", 20, FIRST_INFORMATION, None),
    ("bicing-1a", "bicing", "1", 28, FIRST_INFORMATION, CHANGE),
    ("bicing-1b", "bicing", "1", 30, CHANGE, None),
]

# station_stock as production has it until the link adds its two columns.
UNLINKED_STOCK_SCHEMA = Schema(
    [
        field
        for field in STATION_STOCK_SCHEMA.fields
        if field.name not in {added.name for added in STATION_KEY_FIELDS}
    ]
)
STOCK_COLUMNS = ", ".join(field.name for field in UNLINKED_STOCK_SCHEMA.fields)


def load_script() -> ModuleType:
    """The link's script, imported from its path."""
    spec = importlib.util.spec_from_file_location("link_station_stock", SCRIPT)
    assert spec is not None and spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


link_script = load_script()


def write_counts(tables: Tables, counts: Sequence[Count]) -> None:
    """Merge the counts into ``station_stock``, as the runs before the link did."""
    con = duckdb.connect()
    con.execute(
        "create table counts (system varchar, station_id varchar, "
        "captured_at timestamptz, local_date date, local_minute smallint, "
        "vehicles integer)"
    )
    for system, station_id, captured_at, vehicles in counts:
        local = captured_at.astimezone(LOCAL_TIMEZONE)
        con.execute(
            "insert into counts values (?, ?, ?, ?, ?, ?)",
            [
                system,
                station_id,
                captured_at,
                local.date(),
                local.hour * 60 + local.minute,
                vehicles,
            ],
        )
    captures = [captured_at for _, _, captured_at, _ in counts]
    merge_station_stock(
        tables,
        con.sql(
            "select system, station_id, captured_at, local_date, local_minute, "
            "vehicles as num_vehicles_available, 10 as num_docks_available, "
            "null::integer as num_vehicles_disabled, "
            "null::integer as num_docks_disabled, true as is_installed, "
            "true as is_renting, true as is_returning, "
            "captured_at as last_reported, captured_at as last_updated, "
            "'run-' || vehicles as run_id, 'abc123' as code_version from counts"
        ),
        first_capture=min(captures),
        last_capture=max(captures),
        local_dates={capture.astimezone(LOCAL_TIMEZONE).date() for capture in captures},
    )


def write_versions(tables: Tables, versions: Sequence[Version]) -> None:
    """Merge the versions into ``dim_station``."""
    con = duckdb.connect()
    con.execute(
        "create table versions (station_key varchar, system varchar, "
        "station_id varchar, name varchar, latitude double, longitude double, "
        "capacity integer, has_plus_p boolean, is_inferred boolean, "
        "valid_from timestamptz, valid_to timestamptz, run_id varchar, "
        "code_version varchar)"
    )
    for key, system, station_id, capacity, valid_from, valid_to in versions:
        con.execute(
            "insert into versions values "
            "(?, ?, ?, 'Gran Via', 41.4, 2.1, ?, false, false, ?, ?, 'run-1', 'abc123')",
            [key, system, station_id, capacity, valid_from, valid_to],
        )
    merge_station_versions(tables, con.table("versions"))


@pytest.fixture
def one_day(delta_path: Path) -> Lakehouse:
    """A lakehouse with the counts of the first local day, not linked yet."""
    lakehouse = local_lakehouse(delta_path)
    # ensure_tables would create the table with the columns the link adds.
    DeltaTable.create(
        lakehouse.table_uri(TABLE_PATHS["station_stock"]),
        UNLINKED_STOCK_SCHEMA,
        partition_by=["local_date"],
    )
    tables = ensure_tables(lakehouse)
    write_counts(tables, FIRST_DAY_COUNTS)
    write_versions(tables, VERSIONS)
    return lakehouse


@pytest.fixture
def two_days(one_day: Lakehouse) -> Lakehouse:
    """A lakehouse with the counts of both local days."""
    write_counts(ensure_tables(one_day), SECOND_DAY_COUNTS)
    return one_day


@pytest.fixture
def work(tmp_path: Path) -> Path:
    """The folder the script builds each day in."""
    folder = tmp_path / "work"
    folder.mkdir()
    return folder


def open_table(lakehouse: Lakehouse, table: TableName) -> DeltaTable:
    """A handle of the test's own on ``table``, at its latest version."""
    return DeltaTable(lakehouse.table_uri(TABLE_PATHS[table]))


def query(
    lakehouse: Lakehouse, table: TableName, columns: str
) -> list[tuple[Any, ...]]:
    """The given columns of every row of ``table``, sorted, its instants in UTC."""
    reader = (
        QueryBuilder()
        .register("t", open_table(lakehouse, table))
        .execute(f"select {columns} from t")
    )
    return sorted(
        tuple(
            value.astimezone(UTC) if isinstance(value, datetime) else value
            for value in row
        )
        for row in duckdb.from_arrow(reader).fetchall()
    )


def links(lakehouse: Lakehouse) -> list[tuple[Any, ...]]:
    """Each count with its ``station_key`` and ``is_from_archive``."""
    return query(
        lakehouse,
        "station_stock",
        "system, station_id, captured_at, station_key, is_from_archive",
    )


def assert_as_before(lakehouse: Lakehouse, before: list[tuple[Any, ...]]) -> None:
    """Check that ``station_stock`` is as before the link, with no added column."""
    assert open_table(lakehouse, "station_stock").schema() == UNLINKED_STOCK_SCHEMA
    assert query(lakehouse, "station_stock", STOCK_COLUMNS) == before


# Verifies d016 R37
def test_link_links_every_count_and_changes_no_other_value(
    two_days: Lakehouse, work: Path
) -> None:
    before = query(two_days, "station_stock", STOCK_COLUMNS)

    failed = link_script.link(two_days, work, code_version=CODE_VERSION)

    assert failed == []
    assert links(two_days) == [
        ("ambici", "1", FIRST_INFORMATION, "ambici-1", False),
        ("bicing", "1", FIRST_COUNT, "bicing-1a", False),
        ("bicing", "1", FIRST_INFORMATION, "bicing-1a", False),
        ("bicing", "1", BEFORE_CHANGE, "bicing-1a", False),
        ("bicing", "1", CHANGE, "bicing-1b", False),
    ]
    assert query(two_days, "station_stock", STOCK_COLUMNS) == before


# Verifies d016 R37
def test_link_starts_a_first_version_at_its_stations_first_count(
    one_day: Lakehouse, work: Path
) -> None:
    columns = (
        "station_key, system, station_id, name, latitude, longitude, capacity, "
        "has_plus_p, is_inferred, valid_from, valid_to, code_version"
    )
    before = query(one_day, "dim_station", columns)

    link_script.link(one_day, work, code_version=CODE_VERSION)

    ambici, first, second = before
    moved = (*first[:9], FIRST_COUNT, CHANGE, CODE_VERSION)
    assert query(one_day, "dim_station", columns) == [ambici, moved, second]


def test_link_names_its_code_version_in_each_commit_to_station_stock(
    one_day: Lakehouse, work: Path
) -> None:
    before = open_table(one_day, "station_stock").version()

    link_script.link(one_day, work, code_version=CODE_VERSION)

    history = open_table(one_day, "station_stock").history()
    commits = [commit for commit in history if commit["version"] > before]
    assert commits
    assert {commit.get("code_version") for commit in commits} == {CODE_VERSION}


# Verifies d016 R38
@pytest.mark.parametrize("check", link_script.CHECKS)
def test_link_restores_the_noted_version_when_a_check_is_made_to_fail(
    one_day: Lakehouse, work: Path, check: str
) -> None:
    before = query(one_day, "station_stock", STOCK_COLUMNS)

    failed = link_script.link(
        one_day, work, code_version=CODE_VERSION, inject_failure=check
    )

    assert failed == [check]
    assert_as_before(one_day, before)
    (commit,) = open_table(one_day, "station_stock").history(1)
    assert commit["operation"] == "RESTORE"
    assert commit["code_version"] == CODE_VERSION


def leave_without_key(table: DeltaTable) -> None:
    """Take its key away from one count."""
    table.update(updates={"station_key": "null"}, predicate="system = 'ambici'")


def link_to_another_version(table: DeltaTable) -> None:
    """Give one count the key of its station's other version."""
    table.update(
        updates={"station_key": "'bicing-1b'"}, predicate="num_vehicles_available = 6"
    )


def change_a_value(table: DeltaTable) -> None:
    """Change an observed value of one count."""
    table.update(updates={"num_docks_available": "11"}, predicate="system = 'ambici'")


def change_the_lineage(table: DeltaTable) -> None:
    """Change the run one count names."""
    table.update(updates={"run_id": "'run-9'"}, predicate="system = 'ambici'")


def lose_a_count(table: DeltaTable) -> None:
    """Delete one count."""
    table.delete("system = 'ambici'")


# Verifies d016 R38
@pytest.mark.parametrize(
    ("alter", "expected"),
    [
        (leave_without_key, ["linked", "version_in_force"]),
        (link_to_another_version, ["version_in_force"]),
        (change_a_value, ["same_rows"]),
        (change_the_lineage, ["same_rows"]),
        (lose_a_count, ["same_rows"]),
    ],
    ids=["no_key", "another_version", "value", "lineage", "lost"],
)
def test_link_names_the_check_an_altered_count_fails_and_restores(
    one_day: Lakehouse,
    work: Path,
    monkeypatch: pytest.MonkeyPatch,
    alter: Callable[[DeltaTable], None],
    expected: list[str],
) -> None:
    before = query(one_day, "station_stock", STOCK_COLUMNS)

    def altering_relink(tables: Tables, rows: Any, **bounds: Any) -> MergeMetrics:
        metrics = relink_station_stock(tables, rows, **bounds)
        # The script's own handle, so that its checks read the altered version.
        alter(tables._handles["station_stock"])
        return metrics

    monkeypatch.setattr(link_script, "relink_station_stock", altering_relink)

    failed = link_script.link(one_day, work, code_version=CODE_VERSION)

    assert failed == expected
    assert_as_before(one_day, before)


# Verifies d016 R38
def test_a_link_cut_halfway_is_restored_and_run_again(
    two_days: Lakehouse, work: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    before = query(two_days, "station_stock", STOCK_COLUMNS)
    noted = open_table(two_days, "station_stock").version()
    linked_days: list[set[date]] = []

    def cut_relink(tables: Tables, rows: Any, **bounds: Any) -> MergeMetrics:
        if linked_days:
            raise ConnectionError("cut")
        linked_days.append(set(bounds["local_dates"]))
        return relink_station_stock(tables, rows, **bounds)

    with monkeypatch.context() as patched:
        patched.setattr(link_script, "relink_station_stock", cut_relink)
        with pytest.raises(ConnectionError):
            link_script.link(two_days, work, code_version=CODE_VERSION)
    assert linked_days == [{DAY}]

    link_script.restore(two_days, work, noted, code_version=CODE_VERSION)
    assert_as_before(two_days, before)

    assert link_script.link(two_days, work, code_version=CODE_VERSION) == []


def test_link_refuses_a_table_that_already_has_the_columns(
    one_day: Lakehouse, work: Path
) -> None:
    tables = ensure_tables(one_day)
    add_columns(tables, "station_stock", STATION_KEY_FIELDS, code_version=CODE_VERSION)
    before = table_version(tables, "station_stock")

    with pytest.raises(link_script.LinkRefused, match="station_key"):
        link_script.link(one_day, work, code_version=CODE_VERSION)

    assert open_table(one_day, "station_stock").version() == before


def test_restore_fails_when_the_version_given_has_the_added_columns(
    one_day: Lakehouse, work: Path
) -> None:
    tables = ensure_tables(one_day)
    add_columns(tables, "station_stock", STATION_KEY_FIELDS, code_version=CODE_VERSION)
    too_late = table_version(tables, "station_stock")
    # Delta restores only to a version before the latest.
    lose_a_count(open_table(one_day, "station_stock"))

    with pytest.raises(link_script.RestoreError, match="station_key"):
        link_script.restore(one_day, work, too_late, code_version=CODE_VERSION)


def test_main_exits_1_naming_the_injected_check(
    one_day: Lakehouse,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
) -> None:
    # The script sets it when missing; set here, it is undone after the test.
    monkeypatch.setenv("DBT_LOG_LEVEL", "warn")

    status = link_script.main(["--local", one_day.uri, "--inject-failure", "same_rows"])

    assert status == 1
    assert "same_rows" in capsys.readouterr().err


def test_main_refuses_a_folder_with_no_station_stock(
    tmp_path: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    status = link_script.main(["--local", str(tmp_path / "nowhere")])

    assert status == 1
    assert "station_stock" in capsys.readouterr().err
    assert not (tmp_path / "nowhere").exists()


def test_main_accepts_an_injected_failure_only_on_a_local_copy() -> None:
    with pytest.raises(SystemExit) as exit_info:
        link_script.main(["--inject-failure", "same_rows"])

    assert exit_info.value.code == 2


def fake_git(answers: dict[str, str]) -> Callable[..., str]:
    """Git answering each subcommand, given with its first argument, from ``answers``."""
    return lambda *args: answers.get(" ".join(args[:2]), "")


# Verifies d016 TH4: production is written only by the merged main, with a token.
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
) -> None:
    monkeypatch.delenv("BACKFILL_R2_ACCESS_KEY_ID", raising=False)
    monkeypatch.delenv("BACKFILL_R2_SECRET_ACCESS_KEY", raising=False)
    monkeypatch.setattr(link_script, "_git", fake_git(answers))
    opened: list[object] = []
    monkeypatch.setattr(link_script, "ensure_tables", opened.append)

    status = link_script.main([])

    assert status == 1
    assert message in capsys.readouterr().err
    assert opened == []
