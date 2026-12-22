"""Integration tests of the Delta tables, on a lakehouse in a local folder."""

from collections.abc import Callable, Mapping, Sequence
from datetime import UTC, date, datetime, timedelta
from pathlib import Path

import duckdb
import pytest
from deltalake import DeltaTable, Field, QueryBuilder, Schema
from deltalake.exceptions import CommitFailedError
from deltalake.schema import PrimitiveType

from bikesharing.core.delta_maintenance import (
    CompactionMetrics,
    Partition,
    RetentionMetrics,
)
from bikesharing.core.settings import (
    CHECKPOINT_INTERVAL,
    LOCAL_TIMEZONE,
    SYSTEMS,
    TABLE_PATHS,
    TOMBSTONE_RETENTION,
    System,
    SystemFeed,
    TableName,
)
from bikesharing.core.verdict import MergeMetrics
from bikesharing.shell.delta import (
    DIM_DATE_SCHEMA,
    DIM_STATION_SCHEMA,
    DIM_SYSTEM_SCHEMA,
    DIM_TIME_OF_DAY_SCHEMA,
    FIXED_TABLES,
    PLUS_P_LIST_SCHEMA,
    PROCESSED_OBJECTS_SCHEMA,
    STATION_KEY_FIELDS,
    STATION_STOCK_SCHEMA,
    TABLE_SCHEMAS,
    ProcessedObject,
    Tables,
    add_columns,
    clear_gold_table,
    compact,
    compact_table,
    computed_local_dates,
    current_station_versions,
    daily_fleet,
    dates,
    delete_partitions,
    ensure_tables,
    episodes_started,
    latest_complete_day,
    latest_processed,
    latest_station_counts,
    local_lakehouse,
    merge_daily_fleet,
    merge_episodes,
    merge_latest_station_counts,
    merge_station_stock,
    merge_station_versions,
    merge_system_captures,
    overwrite_fixed_table,
    processed_keys,
    processed_objects_recent,
    r2_lakehouse,
    record_computed_day,
    record_processed,
    relink_station_stock,
    restore_table,
    running_episodes,
    stale_fixed_tables,
    station_keys_since,
    station_stock_day,
    station_stock_day_rows,
    station_versions,
    system_captures,
    table_columns,
    table_files,
    table_partitions,
    vacuum,
)
from bikesharing.shell.delta import table_version as handle_version
from bikesharing.shell.duckdb_session import ArrowStream, connect, write_parquet

T0 = datetime(2026, 11, 19, 10, 0, tzinfo=UTC)
AMBICI: SystemFeed = ("ambici", "station_status")
BICING: SystemFeed = ("bicing", "station_status")

# The station stock's columns in the order and types of its dbt contract
# (d008, dbt model contracts), as DuckDB hands them to the shell.
STOCK_TABLE_SQL = """
create table {name} (
    system varchar not null,
    station_id varchar not null,
    captured_at timestamp with time zone not null,
    local_date date not null,
    local_minute smallint not null,
    num_vehicles_available integer,
    num_docks_available integer,
    num_vehicles_disabled integer,
    num_docks_disabled integer,
    is_installed boolean not null,
    is_renting boolean not null,
    is_returning boolean not null,
    last_reported timestamp with time zone not null,
    last_updated timestamp with time zone not null,
    run_id varchar not null,
    code_version varchar not null,
    station_key varchar not null,
    is_from_archive boolean not null
)
"""

# station_stock as production has it until the link of the counts already stored
# adds its two columns (d016, Counts already stored).
UNLINKED_STOCK_SCHEMA = Schema(
    [
        field
        for field in STATION_STOCK_SCHEMA.fields
        if field.name not in {added.name for added in STATION_KEY_FIELDS}
    ]
)

type StockRow = tuple[System, str, datetime]


@pytest.fixture
def tables(tmp_path: Path) -> Tables:
    """A run's tables, in a lakehouse in a local folder."""
    return ensure_tables(local_lakehouse(tmp_path / "lakehouse"))


@pytest.fixture
def unlinked(tmp_path: Path) -> Tables:
    """A run's tables, with ``station_stock`` as it is before the link."""
    lakehouse = local_lakehouse(tmp_path / "lakehouse")
    DeltaTable.create(
        lakehouse.table_uri(TABLE_PATHS["station_stock"]),
        UNLINKED_STOCK_SCHEMA,
        partition_by=["local_date"],
    )
    return ensure_tables(lakehouse)


@pytest.fixture
def con() -> duckdb.DuckDBPyConnection:
    """An in-memory DuckDB that builds the batches' rows."""
    return duckdb.connect()


@pytest.fixture
def work(tmp_path: Path) -> Path:
    """The folder standing in for the run's work folder."""
    folder = tmp_path / "work"
    folder.mkdir()
    return folder


def stock(
    con: duckdb.DuckDBPyConnection, name: str, rows: Sequence[StockRow]
) -> duckdb.DuckDBPyRelation:
    """A batch's station stock: one row per system, station and capture instant."""
    con.execute(STOCK_TABLE_SQL.format(name=name))
    for system, station_id, captured_at in rows:
        local = captured_at.astimezone(LOCAL_TIMEZONE)
        con.execute(
            f"insert into {name} values "
            "($system, $station_id, $captured_at, $local_date, $local_minute, "
            "3, 5, null, null, true, true, true, $captured_at, $captured_at, "
            "'run-1', 'abc123', 'k1', false)",
            {
                "system": system,
                "station_id": station_id,
                "captured_at": captured_at,
                "local_date": local.date(),
                "local_minute": local.hour * 60 + local.minute,
            },
        )
    return con.table(name)


def unlinked_stock(
    con: duckdb.DuckDBPyConnection, name: str, rows: Sequence[StockRow]
) -> duckdb.DuckDBPyRelation:
    """A batch's station stock as the runs before the link wrote it."""
    return stock(con, name, rows).project("* exclude (station_key, is_from_archive)")


def merge(
    tables: Tables,
    rows: ArrowStream,
    captures: Sequence[datetime],
    *,
    attempts: int = 3,
) -> MergeMetrics:
    """Merge a batch whose rows were captured at ``captures``."""
    return merge_station_stock(
        tables,
        rows,
        first_capture=min(captures),
        last_capture=max(captures),
        local_dates={capture.astimezone(LOCAL_TIMEZONE).date() for capture in captures},
        attempts=attempts,
    )


def open_table(tables: Tables, path: str) -> DeltaTable:
    """A handle of the test's own on the table at ``path``, at its latest version."""
    return DeltaTable(tables.lakehouse.table_uri(path))


def stock_keys(tables: Tables) -> list[tuple[str, str, datetime]]:
    """The natural key of every row of ``station_stock``, sorted."""
    reader = (
        QueryBuilder()
        .register("t", open_table(tables, TABLE_PATHS["station_stock"]))
        .execute("select system, station_id, captured_at from t")
    )
    return sorted(
        (system, station_id, captured_at.astimezone(UTC))
        for system, station_id, captured_at in duckdb.from_arrow(reader).fetchall()
    )


def processed(
    key: str, system: System, captured_at: datetime, feed: str = "station_status"
) -> ProcessedObject:
    """A processed bronze object of ``system``'s ``feed``."""
    return ProcessedObject(
        key=key,
        system=system,
        feed=feed,
        captured_at=captured_at,
        station_count=2,
        status="processed",
        run_id="run-1",
        code_version="abc123",
    )


def remove_data_files(
    tables: Tables, partition: str = "", *, table: TableName = "processed_objects"
) -> None:
    """Delete from disk the data files of ``table`` under ``partition``.

    A read that opens one of them then fails, so a read that succeeds pruned
    them all.
    """
    root = Path(tables.lakehouse.uri) / TABLE_PATHS[table] / partition
    files = list(root.rglob("*.parquet"))
    assert files, f"no data file under {root}"
    for path in files:
        path.unlink()


class Interfering:
    """An Arrow stream that commits another writer's batch when first exported.

    The other writer, a second run with its own tables, commits its MERGE
    between the moment the module reads its table handle and the moment it
    commits, which is a commit conflict.
    """

    def __init__(
        self,
        tables: Tables,
        rows: duckdb.DuckDBPyRelation,
        other_write: Callable[[Tables], object],
    ) -> None:
        self.other_tables = ensure_tables(tables.lakehouse)
        self.rows = rows
        self.other_write = other_write
        self.exports = 0

    def __arrow_c_stream__(self, requested_schema: object | None = None) -> object:
        self.exports += 1
        if self.exports == 1:
            self.other_write(self.other_tables)
        return self.rows.__arrow_c_stream__(requested_schema)


def test_ensure_tables_creates_station_stock_with_its_schema(
    tables: Tables,
) -> None:
    table = open_table(tables, TABLE_PATHS["station_stock"])

    assert table.schema() == STATION_STOCK_SCHEMA
    assert table.metadata().partition_columns == ["local_date"]


