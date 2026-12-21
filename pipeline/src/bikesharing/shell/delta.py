"""The lakehouse's Delta tables: their creation, the processing state, each batch's commits and their maintenance.

Each batch commits twice: its station stock first, with an insert-only MERGE on
the natural key, and its objects in ``processed_objects`` second, with an
insert-only MERGE on the key, so that a run that stops between the two leaves
the batch pending and processing it again adds no row (d008 #4, Delta writes).
No row is ever updated (d005 D4, Business processes and the grain of the
stock); rows leave only with the whole partition that retention deletes (d010
D4, Silver keeps the current local month and the 12 whole months before it).

The maintenance tasks act on the partitions they are given, found from the
log's add actions with no data file read, and write no commit when given none;
vacuum and log cleanup find what to delete from the log, listing no data file
(d010, Compaction; d010, Daily maintenance).

A run opens each table once, with ``ensure_tables``, and every other call reads
and writes through those handles: each of the module's writes refreshes its
handle, and so does a MERGE before its retry, so that opening a table replays
its log once per run (d010, Common table access).

The tables are read through ``deltalake``'s query engine, which returns Arrow
streams that DuckDB writes as dbt's Parquet inputs (d008 #9, Bronze reading).
The SQL the module builds takes only the run's own typed values (instants,
dates and system names), never feed values.
"""

from collections import Counter
from collections.abc import Collection, Mapping, Sequence
from dataclasses import asdict, dataclass
from datetime import UTC, date, datetime, time, timedelta, tzinfo
from pathlib import Path
from typing import Any, Final, Literal

from arro3.core import Array, ChunkedArray, DataType, Table
from deltalake import (
    CommitProperties,
    DeltaTable,
    Field,
    QueryBuilder,
    Schema,
    write_deltalake,
)
from deltalake.exceptions import CommitFailedError
from deltalake.schema import PrimitiveType

from bikesharing.core.delta_maintenance import (
    CompactionMetrics,
    Partition,
    RetentionMetrics,
)
from bikesharing.core.settings import (
    CHECKPOINT_INTERVAL,
    LAKEHOUSE_BUCKET,
    LOCAL_TIMEZONE,
    TABLE_PATHS,
    TOMBSTONE_RETENTION,
    System,
    SystemFeed,
    TableName,
)
from bikesharing.core.verdict import MergeMetrics
from bikesharing.shell.duckdb_session import ArrowStream

_EPOCH: Final = datetime(1970, 1, 1, tzinfo=UTC)
_EPOCH_ORDINAL: Final = _EPOCH.date().toordinal()
_MICROSECOND: Final = timedelta(microseconds=1)


@dataclass(frozen=True, slots=True)
class Lakehouse:
    """Where the Delta tables live, and how ``deltalake`` reaches them.

    Attributes
    ----------
    uri : str
        The lakehouse's root: an ``s3://`` bucket on R2, or a local folder.
    storage_options : Mapping[str, str]
        The options ``deltalake`` passes to its object store.
    """

    uri: str
    storage_options: Mapping[str, str]

    def table_uri(self, path: str) -> str:
        """Return the URI of the table at ``path`` under the lakehouse's root.

        Parameters
        ----------
        path : str
            The table's path under the root, one of ``TABLE_PATHS``' values.

        Returns
        -------
        str
            The table's URI.
        """
        return f"{self.uri.rstrip('/')}/{path}"


@dataclass(frozen=True, slots=True)
class Tables:
    """A run's handle on each table, opened once by ``ensure_tables``.

    Only this module reads the handles: it refreshes one after its own writes
    and before a retried MERGE.

    Attributes
    ----------
    lakehouse : Lakehouse
        The lakehouse that holds the tables.
    _handles : Mapping[TableName, DeltaTable]
        Each table's handle, by table name.
    """

    lakehouse: Lakehouse
    _handles: Mapping[TableName, DeltaTable]


@dataclass(frozen=True, slots=True)
class ProcessedObject:
    """A bronze object a run has processed: one row of ``processed_objects``.

    Attributes
    ----------
    key : str
        The object's bronze key.
    system : System
        The object's system.
    feed : str
        The object's feed.
    captured_at : datetime
        The object's capture instant, in UTC.
    station_count : int
        The number of stations the object lists.
    status : {"processed"}
        The object's processing status.
    run_id : str
        The ID of the run that processed it.
    code_version : str
        The code version of that run.
    """

    key: str
    system: System
    feed: str
    captured_at: datetime
    station_count: int
    status: Literal["processed"]
    run_id: str
    code_version: str


def _field(name: str, kind: str, *, nullable: bool = False) -> Field:
    """Return a Delta field of a primitive type, not nullable by default."""
    return Field(name, PrimitiveType(kind), nullable=nullable)


# Every row of silver and gold names the run and the code version that wrote it
# (ADR-0043, Lineage at four levels).
_LINEAGE: Final = (_field("run_id", "string"), _field("code_version", "string"))

# The columns the link of the counts already stored adds to station_stock, with
# add_columns: nullable since Delta cannot add a mandatory column to a table
# with rows; the dbt contract keeps them never null (d016, station_stock).
STATION_KEY_FIELDS: Final = (
    _field("station_key", "string", nullable=True),
    _field("is_from_archive", "boolean", nullable=True),
)

# The columns of station_stock's dbt contract, in its order, with Delta's type
# for DuckDB's (d008, dbt model contracts), ending with STATION_KEY_FIELDS.
STATION_STOCK_SCHEMA: Final = Schema(
    [
        _field("system", "string"),
        _field("station_id", "string"),
        _field("captured_at", "timestamp"),
        _field("local_date", "date"),
        _field("local_minute", "short"),
        _field("num_vehicles_available", "integer", nullable=True),
        _field("num_docks_available", "integer", nullable=True),
        _field("num_vehicles_disabled", "integer", nullable=True),
        _field("num_docks_disabled", "integer", nullable=True),
        _field("is_installed", "boolean"),
        _field("is_renting", "boolean"),
        _field("is_returning", "boolean"),
        _field("last_reported", "timestamp"),
        _field("last_updated", "timestamp"),
        *_LINEAGE,
        *STATION_KEY_FIELDS,
    ]
)

PROCESSED_OBJECTS_SCHEMA: Final = Schema(
    [
        _field("key", "string"),
        _field("system", "string"),
        _field("feed", "string"),
        _field("captured_at", "timestamp"),
        _field("utc_date", "date"),
        _field("station_count", "integer"),
        _field("status", "string"),
        _field("run_id", "string"),
        _field("code_version", "string"),
    ]
)

# The columns of each dimension's dbt contract, in its order, with Delta's type
# for DuckDB's; a column is nullable where the model can leave it null (d016,
# delta).
DIM_DATE_SCHEMA: Final = Schema(
    [
        _field("local_date", "date"),
        _field("year", "short"),
        _field("month", "short"),
        _field("day", "short"),
        _field("iso_weekday", "short"),
        _field("is_weekend", "boolean"),
        _field("is_holiday", "boolean"),
        _field("hours_in_day", "short"),
        *_LINEAGE,
    ]
)

DIM_TIME_OF_DAY_SCHEMA: Final = Schema(
    [
        _field("local_minute", "short"),
        _field("hour", "short"),
        _field("minute", "short"),
        *_LINEAGE,
    ]
)

DIM_SYSTEM_SCHEMA: Final = Schema(
    [
        _field("system", "string"),
        _field("name", "string"),
        *_LINEAGE,
    ]
)

DIM_STATION_SCHEMA: Final = Schema(
    [
        _field("station_key", "string"),
        _field("system", "string"),
        _field("station_id", "string"),
        _field("name", "string"),
        _field("latitude", "double", nullable=True),
        _field("longitude", "double", nullable=True),
        _field("capacity", "integer", nullable=True),
        _field("has_plus_p", "boolean"),
        _field("is_inferred", "boolean"),
        _field("valid_from", "timestamp"),
        _field("valid_to", "timestamp", nullable=True),
        *_LINEAGE,
    ]
)

PLUS_P_LIST_SCHEMA: Final = Schema(
    [
        _field("station_id", "string"),
        _field("name", "string"),
        *_LINEAGE,
    ]
)

