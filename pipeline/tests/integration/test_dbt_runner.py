"""Integration tests of ``dbt build`` in process, over the bronze fixtures."""

import gzip
import json
import shutil
from dataclasses import replace
from datetime import date
from pathlib import Path
from typing import Any

import duckdb
import pytest

from bikesharing.core.read_schema import (
    STATION_FIELDS,
    STATION_INFORMATION_COLUMNS,
    STATION_STATUS_COLUMNS,
)
from bikesharing.core.settings import FEEDS, SYSTEMS
from bikesharing.core.verdict import NodeResult, judge_batch
from bikesharing.shell.dbt_runner import (
    DbtInvocationError,
    DbtPaths,
    dbt_build,
    dbt_compile,
)
from bikesharing.shell.duckdb_session import connect, station_stock_local_dates

DBT_PROJECT = Path(__file__).resolve().parents[2] / "dbt"

PROCESSED_OBJECTS_COLUMNS = {
    "key": "varchar",
    "system": "varchar",
    "feed": "varchar",
    "captured_at": "timestamptz",
    "station_count": "integer",
    "status": "varchar",
    "run_id": "varchar",
    "code_version": "varchar",
}

LATEST_STATION_COUNT_ALL_COLUMNS = {
    "system": "varchar",
    "station_id": "varchar",
    "num_vehicles_available": "integer",
    "num_docks_available": "integer",
    "is_renting": "boolean",
    "is_returning": "boolean",
    "last_reported": "timestamptz",
    "captured_at": "timestamptz",
}

# The columns of both extracts of dim_station.
DIM_STATION_COLUMNS = {
    "station_key": "varchar",
    "system": "varchar",
    "station_id": "varchar",
    "name": "varchar",
    "latitude": "double",
    "longitude": "double",
    "capacity": "integer",
    "has_plus_p": "boolean",
    "is_inferred": "boolean",
    "valid_from": "timestamptz",
    "valid_to": "timestamptz",
}

STATION_STOCK_SINCE_COLUMNS = {
    "system": "varchar",
    "station_id": "varchar",
    "captured_at": "timestamptz",
    "local_date": "date",
    "station_key": "varchar",
    "is_from_archive": "boolean",
}

STATION_STOCK_DAY_COLUMNS = {
    "system": "varchar",
    "station_id": "varchar",
    "captured_at": "timestamptz",
    "local_date": "date",
    "local_minute": "smallint",
    "num_vehicles_available": "integer",
    "num_docks_available": "integer",
    "num_vehicles_disabled": "integer",
    "num_docks_disabled": "integer",
    "is_installed": "boolean",
    "is_renting": "boolean",
    "is_returning": "boolean",
    "last_reported": "timestamptz",
    "last_updated": "timestamptz",
    "station_key": "varchar",
    "is_from_archive": "boolean",
}

# The columns of both extracts of fct_system_capture.
FCT_SYSTEM_CAPTURE_COLUMNS = {
    "system": "varchar",
    "captured_at": "timestamptz",
    "local_date": "date",
    "local_minute": "smallint",
    "num_stations": "integer",
    "num_stations_frozen": "integer",
    "num_stations_compared": "integer",
    "num_stations_over_capacity": "integer",
    "lateness_seconds": "double",
    "num_vehicles_at_stations": "integer",
    "has_volume_drop": "boolean",
    "is_from_archive": "boolean",
}

DIM_DATE_DAYS_COLUMNS = {
    "local_date": "date",
    "year": "smallint",
    "month": "smallint",
    "day": "smallint",
    "iso_weekday": "smallint",
    "is_weekend": "boolean",
    "is_holiday": "boolean",
    "hours_in_day": "smallint",
}

FCT_DAILY_FLEET_ALL_COLUMNS = {
    "system": "varchar",
    "local_date": "date",
    "is_complete": "boolean",
    "estimated_fleet": "integer",
    "peak_use_captured_at": "timestamptz",
    "peak_num_vehicles_in_use": "integer",
}

# The columns of both extracts of fct_episode.
FCT_EPISODE_COLUMNS = {
    "system": "varchar",
    "station_id": "varchar",
    "episode_type": "varchar",
    "started_at": "timestamptz",
    "station_key": "varchar",
    "local_date": "date",
    "local_minute": "smallint",
    "ended_at": "timestamptz",
    "duration_minutes": "double",
    "is_start_seen": "boolean",
    "is_duration_minimum": "boolean",
    "is_running": "boolean",
}

