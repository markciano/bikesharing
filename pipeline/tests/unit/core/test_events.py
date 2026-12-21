"""Tests for the run's events, their redaction and the log object's key."""

import json
from datetime import UTC, date, datetime, timedelta, timezone
from typing import Literal

import pytest

from bikesharing.core import events
from bikesharing.core.batching import Batch
from bikesharing.core.delta_maintenance import CompactionMetrics, RetentionMetrics
from bikesharing.core.discovery import BronzeObject
from bikesharing.core.events import Event, RunContext, SystemDiscovery
from bikesharing.core.published_file import Violation
from bikesharing.core.verdict import NodeResult

TS = datetime(2026, 11, 19, 8, 30, 15, 123456, tzinfo=UTC)
CONTEXT = RunContext(run_id="0193a1b2-c3d4-7e5f-8a9b-0c1d2e3f4a5b", version="abc1234")
COMMON_FIELDS = ["ts", "level", "component", "version", "run_id", "event"]
HEARTBEAT_URL = "https://hc-ping.com/5f1c9d1e-2b3a-4c5d-8e7f-001122334455"
MAX_ERROR_CHARS = 100


def _json_line(event: Event, secrets: list[str] | None = None) -> str:
    return events.to_json_line(
        event, CONTEXT, secrets or [], max_error_chars=MAX_ERROR_CHARS
    )


def _line(event: Event, secrets: list[str] | None = None) -> dict[str, object]:
    return json.loads(_json_line(event, secrets))


def _failed_batch(error: str) -> Event:
    return events.batch_failed(
        TS,
        batch=1,
        feed="station_status",
        reason="exception",
        error_type="HTTPError",
        error=error,
    )


def _bronze(second: int) -> BronzeObject:
    captured_at = datetime(2026, 11, 19, 8, 0, second, tzinfo=UTC)
    return BronzeObject(
        key=f"bicing/station_status/{second}.json",
        system="bicing",
        feed="station_status",
        captured_at=captured_at,
    )


def test_to_json_line_writes_common_fields_first_in_adr_order() -> None:
    event = events.batch_committed(TS, batch=2, rows_inserted=1500, objects=3)

    record = _line(event)

    assert list(record)[:6] == COMMON_FIELDS
    assert list(record)[6:] == ["batch", "rows_inserted", "objects"]


def test_to_json_line_fills_common_fields_from_context() -> None:
    record = _line(events.stage_drained(TS, end_instant=TS))

    assert record["ts"] == "2026-11-19T08:30:15.123Z"
    assert record["level"] == "warn"
    assert record["component"] == "pipeline"
    assert record["version"] == CONTEXT.version
    assert record["run_id"] == CONTEXT.run_id
    assert record["event"] == "stage_drained"


def test_to_json_line_converts_instants_to_utc_with_milliseconds() -> None:
    madrid = timezone(timedelta(hours=1))
    ts = datetime(2026, 11, 19, 9, 30, 15, 0, tzinfo=madrid)

    record = _line(
        events.file_built(ts, table="latest_station_count", rows=10, data_instant=ts)
    )

    assert record["ts"] == "2026-11-19T08:30:15.000Z"
    assert record["data_instant"] == "2026-11-19T08:30:15.000Z"


def test_to_json_line_rejects_an_instant_without_time_zone() -> None:
    event = events.stage_drained(datetime(2026, 11, 19), end_instant=TS)

    with pytest.raises(ValueError, match="time zone"):
        _json_line(event)


def test_run_started_holds_its_own_fields() -> None:
    record = _line(events.run_started(TS, end_instant=None, excluded_objects=4))

    assert record["level"] == "info"
    assert record["end_instant"] is None
    assert record["excluded_objects"] == 4


def test_objects_discovered_holds_its_feed_and_each_systems_counts() -> None:
    event = events.objects_discovered(
        TS,
        feed="station_information",
        systems={
            "ambici": SystemDiscovery(listed=10, pending=2, full_sweep=False),
            "bicing": SystemDiscovery(listed=20, pending=0, full_sweep=True),
        },
    )

    record = _line(event)

    assert record["level"] == "info"
    assert list(record)[6:] == ["feed", "ambici", "bicing"]
    assert record["feed"] == "station_information"
    assert record["ambici"] == {"listed": 10, "pending": 2, "full_sweep": False}
    assert record["bicing"] == {"listed": 20, "pending": 0, "full_sweep": True}