def test_station_stock_schema_follows_its_dbt_contract() -> None:
    # Each column's name, Delta type and nullability, from DuckDB's type and
    # not_null constraint in station_stock's contract.
    columns = [
        ("system", "string", False),
        ("station_id", "string", False),
        ("captured_at", "timestamp", False),
        ("local_date", "date", False),
        ("local_minute", "short", False),
        ("num_vehicles_available", "integer", True),
        ("num_docks_available", "integer", True),
        ("num_vehicles_disabled", "integer", True),
        ("num_docks_disabled", "integer", True),
        ("is_installed", "boolean", False),
        ("is_renting", "boolean", False),
        ("is_returning", "boolean", False),
        ("last_reported", "timestamp", False),
        ("last_updated", "timestamp", False),
        ("run_id", "string", False),
        ("code_version", "string", False),
        # Never null by the contract; nullable in Delta, which cannot add a
        # mandatory column to a table with rows.
        ("station_key", "string", True),
        ("is_from_archive", "boolean", True),
    ]
    expected = Schema(
        [
            Field(name, PrimitiveType(kind), nullable=nullable)
            for name, kind, nullable in columns
        ]
    )

    assert STATION_STOCK_SCHEMA == expected


def test_ensure_tables_creates_processed_objects_by_system_feed_and_utc_date(
    tables: Tables,
) -> None:
    table = open_table(tables, TABLE_PATHS["processed_objects"])

    assert table.schema() == PROCESSED_OBJECTS_SCHEMA
    assert table.metadata().partition_columns == ["system", "feed", "utc_date"]


@pytest.mark.parametrize("name", list(TABLE_PATHS))
def test_ensure_tables_sets_the_maintenance_properties_of_a_new_table(
    tables: Tables, name: TableName
) -> None:
    table = open_table(tables, TABLE_PATHS[name])

    assert table.metadata().configuration == {
        "delta.checkpointInterval": str(CHECKPOINT_INTERVAL[name]),
        "delta.enableExpiredLogCleanup": "false",
        "delta.deletedFileRetentionDuration": (
            f"interval {TOMBSTONE_RETENTION.days} days"
        ),
    }


def test_ensure_tables_keeps_the_rows_of_existing_tables(
    tables: Tables,
) -> None:
    record_processed(tables, [processed("k1", "ambici", T0)])

    reopened = ensure_tables(tables.lakehouse)

    assert processed_keys(reopened, {AMBICI: T0}) == frozenset({"k1"})