# Silver's folder and the seed its station dimension reads, which is no model of it.
SILVER = "silver plus_p_list"

SILVER_NODES = {
    "plus_p_list",
    "stg_ambici__station_status",
    "stg_bicing__station_status",
    "stg_ambici__station_information",
    "stg_bicing__station_information",
    "dim_date",
    "dim_time_of_day",
    "dim_system",
    "dim_station",
    "station_stock",
    "station_stock_relink",
    "capture_volume",
    "schema_drift",
    "DQR1",
    "DQR7",
    "DQR8",
    "DQR9",
    "DQR11",
    "DQR12",
    "DQR13",
    "DQR15",
    "DQR21",
    "DQR22",
    "DQR23",
}


def write_empty_parquet(path: Path, columns: dict[str, str]) -> str:
    """Write a Parquet file with the given columns and no rows; return its path."""
    select = ", ".join(f"null::{type_} as {name}" for name, type_ in columns.items())
    duckdb.connect().sql(f"select {select} limit 0").write_parquet(str(path))
    return str(path)


@pytest.fixture
def paths(tmp_path: Path) -> DbtPaths:
    """The run's paths: the work folder is the test's own folder."""
    return DbtPaths(
        project_dir=DBT_PROJECT,
        scratch_database=tmp_path / "scratch.duckdb",
        allowed_directory=tmp_path,
        temp_directory=tmp_path / "spill",
        duckdb_memory_limit_mib=256,
    )