# The columns of each gold model's dbt contract, in its order, with Delta's type
# for DuckDB's; a column is nullable where the model can leave it null (d016,
# delta).
LATEST_STATION_COUNT_SCHEMA: Final = Schema(
    [
        _field("system", "string"),
        _field("station_id", "string"),
        _field("num_vehicles_available", "integer", nullable=True),
        _field("num_docks_available", "integer", nullable=True),
        _field("is_renting", "boolean"),
        _field("is_returning", "boolean"),
        _field("last_reported", "timestamp"),
        _field("captured_at", "timestamp"),
        *_LINEAGE,
    ]
)

FCT_SYSTEM_CAPTURE_SCHEMA: Final = Schema(
    [
        _field("system", "string"),
        _field("captured_at", "timestamp"),
        _field("local_date", "date"),
        _field("local_minute", "short"),
        _field("num_stations", "integer"),
        _field("num_stations_frozen", "integer", nullable=True),
        _field("num_stations_compared", "integer"),
        _field("num_stations_over_capacity", "integer"),
        _field("lateness_seconds", "double"),
        _field("num_vehicles_at_stations", "integer"),
        _field("has_volume_drop", "boolean"),
        _field("is_from_archive", "boolean"),
        *_LINEAGE,
    ]
)

FCT_DAILY_FLEET_SCHEMA: Final = Schema(
    [
        _field("system", "string"),
        _field("local_date", "date"),
        _field("is_complete", "boolean"),
        _field("estimated_fleet", "integer", nullable=True),
        _field("peak_use_captured_at", "timestamp", nullable=True),
        _field("peak_num_vehicles_in_use", "integer", nullable=True),
        *_LINEAGE,
    ]
)

FCT_EPISODE_SCHEMA: Final = Schema(
    [
        _field("system", "string"),
        _field("station_id", "string"),
        _field("episode_type", "string"),
        _field("started_at", "timestamp"),
        _field("station_key", "string"),
        _field("local_date", "date"),
        _field("local_minute", "short"),
        _field("ended_at", "timestamp"),
        _field("duration_minutes", "double"),
        _field("is_start_seen", "boolean"),
        _field("is_duration_minimum", "boolean"),
        _field("is_running", "boolean"),
        *_LINEAGE,
    ]
)

# One row per daily table of gold, system and closed local day it holds, from
# which the daily update knows the days still missing (d016, When gold is
# updated).
COMPUTED_DAYS_SCHEMA: Final = Schema(
    [
        _field("table_name", "string"),
        _field("system", "string"),
        _field("local_date", "date"),
        _field("computed_at", "timestamp"),
        *_LINEAGE,
    ]
)

TABLE_SCHEMAS: Final[Mapping[TableName, Schema]] = {
    "station_stock": STATION_STOCK_SCHEMA,
    "processed_objects": PROCESSED_OBJECTS_SCHEMA,
    "dim_date": DIM_DATE_SCHEMA,
    "dim_time_of_day": DIM_TIME_OF_DAY_SCHEMA,
    "dim_system": DIM_SYSTEM_SCHEMA,
    "dim_station": DIM_STATION_SCHEMA,
    "plus_p_list": PLUS_P_LIST_SCHEMA,
    "latest_station_count": LATEST_STATION_COUNT_SCHEMA,
    "fct_system_capture": FCT_SYSTEM_CAPTURE_SCHEMA,
    "fct_daily_fleet": FCT_DAILY_FLEET_SCHEMA,
    "fct_episode": FCT_EPISODE_SCHEMA,
    "computed_days": COMPUTED_DAYS_SCHEMA,
}

# Each table is partitioned by the range its readers filter by; a small table
# read whole is not, since partitions would only split it into tiny files (d010,
# processed_objects layout; d016, Storage of the new tables).
PARTITION_COLUMNS: Final[Mapping[TableName, tuple[str, ...]]] = {
    "station_stock": ("local_date",),
    "processed_objects": ("system", "feed", "utc_date"),
    "dim_date": (),
    "dim_time_of_day": (),
    "dim_system": (),
    "dim_station": (),
    "plus_p_list": (),
    "latest_station_count": (),
    "fct_system_capture": ("local_date",),
    "fct_daily_fleet": (),
    # The day an episode started, the one date of its row that never changes.
    "fct_episode": ("local_date",),
    "computed_days": (),
}

# Each date-partitioned table's date partition, and the time zone its dates are in.
DATE_PARTITION: Final[Mapping[TableName, tuple[str, tzinfo]]] = {
    "station_stock": ("local_date", LOCAL_TIMEZONE),
    "processed_objects": ("utc_date", UTC),
    "fct_system_capture": ("local_date", LOCAL_TIMEZONE),
    "fct_episode": ("local_date", LOCAL_TIMEZONE),
}

# The columns processed_objects_recent returns, those dbt's capture_volume reads: a
# column processed_objects gains, such as utc_date, stays out of dbt's input
# (d010, Common table access).
_PROCESSED_OBJECTS_RECENT_COLUMNS: Final = (
    "key",
    "system",
    "feed",
    "captured_at",
    "station_count",
    "status",
    "run_id",
    "code_version",
)

# The columns station_stock_latest returns, those of station_stock's dbt contract
# but STATION_KEY_FIELDS, which the published file does not read.
_STATION_STOCK_LATEST_COLUMNS: Final = (
    "system",
    "station_id",
    "captured_at",
    "local_date",
    "local_minute",
    "num_vehicles_available",
    "num_docks_available",
    "num_vehicles_disabled",
    "num_docks_disabled",
    "is_installed",
    "is_renting",
    "is_returning",
    "last_reported",
    "last_updated",
    "run_id",
    "code_version",
)

# The columns the readers of dim_station return, those its model reads: never
# the lineage, which the run that writes a row sets (d010, Common table access).
_STATION_VERSION_COLUMNS: Final = (
    "station_key",
    "system",
    "station_id",
    "name",
    "latitude",
    "longitude",
    "capacity",
    "has_plus_p",
    "is_inferred",
    "valid_from",
    "valid_to",
)

# The columns station_stock_day returns, those of station_stock's dbt contract
# with no lineage; station_key and is_from_archive read null until the link of
# the counts already stored fills them (d016, Counts already stored).
_STATION_STOCK_DAY_COLUMNS: Final = (
    "system",
    "station_id",
    "captured_at",
    "local_date",
    "local_minute",
    "num_vehicles_available",
    "num_docks_available",
    "num_vehicles_disabled",
    "num_docks_disabled",
    "is_installed",
    "is_renting",
    "is_returning",
    "last_reported",
    "last_updated",
    "station_key",
    "is_from_archive",
)

# The columns station_keys_since returns: the natural key of a count, its
# partition and the link that the relink may change (d016, delta).
_STATION_KEY_COLUMNS: Final = (
    "system",
    "station_id",
    "captured_at",
    "local_date",
    "station_key",
    "is_from_archive",
)

# The columns the readers of dim_date and of gold return, those dbt's models and
# the questions' queries read: never the lineage (d010, Common table access).
_DATE_COLUMNS: Final = (
    "local_date",
    "year",
    "month",
    "day",
    "iso_weekday",
    "is_weekend",
    "is_holiday",
    "hours_in_day",
)
_LATEST_STATION_COUNT_COLUMNS: Final = (
    "system",
    "station_id",
    "num_vehicles_available",
    "num_docks_available",
    "is_renting",
    "is_returning",
    "last_reported",
    "captured_at",
)
_SYSTEM_CAPTURE_COLUMNS: Final = (
    "system",
    "captured_at",
    "local_date",
    "local_minute",
    "num_stations",
    "num_stations_frozen",
    "num_stations_compared",
    "num_stations_over_capacity",
    "lateness_seconds",
    "num_vehicles_at_stations",
    "has_volume_drop",
    "is_from_archive",
)
_DAILY_FLEET_COLUMNS: Final = (
    "system",
    "local_date",
    "is_complete",
    "estimated_fleet",
    "peak_use_captured_at",
    "peak_num_vehicles_in_use",
)
_EPISODE_COLUMNS: Final = (
    "system",
    "station_id",
    "episode_type",
    "started_at",
    "station_key",
    "local_date",
    "local_minute",
    "ended_at",
    "duration_minutes",
    "is_start_seen",
    "is_duration_minimum",
    "is_running",
)


