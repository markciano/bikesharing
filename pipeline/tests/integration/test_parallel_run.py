"""Learning tests of the third-party behaviour the parallel run relies on (d017 R7, R9).

Each pins a guarantee of dbt or of ``pytest-xdist`` that the test fixtures or the
parallel run depend on, so that an upgrade which changes it fails here, with its
cause, and not in a distant test.
"""

import json
import os
from pathlib import Path

import pytest
from dbt.cli.main import dbtRunner, dbtRunnerResult

from bikesharing.core.read_schema import (
    STATION_FIELDS,
    STATION_INFORMATION_COLUMNS,
    STATION_STATUS_COLUMNS,
)
from bikesharing.core.settings import FEEDS, SYSTEMS

DBT_PROJECT = Path(__file__).resolve().parents[2] / "dbt"
DEFAULT_MANIFEST = DBT_PROJECT / "target" / "manifest.json"


def _modification_time(path: Path) -> int | None:
    """Return the file's modification time in ns, ``None`` if it is absent."""
    return path.stat().st_mtime_ns if path.exists() else None


def _parse_variables(tmp_path: Path) -> dict[str, object]:
    """The variables dbt needs to render the project; ``parse`` reads no file."""
    return {
        "bronze_files": {feed: {system: [] for system in SYSTEMS} for feed in FEEDS},
        "read_columns": {
            "station_information": {
                system: dict(columns)
                for system, columns in STATION_INFORMATION_COLUMNS.items()
            },
            "station_status": {
                system: dict(columns)
                for system, columns in STATION_STATUS_COLUMNS.items()
            },
        },
        "station_fields": {
            system: sorted(fields) for system, fields in STATION_FIELDS.items()
        },
        "processed_objects_recent_file": str(tmp_path / "processed.parquet"),
        "latest_station_count_all_file": str(tmp_path / "latest.parquet"),
        "dim_station_current_file": str(tmp_path / "dim_station_current.parquet"),
        "dim_station_batch_file": str(tmp_path / "dim_station.parquet"),
        "station_stock_since_file": str(tmp_path / "station_stock_since.parquet"),
        "processed_objects_day_file": str(tmp_path / "processed_day.parquet"),
        "station_stock_day_file": str(tmp_path / "station_stock_day.parquet"),
        "fct_system_capture_day_file": str(tmp_path / "captures_day.parquet"),
        "dim_date_days_file": str(tmp_path / "dates.parquet"),
        "fct_episode_running_file": str(tmp_path / "episodes.parquet"),
        "fct_system_capture_month_file": str(tmp_path / "captures_month.parquet"),
        "fct_episode_month_file": str(tmp_path / "episodes_month.parquet"),
        "fct_daily_fleet_all_file": str(tmp_path / "daily_fleet.parquet"),
        "run_id": "test",
        "code_version": "test",
    }


def _set_profile_environment(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    """Set what the profile reads when dbt parses the project; the values are unused."""
    monkeypatch.setenv("BIKESHARING_SCRATCH_DATABASE", str(tmp_path / "scratch.duckdb"))
    monkeypatch.setenv("BIKESHARING_ALLOWED_DIRECTORY", str(tmp_path))
    monkeypatch.setenv("BIKESHARING_TEMP_DIRECTORY", str(tmp_path / "spill"))
    monkeypatch.setenv("BIKESHARING_MEMORY_LIMIT", "256MiB")


def _parse(tmp_path: Path) -> dbtRunnerResult:
    """Run ``dbt parse`` over the pipeline's project, as the pipeline invokes dbt."""
    return dbtRunner().invoke(
        [
            "parse",
            "--project-dir",
            str(DBT_PROJECT),
            "--profiles-dir",
            str(DBT_PROJECT),
            "--vars",
            json.dumps(_parse_variables(tmp_path)),
        ]
    )


# Verifies d017 R7
def test_dbt_writes_its_manifest_and_log_under_the_variables_folders(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    _set_profile_environment(tmp_path, monkeypatch)
    target = Path(os.environ["DBT_TARGET_PATH"])
    logs = Path(os.environ["DBT_LOG_PATH"])
    default_before = _modification_time(DEFAULT_MANIFEST)

    result = _parse(tmp_path)

    assert result.exception is None
    assert (target / "manifest.json").is_file()
    assert (logs / "dbt.log").is_file()
    assert _modification_time(DEFAULT_MANIFEST) == default_before


# Verifies d017 R7
def test_dbt_looks_for_its_packages_in_the_variables_folder(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    _set_profile_environment(tmp_path, monkeypatch)
    empty = tmp_path / "packages"
    empty.mkdir()
    monkeypatch.setenv("DBT_PACKAGES_INSTALL_PATH", str(empty))

    result = _parse(tmp_path)

    # The installed packages in `dbt_packages/` would let the parse succeed, so the
    # failure shows that dbt read the variable's folder instead.
    assert result.exception is not None
    assert "dbt deps" in str(result.exception)


# Verifies d017 R9
def test_a_test_that_ends_its_worker_is_reported_as_failed(
    pytester: pytest.Pytester,
) -> None:
    pytester.makepyfile(
        """
        import os


        def test_ends_its_own_process():
            os._exit(1)
        """
    )

    result = pytester.runpytest_subprocess("-n", "1")

    result.assert_outcomes(failed=1)
    assert result.ret != 0
