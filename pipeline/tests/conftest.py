"""Fixtures shared by every test level: a local bronze folder and a local Delta path."""

import shutil
from pathlib import Path

import pytest

FIXTURES = Path(__file__).parent / "fixtures"

# Lets a learning test run a suite of its own in a subprocess (d017, Parallel run).
pytest_plugins = ["pytester"]


@pytest.fixture(autouse=True)
def dbt_folders(
    monkeypatch: pytest.MonkeyPatch, tmp_path_factory: pytest.TempPathFactory
) -> None:
    """Give the test its own dbt ``target/`` and ``logs/`` folders.

    dbt writes both under ``pipeline/dbt/`` by default, so tests that run dbt
    would share them; with one pair per test, no two tests do, in one worker or
    in several (d017, dbt folders per test).
    """
    folder = tmp_path_factory.mktemp("dbt")
    monkeypatch.setenv("DBT_TARGET_PATH", str(folder / "target"))
    monkeypatch.setenv("DBT_LOG_PATH", str(folder / "logs"))


@pytest.fixture
def bronze_folder(tmp_path: Path) -> Path:
    """A copy of the bronze fixtures, with each object under its bucket key.

    The copy lies in the test's own folder, so that a test may sandbox DuckDB to
    it and change it without touching the repository's fixtures.

    Returns
    -------
    Path
        The folder standing in for the bronze bucket; each object is at
        ``raw/<system>/station_status/<local date>/<instant>.json.gz``.
    """
    folder = tmp_path / "bronze"
    shutil.copytree(FIXTURES / "bronze" / "raw", folder / "raw")
    return folder


@pytest.fixture
def delta_path(tmp_path: Path) -> Path:
    """A local folder standing in for the lakehouse, not yet created.

    Returns
    -------
    Path
        The folder under which the tests' Delta tables are written.
    """
    return tmp_path / "lakehouse"