def _values(column: ChunkedArray) -> list[Any]:
    """Return a column's values as Python objects.

    arro3's type stubs declare neither ``ChunkedArray``'s iteration nor its
    ``to_pylist`` as a list, so the scalars are read by index.
    """
    return [column[i].as_py() for i in range(len(column))]


def _string(value: str) -> str:
    """Return ``value`` as a SQL string literal."""
    return "'" + value.replace("'", "''") + "'"


def _timestamp(value: datetime) -> str:
    """Return an aware datetime as a SQL timestamp literal in UTC."""
    if value.tzinfo is None:
        raise ValueError(f"expected a datetime with a time zone, got {value!r}")
    return f"TIMESTAMP {_string(value.astimezone(UTC).isoformat())}"


def _date(value: date) -> str:
    """Return a date as a SQL date literal."""
    return f"DATE {_string(value.isoformat())}"


def _in_dates(column: str, values: Collection[date]) -> str:
    """Return the condition that ``column`` is one of the dates; false with none."""
    if not values:
        return "false"
    return f"{column} in ({', '.join(_date(value) for value in sorted(set(values)))})"


def _utc_date(value: datetime) -> date:
    """Return an aware datetime's UTC date, ``processed_objects``' partition."""
    if value.tzinfo is None:
        raise ValueError(f"expected a datetime with a time zone, got {value!r}")
    return value.astimezone(UTC).date()


def _query(tables: Tables, table: TableName, sql: str) -> ArrowStream:
    """Run ``sql`` over the run's handle on ``table``, registered as ``t``."""
    return QueryBuilder().register("t", tables._handles[table]).execute(sql)


def _interval(value: timedelta) -> str:
    """Return a whole number of days as a Delta table property's interval."""
    if value % timedelta(days=1):
        raise ValueError(f"expected a whole number of days, got {value!r}")
    return f"interval {value.days} days"


def _table_properties(table: TableName) -> dict[str, str | None]:
    """Return the table properties ``ensure_tables`` creates ``table`` with.

    The daily maintenance cleans the log itself, so no commit lists the log to
    clean it; and tombstones outlive vacuum's retention, so the daily vacuum
    finds each removed file on several days (d010, Daily maintenance; d010,
    Vacuum and tombstone retention).
    """
    return {
        "delta.checkpointInterval": str(CHECKPOINT_INTERVAL[table]),
        "delta.enableExpiredLogCleanup": "false",
        "delta.deletedFileRetentionDuration": _interval(TOMBSTONE_RETENTION),
    }


def r2_lakehouse(
    *, account_id: str, access_key_id: str, secret_access_key: str
) -> Lakehouse:
    """Return the lakehouse's bucket on R2.

    R2 supports conditional put, which makes concurrent commits safe with no
    locking provider (d008, Delta writes).

    Parameters
    ----------
    account_id : str
        The Cloudflare account that holds the bucket.
    access_key_id : str
        The R2 token's access key ID.
    secret_access_key : str
        The R2 token's secret access key.

    Returns
    -------
    Lakehouse
        ``bikesharing-lakehouse`` on R2's S3 endpoint.
    """
    return Lakehouse(
        uri=f"s3://{LAKEHOUSE_BUCKET}",
        storage_options={
            "AWS_ENDPOINT_URL": f"https://{account_id}.r2.cloudflarestorage.com",
            "AWS_REGION": "auto",
            "AWS_ACCESS_KEY_ID": access_key_id,
            "AWS_SECRET_ACCESS_KEY": secret_access_key,
            "aws_conditional_put": "etag",
        },
    )


def local_lakehouse(path: Path) -> Lakehouse:
    """Return a lakehouse in a local folder, as one-off runs and tests use.

    Parameters
    ----------
    path : Path
        The lakehouse's root folder; it is created with the first table.

    Returns
    -------
    Lakehouse
        The lakehouse, with no storage options.
    """
    return Lakehouse(uri=str(path.resolve()), storage_options={})


def ensure_tables(lakehouse: Lakehouse) -> Tables:
    """Create each missing table, then open each once.

    A missing table is created with its explicit schema, its partition columns
    and its maintenance properties; existing tables are kept as they are.

    Parameters
    ----------
    lakehouse : Lakehouse
        The lakehouse that holds the tables.

    Returns
    -------
    Tables
        The run's handle on each table, at its latest version.
    """
    options = dict(lakehouse.storage_options)
    for name, path in TABLE_PATHS.items():
        DeltaTable.create(
            lakehouse.table_uri(path),
            TABLE_SCHEMAS[name],
            mode="ignore",
            partition_by=list(PARTITION_COLUMNS[name]),
            configuration=_table_properties(name),
            storage_options=options,
        )
    return Tables(
        lakehouse=lakehouse,
        _handles={
            name: DeltaTable(lakehouse.table_uri(path), storage_options=options)
            for name, path in TABLE_PATHS.items()
        },
    )


def add_columns(
    tables: Tables, table: TableName, fields: Sequence[Field], *, code_version: str
) -> None:
    """Add fields at the end of an existing table, in one commit of metadata alone.

    ``ensure_tables`` creates missing tables only, so a column added to a table
    that holds rows is a step of a migration, run once by its script before any
    writer that needs it; the files already written lack the column, and
    readers return it as null (d016, Counts already stored).

    Parameters
    ----------
    tables : Tables
        The run's tables.
    table : TableName
        The table that gains the fields.
    fields : Sequence[Field]
        The fields, in the order they are added; each nullable and new.
    code_version : str
        The code version of the script that adds them, which the commit's
        custom metadata names.

    Raises
    ------
    ValueError
        If a field is not nullable or the table already has a column of its
        name, before any commit.
    """
    handle = tables._handles[table]
    existing = {field.name for field in handle.schema().fields}
    for field in fields:
        if not field.nullable:
            raise ValueError(
                f"{field.name} must be nullable to be added to {table}, "
                "which holds rows written without it"
            )
        if field.name in existing:
            raise ValueError(f"{table} already has a column {field.name}")
    handle.alter.add_columns(
        list(fields),
        commit_properties=CommitProperties(
            custom_metadata={"code_version": code_version}
        ),
    )
    handle.update_incremental()


def _feed(feed: SystemFeed) -> str:
    """Return the condition on a system and feed's partition columns."""
    system, name = feed
    return f"system = {_string(system)} and feed = {_string(name)}"


def processed_keys(
    tables: Tables, since: Mapping[SystemFeed, datetime]
) -> frozenset[str]:
    """Return the keys of each system and feed's objects captured at or after its instant.

    Each condition states the feed's partitions from the instant's UTC date and
    the capture range, so that the read prunes every other system, feed and
    date (d010, Bounded calls).

    Parameters
    ----------
    tables : Tables
        The run's tables.
    since : Mapping[SystemFeed, datetime]
        Per system and feed, the first capture instant included; a system and
        feed left out is not read.

    Returns
    -------
    frozenset[str]
        The keys in ``processed_objects`` within those ranges.
    """
    if not since:
        return frozenset()
    conditions = " or ".join(
        f"({_feed(feed)} "
        f"and utc_date >= {_date(_utc_date(instant))} "
        f"and captured_at >= {_timestamp(instant)})"
        for feed, instant in sorted(since.items())
    )
    table = Table.from_arrow(
        _query(tables, "processed_objects", f"select key from t where {conditions}")
    )
    return frozenset(_values(table["key"]))