def test_batch_started_holds_its_feed_size_and_capture_range() -> None:
    batch = Batch(
        number=3, feed="station_status", objects=(_bronze(1), _bronze(5), _bronze(9))
    )

    record = _line(events.batch_started(TS, batch=batch))

    assert record["level"] == "info"
    assert list(record)[6:] == [
        "batch",
        "feed",
        "objects",
        "first_capture",
        "last_capture",
    ]
    assert record["batch"] == 3
    assert record["feed"] == "station_status"
    assert record["objects"] == 3
    assert record["first_capture"] == "2026-11-19T08:00:01.000Z"
    assert record["last_capture"] == "2026-11-19T08:00:09.000Z"


# Verifies d014 R15
# Verifies d014 R30
def test_node_finished_holds_the_nodes_run_without_row_counts() -> None:
    result = NodeResult(
        unique_id="test.bikesharing.DQR3",
        name="DQR3",
        resource_type="test",
        status="warn",
        severity="warn",
        failures=7,
        message=None,
        duration_s=0.42,
    )

    record = _line(events.node_finished(TS, result=result))

    assert record["level"] == "info"
    assert list(record)[6:] == ["node", "status", "duration_s", "error"]
    assert record["node"] == "test.bikesharing.DQR3"
    assert record["status"] == "warn"
    assert record["duration_s"] == 0.42
    assert record["error"] is None


# Verifies d014 R29
def test_node_finished_holds_dbts_message_of_a_node_in_error() -> None:
    result = NodeResult(
        unique_id="model.bikesharing.station_stock",
        name="station_stock",
        resource_type="model",
        status="error",
        severity=None,
        failures=None,
        message="Constraint Error: NOT NULL constraint failed",
        duration_s=0.42,
    )

    record = _line(events.node_finished(TS, result=result))

    assert record["error"] == "Constraint Error: NOT NULL constraint failed"


@pytest.mark.parametrize(
    ("status", "level"),
    [("pass", "info"), ("warn", "warn"), ("fail", "error"), ("error", "error")],
)
def test_rule_checked_takes_its_level_from_its_status(status: str, level: str) -> None:
    event = events.rule_checked(
        TS,
        rule="DQR5",
        severity="error",
        status=status,  # type: ignore[arg-type]
        failures=0,
        error=None,
    )

    record = _line(event)

    assert record["level"] == level
    assert list(record)[6:] == [
        "rule",
        "rule_severity",
        "status",
        "failures",
        "error",
    ]
    assert record["rule"] == "DQR5"
    assert record["rule_severity"] == "error"
    assert "severity" not in record
    assert record["status"] == status
    assert record["failures"] == 0
    assert record["error"] is None


# Verifies d014 R1
def test_table_merged_holds_its_table_and_the_rows_added() -> None:
    record = _line(events.table_merged(TS, table="station_stock", rows=0))

    assert record["level"] == "info"
    assert record["event"] == "table_merged"
    assert list(record)[6:] == ["table", "rows"]
    assert record["table"] == "station_stock"
    assert record["rows"] == 0


# Verifies d014 R1
def test_file_built_holds_its_table_rows_and_data_instant() -> None:
    event = events.file_built(
        TS, table="latest_station_count", rows=10, data_instant=TS
    )

    record = _line(event)

    assert record["level"] == "info"
    assert list(record)[6:] == ["table", "rows", "data_instant"]
    assert record["table"] == "latest_station_count"
    assert record["rows"] == 10
    assert record["data_instant"] == "2026-11-19T08:30:15.123Z"


def test_volume_not_evaluated_holds_its_own_fields() -> None:
    event = events.volume_not_evaluated(
        TS, system="ambici", captured_at=TS, captures_in_window=12
    )

    record = _line(event)

    assert record["level"] == "info"
    assert record["system"] == "ambici"
    assert record["captured_at"] == "2026-11-19T08:30:15.123Z"
    assert record["captures_in_window"] == 12


def test_schema_drift_field_is_a_warning() -> None:
    event = events.schema_drift_field(
        TS, system="bicing", field="vehicle_types", change="added"
    )

    record = _line(event)

    assert record["level"] == "warn"
    assert record["system"] == "bicing"
    assert record["field"] == "vehicle_types"
    assert record["change"] == "added"