@pytest.fixture
def batch_variables(tmp_path: Path, bronze_folder: Path) -> dict[str, Any]:
    """The variables of every layer, with bronze's files being every fixture.

    dbt parses the whole project, so each call passes them all (d008, ``dbt_runner``).
    """
    return {
        "bronze_files": {
            feed: {
                system: sorted(
                    str(file)
                    for file in (bronze_folder / "raw" / system / feed).rglob(
                        "*.json.gz"
                    )
                )
                for system in SYSTEMS
            }
            for feed in FEEDS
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
        "processed_objects_recent_file": write_empty_parquet(
            tmp_path / "processed_objects_recent.parquet",
            PROCESSED_OBJECTS_COLUMNS,
        ),
        "processed_objects_day_file": write_empty_parquet(
            tmp_path / "processed_objects_day.parquet", PROCESSED_OBJECTS_COLUMNS
        ),
        "latest_station_count_all_file": write_empty_parquet(
            tmp_path / "latest_station_count_all.parquet",
            LATEST_STATION_COUNT_ALL_COLUMNS,
        ),
        "dim_station_current_file": write_empty_parquet(
            tmp_path / "dim_station_current.parquet", DIM_STATION_COLUMNS
        ),
        "dim_station_batch_file": write_empty_parquet(
            tmp_path / "dim_station_batch.parquet", DIM_STATION_COLUMNS
        ),
        "station_stock_since_file": write_empty_parquet(
            tmp_path / "station_stock_since.parquet", STATION_STOCK_SINCE_COLUMNS
        ),
        "station_stock_day_file": write_empty_parquet(
            tmp_path / "station_stock_day.parquet", STATION_STOCK_DAY_COLUMNS
        ),
        "fct_system_capture_day_file": write_empty_parquet(
            tmp_path / "fct_system_capture_day.parquet", FCT_SYSTEM_CAPTURE_COLUMNS
        ),
        "dim_date_days_file": write_empty_parquet(
            tmp_path / "dim_date_days.parquet", DIM_DATE_DAYS_COLUMNS
        ),
        "fct_episode_running_file": write_empty_parquet(
            tmp_path / "fct_episode_running.parquet", FCT_EPISODE_COLUMNS
        ),
        "fct_system_capture_month_file": write_empty_parquet(
            tmp_path / "fct_system_capture_month.parquet", FCT_SYSTEM_CAPTURE_COLUMNS
        ),
        "fct_episode_month_file": write_empty_parquet(
            tmp_path / "fct_episode_month.parquet", FCT_EPISODE_COLUMNS
        ),
        "fct_daily_fleet_all_file": write_empty_parquet(
            tmp_path / "fct_daily_fleet_all.parquet", FCT_DAILY_FLEET_ALL_COLUMNS
        ),
        "episode_max_gap_minutes": 10,
        "run_id": "test",
        "code_version": "test",
    }


def by_name(results: list[NodeResult]) -> dict[str, NodeResult]:
    """Index the nodes of a build by name."""
    return {result.name: result for result in results}


# Verifies d008 R8
def test_dbt_build_returns_each_node_with_its_status(
    paths: DbtPaths, batch_variables: dict[str, Any]
) -> None:
    reported: list[NodeResult] = []

    results = dbt_build(
        paths, select=SILVER, variables=batch_variables, on_node=reported.append
    )

    nodes = by_name(results)
    assert set(nodes) == SILVER_NODES
    # The fixtures' objects lack a declared field or carry an extra one: DQR11 warns.
    assert nodes["DQR11"].status == "warn"
    assert nodes["DQR11"].severity == "warn"
    assert {r.status for r in results if r.name != "DQR11"} == {"success", "pass"}
    assert nodes["station_stock"].resource_type == "model"
    assert nodes["station_stock"].severity is None
    assert nodes["station_stock"].failures is None
    assert nodes["DQR1"].resource_type == "test"
    assert nodes["DQR1"].severity == "error"
    assert nodes["DQR1"].failures == 0
    assert nodes["DQR12"].severity == "warn"
    assert all(result.duration_s >= 0 for result in results)
    assert sorted(reported, key=lambda r: r.unique_id) == sorted(
        results, key=lambda r: r.unique_id
    )
    assert judge_batch(results).commit


def test_dbt_build_runs_only_the_tests_whose_parents_are_all_selected(
    paths: DbtPaths, batch_variables: dict[str, Any]
) -> None:
    results = dbt_build(
        paths, select="+dim_station", variables=batch_variables, on_node=lambda _: None
    )

    nodes = by_name(results)
    # DQR13 also reads station_stock, which this selection does not build.
    assert "DQR13" not in nodes
    assert "DQR15" in nodes
    assert judge_batch(results).commit


def duplicate_first_station(object_file: Path) -> None:
    """Rewrite a bronze object so that its first station is listed twice."""
    body = json.loads(gzip.decompress(object_file.read_bytes()))
    stations = body["data"]["stations"]
    stations.append(stations[0])
    object_file.write_bytes(gzip.compress(json.dumps(body).encode()))


# Verifies d008 R8
def test_dbt_build_ends_a_failing_data_test_in_fail_and_runs_the_others(
    paths: DbtPaths, batch_variables: dict[str, Any]
) -> None:
    duplicate_first_station(
        Path(batch_variables["bronze_files"]["station_status"]["ambici"][0])
    )

    results = dbt_build(
        paths, select=SILVER, variables=batch_variables, on_node=lambda _: None
    )

    nodes = by_name(results)
    assert set(nodes) == SILVER_NODES
    assert nodes["DQR1"].status == "fail"
    assert nodes["DQR1"].failures is not None
    assert nodes["DQR1"].failures > 0
    assert nodes["capture_volume"].status == "success"
    assert nodes["DQR13"].status == "pass"
    assert not judge_batch(results).commit


def test_dbt_build_raises_on_a_parse_error(
    tmp_path: Path, paths: DbtPaths, batch_variables: dict[str, Any]
) -> None:
    project = tmp_path / "broken_project"
    shutil.copytree(
        DBT_PROJECT, project, ignore=shutil.ignore_patterns("target", "logs")
    )
    (project / "models" / "silver" / "broken.sql").write_text(
        "select * from {{ ref('does_not_exist') }}\n"
    )
    broken = DbtPaths(
        project_dir=project,
        scratch_database=paths.scratch_database,
        allowed_directory=paths.allowed_directory,
        temp_directory=paths.temp_directory,
        duckdb_memory_limit_mib=paths.duckdb_memory_limit_mib,
    )

    with pytest.raises(DbtInvocationError):
        dbt_build(
            broken, select=SILVER, variables=batch_variables, on_node=lambda _: None
        )


def test_dbt_build_reads_an_empty_file_as_a_system_with_no_object(
    tmp_path: Path, paths: DbtPaths, batch_variables: dict[str, Any]
) -> None:
    # DuckDB reads no empty list of files, so the shell passes, for a system with
    # no object in the batch, one empty file of the work folder.
    empty = tmp_path / "empty.json"
    empty.touch()
    batch_variables["bronze_files"]["station_status"]["ambici"] = [str(empty)]

    results = dbt_build(
        paths, select=SILVER, variables=batch_variables, on_node=lambda _: None
    )

    nodes = by_name(results)
    assert nodes["stg_ambici__station_status"].status == "success"
    assert nodes["station_stock"].status == "success"
    assert judge_batch(results).commit


def test_dbt_build_leaves_the_scratch_database_openable_by_connect(
    paths: DbtPaths, batch_variables: dict[str, Any]
) -> None:
    dbt_build(paths, select=SILVER, variables=batch_variables, on_node=lambda _: None)

    con = connect(
        paths.scratch_database,
        allowed_directories=[paths.allowed_directory],
        temp_directory=paths.temp_directory,
        duckdb_memory_limit_mib=paths.duckdb_memory_limit_mib,
    )

    assert station_stock_local_dates(con) == frozenset(
        {date(2026, 10, 19), date(2026, 10, 22)}
    )


def test_dbt_build_runs_two_batches_in_one_process(
    paths: DbtPaths, batch_variables: dict[str, Any]
) -> None:
    for _ in range(2):
        results = dbt_build(
            paths, select=SILVER, variables=batch_variables, on_node=lambda _: None
        )

        assert judge_batch(results).commit


def test_dbt_build_builds_gold_with_the_variables_of_every_layer(
    paths: DbtPaths, batch_variables: dict[str, Any]
) -> None:
    results = dbt_build(
        paths,
        # fct_system_capture and latest_station_count read models of silver, which
        # are built with them.
        select=(
            "+fct_system_capture latest_station_count published_station_count "
            "fct_daily_fleet fct_episode latest_fleet_use"
        ),
        variables=batch_variables,
        on_node=lambda _: None,
    )

    nodes = by_name(results)
    assert nodes["latest_station_count"].status == "success"
    assert nodes["DQR20"].status == "pass"
    assert nodes["published_station_count"].status == "success"
    assert nodes["fct_system_capture"].status == "success"
    assert nodes["DQR16"].status == "pass"
    assert nodes["fct_daily_fleet"].status == "success"
    assert nodes["DQR17"].status == "pass"
    assert nodes["fct_episode"].status == "success"
    assert nodes["DQR18"].status == "pass"
    assert nodes["latest_fleet_use"].status == "success"
    assert judge_batch(results).commit


def with_an_analysis(paths: DbtPaths, folder: Path, name: str, sql: str) -> DbtPaths:
    """Return the paths of a copy of the dbt project, in folder, with one more analysis."""
    project = folder / "project_with_an_analysis"
    shutil.copytree(
        DBT_PROJECT, project, ignore=shutil.ignore_patterns("target", "logs")
    )
    analyses = project / "analyses"
    analyses.mkdir(exist_ok=True)
    (analyses / f"{name}.sql").write_text(sql)
    return replace(paths, project_dir=project)


def test_dbt_compile_returns_sql_that_runs_on_the_views_dbt_build_left(
    tmp_path: Path, paths: DbtPaths, batch_variables: dict[str, Any]
) -> None:
    project = with_an_analysis(
        paths,
        tmp_path,
        "fleet_rows",
        "select '{{ var(\"run_id\") }}' as run_id, count(*) as num_rows\n"
        "from {{ ref('latest_fleet_use') }}\n",
    )
    dbt_build(
        project,
        select="latest_fleet_use",
        variables=batch_variables,
        on_node=lambda _: None,
    )

    compiled = dbt_compile(project, select="fleet_rows", variables=batch_variables)

    assert set(compiled) == {"fleet_rows"}
    con = connect(
        paths.scratch_database,
        allowed_directories=[paths.allowed_directory],
        temp_directory=paths.temp_directory,
        duckdb_memory_limit_mib=paths.duckdb_memory_limit_mib,
    )
    assert con.execute(compiled["fleet_rows"]).fetchall() == [("test", 0)]


def test_dbt_compile_returns_only_the_selected_nodes_without_their_tests(
    paths: DbtPaths, batch_variables: dict[str, Any]
) -> None:
    compiled = dbt_compile(
        paths, select="fct_daily_fleet fct_episode", variables=batch_variables
    )

    assert set(compiled) == {"fct_daily_fleet", "fct_episode"}


@pytest.mark.parametrize(
    "sql",
    [
        pytest.param("select * from {{ ref('does_not_exist') }}\n", id="parse"),
        pytest.param(
            "{% if execute %}{{ exceptions.raise_compiler_error('no') }}{% endif %}\n",
            id="compile",
        ),
    ],
)
def test_dbt_compile_raises_if_dbt_fails(
    tmp_path: Path, paths: DbtPaths, batch_variables: dict[str, Any], sql: str
) -> None:
    broken = with_an_analysis(paths, tmp_path, "broken", sql)

    with pytest.raises(DbtInvocationError):
        dbt_compile(broken, select="broken", variables=batch_variables)