def latest_processed(tables: Tables) -> dict[SystemFeed, datetime]:
    """Return each system and feed's latest processed capture instant, reading no data file.

    It is the maximum of ``captured_at``'s statistics over the files of the
    feed's latest ``utc_date`` partition, from the log the run's handle holds
    (d010, Bounded calls). The statistics keep milliseconds, which is exact
    here: a capture instant derives from its bronze key, in whole seconds.

    Parameters
    ----------
    tables : Tables
        The run's tables.

    Returns
    -------
    dict[SystemFeed, datetime]
        Per system and feed with processed objects, its latest ``captured_at``,
        in UTC; one with none is left out.
    """
    actions = Table.from_arrow(
        tables._handles["processed_objects"].get_add_actions(flatten=True)
    )
    if actions.num_rows == 0:
        return {}
    latest: dict[SystemFeed, tuple[date, datetime]] = {}
    for system, feed, utc_date, captured_at in zip(
        _values(actions["partition.system"]),
        _values(actions["partition.feed"]),
        _values(actions["partition.utc_date"]),
        _values(actions["max.captured_at"]),
        strict=True,
    ):
        candidate = (utc_date, captured_at)
        latest[(system, feed)] = max(latest.get((system, feed), candidate), candidate)
    return {
        feed: captured_at.astimezone(UTC) for feed, (_, captured_at) in latest.items()
    }


def processed_objects_recent(
    tables: Tables,
    *,
    feeds: Collection[SystemFeed],
    since: datetime,
    until: datetime,
) -> ArrowStream:
    """Return the objects of ``feeds`` captured in ``[since, until)``.

    They are the history ``capture_volume`` compares a batch's captures with
    (d008 #14, Transformation in dbt). The read states the feeds' partitions
    and the range's UTC dates, so that it prunes every other system, feed and
    date (d010, Bounded calls).

    Parameters
    ----------
    tables : Tables
        The run's tables.
    feeds : Collection[SystemFeed]
        The systems and feeds read; none reads no row.
    since : datetime
        The first capture instant included.
    until : datetime
        The first capture instant excluded.

    Returns
    -------
    ArrowStream
        The rows of ``processed_objects``, in every column but ``utc_date``.
    """
    partitions = " or ".join(f"({_feed(feed)})" for feed in sorted(set(feeds)))
    return _query(
        tables,
        "processed_objects",
        f"select {', '.join(_PROCESSED_OBJECTS_RECENT_COLUMNS)} from t "
        f"where ({partitions or 'false'}) "
        f"and utc_date >= {_date(_utc_date(since))} "
        f"and utc_date <= {_date(_utc_date(until))} "
        f"and captured_at >= {_timestamp(since)} "
        f"and captured_at < {_timestamp(until)}",
    )


def merge_station_stock(
    tables: Tables,
    rows: ArrowStream,
    *,
    first_capture: datetime,
    last_capture: datetime,
    local_dates: Collection[date],
    attempts: int = 3,
) -> MergeMetrics:
    """Insert the batch's rows that ``station_stock`` lacks, with an insert-only MERGE.

    The MERGE matches on the natural key, bounded by the batch's capture range
    and local dates, so that it reads only the partitions the batch writes. A
    commit that conflicts with another writer's is retried on the run's handle
    refreshed, which reads that writer's rows (d008, Delta writes).

    Parameters
    ----------
    tables : Tables
        The run's tables.
    rows : ArrowStream
        The batch's ``station_stock``, in its contract's columns. It is exported
        once per attempt, so it must export afresh each time, as a DuckDB
        relation does.
    first_capture : datetime
        The earliest capture instant of the batch's rows.
    last_capture : datetime
        The latest capture instant of the batch's rows.
    local_dates : Collection[date]
        The local dates the batch's rows fall on; none for a batch with no row.
    attempts : int
        The attempts in all, the first included.

    Returns
    -------
    MergeMetrics
        The rows the MERGE inserted, updated and deleted.

    Raises
    ------
    CommitFailedError
        If the commit still conflicts on the last attempt.
    """
    if not local_dates:
        return MergeMetrics(rows_inserted=0, rows_updated=0, rows_deleted=0)
    return _merge(
        tables,
        "station_stock",
        rows,
        predicate=_station_stock_match(first_capture, last_capture, local_dates),
        when_matched="ignore",
        attempts=attempts,
    )


def _station_stock_match(
    first_capture: datetime, last_capture: datetime, local_dates: Collection[date]
) -> str:
    """Return the predicate that matches a count of ``station_stock`` on its natural key.

    It is bounded by the capture range and the local dates of the rows merged,
    so that the MERGE reads only their partitions and files (d008, Delta
    writes).
    """
    dates = ", ".join(_date(local_date) for local_date in sorted(local_dates))
    return (
        "target.system = source.system "
        "and target.station_id = source.station_id "
        "and target.captured_at = source.captured_at "
        f"and target.captured_at >= {_timestamp(first_capture)} "
        f"and target.captured_at <= {_timestamp(last_capture)} "
        f"and target.local_date in ({dates})"
    )


def merge_station_versions(
    tables: Tables, rows: ArrowStream, *, attempts: int = 3
) -> MergeMetrics:
    """Merge the new or completed versions of ``dim_station`` on ``station_key``.

    A matched version is replaced, which sets the ``valid_to`` of the version
    that stops being in force or completes an inferred one with its key and
    start kept; a new one is inserted (d016, dim_station). The table has no
    partitions and is small, so the MERGE reads it whole.

    Parameters
    ----------
    tables : Tables
        The run's tables.
    rows : ArrowStream
        The versions, in ``DIM_STATION_SCHEMA``'s columns, at least one. It is
        exported once per attempt, so it must export afresh each time.
    attempts : int
        The attempts in all, the first included.

    Returns
    -------
    MergeMetrics
        The rows the MERGE inserted, updated and deleted.

    Raises
    ------
    CommitFailedError
        If the commit still conflicts on the last attempt.
    """
    return _merge(
        tables,
        "dim_station",
        rows,
        predicate="target.station_key = source.station_key",
        when_matched="update_all",
        attempts=attempts,
    )


def merge_latest_station_counts(tables: Tables, rows: ArrowStream) -> MergeMetrics:
    """Merge each station's latest count of the batch into ``latest_station_count``.

    The MERGE matches on ``system`` and ``station_id``, and replaces a matched
    row only when the incoming ``captured_at`` is later, so that an earlier
    count never replaces a later one (d016, Storage of the new tables). The
    table has one row per station and no partitions, so it is read whole.

    Parameters
    ----------
    tables : Tables
        The run's tables.
    rows : ArrowStream
        One count per station, in ``LATEST_STATION_COUNT_SCHEMA``'s columns, at
        least one. It must export afresh each time.

    Returns
    -------
    MergeMetrics
        The rows the MERGE inserted, updated and deleted.

    Raises
    ------
    CommitFailedError
        If the commit still conflicts on the last attempt.
    """
    return _merge(
        tables,
        "latest_station_count",
        rows,
        predicate=(
            "target.system = source.system and target.station_id = source.station_id"
        ),
        when_matched="update_all",
        matched_condition="source.captured_at > target.captured_at",
    )


def merge_system_captures(
    tables: Tables,
    rows: ArrowStream,
    *,
    first_capture: datetime,
    last_capture: datetime,
    local_dates: Collection[date],
) -> MergeMetrics:
    """Insert the batch's rows that ``fct_system_capture`` lacks.

    The insert-only MERGE matches on ``system`` and ``captured_at``, bounded by
    the batch's capture range and local dates as ``merge_station_stock``'s is
    (d016, Storage of the new tables).

    Parameters
    ----------
    tables : Tables
        The run's tables.
    rows : ArrowStream
        One row per system and capture, in ``FCT_SYSTEM_CAPTURE_SCHEMA``'s
        columns, at least one. It must export afresh each time.
    first_capture : datetime
        The earliest capture instant of the rows.
    last_capture : datetime
        The latest capture instant of the rows.
    local_dates : Collection[date]
        The local dates the rows fall on.

    Returns
    -------
    MergeMetrics
        The rows the MERGE inserted; it updates and deletes none.

    Raises
    ------
    CommitFailedError
        If the commit still conflicts on the last attempt.
    """
    return _merge(
        tables,
        "fct_system_capture",
        rows,
        predicate=(
            "target.system = source.system "
            "and target.captured_at = source.captured_at "
            f"and target.captured_at >= {_timestamp(first_capture)} "
            f"and target.captured_at <= {_timestamp(last_capture)} "
            f"and {_in_dates('target.local_date', local_dates)}"
        ),
        when_matched="ignore",
    )