def test_fixed_table_written_holds_its_table_rows_and_duration() -> None:
    record = _line(
        events.fixed_table_written(TS, table="station_stock", rows=5, duration_s=0.8)
    )

    assert record["level"] == "info"
    assert record["event"] == "fixed_table_written"
    assert list(record)[6:] == ["table", "rows", "duration_s"]
    assert record["table"] == "station_stock"
    assert record["rows"] == 5


def test_fixed_table_failed_is_an_error_with_its_table_and_exception() -> None:
    record = _line(
        events.fixed_table_failed(
            TS, table="station_stock", error_type="CommitFailedError", error="conflict"
        )
    )

    assert record["level"] == "error"
    assert record["event"] == "fixed_table_failed"
    assert list(record)[6:] == ["table", "error_type", "error"]
    assert record["error_type"] == "CommitFailedError"
    assert record["error"] == "conflict"


def test_gold_day_computed_holds_its_table_system_day_and_rows() -> None:
    record = _line(
        events.gold_day_computed(
            TS,
            table="fct_episode",
            system="bicing",
            local_date=date(2026, 3, 29),
            rows=12,
            duration_s=1.5,
        )
    )

    assert record["level"] == "info"
    assert record["event"] == "gold_day_computed"
    assert list(record)[6:] == ["table", "system", "local_date", "rows", "duration_s"]
    assert record["local_date"] == "2026-03-29"
    assert record["rows"] == 12


@pytest.mark.parametrize(
    ("status", "level"), [("retrying", "warn"), ("given_up", "error")]
)
def test_gold_day_failed_takes_its_level_from_its_status(
    status: Literal["retrying", "given_up"], level: str
) -> None:
    record = _line(
        events.gold_day_failed(
            TS,
            table="fct_daily_fleet",
            system="ambici",
            local_date=date(2026, 3, 29),
            status=status,
            error_type="IOException",
            error="disk full",
        )
    )

    assert record["level"] == level
    assert record["event"] == "gold_day_failed"
    assert list(record)[6:] == [
        "table",
        "system",
        "local_date",
        "status",
        "error_type",
        "error",
    ]
    assert record["local_date"] == "2026-03-29"
    assert record["status"] == status


def test_batch_failed_is_an_error_with_its_feed_and_reason() -> None:
    event = events.batch_failed(
        TS,
        batch=1,
        feed="station_information",
        reason="exception",
        error_type="IOException",
        error="disk full",
    )

    record = _line(event)

    assert record["level"] == "error"
    assert list(record)[6:] == ["batch", "feed", "reason", "error_type", "error"]
    assert record["feed"] == "station_information"
    assert record["reason"] == "exception"
    assert record["error_type"] == "IOException"
    assert record["error"] == "disk full"


def test_table_compacted_holds_its_table_counts_and_duration() -> None:
    metrics = CompactionMetrics(partitions=2, files_removed=12, files_added=2)

    record = _line(
        events.table_compacted(
            TS, table="processed_objects", metrics=metrics, duration_s=1.5
        )
    )

    assert record["level"] == "info"
    assert record["event"] == "table_compacted"
    assert list(record)[6:] == [
        "table",
        "partitions",
        "files_removed",
        "files_added",
        "duration_s",
    ]
    assert list(record.values())[6:] == ["processed_objects", 2, 12, 2, 1.5]


def test_retention_applied_holds_its_counts_when_it_deletes_nothing() -> None:
    metrics = RetentionMetrics(partitions_deleted=0, rows_deleted=0)

    record = _line(
        events.retention_applied(
            TS, table="station_stock", metrics=metrics, duration_s=0.25
        )
    )

    assert record["level"] == "info"
    assert record["event"] == "retention_applied"
    assert list(record)[6:] == [
        "table",
        "partitions_deleted",
        "rows_deleted",
        "duration_s",
    ]
    assert list(record.values())[6:] == ["station_stock", 0, 0, 0.25]


def test_table_vacuumed_holds_the_files_it_deleted() -> None:
    record = _line(
        events.table_vacuumed(
            TS, table="station_stock", files_deleted=96, duration_s=3.0
        )
    )

    assert record["level"] == "info"
    assert record["event"] == "table_vacuumed"
    assert list(record)[6:] == ["table", "files_deleted", "duration_s"]
    assert list(record.values())[6:] == ["station_stock", 96, 3.0]


