"""Print, as JSON, the dbt variables the pipeline's checks run dbt with.

The variables are those the shell passes to ``dbt build`` (d008, Tests and CI),
over the bronze fixtures and empty Parquet files of the lakehouse's inputs. The
read schema comes from ``bikesharing.core.read_schema``, so that it lives in one
place. DuckDB reads only inside the run's work folder, so the fixtures are copied
there under their bronze keys, as the shell downloads a batch (d008 #9, Bronze
reading).

Usage: ``uv run python scripts/dbt_check_vars.py <work folder>``, from ``pipeline/``.
"""

import json
import shutil
import sys
from pathlib import Path

import duckdb

from bikesharing.core.read_schema import (
    STATION_FIELDS,
    STATION_INFORMATION_COLUMNS,
    STATION_STATUS_COLUMNS,
)
from bikesharing.core.settings import FEEDS, SYSTEMS

FIXTURES = Path(__file__).resolve().parent.parent / "tests" / "fixtures" / "bronze"

# The columns of processed_objects (d008, bikesharing.shell.delta), with no rows:
# dbt needs only their names and types.
PROCESSED_OBJECTS_SQL = """
select
    null::varchar as key,
    null::varchar as system,
    null::varchar as feed,
    null::timestamptz as captured_at,
    null::integer as station_count,
    null::varchar as status,
    null::varchar as run_id,
    null::varchar as code_version
limit 0
"""

# The columns of latest_station_count with no lineage (d016, delta).
LATEST_STATION_COUNT_ALL_SQL = """
select
    null::varchar as system,
    null::varchar as station_id,
    null::integer as num_vehicles_available,
    null::integer as num_docks_available,
    null::boolean as is_renting,
    null::boolean as is_returning,
    null::timestamptz as last_reported,
    null::timestamptz as captured_at
limit 0
"""

# The columns of dim_station that its extracts hold, without the lineage (d016, delta).
DIM_STATION_SQL = """
select
    null::varchar as station_key,
    null::varchar as system,
    null::varchar as station_id,
    null::varchar as name,
    null::double as latitude,
    null::double as longitude,
    null::integer as capacity,
    null::boolean as has_plus_p,
    null::boolean as is_inferred,
    null::timestamptz as valid_from,
    null::timestamptz as valid_to
limit 0
"""

# The columns of station_stock that the relink reads (d016, delta).
STATION_STOCK_SINCE_SQL = """
select
    null::varchar as system,
    null::varchar as station_id,
    null::timestamptz as captured_at,
    null::date as local_date,
    null::varchar as station_key,
    null::boolean as is_from_archive
limit 0
"""

# The columns of station_stock with no lineage (d016, delta).
STATION_STOCK_DAY_SQL = """
select
    null::varchar as system,
    null::varchar as station_id,
    null::timestamptz as captured_at,
    null::date as local_date,
    null::smallint as local_minute,
    null::integer as num_vehicles_available,
    null::integer as num_docks_available,
    null::integer as num_vehicles_disabled,
    null::integer as num_docks_disabled,
    null::boolean as is_installed,
    null::boolean as is_renting,
    null::boolean as is_returning,
    null::timestamptz as last_reported,
    null::timestamptz as last_updated,
    null::varchar as station_key,
    null::boolean as is_from_archive
limit 0
"""

# The columns of fct_system_capture and of dim_date with no lineage (d016, delta).
FCT_SYSTEM_CAPTURE_SQL = """
select
    null::varchar as system,
    null::timestamptz as captured_at,
    null::date as local_date,
    null::smallint as local_minute,
    null::integer as num_stations,
    null::integer as num_stations_frozen,
    null::integer as num_stations_compared,
    null::integer as num_stations_over_capacity,
    null::double as lateness_seconds,
    null::integer as num_vehicles_at_stations,
    null::boolean as has_volume_drop,
    null::boolean as is_from_archive
limit 0
"""
DIM_DATE_DAYS_SQL = """
select
    null::date as local_date,
    null::smallint as year,
    null::smallint as month,
    null::smallint as day,
    null::smallint as iso_weekday,
    null::boolean as is_weekend,
    null::boolean as is_holiday,
    null::smallint as hours_in_day
limit 0
"""

# The columns of fct_daily_fleet with no lineage (d016, delta).
FCT_DAILY_FLEET_ALL_SQL = """
select
    null::varchar as system,
    null::date as local_date,
    null::boolean as is_complete,
    null::integer as estimated_fleet,
    null::timestamptz as peak_use_captured_at,
    null::integer as peak_num_vehicles_in_use
limit 0
"""