def merge_daily_fleet(
    tables: Tables, rows: ArrowStream, *, system: System, local_date: date
) -> MergeMetrics:
    """Merge one system and day of ``fct_daily_fleet``.

    The MERGE matches on ``system`` and ``local_date``, so that a day computed
    again replaces its row (d016, Storage of the new tables).

    Parameters
    ----------
    tables : Tables
        The run's tables.
    rows : ArrowStream
        The day's row, in ``FCT_DAILY_FLEET_SCHEMA``'s columns. It must export
        afresh each time.
    system : System
        The row's system.
    local_date : date
        The row's local day.

    Returns
    -------
    MergeMetrics
        The rows the MERGE inserted, updated and deleted.

    Raises
    ------
    CommitFailedError
        If the commit still conflicts on the last attempt.
    """
    return _merge(
        tables,
        "fct_daily_fleet",
        rows,
        predicate=(
            "target.system = source.system "
            "and target.local_date = source.local_date "
            f"and target.system = {_string(system)} "
            f"and target.local_date = {_date(local_date)}"
        ),
        when_matched="update_all",
    )


def merge_episodes(
    tables: Tables, rows: ArrowStream, *, system: System, start_dates: Collection[date]
) -> MergeMetrics:
    """Merge one system's episodes into ``fct_episode``.

    The MERGE matches on ``system``, ``station_id``, ``episode_type`` and
    ``started_at``, bounded by the local days the rows started on, their
    partitions. A matched episode is replaced, which extends a running one in
    its start day's partition; a new one is inserted (d016, Storage of the new
    tables).

    Parameters
    ----------
    tables : Tables
        The run's tables.
    rows : ArrowStream
        The episodes, in ``FCT_EPISODE_SCHEMA``'s columns, at least one. It must
        export afresh each time.
    system : System
        The episodes' system.
    start_dates : Collection[date]
        The local days the episodes started on, their ``local_date``.

    Returns
    -------
    MergeMetrics
        The rows the MERGE inserted, updated and deleted.

    Raises
    ------
    CommitFailedError
        If the commit still conflicts on the last attempt.
    """
    return _merge(
        tables,
        "fct_episode",
        rows,
        predicate=(
            "target.system = source.system "
            "and target.station_id = source.station_id "
            "and target.episode_type = source.episode_type "
            "and target.started_at = source.started_at "
            f"and target.system = {_string(system)} "
            f"and {_in_dates('target.local_date', start_dates)}"
        ),
        when_matched="update_all",
    )


def relink_station_stock(
    tables: Tables,
    rows: ArrowStream,
    *,
    first_capture: datetime,
    last_capture: datetime,
    local_dates: Collection[date],
    run_id: str,
    code_version: str,
) -> MergeMetrics:
    """Set the ``station_key`` of counts already in ``station_stock``.

    The MERGE matches on the natural key, bounded as ``merge_station_stock``'s
    is. A matched count takes the incoming ``station_key``, and
    ``is_from_archive`` only where it is null, the one time being the link of
    the counts already stored; no other column changes, its lineage included,
    since a relinked count keeps that of the run that observed it, and no row
    is inserted. Who relinked it is in the commit's custom metadata (d016,
    station_stock; d016, delta).

    Parameters
    ----------
    tables : Tables
        The run's tables.
    rows : ArrowStream
        The links: ``system``, ``station_id``, ``captured_at``, ``local_date``,
        ``station_key`` and ``is_from_archive``. It is exported once per
        attempt, so it must export afresh each time.
    first_capture : datetime
        The earliest capture instant of the rows.
    last_capture : datetime
        The latest capture instant of the rows.
    local_dates : Collection[date]
        The local dates the rows fall on; none for no row.
    run_id : str
        The ID of the run that relinks.
    code_version : str
        The code version of that run.

    Returns
    -------
    MergeMetrics
        The rows the MERGE updated; it inserts and deletes none.

    Raises
    ------
    CommitFailedError
        If the commit still conflicts on the last attempt.
    """
    if not local_dates:
        return MergeMetrics(rows_inserted=0, rows_updated=0, rows_deleted=0)
    return _merge(
        tables,
        "station_stock",
        rows,
        predicate=_station_stock_match(first_capture, last_capture, local_dates),
        when_matched={
            "station_key": "source.station_key",
            "is_from_archive": "coalesce(target.is_from_archive, source.is_from_archive)",
        },
        insert_unmatched=False,
        commit_metadata={"run_id": run_id, "code_version": code_version},
    )


def _merge(
    tables: Tables,
    table: TableName,
    rows: ArrowStream | Table,
    *,
    predicate: str,
    when_matched: Literal["update_all", "ignore"] | Mapping[str, str],
    matched_condition: str | None = None,
    insert_unmatched: bool = True,
    commit_metadata: Mapping[str, str] | None = None,
    attempts: int = 3,
) -> MergeMetrics:
    """Merge rows into ``table`` on ``predicate``.

    Rows with no match are inserted unless ``insert_unmatched`` is false. A
    matched row is replaced whole with ``update_all``, left as it is with
    ``ignore``, or has only the columns a mapping names set, each to its SQL
    expression; only where ``matched_condition`` holds, when given.
    ``commit_metadata`` goes into the commit's custom metadata. A commit that
    conflicts with another writer's is retried on the run's handle refreshed,
    which reads that writer's rows (d008, Delta writes).
    """
    handle = tables._handles[table]
    properties = (
        CommitProperties(custom_metadata=dict(commit_metadata))
        if commit_metadata
        else None
    )
    for attempt in range(1, attempts + 1):
        try:
            merger = handle.merge(
                source=rows,
                predicate=predicate,
                source_alias="source",
                target_alias="target",
                commit_properties=properties,
            )
            if when_matched == "update_all":
                merger = merger.when_matched_update_all(predicate=matched_condition)
            elif when_matched != "ignore":
                merger = merger.when_matched_update(
                    dict(when_matched), predicate=matched_condition
                )
            if insert_unmatched:
                merger = merger.when_not_matched_insert_all()
            metrics = merger.execute()
        except CommitFailedError:
            if attempt == attempts:
                raise
            handle.update_incremental()
            continue
        handle.update_incremental()
        return MergeMetrics(
            rows_inserted=metrics["num_target_rows_inserted"],
            rows_updated=metrics["num_target_rows_updated"],
            rows_deleted=metrics["num_target_rows_deleted"],
        )
    raise ValueError(f"attempts must be at least 1, got {attempts}")