def test_log_cleaned_holds_its_table_and_duration() -> None:
    record = _line(events.log_cleaned(TS, table="station_stock", duration_s=0.75))

    assert record["level"] == "info"
    assert record["event"] == "log_cleaned"
    assert list(record)[6:] == ["table", "duration_s"]
    assert list(record.values())[6:] == ["station_stock", 0.75]


def test_maintenance_failed_is_a_warning_with_its_task_and_error() -> None:
    record = _line(
        events.maintenance_failed(
            TS,
            table="station_stock",
            task="vacuum",
            error_type="OSError",
            error="access denied",
        )
    )

    assert record["level"] == "warn"
    assert record["event"] == "maintenance_failed"
    assert list(record)[6:] == ["table", "task", "error_type", "error"]
    assert list(record.values())[6:] == [
        "station_stock",
        "vacuum",
        "OSError",
        "access denied",
    ]


def test_file_invalid_holds_each_violation_with_its_path() -> None:
    violations = [
        Violation(path="/stations/0/station_id", message="1 is not of type 'string'"),
        Violation(path="", message="'data_instant' is a required property"),
    ]

    record = _line(events.file_invalid(TS, violations=violations))

    assert record["level"] == "error"
    assert record["violations"] == [
        {"path": "/stations/0/station_id", "message": "1 is not of type 'string'"},
        {"path": "", "message": "'data_instant' is a required property"},
    ]


def test_page_deployed_holds_its_tag_and_peak_memory() -> None:
    record = _line(events.page_deployed(TS, tag="v42", deploy_peak_memory_mb=180.5))

    assert record["level"] == "info"
    assert record["tag"] == "v42"
    assert record["deploy_peak_memory_mb"] == 180.5


def test_page_deploy_failed_is_an_error_with_its_output() -> None:
    record = _line(events.page_deploy_failed(TS, exit_code=1, output="boom"))

    assert record["level"] == "error"
    assert record["exit_code"] == 1
    assert record["output"] == "boom"


def test_heartbeat_failed_is_a_warning_without_the_url() -> None:
    event = events.heartbeat_failed(
        TS, signal="fail", attempts=3, error_type="URLError"
    )

    record = _line(event)

    assert record["level"] == "warn"
    assert list(record)[6:] == ["signal", "attempts", "error_type"]
    assert record["signal"] == "fail"
    assert record["attempts"] == 3
    assert record["error_type"] == "URLError"


def test_log_upload_failed_is_a_warning() -> None:
    record = _line(events.log_upload_failed(TS, error_type="ClientError"))

    assert record["level"] == "warn"
    assert record["error_type"] == "ClientError"


# Verifies d009 R3
def test_otlp_send_failed_is_a_warning_with_its_error_type() -> None:
    record = _line(events.otlp_send_failed(TS, error_type="TimeoutError"))

    assert record["level"] == "warn"
    assert record["event"] == "otlp_send_failed"
    assert list(record)[6:] == ["error_type"]
    assert record["error_type"] == "TimeoutError"


@pytest.mark.parametrize(
    ("outcome", "level"), [("succeeded", "info"), ("failed", "error")]
)
def test_run_finished_takes_its_level_from_its_outcome(
    outcome: str, level: str
) -> None:
    event = events.run_finished(
        TS,
        outcome=outcome,  # type: ignore[arg-type]
        batches=2,
        duration_s=95.5,
        peak_memory_mb=812.3,
        error_type=None,
        error=None,
    )

    record = _line(event)

    assert record["level"] == level
    assert list(record)[6:] == [
        "outcome",
        "batches",
        "duration_s",
        "peak_memory_mb",
        "error_type",
        "error",
    ]
    assert record["outcome"] == outcome
    assert record["error_type"] is None
    assert record["error"] is None


def test_run_finished_holds_an_exception_raised_outside_a_batch() -> None:
    event = events.run_finished(
        TS,
        outcome="failed",
        batches=0,
        duration_s=1.5,
        peak_memory_mb=120.0,
        error_type="GenericError",
        error=f"listing failed for {HEARTBEAT_URL}",
    )

    record = _line(event, [HEARTBEAT_URL])

    assert record["level"] == "error"
    assert record["error_type"] == "GenericError"
    assert record["error"] == "listing failed for ***"