# Verifies DQR2
def test_merge_station_stock_returns_the_metrics_of_an_insert_only_merge(
    tables: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    rows = stock(con, "b1", [("ambici", "1", T0), ("ambici", "2", T0)])

    metrics = merge(tables, rows, [T0])

    assert metrics == MergeMetrics(rows_inserted=2, rows_updated=0, rows_deleted=0)


# Verifies DQR2
def test_merge_station_stock_adds_no_row_when_a_batch_is_merged_twice(
    tables: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    rows = stock(con, "b1", [("ambici", "1", T0), ("bicing", "1", T0)])
    merge(tables, rows, [T0])

    metrics = merge(tables, rows, [T0])

    assert metrics == MergeMetrics(rows_inserted=0, rows_updated=0, rows_deleted=0)
    assert len(stock_keys(tables)) == 2


# Verifies DQR2
def test_merge_station_stock_adds_only_the_rows_the_table_lacks(
    tables: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    t1 = T0 + timedelta(minutes=10)
    merge(tables, stock(con, "b1", [("ambici", "1", T0)]), [T0])
    rows = stock(con, "b2", [("ambici", "1", T0), ("ambici", "1", t1)])

    metrics = merge(tables, rows, [T0, t1])

    assert metrics.rows_inserted == 1
    assert stock_keys(tables) == [("ambici", "1", T0), ("ambici", "1", t1)]


def test_merge_station_stock_spans_the_local_dates_of_its_batch(
    tables: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    # 22:50 and 23:10 UTC fall on both sides of Madrid's midnight in November.
    before = datetime(2026, 11, 18, 22, 50, tzinfo=UTC)
    after = datetime(2026, 11, 18, 23, 10, tzinfo=UTC)
    rows = stock(con, "b1", [("ambici", "1", before), ("ambici", "1", after)])
    merge(tables, rows, [before, after])

    metrics = merge(tables, rows, [before, after])

    assert metrics.rows_inserted == 0
    assert len(stock_keys(tables)) == 2


def test_merge_station_stock_retries_a_conflict_on_a_fresh_handle(
    tables: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    # A conflict is only certain when both writers insert a same key, the case
    # that could duplicate a row; one shared key among others must be enough.
    rows = stock(con, "b1", [("ambici", station, T0) for station in ("1", "2", "3")])
    other = stock(con, "b2", [("ambici", station, T0) for station in ("3", "4")])
    stream = Interfering(
        tables, rows, lambda other_tables: merge(other_tables, other, [T0])
    )

    metrics = merge(tables, stream, [T0])

    assert stream.exports == 2
    assert metrics.rows_inserted == 2
    assert stock_keys(tables) == [
        ("ambici", station, T0) for station in ("1", "2", "3", "4")
    ]


def test_merge_station_stock_raises_a_conflict_after_its_attempts(
    tables: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    rows = stock(con, "b1", [("ambici", station, T0) for station in ("1", "2", "3")])
    other = stock(con, "b2", [("ambici", station, T0) for station in ("3", "4")])
    stream = Interfering(
        tables, rows, lambda other_tables: merge(other_tables, other, [T0])
    )

    with pytest.raises(CommitFailedError):
        merge(tables, stream, [T0], attempts=1)

    assert stock_keys(tables) == [("ambici", "3", T0), ("ambici", "4", T0)]


def test_record_processed_adds_no_row_for_a_key_already_recorded(
    tables: Tables,
) -> None:
    record_processed(tables, [processed("k1", "ambici", T0)])

    record_processed(
        tables,
        [processed("k1", "ambici", T0), processed("k2", "bicing", T0)],
    )

    assert processed_keys(tables, {AMBICI: T0, BICING: T0}) == frozenset({"k1", "k2"})
    reader = processed_objects_recent(
        tables, feeds=[AMBICI, BICING], since=T0, until=T0 + timedelta(seconds=1)
    )
    assert duckdb.from_arrow(reader).count("*").fetchall() == [(2,)]


def processed_rows(tables: Tables) -> list[tuple[str, str, date]]:
    """The key, system and UTC date of every row of ``processed_objects``, sorted."""
    reader = (
        QueryBuilder()
        .register("t", open_table(tables, TABLE_PATHS["processed_objects"]))
        .execute("select key, system, utc_date from t")
    )
    return sorted(duckdb.from_arrow(reader).fetchall())


def test_record_processed_writes_the_utc_date_of_each_capture(
    tables: Tables,
) -> None:
    # 23:30 UTC falls on the next local date in Madrid; utc_date keeps the UTC one.
    late = datetime(2026, 11, 18, 23, 30, tzinfo=UTC)

    record_processed(tables, [processed("k1", "ambici", late)])

    assert processed_rows(tables) == [("k1", "ambici", date(2026, 11, 18))]


# Verifies d010 R3
def test_record_processed_records_two_systems_in_one_table(
    tables: Tables,
) -> None:
    record_processed(
        tables,
        [processed("k1", "ambici", T0), processed("k2", "bicing", T0)],
    )

    assert processed_rows(tables) == [
        ("k1", "ambici", T0.date()),
        ("k2", "bicing", T0.date()),
    ]


# Verifies d010 R16
def test_a_batch_recorded_twice_adds_no_rows_to_either_table(
    tables: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    rows = stock(con, "b1", [("ambici", "1", T0), ("bicing", "1", T0)])
    objects = [processed("k1", "ambici", T0), processed("k2", "bicing", T0)]
    merge(tables, rows, [T0])
    record_processed(tables, objects)

    merge(tables, rows, [T0])
    record_processed(tables, objects)

    assert len(stock_keys(tables)) == 2
    assert len(processed_rows(tables)) == 2


def test_processed_keys_is_empty_on_new_tables(tables: Tables) -> None:
    assert processed_keys(tables, {AMBICI: T0}) == frozenset()


# Verifies d010 R10
def test_processed_keys_returns_no_key_captured_before_the_feed_instant(
    tables: Tables,
) -> None:
    record_processed(
        tables,
        [
            processed("day_before", "ambici", T0 - timedelta(days=1)),
            processed("just_before", "ambici", T0 - timedelta(microseconds=1)),
            processed("at", "ambici", T0),
            processed("after", "ambici", T0 + timedelta(minutes=10)),
        ],
    )

    assert processed_keys(tables, {AMBICI: T0}) == frozenset({"at", "after"})


# Verifies d010 R4
def test_processed_keys_reads_only_the_partitions_of_its_feeds(
    tables: Tables,
) -> None:
    record_processed(
        tables,
        [processed("k1", "ambici", T0), processed("k2", "bicing", T0)],
    )
    remove_data_files(tables, "system=bicing")

    assert processed_keys(tables, {AMBICI: T0}) == frozenset({"k1"})


def test_latest_processed_returns_each_system_and_feed_latest_capture(
    tables: Tables,
) -> None:
    t1 = T0 + timedelta(minutes=10)
    earlier = T0 - timedelta(days=1)
    record_processed(
        tables,
        [
            processed("k1", "ambici", earlier),
            processed("k2", "ambici", T0),
            processed("k3", "ambici", t1),
            processed("k4", "bicing", T0),
            processed("k5", "ambici", earlier, feed="station_information"),
        ],
    )

    assert latest_processed(tables) == {
        AMBICI: t1,
        BICING: T0,
        ("ambici", "station_information"): earlier,
    }


# Verifies d010 R11
def test_latest_processed_leaves_out_a_feed_with_no_object(
    tables: Tables,
) -> None:
    record_processed(tables, [processed("k1", "bicing", T0)])

    assert latest_processed(tables) == {BICING: T0}


def test_latest_processed_reads_no_data_file(tables: Tables) -> None:
    record_processed(
        tables,
        [processed("k1", "ambici", T0), processed("k2", "bicing", T0)],
    )
    remove_data_files(tables)

    assert latest_processed(tables) == {AMBICI: T0, BICING: T0}


# Verifies d010 R4
def test_processed_objects_recent_reads_only_the_partitions_of_its_feeds(
    tables: Tables,
) -> None:
    record_processed(
        tables,
        [processed("k1", "ambici", T0), processed("k2", "bicing", T0)],
    )
    remove_data_files(tables, "system=bicing")

    reader = processed_objects_recent(
        tables, feeds=[AMBICI], since=T0, until=T0 + timedelta(seconds=1)
    )

    assert duckdb.from_arrow(reader).project("key").fetchall() == [("k1",)]


# Verifies d010 R1
def test_processed_objects_recent_writes_the_objects_captured_in_its_range_as_parquet(
    tables: Tables, work: Path
) -> None:
    since, until = T0, T0 + timedelta(hours=24)
    record_processed(
        tables,
        [
            processed("before", "ambici", since - timedelta(microseconds=1)),
            processed("first", "ambici", since),
            processed("last", "bicing", until - timedelta(microseconds=1)),
            processed("after", "bicing", until),
        ],
    )
    scratch = connect(
        work / "scratch.duckdb",
        allowed_directories=[work],
        temp_directory=work / "spill",
        duckdb_memory_limit_mib=256,
    )
    path = work / "processed_objects_recent.parquet"

    write_parquet(
        scratch,
        processed_objects_recent(
            tables, feeds=[AMBICI, BICING], since=since, until=until
        ),
        path,
    )

    rows = scratch.sql(
        f"select key, station_count from read_parquet('{path}') order by key"
    ).fetchall()
    assert rows == [("first", 2), ("last", 2)]
    columns = scratch.sql(f"describe select * from read_parquet('{path}')").fetchall()
    assert [(name, kind) for name, kind, *_ in columns] == [
        ("key", "VARCHAR"),
        ("system", "VARCHAR"),
        ("feed", "VARCHAR"),
        ("captured_at", "TIMESTAMP WITH TIME ZONE"),
        ("station_count", "INTEGER"),
        ("status", "VARCHAR"),
        ("run_id", "VARCHAR"),
        ("code_version", "VARCHAR"),
    ]


def test_r2_lakehouse_sets_the_endpoint_and_conditional_put() -> None:
    lakehouse = r2_lakehouse(
        account_id="acc", access_key_id="id", secret_access_key="secret"
    )
    path = TABLE_PATHS["station_stock"]

    assert lakehouse.uri == "s3://bikesharing-lakehouse"
    assert lakehouse.table_uri(path) == f"s3://bikesharing-lakehouse/{path}"
    assert lakehouse.storage_options == {
        "AWS_ENDPOINT_URL": "https://acc.r2.cloudflarestorage.com",
        "AWS_REGION": "auto",
        "AWS_ACCESS_KEY_ID": "id",
        "AWS_SECRET_ACCESS_KEY": "secret",
        "aws_conditional_put": "etag",
    }


def objects_partition(system: System, day: date, *, files: int) -> Partition:
    """A partition of ``processed_objects``: ``system``'s ``station_status`` on ``day``."""
    return Partition(
        values=(
            ("system", system),
            ("feed", "station_status"),
            ("utc_date", day.isoformat()),
        ),
        day=day,
        files=files,
    )


def stock_partition(day: date, *, files: int) -> Partition:
    """A partition of ``station_stock``: the local date ``day``."""
    return Partition(values=(("local_date", day.isoformat()),), day=day, files=files)


def record_twice_per_system(tables: Tables) -> None:
    """Record two batches of both systems, which leave two files in each partition."""
    for minutes in (0, 10):
        captured_at = T0 + timedelta(minutes=minutes)
        record_processed(
            tables,
            [
                processed(f"a{minutes}", "ambici", captured_at),
                processed(f"b{minutes}", "bicing", captured_at),
            ],
        )


def table_version(tables: Tables, table: TableName) -> int:
    """The latest version of ``table``, read on a handle of the test's own."""
    return open_table(tables, TABLE_PATHS[table]).version()


def test_table_partitions_returns_each_partition_with_its_data_files(
    tables: Tables,
) -> None:
    record_twice_per_system(tables)
    record_processed(tables, [processed("a_late", "ambici", T0 + timedelta(days=1))])
    remove_data_files(tables)

    assert table_partitions(tables, "processed_objects") == [
        objects_partition("ambici", T0.date(), files=2),
        objects_partition("ambici", T0.date() + timedelta(days=1), files=1),
        objects_partition("bicing", T0.date(), files=2),
    ]


def test_table_partitions_is_empty_on_a_new_table(tables: Tables) -> None:
    assert table_partitions(tables, "station_stock") == []


def test_compact_compacts_only_the_partitions_given(tables: Tables) -> None:
    record_twice_per_system(tables)

    metrics = compact(
        tables,
        "processed_objects",
        [objects_partition("ambici", T0.date(), files=2)],
    )

    assert metrics == CompactionMetrics(partitions=1, files_removed=2, files_added=1)
    assert table_partitions(tables, "processed_objects") == [
        objects_partition("ambici", T0.date(), files=1),
        objects_partition("bicing", T0.date(), files=2),
    ]


def test_compact_adds_up_the_metrics_of_each_partition_given(
    tables: Tables,
) -> None:
    record_twice_per_system(tables)

    metrics = compact(
        tables, "processed_objects", table_partitions(tables, "processed_objects")
    )

    assert metrics == CompactionMetrics(partitions=2, files_removed=4, files_added=2)


# Verifies d010 R14
def test_compact_given_no_partition_writes_no_commit(tables: Tables) -> None:
    record_twice_per_system(tables)
    version = table_version(tables, "processed_objects")

    metrics = compact(tables, "processed_objects", [])

    assert metrics == CompactionMetrics(partitions=0, files_removed=0, files_added=0)
    assert table_version(tables, "processed_objects") == version


# Verifies d010 R12
def test_delete_partitions_removes_the_partitions_given(
    tables: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    old = datetime(2025, 10, 15, 10, 0, tzinfo=UTC)
    rows = stock(
        con, "b1", [("ambici", "1", old), ("ambici", "2", old), ("ambici", "1", T0)]
    )
    merge(tables, rows, [old, T0])

    metrics = delete_partitions(
        tables, "station_stock", [stock_partition(old.date(), files=1)]
    )

    assert metrics == RetentionMetrics(partitions_deleted=1, rows_deleted=2)
    assert stock_keys(tables) == [("ambici", "1", T0)]


# Verifies d010 R14
def test_delete_partitions_given_no_partition_writes_no_commit(
    tables: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    merge(tables, stock(con, "b1", [("ambici", "1", T0)]), [T0])
    version = table_version(tables, "station_stock")

    metrics = delete_partitions(tables, "station_stock", [])

    assert metrics == RetentionMetrics(partitions_deleted=0, rows_deleted=0)
    assert table_version(tables, "station_stock") == version


def remove_one_file(tables: Tables) -> None:
    """Leave one data file of ``processed_objects`` removed by the table, still on disk."""
    record_processed(tables, [processed("k1", "ambici", T0)])
    delete_partitions(
        tables, "processed_objects", table_partitions(tables, "processed_objects")
    )


def test_vacuum_deletes_a_file_removed_longer_ago_than_its_retention(
    tables: Tables,
) -> None:
    remove_one_file(tables)

    deleted = vacuum(tables, "processed_objects", retention=timedelta(0))

    assert deleted == 1
    root = Path(tables.lakehouse.uri) / TABLE_PATHS["processed_objects"]
    assert list(root.rglob("*.parquet")) == []


def test_vacuum_keeps_a_file_removed_within_its_retention(tables: Tables) -> None:
    remove_one_file(tables)

    deleted = vacuum(tables, "processed_objects", retention=timedelta(hours=1))

    assert deleted == 0


def test_vacuum_rejects_a_retention_of_no_whole_hours(tables: Tables) -> None:
    with pytest.raises(ValueError, match="whole number of hours"):
        vacuum(tables, "processed_objects", retention=timedelta(minutes=90))


SILVER_DIMENSIONS: list[tuple[TableName, Schema]] = [
    ("dim_date", DIM_DATE_SCHEMA),
    ("dim_time_of_day", DIM_TIME_OF_DAY_SCHEMA),
    ("dim_system", DIM_SYSTEM_SCHEMA),
    ("dim_station", DIM_STATION_SCHEMA),
    ("plus_p_list", PLUS_P_LIST_SCHEMA),
]


@pytest.mark.parametrize(("name", "schema"), SILVER_DIMENSIONS)
def test_ensure_tables_creates_each_dimension_with_its_schema_and_no_partitions(
    tables: Tables, name: TableName, schema: Schema
) -> None:
    table = open_table(tables, TABLE_PATHS[name])

    assert table.schema() == schema
    assert table.metadata().partition_columns == []


# The columns of dim_station's dbt contract, in its order, as DuckDB hands them
# to the shell.
VERSION_TABLE_SQL = """
create table {name} (
    station_key varchar not null,
    system varchar not null,
    station_id varchar not null,
    name varchar not null,
    latitude double,
    longitude double,
    capacity integer,
    has_plus_p boolean not null,
    is_inferred boolean not null,
    valid_from timestamp with time zone not null,
    valid_to timestamp with time zone,
    run_id varchar not null,
    code_version varchar not null
)
"""

# A version of a station: its key, station, capacity (None while inferred), and
# validity period.
type VersionRow = tuple[str, System, str, int | None, datetime, datetime | None]


def versions(
    con: duckdb.DuckDBPyConnection, name: str, rows: Sequence[VersionRow]
) -> duckdb.DuckDBPyRelation:
    """Versions of dim_station; one with no capacity is an inferred member."""
    con.execute(VERSION_TABLE_SQL.format(name=name))
    for key, system, station_id, capacity, valid_from, valid_to in rows:
        inferred = capacity is None
        con.execute(
            f"insert into {name} values "
            "($key, $system, $station_id, $name, $coordinate, $coordinate, "
            "$capacity, false, $inferred, $valid_from, $valid_to, 'run-1', 'abc123')",
            {
                "key": key,
                "system": system,
                "station_id": station_id,
                "name": "Unknown" if inferred else f"Station {station_id}",
                "coordinate": None if inferred else 41.4,
                "capacity": capacity,
                "inferred": inferred,
                "valid_from": valid_from,
                "valid_to": valid_to,
            },
        )
    return con.table(name)


def stored_versions(stream: ArrowStream) -> list[VersionRow]:
    """The versions a reader returned, sorted, in the shape of ``VersionRow``."""
    rows = duckdb.from_arrow(stream).fetchall()
    return sorted(
        (
            row[0],
            row[1],
            row[2],
            row[6],
            row[9].astimezone(UTC),
            row[10].astimezone(UTC) if row[10] else None,
        )
        for row in rows
    )


def test_station_versions_returns_every_version_in_the_columns_dbt_reads(
    tables: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    t1 = T0 + timedelta(days=1)
    rows: list[VersionRow] = [
        ("k1", "ambici", "1", 20, T0, t1),
        ("k2", "ambici", "1", 24, t1, None),
        ("k3", "bicing", "1", None, T0, None),
    ]
    merge_station_versions(tables, versions(con, "v1", rows))

    stream = station_versions(tables)

    assert duckdb.from_arrow(stream).columns == [
        "station_key", "system", "station_id", "name", "latitude", "longitude",
        "capacity", "has_plus_p", "is_inferred", "valid_from", "valid_to",
    ]  # fmt: skip
    assert stored_versions(station_versions(tables)) == rows


# Verifies d016 R4
def test_merge_station_versions_completes_an_inferred_version_in_place(
    tables: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    merge_station_versions(
        tables, versions(con, "v1", [("k1", "bicing", "1", None, T0, None)])
    )
    completed: VersionRow = ("k1", "bicing", "1", 20, T0, None)

    metrics = merge_station_versions(tables, versions(con, "v2", [completed]))

    assert metrics == MergeMetrics(rows_inserted=0, rows_updated=1, rows_deleted=0)
    assert stored_versions(station_versions(tables)) == [completed]


def test_merge_station_versions_ends_the_version_a_new_one_replaces(
    tables: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    t1 = T0 + timedelta(days=1)
    merge_station_versions(
        tables, versions(con, "v1", [("k1", "bicing", "1", 20, T0, None)])
    )
    rows: list[VersionRow] = [
        ("k1", "bicing", "1", 20, T0, t1),
        ("k2", "bicing", "1", 24, t1, None),
    ]

    metrics = merge_station_versions(tables, versions(con, "v2", rows))

    assert metrics == MergeMetrics(rows_inserted=1, rows_updated=1, rows_deleted=0)
    assert stored_versions(station_versions(tables)) == rows


def test_merge_station_versions_retries_a_conflict_on_a_fresh_handle(
    tables: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    rows = versions(con, "v1", [("k1", "bicing", "1", 20, T0, None)])
    other = versions(con, "v2", [("k1", "bicing", "1", None, T0, None)])
    stream = Interfering(
        tables, rows, lambda other_tables: merge_station_versions(other_tables, other)
    )

    metrics = merge_station_versions(tables, stream)

    assert stream.exports == 2
    assert metrics == MergeMetrics(rows_inserted=0, rows_updated=1, rows_deleted=0)
    assert stored_versions(station_versions(tables)) == [
        ("k1", "bicing", "1", 20, T0, None)
    ]


# A version as long as a Git commit's SHA, so that a statistic truncated by the
# Parquet writer would show.
CODE_VERSION = "0123456789abcdef0123456789abcdef01234567"


def systems(
    con: duckdb.DuckDBPyConnection, code_version: str
) -> duckdb.DuckDBPyRelation:
    """The rows of dim_system, with the lineage of a run of ``code_version``."""
    return con.sql(
        "select * from (values "
        f"('ambici', 'AMBici', 'run-1', '{code_version}'), "
        f"('bicing', 'Bicing', 'run-1', '{code_version}')"
        ") as t(system, name, run_id, code_version)"
    )


def test_stale_fixed_tables_returns_every_fixed_table_never_written(
    tables: Tables,
) -> None:
    assert stale_fixed_tables(tables, CODE_VERSION) == FIXED_TABLES


def test_stale_fixed_tables_leaves_out_a_table_just_written_by_its_version(
    tables: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    overwrite_fixed_table(tables, "dim_system", systems(con, CODE_VERSION))

    stale = stale_fixed_tables(tables, CODE_VERSION)

    assert "dim_system" not in stale
    assert set(stale) == set(FIXED_TABLES) - {"dim_system"}


def test_stale_fixed_tables_returns_a_table_written_by_another_version(
    tables: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    overwrite_fixed_table(tables, "dim_system", systems(con, CODE_VERSION))

    assert "dim_system" in stale_fixed_tables(tables, "fedcba9876543210")


def test_overwrite_fixed_table_replaces_every_row_in_one_commit(
    tables: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    overwrite_fixed_table(tables, "dim_system", systems(con, "old"))
    before = table_version(tables, "dim_system")

    overwrite_fixed_table(tables, "dim_system", systems(con, CODE_VERSION))

    table = open_table(tables, TABLE_PATHS["dim_system"])
    rows = duckdb.from_arrow(
        QueryBuilder().register("t", table).execute("select code_version from t")
    ).fetchall()
    assert rows == [(CODE_VERSION,), (CODE_VERSION,)]
    assert table.version() == before + 1


def merge_versions_one_at_a_time(
    tables: Tables, con: duckdb.DuckDBPyConnection, count: int
) -> None:
    """Merge ``count`` stations into dim_station, one commit and data file each."""
    for station in range(count):
        merge_station_versions(
            tables,
            versions(
                con,
                f"s{station}",
                [(f"k{station}", "bicing", str(station), 20, T0, None)],
            ),
        )


def test_table_files_counts_the_data_files_of_a_table_with_no_partitions(
    tables: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    merge_versions_one_at_a_time(tables, con, 3)

    assert table_files(tables, "dim_station") == 3


def test_table_files_is_zero_on_a_new_table(tables: Tables) -> None:
    assert table_files(tables, "dim_station") == 0


def test_compact_table_compacts_a_table_with_no_partitions_into_one_file(
    tables: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    merge_versions_one_at_a_time(tables, con, 3)

    metrics = compact_table(tables, "dim_station")

    assert metrics == CompactionMetrics(partitions=1, files_removed=3, files_added=1)
    assert table_files(tables, "dim_station") == 1
    assert len(stored_versions(station_versions(tables))) == 3


def test_overwrite_fixed_table_rejects_a_table_that_is_not_fixed(
    tables: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    with pytest.raises(ValueError, match="dim_station"):
        overwrite_fixed_table(tables, "dim_station", systems(con, CODE_VERSION))


DAY = date(2026, 11, 19)
# The start of DAY in Barcelona, in UTC: CET is UTC+1 in November.
DAY_START = datetime(2026, 11, 18, 23, 0, tzinfo=UTC)


def file_uris(tables: Tables) -> set[str]:
    """The data files of ``station_stock``, read on a handle of the test's own."""
    return set(open_table(tables, TABLE_PATHS["station_stock"]).file_uris())


def test_add_columns_adds_nullable_fields_at_the_end_in_one_commit_of_metadata(
    unlinked: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    merge(unlinked, unlinked_stock(con, "s1", [("ambici", "1", T0)]), [T0])
    before = table_version(unlinked, "station_stock")
    files = file_uris(unlinked)

    add_columns(
        unlinked, "station_stock", STATION_KEY_FIELDS, code_version=CODE_VERSION
    )

    table = open_table(unlinked, TABLE_PATHS["station_stock"])
    assert table.schema().fields == [*UNLINKED_STOCK_SCHEMA.fields, *STATION_KEY_FIELDS]
    assert table.version() == before + 1
    assert file_uris(unlinked) == files
    assert last_commit(unlinked)["code_version"] == CODE_VERSION


def test_table_columns_follows_the_columns_added_and_restored(unlinked: Tables) -> None:
    before = tuple(field.name for field in UNLINKED_STOCK_SCHEMA.fields)
    noted = handle_version(unlinked, "station_stock")
    assert table_columns(unlinked, "station_stock") == before

    add_columns(
        unlinked, "station_stock", STATION_KEY_FIELDS, code_version=CODE_VERSION
    )
    added = table_columns(unlinked, "station_stock")
    restore_table(unlinked, "station_stock", noted, code_version=CODE_VERSION)

    assert added == (*before, "station_key", "is_from_archive")
    assert table_columns(unlinked, "station_stock") == before


@pytest.mark.parametrize(
    ("field", "message"),
    [
        (Field("station_key", PrimitiveType("string"), nullable=False), "nullable"),
        (Field("system", PrimitiveType("string"), nullable=True), "already has"),
    ],
)
def test_add_columns_refuses_a_mandatory_or_existing_field_before_any_commit(
    unlinked: Tables, field: Field, message: str
) -> None:
    before = table_version(unlinked, "station_stock")

    with pytest.raises(ValueError, match=message):
        add_columns(
            unlinked,
            "station_stock",
            [STATION_KEY_FIELDS[1], field],
            code_version=CODE_VERSION,
        )

    assert table_version(unlinked, "station_stock") == before
    assert open_table(unlinked, TABLE_PATHS["station_stock"]).schema() == (
        UNLINKED_STOCK_SCHEMA
    )


# A link of a count: its system, station, capture, the key of its station's
# version and whether it comes from the archive.
type LinkRow = tuple[System, str, datetime, str, bool]


def links(
    con: duckdb.DuckDBPyConnection, name: str, rows: Sequence[LinkRow]
) -> duckdb.DuckDBPyRelation:
    """The rows ``relink_station_stock`` takes, as DuckDB hands them to the shell."""
    con.execute(
        f"create table {name} (system varchar not null, "
        "station_id varchar not null, captured_at timestamp with time zone not null, "
        "local_date date not null, station_key varchar not null, "
        "is_from_archive boolean not null)"
    )
    for system, station_id, captured_at, station_key, is_from_archive in rows:
        con.execute(
            f"insert into {name} values "
            "($system, $station_id, $captured_at, $local_date, $key, $archive)",
            {
                "system": system,
                "station_id": station_id,
                "captured_at": captured_at,
                "local_date": captured_at.astimezone(LOCAL_TIMEZONE).date(),
                "key": station_key,
                "archive": is_from_archive,
            },
        )
    return con.table(name)


def relink(
    tables: Tables, rows: ArrowStream, captures: Sequence[datetime]
) -> MergeMetrics:
    """Relink the counts captured at ``captures``, as a run of CODE_VERSION."""
    return relink_station_stock(
        tables,
        rows,
        first_capture=min(captures),
        last_capture=max(captures),
        local_dates={capture.astimezone(LOCAL_TIMEZONE).date() for capture in captures},
        run_id="run-2",
        code_version=CODE_VERSION,
    )


def stored_links(tables: Tables) -> list[tuple[str, datetime, str | None, bool | None]]:
    """Each count of DAY: its station, capture, station_key and is_from_archive."""
    rows = duckdb.from_arrow(
        station_stock_day(tables, DAY, systems={"ambici", "bicing"})
    ).fetchall()
    return sorted((row[1], row[2].astimezone(UTC), row[14], row[15]) for row in rows)


def last_commit(tables: Tables) -> dict[str, object]:
    """The latest commit of ``station_stock``, with its custom metadata."""
    return next(iter(open_table(tables, TABLE_PATHS["station_stock"]).history(1)))


def day_rows(tables: Tables, version: int | None = None) -> list[tuple[object, ...]]:
    """Every row of DAY in station_stock, of ``version`` when given, sorted."""
    return sorted(
        duckdb.from_arrow(
            station_stock_day_rows(tables, DAY, version=version)
        ).fetchall()
    )


# Verifies d016 R37
def test_relink_station_stock_sets_the_key_of_each_count_and_no_other_column(
    unlinked: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    t1 = T0 + timedelta(hours=1)
    merge(
        unlinked,
        unlinked_stock(con, "s1", [("ambici", "1", T0), ("ambici", "1", t1)]),
        [T0, t1],
    )
    add_columns(
        unlinked, "station_stock", STATION_KEY_FIELDS, code_version=CODE_VERSION
    )
    before = day_rows(unlinked)

    metrics = relink(
        unlinked,
        links(
            con,
            "l1",
            [("ambici", "1", T0, "k1", False), ("ambici", "1", t1, "k2", False)],
        ),
        [T0, t1],
    )

    assert metrics == MergeMetrics(rows_inserted=0, rows_updated=2, rows_deleted=0)
    assert stored_links(unlinked) == [("1", T0, "k1", False), ("1", t1, "k2", False)]
    # Only the last two columns, those the link adds, change.
    assert [row[:-2] for row in day_rows(unlinked)] == [row[:-2] for row in before]


# Verifies d016 R37
def test_relink_station_stock_keeps_an_is_from_archive_already_set(
    unlinked: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    merge(unlinked, unlinked_stock(con, "s1", [("ambici", "1", T0)]), [T0])
    add_columns(
        unlinked, "station_stock", STATION_KEY_FIELDS, code_version=CODE_VERSION
    )
    relink(unlinked, links(con, "l1", [("ambici", "1", T0, "k1", False)]), [T0])

    relink(unlinked, links(con, "l2", [("ambici", "1", T0, "k2", True)]), [T0])

    assert stored_links(unlinked) == [("1", T0, "k2", False)]


def test_relink_station_stock_inserts_no_count_the_table_lacks(
    unlinked: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    t1 = T0 + timedelta(hours=1)
    merge(unlinked, unlinked_stock(con, "s1", [("ambici", "1", T0)]), [T0])
    add_columns(
        unlinked, "station_stock", STATION_KEY_FIELDS, code_version=CODE_VERSION
    )

    metrics = relink(
        unlinked,
        links(
            con,
            "l1",
            [("ambici", "1", T0, "k1", False), ("ambici", "2", t1, "k9", False)],
        ),
        [T0, t1],
    )

    assert metrics == MergeMetrics(rows_inserted=0, rows_updated=1, rows_deleted=0)
    assert stored_links(unlinked) == [("1", T0, "k1", False)]


def test_relink_station_stock_names_its_run_in_the_commit(
    unlinked: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    merge(unlinked, unlinked_stock(con, "s1", [("ambici", "1", T0)]), [T0])
    add_columns(
        unlinked, "station_stock", STATION_KEY_FIELDS, code_version=CODE_VERSION
    )

    relink(unlinked, links(con, "l1", [("ambici", "1", T0, "k1", False)]), [T0])

    commit = last_commit(unlinked)
    assert commit["run_id"] == "run-2"
    assert commit["code_version"] == CODE_VERSION


# Verifies d016 R38
def test_restore_table_returns_the_table_to_a_noted_version_without_its_new_columns(
    unlinked: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    t1 = T0 + timedelta(hours=1)
    merge(unlinked, unlinked_stock(con, "s1", [("ambici", "1", T0)]), [T0])
    noted = handle_version(unlinked, "station_stock")
    rows = day_rows(unlinked)
    add_columns(
        unlinked, "station_stock", STATION_KEY_FIELDS, code_version=CODE_VERSION
    )
    relink(unlinked, links(con, "l1", [("ambici", "1", T0, "k1", False)]), [T0])
    merge(unlinked, unlinked_stock(con, "s2", [("ambici", "1", t1)]), [t1])

    restore_table(unlinked, "station_stock", noted, code_version=CODE_VERSION)

    table = open_table(unlinked, TABLE_PATHS["station_stock"])
    assert table.schema() == UNLINKED_STOCK_SCHEMA
    assert day_rows(unlinked) == rows
    assert last_commit(unlinked)["code_version"] == CODE_VERSION
    assert handle_version(unlinked, "station_stock") == table.version()


def test_table_version_returns_the_version_the_run_handle_loaded(
    tables: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    merge(tables, stock(con, "s1", [("ambici", "1", T0)]), [T0])

    assert handle_version(tables, "station_stock") == table_version(
        tables, "station_stock"
    )


def test_station_stock_day_rows_reads_a_noted_version_by_time_travel(
    unlinked: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    t1 = T0 + timedelta(hours=1)
    merge(unlinked, unlinked_stock(con, "s1", [("ambici", "1", T0)]), [T0])
    noted = handle_version(unlinked, "station_stock")
    add_columns(
        unlinked, "station_stock", STATION_KEY_FIELDS, code_version=CODE_VERSION
    )
    merge(unlinked, stock(con, "s2", [("ambici", "1", t1)]), [t1])

    earlier = duckdb.from_arrow(station_stock_day_rows(unlinked, DAY, version=noted))
    current = duckdb.from_arrow(station_stock_day_rows(unlinked, DAY))

    # The noted version lacks the columns added since.
    assert earlier.columns == [field.name for field in UNLINKED_STOCK_SCHEMA.fields]
    assert [row[2].astimezone(UTC) for row in earlier.fetchall()] == [T0]
    assert current.columns == [field.name for field in STATION_STOCK_SCHEMA.fields]
    assert len(current.fetchall()) == 2


# Verifies d016 R13
def test_station_stock_day_returns_the_day_and_the_lookback_before_it(
    unlinked: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    lookback = timedelta(minutes=10)
    captures = [
        DAY_START - timedelta(minutes=11),
        DAY_START - lookback,
        DAY_START - timedelta(minutes=1),
        DAY_START,
        DAY_START + timedelta(hours=23, minutes=59),
        DAY_START + timedelta(days=1),
    ]
    rows: list[StockRow] = [("ambici", "1", c) for c in captures]
    merge(unlinked, unlinked_stock(con, "s1", [*rows, ("bicing", "1", T0)]), captures)
    add_columns(
        unlinked, "station_stock", STATION_KEY_FIELDS, code_version=CODE_VERSION
    )

    stream = station_stock_day(unlinked, DAY, systems={"ambici"}, lookback=lookback)

    relation = duckdb.from_arrow(stream)
    assert relation.columns == [
        *(field.name for field in UNLINKED_STOCK_SCHEMA.fields[:-2]),
        "station_key", "is_from_archive",
    ]  # fmt: skip
    assert (
        sorted(row[2].astimezone(UTC) for row in relation.fetchall()) == captures[1:5]
    )


def test_station_stock_day_with_no_lookback_returns_only_the_day_with_null_links(
    unlinked: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    captures = [DAY_START - timedelta(minutes=1), DAY_START, T0]
    merge(
        unlinked,
        unlinked_stock(con, "s1", [("ambici", "1", c) for c in captures]),
        captures,
    )
    add_columns(
        unlinked, "station_stock", STATION_KEY_FIELDS, code_version=CODE_VERSION
    )

    assert stored_links(unlinked) == [
        ("1", DAY_START, None, None),
        ("1", T0, None, None),
    ]


# Verifies d016 R37
def test_station_keys_since_returns_each_system_counts_from_its_instant_on(
    tables: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    second = timedelta(seconds=1)
    t1 = T0 + timedelta(hours=1)
    next_day = T0 + timedelta(days=1)
    captures = [T0 - second, T0, t1 - second, t1, next_day]
    rows: list[StockRow] = [
        (system, "1", c) for system in ("ambici", "bicing") for c in captures
    ]
    merge(tables, stock(con, "s1", rows), captures)

    stream = station_keys_since(tables, {"ambici": T0, "bicing": t1})

    relation = duckdb.from_arrow(stream)
    assert relation.columns == [
        "system", "station_id", "captured_at", "local_date",
        "station_key", "is_from_archive",
    ]  # fmt: skip
    assert sorted((row[0], row[2].astimezone(UTC)) for row in relation.fetchall()) == [
        ("ambici", T0),
        ("ambici", t1 - second),
        ("ambici", t1),
        ("ambici", next_day),
        ("bicing", t1),
        ("bicing", next_day),
    ]


def test_station_keys_since_leaves_out_a_system_not_given(
    tables: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    merge(tables, stock(con, "s1", [("ambici", "1", T0), ("bicing", "1", T0)]), [T0])

    relation = duckdb.from_arrow(station_keys_since(tables, {"bicing": T0}))

    assert [row[0] for row in relation.fetchall()] == ["bicing"]


def test_station_keys_since_reads_from_the_earliest_instant_partition_on(
    tables: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    # DAY starts at 23:00 UTC of the day before, so the partition read is that of
    # the instant's local date, not of its UTC date.
    before = DAY_START - timedelta(minutes=1)
    for name, capture in (("s1", before), ("s2", DAY_START), ("s3", T0)):
        merge(tables, stock(con, name, [("ambici", "1", capture)]), [capture])
    remove_data_files(tables, "local_date=2026-11-18", table="station_stock")

    stream = station_keys_since(tables, {"ambici": DAY_START, "bicing": T0})

    rows = duckdb.from_arrow(stream).fetchall()
    assert sorted(row[2].astimezone(UTC) for row in rows) == [DAY_START, T0]


# Each table of gold and computed_days: its partitions, and its columns with
# their Delta type, those marked with "?" nullable, from the type and the
# not_null constraint of its dbt contract.
GOLD_TABLES: list[tuple[TableName, list[str], str]] = [
    (
        "latest_station_count",
        [],
        (
            "system string, station_id string, num_vehicles_available integer?, "
            "num_docks_available integer?, is_renting boolean, is_returning boolean, "
            "last_reported timestamp, captured_at timestamp"
        ),
    ),
    (
        "fct_system_capture",
        ["local_date"],
        (
            "system string, captured_at timestamp, local_date date, "
            "local_minute short, num_stations integer, num_stations_frozen integer?, "
            "num_stations_compared integer, num_stations_over_capacity integer, "
            "lateness_seconds double, num_vehicles_at_stations integer, "
            "has_volume_drop boolean, is_from_archive boolean"
        ),
    ),
    (
        "fct_daily_fleet",
        [],
        (
            "system string, local_date date, is_complete boolean, "
            "estimated_fleet integer?, peak_use_captured_at timestamp?, "
            "peak_num_vehicles_in_use integer?"
        ),
    ),
    (
        "fct_episode",
        ["local_date"],
        (
            "system string, station_id string, episode_type string, "
            "started_at timestamp, station_key string, local_date date, "
            "local_minute short, ended_at timestamp, duration_minutes double, "
            "is_start_seen boolean, is_duration_minimum boolean, is_running boolean"
        ),
    ),
    (
        "computed_days",
        [],
        "table_name string, system string, local_date date, computed_at timestamp",
    ),
]


@pytest.mark.parametrize(("name", "partitions", "columns"), GOLD_TABLES)
def test_ensure_tables_creates_each_gold_table_with_its_contract_and_partitions(
    tables: Tables, name: TableName, partitions: list[str], columns: str
) -> None:
    fields = [
        column.split()
        for column in f"{columns}, run_id string, code_version string".split(", ")
    ]

    table = open_table(tables, TABLE_PATHS[name])

    assert table.schema() == Schema(
        [
            Field(column, PrimitiveType(kind.rstrip("?")), nullable=kind.endswith("?"))
            for column, kind in fields
        ]
    )
    assert table.metadata().partition_columns == partitions


DUCKDB_TYPES = {
    "string": "varchar",
    "short": "smallint",
    "timestamp": "timestamp with time zone",
}


def table_rows(
    con: duckdb.DuckDBPyConnection,
    name: str,
    table: TableName,
    rows: Sequence[Mapping[str, object]],
) -> duckdb.DuckDBPyRelation:
    """Rows of ``table`` in its schema's columns, as DuckDB hands them to the shell.

    A column a row leaves out is null, but the lineage, which is that of run-1.
    """
    fields = TABLE_SCHEMAS[table].fields
    columns = ", ".join(
        f"{field.name} {DUCKDB_TYPES.get(kind, kind)}"
        for field in fields
        if isinstance(field.type, PrimitiveType) and (kind := field.type.type)
    )
    con.execute(f"create table {name} ({columns})")
    for row in rows:
        values = {"run_id": "run-1", "code_version": "abc123", **row}
        con.execute(
            f"insert into {name} by name select "
            + ", ".join(f"${column} as {column}" for column in values),
            values,
        )
    return con.table(name)


def local_day(instant: datetime) -> date:
    """The local day of an instant."""
    return instant.astimezone(LOCAL_TIMEZONE).date()


def test_current_station_versions_returns_only_the_versions_in_force(
    tables: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    t1 = T0 + timedelta(days=1)
    in_force: list[VersionRow] = [
        ("k2", "ambici", "1", 24, t1, None),
        ("k3", "bicing", "1", None, T0, None),
    ]
    ended: VersionRow = ("k1", "ambici", "1", 20, T0, t1)
    merge_station_versions(tables, versions(con, "v1", [ended, *in_force]))

    stream = current_station_versions(tables)

    assert stored_versions(stream) == in_force


def latest_count(
    station_id: str, captured_at: datetime, vehicles: int
) -> dict[str, object]:
    """A row of latest_station_count, of a Bicing station."""
    return {
        "system": "bicing",
        "station_id": station_id,
        "num_vehicles_available": vehicles,
        "num_docks_available": 5,
        "is_renting": True,
        "is_returning": True,
        "last_reported": captured_at,
        "captured_at": captured_at,
    }


# Verifies d016 R1
def test_merge_latest_station_counts_keeps_the_later_count_of_each_station(
    tables: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    minute = timedelta(minutes=1)
    stored = [latest_count("1", T0, 3), latest_count("2", T0, 3)]
    merge_latest_station_counts(
        tables, table_rows(con, "c1", "latest_station_count", stored)
    )
    incoming = [
        latest_count("1", T0 + minute, 7),
        latest_count("2", T0 - minute, 7),
        latest_count("3", T0 - minute, 7),
    ]

    metrics = merge_latest_station_counts(
        tables, table_rows(con, "c2", "latest_station_count", incoming)
    )

    assert metrics == MergeMetrics(rows_inserted=1, rows_updated=1, rows_deleted=0)
    relation = duckdb.from_arrow(latest_station_counts(tables))
    assert relation.columns == [
        "system", "station_id", "num_vehicles_available", "num_docks_available",
        "is_renting", "is_returning", "last_reported", "captured_at",
    ]  # fmt: skip
    assert sorted(
        (row[1], row[2], row[7].astimezone(UTC)) for row in relation.fetchall()
    ) == [("1", 7, T0 + minute), ("2", 3, T0), ("3", 7, T0 - minute)]


def system_capture(
    system: System, captured_at: datetime, vehicles: int = 100
) -> dict[str, object]:
    """A row of fct_system_capture."""
    return {
        "system": system,
        "captured_at": captured_at,
        "local_date": local_day(captured_at),
        "local_minute": 0,
        "num_stations": 10,
        "num_stations_compared": 10,
        "num_stations_over_capacity": 0,
        "lateness_seconds": 1.5,
        "num_vehicles_at_stations": vehicles,
        "has_volume_drop": False,
        "is_from_archive": False,
    }


def merge_captures(
    tables: Tables,
    con: duckdb.DuckDBPyConnection,
    name: str,
    rows: Sequence[tuple[System, datetime, int]],
) -> MergeMetrics:
    """Merge a batch of fct_system_capture: a system, instant and vehicles per row."""
    captures = [captured_at for _, captured_at, _ in rows]
    return merge_system_captures(
        tables,
        table_rows(
            con, name, "fct_system_capture", [system_capture(*row) for row in rows]
        ),
        first_capture=min(captures),
        last_capture=max(captures),
        local_dates={local_day(capture) for capture in captures},
    )


def test_merge_system_captures_leaves_a_stored_capture_as_it_is(
    tables: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    t1 = T0 + timedelta(minutes=5)
    merge_captures(tables, con, "c1", [("bicing", T0, 100)])

    metrics = merge_captures(
        tables, con, "c2", [("bicing", T0, 200), ("bicing", t1, 200)]
    )

    assert metrics == MergeMetrics(rows_inserted=1, rows_updated=0, rows_deleted=0)
    rows = duckdb.from_arrow(system_captures(tables, "bicing", [DAY])).fetchall()
    assert sorted((row[1].astimezone(UTC), row[9]) for row in rows) == [
        (T0, 100),
        (t1, 200),
    ]


def test_system_captures_reads_only_the_system_and_days_given(
    tables: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    next_day = T0 + timedelta(days=1)
    before = DAY_START - timedelta(minutes=1)
    merge_captures(
        tables,
        con,
        "c1",
        [
            ("bicing", before, 1),
            ("bicing", DAY_START, 2),
            ("ambici", T0, 3),
            ("bicing", next_day, 4),
        ],
    )
    remove_data_files(tables, "local_date=2026-11-18", table="fct_system_capture")

    relation = duckdb.from_arrow(
        system_captures(tables, "bicing", [DAY, DAY + timedelta(days=1)])
    )

    assert relation.columns == [
        field.name for field in TABLE_SCHEMAS["fct_system_capture"].fields[:-2]
    ]
    assert sorted(row[9] for row in relation.fetchall()) == [2, 4]
    assert duckdb.from_arrow(system_captures(tables, "bicing", [])).fetchall() == []


def merge_fleet_day(
    tables: Tables,
    con: duckdb.DuckDBPyConnection,
    name: str,
    day: date,
    *,
    fleet: int | None,
    system: System = "bicing",
) -> MergeMetrics:
    """Merge one day of fct_daily_fleet; one with no fleet is incomplete."""
    row = {
        "system": system,
        "local_date": day,
        "is_complete": fleet is not None,
        "estimated_fleet": fleet,
    }
    return merge_daily_fleet(
        tables,
        table_rows(con, name, "fct_daily_fleet", [row]),
        system=system,
        local_date=day,
    )


def test_merge_daily_fleet_replaces_the_row_of_a_day_computed_again(
    tables: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    merge_fleet_day(tables, con, "f1", DAY, fleet=5000)
    merge_fleet_day(tables, con, "f2", DAY, fleet=800, system="ambici")

    metrics = merge_fleet_day(tables, con, "f3", DAY, fleet=6000)

    assert metrics == MergeMetrics(rows_inserted=0, rows_updated=1, rows_deleted=0)
    assert sorted(duckdb.from_arrow(daily_fleet(tables)).fetchall()) == [
        ("ambici", DAY, True, 800, None, None),
        ("bicing", DAY, True, 6000, None, None),
    ]


def test_latest_complete_day_skips_the_incomplete_days_and_the_other_system(
    tables: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    days = [DAY + timedelta(days=n) for n in range(4)]
    merge_fleet_day(tables, con, "f1", days[0], fleet=5000)
    merge_fleet_day(tables, con, "f2", days[1], fleet=5000)
    merge_fleet_day(tables, con, "f3", days[2], fleet=None)
    merge_fleet_day(tables, con, "f4", days[3], fleet=800, system="ambici")

    assert latest_complete_day(tables, "bicing") == days[1]


def test_latest_complete_day_is_none_with_no_complete_day(
    tables: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    merge_fleet_day(tables, con, "f1", DAY, fleet=None)

    assert latest_complete_day(tables, "bicing") is None


def episode(
    station_id: str,
    started_at: datetime,
    ended_at: datetime,
    *,
    running: bool,
    system: System = "bicing",
) -> dict[str, object]:
    """An empty episode of fct_episode, whose start was seen."""
    return {
        "system": system,
        "station_id": station_id,
        "episode_type": "Empty",
        "started_at": started_at,
        "station_key": "k1",
        "local_date": local_day(started_at),
        "local_minute": 0,
        "ended_at": ended_at,
        "duration_minutes": (ended_at - started_at) / timedelta(minutes=1),
        "is_start_seen": True,
        "is_duration_minimum": running,
        "is_running": running,
    }


def merge_day_episodes(
    tables: Tables,
    con: duckdb.DuckDBPyConnection,
    name: str,
    rows: Sequence[dict[str, object]],
    *,
    system: System = "bicing",
) -> MergeMetrics:
    """Merge the episodes of one system into fct_episode."""
    start_dates = {day for row in rows if isinstance(day := row["local_date"], date)}
    return merge_episodes(
        tables,
        table_rows(con, name, "fct_episode", rows),
        system=system,
        start_dates=start_dates,
    )


def episode_ends(stream: ArrowStream) -> list[tuple[str, datetime, bool]]:
    """Each episode's station, end and whether it is running, sorted."""
    return sorted(
        (row[1], row[7].astimezone(UTC), row[11])
        for row in duckdb.from_arrow(stream).fetchall()
    )


# Verifies d016 R12
def test_merge_episodes_extends_a_running_episode_with_no_second_row(
    tables: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    started_at = DAY_START - timedelta(minutes=20)
    last_count = DAY_START - timedelta(minutes=1)
    ended_at = DAY_START + timedelta(minutes=30)
    merge_day_episodes(
        tables, con, "e1", [episode("1", started_at, last_count, running=True)]
    )

    metrics = merge_day_episodes(
        tables,
        con,
        "e2",
        [
            episode("1", started_at, ended_at, running=False),
            episode("2", T0, T0, running=True),
        ],
    )

    assert metrics == MergeMetrics(rows_inserted=1, rows_updated=1, rows_deleted=0)
    stream = episodes_started(tables, "bicing", [DAY - timedelta(days=1), DAY])
    assert episode_ends(stream) == [("1", ended_at, False), ("2", T0, True)]


def test_episodes_started_reads_only_the_system_and_start_days_given(
    tables: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    before = DAY_START - timedelta(minutes=1)
    merge_day_episodes(
        tables,
        con,
        "e1",
        [
            episode("1", before, T0, running=False),
            episode("2", DAY_START, T0, running=False),
        ],
    )
    merge_day_episodes(
        tables,
        con,
        "e2",
        [episode("3", T0, T0, running=False, system="ambici")],
        system="ambici",
    )
    remove_data_files(tables, "local_date=2026-11-18", table="fct_episode")

    relation = duckdb.from_arrow(episodes_started(tables, "bicing", [DAY]))

    assert relation.columns == [
        field.name for field in TABLE_SCHEMAS["fct_episode"].fields[:-2]
    ]
    assert [row[1] for row in relation.fetchall()] == ["2"]


# Verifies d016 R12
def test_running_episodes_returns_those_running_when_the_day_began(
    tables: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    hour = timedelta(hours=1)
    last_count = DAY_START - timedelta(minutes=1)
    started_at = DAY_START - 2 * hour
    merge_day_episodes(
        tables,
        con,
        "e1",
        [
            episode("still-running", started_at, last_count, running=True),
            # The day was computed before, and its run stopped before recording it.
            episode("ended-in-the-day", started_at, DAY_START + hour, running=False),
            episode("ended-at-its-start", started_at, DAY_START, running=False),
            episode("ended-before", started_at, last_count, running=False),
            episode("started-in-the-day", DAY_START, T0, running=True),
        ],
    )
    merge_day_episodes(
        tables,
        con,
        "e2",
        [episode("other", started_at, last_count, running=True, system="ambici")],
        system="ambici",
    )

    stream = running_episodes(tables, "bicing", DAY)

    assert episode_ends(stream) == [
        ("ended-at-its-start", DAY_START, False),
        ("ended-in-the-day", DAY_START + hour, False),
        ("still-running", last_count, True),
    ]


def test_running_episodes_reads_no_file_whose_episodes_all_ended_before_the_day(
    tables: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    two_days_before = DAY_START - timedelta(hours=30)
    last_count = DAY_START - timedelta(minutes=1)
    merge_day_episodes(
        tables,
        con,
        "e1",
        [
            episode("1", two_days_before, two_days_before, running=False),
            episode("2", last_count, last_count, running=True),
        ],
    )
    remove_data_files(tables, "local_date=2026-11-17", table="fct_episode")

    stream = running_episodes(tables, "bicing", DAY)

    assert episode_ends(stream) == [("2", last_count, True)]


def test_running_episodes_is_empty_on_a_new_table(tables: Tables) -> None:
    assert episode_ends(running_episodes(tables, "bicing", DAY)) == []


def test_dates_returns_the_rows_of_the_days_given(
    tables: Tables, con: duckdb.DuckDBPyConnection
) -> None:
    calendar: list[dict[str, object]] = [
        {
            "local_date": DAY + timedelta(days=n),
            "year": 2026,
            "month": 11,
            "day": DAY.day + n,
            "iso_weekday": 4 + n,
            "is_weekend": False,
            "is_holiday": False,
            "hours_in_day": 24,
        }
        for n in range(2)
    ]
    overwrite_fixed_table(
        tables, "dim_date", table_rows(con, "d1", "dim_date", calendar)
    )

    relation = duckdb.from_arrow(dates(tables, [DAY]))

    assert relation.columns == list(calendar[0])
    assert relation.fetchall() == [tuple(calendar[0].values())]


def record_day(
    tables: Tables, day: date, *, table: TableName, system: System = "bicing"
) -> None:
    """Record a day of a daily table in computed_days."""
    record_computed_day(
        tables,
        table=table,
        system=system,
        local_date=day,
        computed_at=T0,
        run_id="run-1",
        code_version="abc123",
    )


def test_record_computed_day_twice_adds_one_row(tables: Tables) -> None:
    record_day(tables, DAY, table="fct_episode")

    record_day(tables, DAY, table="fct_episode")

    reader = (
        QueryBuilder()
        .register("t", open_table(tables, TABLE_PATHS["computed_days"]))
        .execute("select * from t")
    )
    [row] = duckdb.from_arrow(reader).fetchall()
    assert (*row[:3], row[3].astimezone(UTC), *row[4:]) == (
        "fct_episode", "bicing", DAY, T0, "run-1", "abc123",
    )  # fmt: skip


def test_computed_local_dates_returns_the_days_of_one_table_and_system(
    tables: Tables,
) -> None:
    next_day = DAY + timedelta(days=1)
    record_day(tables, next_day, table="fct_episode")
    record_day(tables, DAY, table="fct_episode")
    record_day(tables, DAY + timedelta(days=2), table="fct_daily_fleet")
    record_day(tables, DAY + timedelta(days=3), table="fct_episode", system="ambici")

    computed = computed_local_dates(tables, "fct_episode", "bicing")

    assert sorted(computed) == [DAY, next_day]


# fct_episode has partitions and fct_daily_fleet has none.
@pytest.mark.parametrize(
    ("cleared", "kept"),
    [("fct_episode", "fct_daily_fleet"), ("fct_daily_fleet", "fct_episode")],
)
def test_clear_gold_table_empties_one_table_and_its_computed_days_alone(
    tables: Tables, con: duckdb.DuckDBPyConnection, cleared: TableName, kept: TableName
) -> None:
    next_day = T0 + timedelta(days=1)
    merge_day_episodes(
        tables,
        con,
        "e1",
        [
            episode("1", T0, T0, running=False),
            episode("1", next_day, next_day, running=True),
        ],
    )
    merge_fleet_day(tables, con, "f1", DAY, fleet=5000)
    merge_fleet_day(tables, con, "f2", DAY, fleet=800, system="ambici")
    for table in (cleared, kept):
        record_day(tables, DAY, table=table)
        record_day(tables, DAY, table=table, system="ambici")

    clear_gold_table(tables, cleared)

    # Read through the run's handle, which the next write of a load goes through.
    left = {
        "fct_episode": episodes_started(tables, "bicing", [DAY, next_day.date()]),
        "fct_daily_fleet": daily_fleet(tables),
    }
    assert duckdb.from_arrow(left[cleared]).fetchall() == []
    assert len(duckdb.from_arrow(left[kept]).fetchall()) == 2
    for system in SYSTEMS:
        assert computed_local_dates(tables, cleared, system) == []
        assert computed_local_dates(tables, kept, system) == [DAY]


@pytest.mark.parametrize("table", ["station_stock", "computed_days"])
def test_clear_gold_table_refuses_a_table_that_is_not_gold_before_any_commit(
    tables: Tables, con: duckdb.DuckDBPyConnection, table: TableName
) -> None:
    merge(tables, stock(con, "s1", [("bicing", "1", T0)]), [T0])
    record_day(tables, DAY, table="fct_episode")
    before = {name: table_version(tables, name) for name in TABLE_PATHS}

    with pytest.raises(ValueError, match=table):
        clear_gold_table(tables, table)

    assert {name: table_version(tables, name) for name in TABLE_PATHS} == before