# The columns of fct_episode with no lineage (d016, delta).
FCT_EPISODE_SQL = """
select
    null::varchar as system,
    null::varchar as station_id,
    null::varchar as episode_type,
    null::timestamptz as started_at,
    null::varchar as station_key,
    null::date as local_date,
    null::smallint as local_minute,
    null::timestamptz as ended_at,
    null::double as duration_minutes,
    null::boolean as is_start_seen,
    null::boolean as is_duration_minimum,
    null::boolean as is_running
limit 0
"""


def copy_fixtures(work: Path) -> dict[str, dict[str, list[str]]]:
    """Copy the bronze fixtures to ``work`` under their keys and list them per feed and system.

    Parameters
    ----------
    work : Path
        The folder standing in for the run's work folder.

    Returns
    -------
    dict[str, dict[str, list[str]]]
        Per feed and then system, the copied files' paths, sorted.
    """
    bronze_files: dict[str, dict[str, list[str]]] = {}
    for feed in FEEDS:
        for system in SYSTEMS:
            sources = sorted((FIXTURES / "raw" / system / feed).rglob("*.json.gz"))
            copies = []
            for source in sources:
                copy = work / "bronze" / source.relative_to(FIXTURES)
                copy.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(source, copy)
                copies.append(str(copy))
            bronze_files.setdefault(feed, {})[system] = copies
    return bronze_files


def write_empty_parquet(sql: str, path: Path) -> str:
    """Write the result of ``sql``, with no rows, as a Parquet file.

    Parameters
    ----------
    sql : str
        A query that names and types the file's columns.
    path : Path
        The file to write.

    Returns
    -------
    str
        The file's path.
    """
    with duckdb.connect() as con:
        con.sql(sql).write_parquet(str(path))
    return str(path)


def check_vars(work: Path) -> dict[str, object]:
    """Build the dbt variables of the checks inside ``work``.

    Parameters
    ----------
    work : Path
        The folder standing in for the run's work folder.

    Returns
    -------
    dict[str, object]
        The variables of ``bikesharing.shell.dbt_runner``, for both selections.
    """
    return {
        "bronze_files": copy_fixtures(work),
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
        "processed_objects_recent_file": write_empty_parquet(
            PROCESSED_OBJECTS_SQL, work / "processed_objects_recent.parquet"
        ),
        "processed_objects_day_file": write_empty_parquet(
            PROCESSED_OBJECTS_SQL, work / "processed_objects_day.parquet"
        ),
        "latest_station_count_all_file": write_empty_parquet(
            LATEST_STATION_COUNT_ALL_SQL, work / "latest_station_count_all.parquet"
        ),
        "dim_station_current_file": write_empty_parquet(
            DIM_STATION_SQL, work / "dim_station_current.parquet"
        ),
        "dim_station_batch_file": write_empty_parquet(
            DIM_STATION_SQL, work / "dim_station_batch.parquet"
        ),
        "station_stock_since_file": write_empty_parquet(
            STATION_STOCK_SINCE_SQL, work / "station_stock_since.parquet"
        ),
        "station_stock_day_file": write_empty_parquet(
            STATION_STOCK_DAY_SQL, work / "station_stock_day.parquet"
        ),
        "fct_system_capture_day_file": write_empty_parquet(
            FCT_SYSTEM_CAPTURE_SQL, work / "fct_system_capture_day.parquet"
        ),
        "dim_date_days_file": write_empty_parquet(
            DIM_DATE_DAYS_SQL, work / "dim_date_days.parquet"
        ),
        "fct_episode_running_file": write_empty_parquet(
            FCT_EPISODE_SQL, work / "fct_episode_running.parquet"
        ),
        "fct_system_capture_month_file": write_empty_parquet(
            FCT_SYSTEM_CAPTURE_SQL, work / "fct_system_capture_month.parquet"
        ),
        "fct_episode_month_file": write_empty_parquet(
            FCT_EPISODE_SQL, work / "fct_episode_month.parquet"
        ),
        "fct_daily_fleet_all_file": write_empty_parquet(
            FCT_DAILY_FLEET_ALL_SQL, work / "fct_daily_fleet_all.parquet"
        ),
        "episode_max_gap_minutes": 10,
        "run_id": "check",
        "code_version": "check",
    }


if __name__ == "__main__":
    print(json.dumps(check_vars(Path(sys.argv[1]))))