# Verifies d008 R24
def test_redact_replaces_the_heartbeat_url_in_an_error_message() -> None:
    message = f"<urlopen error timed out> for {HEARTBEAT_URL}/fail"

    redacted = events.redact(message, [HEARTBEAT_URL, "token-123"])

    assert HEARTBEAT_URL not in redacted
    assert redacted == "<urlopen error timed out> for ***/fail"


# Verifies d008 R24
def test_redact_replaces_every_occurrence_of_each_secret() -> None:
    message = "key=AKIA1 secret=s3cr3t again AKIA1"

    redacted = events.redact(message, ["AKIA1", "s3cr3t"])

    assert redacted == "key=*** secret=*** again ***"


# Verifies d008 R24
def test_redact_hides_a_secret_that_contains_another_whole() -> None:
    redacted = events.redact(f"ping {HEARTBEAT_URL}", ["hc-ping.com", HEARTBEAT_URL])

    assert redacted == "ping ***"


def test_redact_ignores_an_empty_secret() -> None:
    assert events.redact("nothing to hide", ["", "x-token"]) == "nothing to hide"


# Verifies d008 R24
def test_to_json_line_redacts_secrets_in_every_string_value() -> None:
    event = events.batch_failed(
        TS,
        batch=1,
        feed="station_status",
        reason="exception",
        error_type="HTTPError",
        error=f"403 from https://acct.r2.dev?X-Amz-Credential=AKIA1 and {HEARTBEAT_URL}",
    )

    line = _json_line(event, [HEARTBEAT_URL, "AKIA1"])

    assert HEARTBEAT_URL not in line
    assert "AKIA1" not in line
    assert json.loads(line)["error"] == (
        "403 from https://acct.r2.dev?X-Amz-Credential=*** and ***"
    )


# Verifies d008 R24
def test_to_json_line_redacts_secrets_in_nested_values() -> None:
    violations = [Violation(path="/stations/0", message="leaked s3cr3t here")]

    line = _json_line(events.file_invalid(TS, violations=violations), ["s3cr3t"])

    assert "s3cr3t" not in line
    assert json.loads(line)["violations"][0]["message"] == "leaked *** here"


# Verifies d008 R24
def test_to_json_line_redacts_secrets_in_mapping_keys() -> None:
    event = Event(TS, "info", "probe", {"by_target": {HEARTBEAT_URL: 1}})

    line = _json_line(event, [HEARTBEAT_URL])

    assert HEARTBEAT_URL not in line
    assert json.loads(line)["by_target"] == {"***": 1}


# Verifies d014 R12
def test_to_json_line_cuts_an_error_longer_than_the_bound_and_marks_it() -> None:
    record = _line(_failed_batch("a" * (MAX_ERROR_CHARS + 1)))

    error = record["error"]
    assert error == "a" * (MAX_ERROR_CHARS - len("… [truncated]")) + "… [truncated]"


# Verifies d014 R12
def test_to_json_line_keeps_an_error_at_the_bound_whole() -> None:
    record = _line(_failed_batch("a" * MAX_ERROR_CHARS))

    assert record["error"] == "a" * MAX_ERROR_CHARS


# Verifies d014 R13
def test_to_json_line_redacts_a_secret_across_the_bound_before_cutting() -> None:
    # The secret starts three characters before the cut, so cutting first would
    # leave those three in the line.
    before = "a" * (MAX_ERROR_CHARS - len("… [truncated]") - 3)
    error = before + HEARTBEAT_URL + "b" * MAX_ERROR_CHARS

    record = _line(_failed_batch(error), [HEARTBEAT_URL])

    assert record["error"] == before + "***… [truncated]"


def test_peak_memory_mb_converts_kib_to_decimal_mb() -> None:
    assert events.peak_memory_mb(1_000_000) == pytest.approx(1024.0)


def test_log_object_key_is_dated_by_the_runs_utc_start() -> None:
    # 00:30 in Madrid on the 20th is still the 19th in UTC.
    started_at = datetime(2026, 11, 20, 0, 30, tzinfo=timezone(timedelta(hours=1)))

    key = events.log_object_key(CONTEXT.run_id, started_at)

    assert key == f"logs/pipeline/date=2026-11-19/{CONTEXT.run_id}.jsonl"


def test_log_object_key_rejects_a_start_without_time_zone() -> None:
    with pytest.raises(ValueError, match="time zone"):
        events.log_object_key(CONTEXT.run_id, datetime(2026, 11, 19, 8))