def _rows_table(schema: Schema, rows: Sequence[Mapping[str, Any]]) -> Table:
    """Return rows given as Python values as an Arrow table of ``schema``.

    arro3 builds no timestamp or date array from Python's own: those are cast
    from the microseconds or the days since the epoch instead.
    """
    arrow = schema.to_arrow()
    arrays = []
    for name in arrow.names:
        field = arrow.field(name)
        values = [row[name] for row in rows]
        if all(isinstance(value, datetime) for value in values):
            micros = [(value - _EPOCH) // _MICROSECOND for value in values]
            arrays.append(Array(micros, type=DataType.int64()).cast(field))
        elif all(isinstance(value, date) for value in values):
            days = [value.toordinal() - _EPOCH_ORDINAL for value in values]
            arrays.append(Array(days, type=DataType.int32()).cast(field))
        else:
            arrays.append(Array(values, type=field))
    return Table.from_arrays(arrays, schema=arrow)


def record_computed_day(
    tables: Tables,
    *,
    table: TableName,
    system: System,
    local_date: date,
    computed_at: datetime,
    run_id: str,
    code_version: str,
) -> None:
    """Record in ``computed_days`` that a daily table holds one system's local day.

    The insert-only MERGE on ``table_name``, ``system`` and ``local_date`` makes
    a day written again add no row (d016, When gold is updated).

    Parameters
    ----------
    tables : Tables
        The run's tables.
    table : TableName
        The daily table of gold that holds the day.
    system : System
        The day's system.
    local_date : date
        The closed local day.
    computed_at : datetime
        When the day was written.
    run_id : str
        The ID of the run that computed it.
    code_version : str
        The code version of that run.

    Raises
    ------
    CommitFailedError
        If the commit still conflicts on the last attempt.
    """
    row = {
        "table_name": table,
        "system": system,
        "local_date": local_date,
        "computed_at": computed_at,
        "run_id": run_id,
        "code_version": code_version,
    }
    _merge(
        tables,
        "computed_days",
        _rows_table(COMPUTED_DAYS_SCHEMA, [row]),
        predicate=(
            "target.table_name = source.table_name "
            "and target.system = source.system "
            "and target.local_date = source.local_date"
        ),
        when_matched="ignore",
    )


def record_processed(tables: Tables, objects: Sequence[ProcessedObject]) -> None:
    """Record the batch's objects in ``processed_objects``, each key once.

    The insert-only MERGE on ``key`` makes a second writer of the same batch
    add no row (d008 #4, Delta writes). Its predicate also states the batch's
    systems, feeds, UTC dates and capture range, so that it reads only the
    partitions and files the batch writes; the match is the same, since the
    capture instant derives from the key (d010, Bounded calls).

    Parameters
    ----------
    tables : Tables
        The run's tables.
    objects : Sequence[ProcessedObject]
        The batch's objects.
    """
    if not objects:
        return
    source = _rows_table(
        PROCESSED_OBJECTS_SCHEMA,
        [{**asdict(obj), "utc_date": _utc_date(obj.captured_at)} for obj in objects],
    )
    systems = ", ".join(
        _string(system) for system in sorted({o.system for o in objects})
    )
    feeds = ", ".join(_string(feed) for feed in sorted({o.feed for o in objects}))
    dates = ", ".join(
        _date(utc_date)
        for utc_date in sorted({_utc_date(o.captured_at) for o in objects})
    )
    captures = [obj.captured_at for obj in objects]
    predicate = (
        "target.key = source.key "
        f"and target.system in ({systems}) "
        f"and target.feed in ({feeds}) "
        f"and target.utc_date in ({dates}) "
        f"and target.captured_at >= {_timestamp(min(captures))} "
        f"and target.captured_at <= {_timestamp(max(captures))}"
    )
    handle = tables._handles["processed_objects"]
    (
        handle.merge(
            source=source,
            predicate=predicate,
            source_alias="source",
            target_alias="target",
        )
        .when_not_matched_insert_all()
        .execute()
    )
    handle.update_incremental()


def station_stock_latest(
    tables: Tables, latest: Mapping[System, datetime]
) -> ArrowStream:
    """Return the ``station_stock`` rows of each system's latest capture.

    The read is pruned by each capture's local date, its partition (d008,
    Publishing).

    Parameters
    ----------
    tables : Tables
        The run's tables.
    latest : Mapping[System, datetime]
        Per system, its latest capture instant; a system left out has no row.

    Returns
    -------
    ArrowStream
        The rows, in the columns of ``station_stock``.
    """
    conditions = [
        f"(system = {_string(system)} "
        f"and local_date = {_date(captured_at.astimezone(LOCAL_TIMEZONE).date())} "
        f"and captured_at = {_timestamp(captured_at)})"
        for system, captured_at in sorted(latest.items())
    ]
    where = " or ".join(conditions) if conditions else "false"
    return _query(
        tables,
        "station_stock",
        f"select {', '.join(_STATION_STOCK_LATEST_COLUMNS)} from t where {where}",
    )


def station_versions(tables: Tables) -> ArrowStream:
    """Return every version of every station in ``dim_station``.

    A batch of either feed reads them all, since the end of a version is the
    start of the next and a change processed late takes its place in the
    history; the table is small and has no partitions, so it is read whole
    (d016 DI3, delta).

    Parameters
    ----------
    tables : Tables
        The run's tables.

    Returns
    -------
    ArrowStream
        The versions, in the columns ``dim_station``'s model reads.
    """
    return _query(
        tables, "dim_station", f"select {', '.join(_STATION_VERSION_COLUMNS)} from t"
    )


def station_stock_day(
    tables: Tables,
    local_date: date,
    *,
    systems: Collection[System],
    lookback: timedelta = timedelta(0),
) -> ArrowStream:
    """Return the counts of one local day, and those captured within ``lookback`` before it.

    The read is pruned by the day's partition and, with a lookback, by those of
    the days it reaches back to. The link of the counts already stored reads a
    day with no lookback; the daily update of the episodes reads it with the
    longest gap that does not cut an episode (d016, Counts already stored;
    d016, delta).

    Parameters
    ----------
    tables : Tables
        The run's tables.
    local_date : date
        The local day read.
    systems : Collection[System]
        The systems read; none reads no row.
    lookback : timedelta
        How long before the day's start the counts are also read; none by
        default.

    Returns
    -------
    ArrowStream
        The counts, in the columns of ``station_stock``'s dbt contract with no
        lineage, ``station_key`` and ``is_from_archive`` included.
    """
    since = datetime.combine(local_date, time(0), tzinfo=LOCAL_TIMEZONE) - lookback
    first_date = since.astimezone(LOCAL_TIMEZONE).date()
    names = ", ".join(_string(system) for system in sorted(set(systems)))
    return _query(
        tables,
        "station_stock",
        f"select {', '.join(_STATION_STOCK_DAY_COLUMNS)} from t "
        f"where {f'system in ({names})' if names else 'false'} "
        f"and local_date >= {_date(first_date)} "
        f"and local_date <= {_date(local_date)} "
        f"and captured_at >= {_timestamp(since)}",
    )


def station_keys_since(tables: Tables, since: Mapping[System, datetime]) -> ArrowStream:
    """Return the counts of each system captured at or after its instant, with their link.

    They are the counts whose station's version a change processed late may
    replace. The read is pruned by the partitions from the local date of the
    earliest instant on (d016, run.py).

    Parameters
    ----------
    tables : Tables
        The run's tables.
    since : Mapping[System, datetime]
        Per system, the first capture instant included; a system left out has
        no row.

    Returns
    -------
    ArrowStream
        The counts' ``system``, ``station_id``, ``captured_at``,
        ``local_date``, ``station_key`` and ``is_from_archive``.
    """
    conditions = [
        f"(system = {_string(system)} "
        f"and local_date >= {_date(instant.astimezone(LOCAL_TIMEZONE).date())} "
        f"and captured_at >= {_timestamp(instant)})"
        for system, instant in sorted(since.items())
    ]
    where = " or ".join(conditions) if conditions else "false"
    return _query(
        tables,
        "station_stock",
        f"select {', '.join(_STATION_KEY_COLUMNS)} from t where {where}",
    )


def current_station_versions(tables: Tables) -> ArrowStream:
    """Return the version in force of every station in ``dim_station``.

    Parameters
    ----------
    tables : Tables
        The run's tables.

    Returns
    -------
    ArrowStream
        The versions with no ``valid_to``, one per station, in the columns of
        ``station_versions``.
    """
    return _query(
        tables,
        "dim_station",
        f"select {', '.join(_STATION_VERSION_COLUMNS)} from t where valid_to is null",
    )


def latest_station_counts(tables: Tables) -> ArrowStream:
    """Return every row of ``latest_station_count``, a small table read whole.

    Parameters
    ----------
    tables : Tables
        The run's tables.

    Returns
    -------
    ArrowStream
        One count per station, in the table's columns with no lineage.
    """
    return _query(
        tables,
        "latest_station_count",
        f"select {', '.join(_LATEST_STATION_COUNT_COLUMNS)} from t",
    )


def system_captures(
    tables: Tables, system: System, local_dates: Collection[date]
) -> ArrowStream:
    """Return the rows of ``fct_system_capture`` of one system and the days given.

    The read is pruned by the days' partitions (d016, Storage of the new
    tables).

    Parameters
    ----------
    tables : Tables
        The run's tables.
    system : System
        The system read.
    local_dates : Collection[date]
        The local days read; none reads no row.

    Returns
    -------
    ArrowStream
        One row per capture, in the table's columns with no lineage.
    """
    return _query(
        tables,
        "fct_system_capture",
        f"select {', '.join(_SYSTEM_CAPTURE_COLUMNS)} from t "
        f"where system = {_string(system)} "
        f"and {_in_dates('local_date', local_dates)}",
    )


def daily_fleet(tables: Tables) -> ArrowStream:
    """Return every row of ``fct_daily_fleet``, a small table read whole.

    Parameters
    ----------
    tables : Tables
        The run's tables.

    Returns
    -------
    ArrowStream
        One row per system and local day, in the table's columns with no
        lineage.
    """
    return _query(
        tables,
        "fct_daily_fleet",
        f"select {', '.join(_DAILY_FLEET_COLUMNS)} from t",
    )


def latest_complete_day(tables: Tables, system: System) -> date | None:
    """Return the latest complete local day of one system in ``fct_daily_fleet``.

    Parameters
    ----------
    tables : Tables
        The run's tables.
    system : System
        The system.

    Returns
    -------
    date | None
        The latest ``local_date`` with ``is_complete`` true, or None when the
        system has none.
    """
    table = Table.from_arrow(
        _query(
            tables,
            "fct_daily_fleet",
            "select local_date from t "
            f"where system = {_string(system)} and is_complete",
        )
    )
    return max(_values(table["local_date"]), default=None)


def episodes_started(
    tables: Tables, system: System, local_dates: Collection[date]
) -> ArrowStream:
    """Return the episodes of one system that started on the days given.

    The read is pruned by the days' partitions (d016, Storage of the new
    tables).

    Parameters
    ----------
    tables : Tables
        The run's tables.
    system : System
        The system read.
    local_dates : Collection[date]
        The local days of the starts; none reads no row.

    Returns
    -------
    ArrowStream
        The episodes, in ``fct_episode``'s columns with no lineage.
    """
    return _query(
        tables,
        "fct_episode",
        f"select {', '.join(_EPISODE_COLUMNS)} from t "
        f"where system = {_string(system)} "
        f"and {_in_dates('local_date', local_dates)}",
    )


def running_episodes(tables: Tables, system: System, local_date: date) -> ArrowStream:
    """Return the episodes of one system that were running when a local day began.

    They are those that started before the day and are still running, or ended
    in it or later. The second case is a day computed again, such as after a
    run that stopped between writing its episodes and recording it: without
    them, the day would start a second episode for each one that crossed its
    midnight. The read is pruned by the start days that may hold such an
    episode, found from the log's statistics of ``is_running`` and
    ``ended_at``: the query engine skips no file by a boolean's statistics, and
    would open the whole history (d016, delta).

    Parameters
    ----------
    tables : Tables
        The run's tables.
    system : System
        The system read.
    local_date : date
        The local day being computed.

    Returns
    -------
    ArrowStream
        The episodes, in ``fct_episode``'s columns with no lineage.
    """
    day_start = datetime.combine(local_date, time(0), tzinfo=LOCAL_TIMEZONE)
    actions = Table.from_arrow(
        tables._handles["fct_episode"].get_add_actions(flatten=True)
    )
    start_dates: set[date] = set()
    if actions.num_rows > 0:
        # A file with no statistics may hold such an episode, so it is read.
        start_dates = {
            start_date
            for start_date, any_running, last_end in zip(
                _values(actions["partition.local_date"]),
                _values(actions["max.is_running"]),
                _values(actions["max.ended_at"]),
                strict=True,
            )
            if start_date < local_date
            and (any_running is not False or last_end is None or last_end >= day_start)
        }
    return _query(
        tables,
        "fct_episode",
        f"select {', '.join(_EPISODE_COLUMNS)} from t "
        f"where system = {_string(system)} "
        f"and {_in_dates('local_date', start_dates)} "
        f"and (is_running or ended_at >= {_timestamp(day_start)})",
    )


def dates(tables: Tables, local_dates: Collection[date]) -> ArrowStream:
    """Return the rows of ``dim_date`` of the days given.

    Parameters
    ----------
    tables : Tables
        The run's tables.
    local_dates : Collection[date]
        The local days read; none reads no row.

    Returns
    -------
    ArrowStream
        One row per day, in the table's columns with no lineage.
    """
    return _query(
        tables,
        "dim_date",
        f"select {', '.join(_DATE_COLUMNS)} from t "
        f"where {_in_dates('local_date', local_dates)}",
    )


def computed_local_dates(
    tables: Tables, table: TableName, system: System
) -> list[date]:
    """Return the local days a daily table of gold holds for one system.

    Parameters
    ----------
    tables : Tables
        The run's tables.
    table : TableName
        The daily table of gold.
    system : System
        The system.

    Returns
    -------
    list[date]
        The days ``computed_days`` records for both, in no order.
    """
    rows = Table.from_arrow(
        _query(
            tables,
            "computed_days",
            "select local_date from t "
            f"where table_name = {_string(table)} and system = {_string(system)}",
        )
    )
    return _values(rows["local_date"])


# The tables that change only with the code deployed, written whole once per
# deployed version (d016, Storage of the new tables).
FIXED_TABLES: Final[tuple[TableName, ...]] = (
    "dim_date",
    "dim_time_of_day",
    "dim_system",
    "plus_p_list",
)


def stale_fixed_tables(tables: Tables, code_version: str) -> tuple[TableName, ...]:
    """Return the fixed tables that ``code_version`` did not write.

    The version that wrote a table is that of its rows' lineage, whose minimum
    and maximum the log holds for each data file, so the check reads only the
    log already loaded. A table with no data file, or with a file whose
    statistics of ``code_version`` are missing or differ, is stale (d016,
    Storage of the new tables).

    Parameters
    ----------
    tables : Tables
        The run's tables.
    code_version : str
        The run's code version.

    Returns
    -------
    tuple[TableName, ...]
        The stale tables, in the order of ``FIXED_TABLES``.
    """
    stale: list[TableName] = []
    for table in FIXED_TABLES:
        actions = Table.from_arrow(tables._handles[table].get_add_actions(flatten=True))
        bounds = ("min.code_version", "max.code_version")
        written = (
            actions.num_rows > 0
            and all(bound in actions.column_names for bound in bounds)
            and all(
                value == code_version
                for bound in bounds
                for value in _values(actions[bound])
            )
        )
        if not written:
            stale.append(table)
    return tuple(stale)


def overwrite_fixed_table(
    tables: Tables, table: TableName, rows: ArrowStream | Table, *, attempts: int = 3
) -> None:
    """Replace every row of a fixed table, in one commit.

    The rows are written even when equal to those stored, so that their lineage
    names the version deployed and the next run's check finds the table
    current. A commit that conflicts with another writer's is retried on the
    run's handle refreshed, as ``_merge`` does (d016, Storage of the new tables).

    Parameters
    ----------
    tables : Tables
        The run's tables.
    table : TableName
        One of ``FIXED_TABLES``.
    rows : ArrowStream | Table
        Every row of the table, in its schema's columns, with the run's lineage.
        A stream is exported once per attempt, so it must export afresh each time.
    attempts : int
        The attempts in all, the first included.

    Raises
    ------
    ValueError
        If ``table`` is not a fixed table, before any commit.
    CommitFailedError
        If the commit still conflicts on the last attempt.
    """
    if table not in FIXED_TABLES:
        raise ValueError(f"{table} is not a fixed table")
    handle = tables._handles[table]
    for attempt in range(1, attempts + 1):
        try:
            write_deltalake(handle, rows, mode="overwrite")
        except CommitFailedError:
            if attempt == attempts:
                raise
            handle.update_incremental()
            continue
        handle.update_incremental()
        return
    raise ValueError(f"attempts must be at least 1, got {attempts}")


def _partition_value(value: object) -> str:
    """Return a partition value as the log writes it: a date in ISO format."""
    return value.isoformat() if isinstance(value, date) else str(value)


def table_partitions(tables: Tables, table: TableName) -> list[Partition]:
    """Return each partition of ``table`` with its number of data files, reading no data file.

    The partitions come from the add actions of the log the run's handle holds.

    Parameters
    ----------
    tables : Tables
        The run's tables.
    table : TableName
        The table whose partitions are listed.

    Returns
    -------
    list[Partition]
        Each partition with at least one data file, sorted by its values.
    """
    actions = Table.from_arrow(tables._handles[table].get_add_actions(flatten=True))
    if actions.num_rows == 0:
        return []
    columns = PARTITION_COLUMNS[table]
    files = Counter(
        tuple(
            (column, _partition_value(value))
            for column, value in zip(columns, row, strict=True)
        )
        for row in zip(
            *(_values(actions[f"partition.{column}"]) for column in columns),
            strict=True,
        )
    )
    date_column, _ = DATE_PARTITION[table]
    return [
        Partition(
            values=values,
            day=date.fromisoformat(dict(values)[date_column]),
            files=count,
        )
        for values, count in sorted(files.items())
    ]


def compact(
    tables: Tables, table: TableName, partitions: Collection[Partition]
) -> CompactionMetrics:
    """Compact each partition given into as few data files as its size allows.

    ``optimize.compact`` takes the filter of one partition, so each partition
    is compacted in a commit of its own: one per system and feed whose active
    partition reached its threshold, which the checkpoint interval counts as
    commits per run (d010, Compaction; d010, Checkpoint interval).

    Parameters
    ----------
    tables : Tables
        The run's tables.
    table : TableName
        The table compacted.
    partitions : Collection[Partition]
        The partitions compacted; none writes no commit.

    Returns
    -------
    CompactionMetrics
        The partitions compacted and the data files removed and added, over all
        of them.
    """
    handle = tables._handles[table]
    compacted = removed = added = 0
    for partition in partitions:
        metrics = handle.optimize.compact(
            partition_filters=[
                (column, "=", value) for column, value in partition.values
            ]
        )
        handle.update_incremental()
        compacted += metrics["partitionsOptimized"]
        removed += metrics["numFilesRemoved"]
        added += metrics["numFilesAdded"]
    return CompactionMetrics(
        partitions=compacted, files_removed=removed, files_added=added
    )


def table_files(tables: Tables, table: TableName) -> int:
    """Return the data files of a table with no partitions, reading no data file.

    Any batch may write such a table, so it is one partition always open, whose
    files decide its compaction (d016, Storage of the new tables).

    Parameters
    ----------
    tables : Tables
        The run's tables.
    table : TableName
        A table with no partition columns.

    Returns
    -------
    int
        The add actions of the log the run's handle holds.
    """
    return Table.from_arrow(tables._handles[table].get_add_actions()).num_rows


def compact_table(tables: Tables, table: TableName) -> CompactionMetrics:
    """Compact a table with no partitions into as few data files as its size allows, in one commit.

    Parameters
    ----------
    tables : Tables
        The run's tables.
    table : TableName
        A table with no partition columns.

    Returns
    -------
    CompactionMetrics
        The data files removed and added, with the table counted as one
        partition.
    """
    handle = tables._handles[table]
    metrics = handle.optimize.compact()
    handle.update_incremental()
    return CompactionMetrics(
        partitions=metrics["partitionsOptimized"],
        files_removed=metrics["numFilesRemoved"],
        files_added=metrics["numFilesAdded"],
    )


def table_version(tables: Tables, table: TableName) -> int:
    """Return the table's current version, as the run's handle loaded it.

    The link of the counts already stored notes it before its first commit, to
    compare every row with it and to restore it (d016, Counts already stored).

    Parameters
    ----------
    tables : Tables
        The run's tables.
    table : TableName
        The table.

    Returns
    -------
    int
        The version of the table's latest commit the handle holds.
    """
    return tables._handles[table].version()


def table_columns(tables: Tables, table: TableName) -> tuple[str, ...]:
    """Return the names of the table's columns, as the run's handle loaded them.

    The link of the counts already stored checks with it that a restore took
    away the columns it had added (d016, Counts already stored).

    Parameters
    ----------
    tables : Tables
        The run's tables.
    table : TableName
        The table.

    Returns
    -------
    tuple[str, ...]
        The columns' names, in the table's order.
    """
    return tuple(field.name for field in tables._handles[table].schema().fields)


def station_stock_day_rows(
    tables: Tables, local_date: date, *, version: int | None = None
) -> ArrowStream:
    """Return every row of ``station_stock`` of one local day, its lineage included.

    It is the one reader that returns the lineage, since it feeds the check of
    the link of the counts already stored, not dbt: each row is compared with
    the noted version, read by time travel on a handle of its own, so that the
    run's handle stays at the current version (d016, Counts already stored).
    The read is pruned by the day's partition.

    Parameters
    ----------
    tables : Tables
        The run's tables.
    local_date : date
        The local day read.
    version : int | None
        The table's version read; the current one when None.

    Returns
    -------
    ArrowStream
        The rows, in the columns of ``STATION_STOCK_SCHEMA`` that the version
        read has: one before the link lacks ``STATION_KEY_FIELDS``.
    """
    handle = tables._handles["station_stock"]
    if version is not None:
        handle = DeltaTable(
            tables.lakehouse.table_uri(TABLE_PATHS["station_stock"]),
            version=version,
            storage_options=dict(tables.lakehouse.storage_options),
        )
    present = {field.name for field in handle.schema().fields}
    columns = ", ".join(
        field.name for field in STATION_STOCK_SCHEMA.fields if field.name in present
    )
    return (
        QueryBuilder()
        .register("t", handle)
        .execute(f"select {columns} from t where local_date = {_date(local_date)}")
    )


def restore_table(
    tables: Tables, table: TableName, version: int, *, code_version: str
) -> None:
    """Restore the table to ``version``, in one commit that copies no data.

    The restore brings back that version's schema too, so it takes away the
    columns added since; the commit's custom metadata names ``code_version``
    (d016, Counts already stored).

    Parameters
    ----------
    tables : Tables
        The run's tables.
    table : TableName
        The table restored.
    version : int
        The version it returns to.
    code_version : str
        The code version of the script that restores it.
    """
    handle = tables._handles[table]
    handle.restore(
        version,
        commit_properties=CommitProperties(
            custom_metadata={"code_version": code_version}
        ),
    )
    handle.update_incremental()


def _partition_condition(table: TableName, partition: Partition) -> str:
    """Return the SQL condition that selects ``partition`` of ``table``."""
    date_column, _ = DATE_PARTITION[table]
    return " and ".join(
        f"{column} = {_date(partition.day) if column == date_column else _string(value)}"
        for column, value in partition.values
    )


def delete_partitions(
    tables: Tables, table: TableName, partitions: Collection[Partition]
) -> RetentionMetrics:
    """Delete every row of each partition given, in one commit.

    The predicate states partition columns only, so the delete removes whole
    data files and rewrites none.

    Parameters
    ----------
    tables : Tables
        The run's tables.
    table : TableName
        The table the partitions are deleted from.
    partitions : Collection[Partition]
        The partitions deleted; none writes no commit.

    Returns
    -------
    RetentionMetrics
        The partitions deleted and their rows.
    """
    if not partitions:
        return RetentionMetrics(partitions_deleted=0, rows_deleted=0)
    predicate = " or ".join(
        f"({_partition_condition(table, partition)})" for partition in partitions
    )
    handle = tables._handles[table]
    metrics = handle.delete(predicate)
    handle.update_incremental()
    return RetentionMetrics(
        partitions_deleted=len(set(partitions)),
        rows_deleted=metrics["num_deleted_rows"],
    )


def vacuum(tables: Tables, table: TableName, *, retention: timedelta) -> int:
    """Delete the data files ``table`` removed more than ``retention`` ago.

    The files come from the log's tombstones. The retention is passed
    explicitly, and ``deltalake``'s check that it is at least the tombstone
    retention is turned off, since tombstones outlive it by design (d010,
    Vacuum and tombstone retention).

    Parameters
    ----------
    tables : Tables
        The run's tables.
    table : TableName
        The table vacuumed.
    retention : timedelta
        How long a removed file is kept, in whole hours.

    Returns
    -------
    int
        The number of data files deleted.

    Raises
    ------
    ValueError
        If ``retention`` is not a whole number of hours.
    """
    hours, remainder = divmod(retention, timedelta(hours=1))
    if remainder:
        raise ValueError(f"expected a whole number of hours, got {retention!r}")
    handle = tables._handles[table]
    deleted = handle.vacuum(
        retention_hours=hours, dry_run=False, enforce_retention_duration=False
    )
    handle.update_incremental()
    return len(deleted)


def cleanup_log(tables: Tables, table: TableName) -> None:
    """Delete the log files of ``table`` older than the log's retention.

    Parameters
    ----------
    tables : Tables
        The run's tables.
    table : TableName
        The table whose log is cleaned.
    """
    tables._handles[table].cleanup_metadata()
