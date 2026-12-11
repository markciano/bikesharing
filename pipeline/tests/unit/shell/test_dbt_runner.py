"""Tests of how the dbt runner turns dbt's report of a node into a ``NodeResult``."""

from types import SimpleNamespace

from bikesharing.core.verdict import NodeResult
from bikesharing.shell.dbt_runner import _node_result

CAUSE = 'Binder Error: Referenced column "station_id" not found'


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
