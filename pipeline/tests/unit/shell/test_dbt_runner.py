"""Tests of how the dbt runner calls dbt and turns its report of a node into a ``NodeResult``."""

from pathlib import Path
from types import SimpleNamespace
from typing import Any

import pytest

from bikesharing.core.verdict import NodeResult
from bikesharing.shell import dbt_runner
from bikesharing.shell.dbt_runner import DbtPaths, _node_result, dbt_build

CAUSE = 'Binder Error: Referenced column "station_id" not found'


def _recording_runner(invocations: list[list[str]]) -> type:
    """Return a stand-in for ``dbtRunner`` that records each invocation's arguments and succeeds."""

    class RecordingRunner:
        def __init__(self, **_: Any) -> None:
            pass

        def invoke(self, args: list[str]) -> SimpleNamespace:
            invocations.append(args)
            result = (
                SimpleNamespace(nodes={})
                if args[0] == "parse"
                else SimpleNamespace(results=[])
            )
            return SimpleNamespace(success=True, exception=None, result=result)

    return RecordingRunner


def test_dbt_build_selects_the_nodes_given_for_a_union_of_selectors(
    monkeypatch: pytest.MonkeyPatch, tmp_path: Path
) -> None:
    invocations: list[list[str]] = []
    monkeypatch.setattr(dbt_runner, "dbtRunner", _recording_runner(invocations))
    paths = DbtPaths(
        project_dir=tmp_path,
        scratch_database=tmp_path / "scratch.duckdb",
        allowed_directory=tmp_path,
        temp_directory=tmp_path / "spill",
        duckdb_memory_limit_mib=64,
    )

    dbt_build(
        paths,
        select="+station_stock capture_volume schema_drift",
        variables={},
        on_node=lambda _: None,
    )

    build = next(args for args in invocations if args[0] == "build")
    assert (
        build[build.index("--select") + 1]
        == "+station_stock capture_volume schema_drift"
    )


def _data_test(status: str, *, failures: int, message: str) -> NodeResult:
    # An empty manifest: the severity is not what these tests check.
    return _node_result(
        SimpleNamespace(nodes={}),
        unique_id="test.bikesharing.DQR1",
        name="DQR1",
        resource_type="test",
        status=status,
        failures=failures,
        message=message,
        duration_s=0.1,
    )


# Verifies d014 R9
def test_node_result_has_no_failures_for_a_test_in_error() -> None:
    # dbt reports 0 failing rows for a test it could not run.
    result = _data_test("error", failures=0, message=CAUSE)

    assert result.failures is None


# Verifies d014 R10
def test_node_result_keeps_dbts_message_for_a_test_in_error() -> None:
    result = _data_test("error", failures=0, message=CAUSE)

    assert result.message == CAUSE


# Verifies d014 R11
def test_node_result_has_no_message_for_a_test_that_passes() -> None:
    result = _data_test("pass", failures=0, message="")

    assert result.message is None
    assert result.failures == 0
