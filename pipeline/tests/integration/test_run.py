"""Integration tests of a run end to end, over the bronze fixtures and local Delta tables.

Bronze is a ``LocalStore`` over a copy of the fixtures, the lakehouse a local
folder, and the log store another; ``wrangler`` is a stand-in script and the
heartbeat's check a local HTTP stub, so a run executes the production code with
no network beyond the loopback (d008, Tests and CI).
"""

import functools
import gzip
import io
import json
import shutil
import stat
import sys
import threading
import time
from collections.abc import Callable, Iterator
from dataclasses import dataclass, field, replace
from datetime import UTC, date, datetime, timedelta
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any

import duckdb
import pytest
from arro3.core import Table
from deltalake import DeltaTable, QueryBuilder
from obstore.store import LocalStore

from bikesharing.core.batching import Batch
from bikesharing.core.discovery import parse_bronze_key, parse_exclusion_list
from bikesharing.core.events import RunContext
from bikesharing.core.settings import TABLE_PATHS, System, TableName
from bikesharing.core.verdict import NodeResult
from bikesharing.shell.dbt_runner import DbtPaths, dbt_build
from bikesharing.shell.delta import (
    Tables,
    computed_local_dates,
    ensure_tables,
    local_lakehouse,
    merge_episodes,
    merge_station_versions,
    record_computed_day,
)
from bikesharing.shell.event_log import EventLog
from bikesharing.shell.heartbeat import PingFailure, Signal
from bikesharing.shell.otlp_exporter import OtlpTarget, send_logs
from bikesharing.shell.r2 import download_batch
from bikesharing.shell.run import (
    PublishTarget,
    RunConfig,
    _commit_batch,
    _Inputs,
    _Run,
    one_off_config,
    run,
    scheduled_config,
)
from bikesharing.shell.run_settings import RUN_SETTINGS

REPO = Path(__file__).resolve().parents[3]
DBT_PROJECT = REPO / "pipeline" / "dbt"
SCHEMA = json.loads(
    (REPO / "contracts" / "latest-station-count.schema.json").read_text()
)
NOW = datetime(2026, 10, 22, 8, 0, tzinfo=UTC)
VERSION = "0123456789abcdef0123456789abcdef01234567"
SECRET = "cf-secret-token"
OTLP_TOKEN = "b3RscC1pbnN0YW5jZTpvdGxwLXRva2Vu"

AMBICI = [
    f"raw/ambici/station_status/2026-10-19/20261019T08{minute}45Z.json.gz"
    for minute in ("57", "58", "59")
]
BICING = [
    f"raw/bicing/station_status/2026-10-22/20261022T074{minute}19Z.json.gz"
    for minute in ("2", "3", "4", "5")
]
# Each system's station_information object, trimmed to its station_status
# stations but one, which reaches the run with no attributes.
INFORMATION = [
    "raw/ambici/station_information/2026-10-19/20261019T081745Z.json.gz",
    "raw/bicing/station_information/2026-10-22/20261022T071719Z.json.gz",
]
# With batches of 4, station_information first in a batch of its own, then the
# counts oldest first: AMBICI's three and BICING's first, then the rest.
BATCH_1 = [*AMBICI, BICING[0]]
BATCH_2 = BICING[1:]

MAINTENANCE_WINDOW = timedelta(minutes=15)
# 04:00 in Europe/Madrid (CEST) on the day of BICING's captures: the start of
# the maintenance run. NOW, 10:00 there, is outside its window.
MAINTENANCE_START = datetime(2026, 10, 22, 2, 0, tzinfo=UTC)
# The tables a batch's compaction reaches; those with no partitions stay below
# their threshold, or have none, in every run of these fixtures.
COMPACTED_TABLES = ["station_stock", "fct_system_capture", "processed_objects"]
REGISTRY = json.loads((REPO / "contracts" / "log-events.registry.json").read_text())

# The stand-in records its call in ``calls.json`` and exits with the code in
# ``exit_code``, both in its working directory, which is the web folder.
_WRANGLER = f"""#!{sys.executable}
import json, sys

with open("calls.json", "w", encoding="utf-8") as calls:
    json.dump(sys.argv[1:], calls)
with open("exit_code", encoding="utf-8") as code:
    sys.exit(int(code.read()))
"""


@pytest.fixture
def config(tmp_path: Path, bronze_folder: Path, delta_path: Path) -> RunConfig:
    """A run over the fixtures that publishes nothing and pings no check."""
    exclusion_list = tmp_path / "excluded_objects.txt"
    exclusion_list.write_text("# No object is excluded.\n", encoding="utf-8")
    logs = tmp_path / "logs"
    logs.mkdir()
    return RunConfig(
        version=VERSION,
        bronze=LocalStore(bronze_folder),
        lakehouse=local_lakehouse(delta_path),
        log_store=LocalStore(logs),
        publish=None,
        heartbeat_url=None,
        secrets=frozenset({SECRET}),
        file_schema=SCHEMA,
        dbt_project_dir=DBT_PROJECT,
        exclusion_list=exclusion_list,
        work_dir=tmp_path / "work",
        memory_request_mib=512,
        end_instant=None,
        max_objects=4,
        time_budget=timedelta(hours=1),
        lookback=timedelta(hours=1),
        clock=lambda: NOW,
        maintenance_window=MAINTENANCE_WINDOW,
    )


def _web_dir(tmp_path: Path, exit_code: int) -> Path:
    """Return a web folder whose ``wrangler`` is the stand-in."""
    folder = tmp_path / "web"
    binary = folder / "node_modules" / ".bin" / "wrangler"
    binary.parent.mkdir(parents=True)
    binary.write_text(_WRANGLER, encoding="utf-8")
    binary.chmod(binary.stat().st_mode | stat.S_IXUSR)
    (folder / "exit_code").write_text(str(exit_code), encoding="utf-8")
    return folder


def _publishing(config: RunConfig, tmp_path: Path, exit_code: int = 0) -> RunConfig:
    target = PublishTarget(
        web_dir=_web_dir(tmp_path, exit_code), account_id="acct", api_token=SECRET
    )
    return replace(config, publish=target)


def _runs(tmp_path: Path) -> list[list[dict[str, Any]]]:
    """Return each run's events, from its log object, oldest run first."""
    objects = sorted((tmp_path / "logs").rglob("*.jsonl"), key=lambda path: path.name)
    return [
        [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines()]
        for path in objects
    ]


def _events(tmp_path: Path) -> list[dict[str, Any]]:
    """Return the events of the latest run."""
    return _runs(tmp_path)[-1]


def _named(events: list[dict[str, Any]], name: str) -> list[dict[str, Any]]:
    return [event for event in events if event["event"] == name]


def _count(delta_path: Path, path: str, sql: str) -> int:
    table = DeltaTable(str(delta_path.resolve() / path))
    result = Table.from_arrow(QueryBuilder().register("t", table).execute(sql))
    value = result["n"][0].as_py()
    return int(value) if value is not None else 0


def _stock_rows(delta_path: Path) -> int:
    return _count(
        delta_path, TABLE_PATHS["station_stock"], "select count(*) as n from t"
    )


def _capture_rows(delta_path: Path) -> int:
    return _count(
        delta_path, TABLE_PATHS["fct_system_capture"], "select count(*) as n from t"
    )


def _processed_stations(delta_path: Path) -> int:
    """Return the stations the processed ``station_status`` objects list."""
    return _count(
        delta_path,
        TABLE_PATHS["processed_objects"],
        "select sum(station_count) as n from t where feed = 'station_status'",
    )


def _processed(delta_path: Path) -> set[str]:
    """Return every key of ``processed_objects``, read with no bound."""
    table = DeltaTable(str(delta_path.resolve() / TABLE_PATHS["processed_objects"]))
    keys = Table.from_arrow(
        QueryBuilder().register("t", table).execute("select key from t")
    )["key"]
    return {keys[i].as_py() for i in range(len(keys))}


def _rewrite(object_file: Path, change: Callable[[list[dict[str, Any]]], None]) -> None:
    """Rewrite a bronze object, changing its list of stations in place."""
    body = json.loads(gzip.decompress(object_file.read_bytes()))
    change(body["data"]["stations"])
    object_file.write_bytes(gzip.compress(json.dumps(body).encode()))


@dataclass
class _Check:
    """The heartbeat check's stand-in: records each request's path and body."""

    port: int
    requests: list[tuple[str, str]] = field(default_factory=list)

    @property
    def url(self) -> str:
        return f"http://127.0.0.1:{self.port}/ping/check-id"


@pytest.fixture
def check() -> Iterator[_Check]:
    state = _Check(port=0)

    class Handler(BaseHTTPRequestHandler):
        def do_POST(self) -> None:
            length = int(self.headers.get("Content-Length", "0"))
            body = self.rfile.read(length).decode("utf-8")
            state.requests.append((self.path, body))
            self.send_response(200)
            self.send_header("Content-Length", "0")
            self.end_headers()

        def log_message(self, format: str, *args: object) -> None:
            """Keep the test output free of the server's access log."""

    server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    server.daemon_threads = True
    state.port = server.server_address[1]
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    yield state
    server.shutdown()
    server.server_close()


# Verifies d008 R8
def test_two_batches_commit_in_one_process_and_log_each_rule(
    config: RunConfig, tmp_path: Path, delta_path: Path
) -> None:
    outcome = run(config)

    events = _events(tmp_path)
    assert outcome == "succeeded"
    assert _processed(delta_path) == set(INFORMATION + AMBICI + BICING)
    assert _stock_rows(delta_path) == _processed_stations(delta_path) > 0
    assert [e["objects"] for e in _named(events, "batch_committed")] == [2, 4, 3]
    assert {
        (e["rule"], e["rule_severity"]) for e in _named(events, "rule_checked")
    } == {
        ("DQR1", "error"),
        ("DQR2", "error"),
        ("DQR7", "error"),
        ("DQR8", "error"),
        ("DQR9", "error"),
        ("DQR11", "warn"),
        ("DQR12", "warn"),
        ("DQR13", "error"),
        ("DQR14", "error"),
        ("DQR15", "error"),
        ("DQR16", "error"),
        ("DQR20", "error"),
        ("DQR21", "error"),
        ("DQR22", "error"),
        ("DQR23", "error"),
    }
    assert _named(events, "file_built")
    finished = _named(events, "run_finished")[0]
    assert finished["outcome"] == "succeeded"
    assert finished["batches"] == 3
    assert finished["error_type"] is None


def test_every_dbt_call_of_a_run_takes_the_same_variables(
    config: RunConfig, monkeypatch: pytest.MonkeyPatch
) -> None:
    calls: list[str] = []

    def recording_build(*args: Any, **kwargs: Any) -> list[NodeResult]:
        calls.append(json.dumps(kwargs["variables"]))
        return dbt_build(*args, **kwargs)

    monkeypatch.setattr("bikesharing.shell.run.dbt_build", recording_build)

    assert run(config) == "succeeded"

    # dbt parses the whole project again whenever a variable's value changes.
    assert len(calls) > 1
    assert len(set(calls)) == 1


@pytest.mark.parametrize("fault", ["missing", "left over"])
def test_a_batch_whose_folder_does_not_hold_exactly_its_files_commits_nothing(
    config: RunConfig,
    tmp_path: Path,
    delta_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    fault: str,
) -> None:
    def faulty_download(store: Any, batch: Batch, folder: Path) -> list[Path]:
        paths = download_batch(store, batch, folder)
        if batch.feed == "station_status":
            if fault == "missing":
                paths[0].unlink()
            else:
                shutil.copy(paths[0], paths[0].with_name("20261019T080045Z.json.gz"))
        return paths

    monkeypatch.setattr("bikesharing.shell.run.download_batch", faulty_download)

    outcome = run(config)

    failed = _named(_events(tmp_path), "batch_failed")
    assert outcome == "failed"
    assert [(e["batch"], e["error_type"]) for e in failed] == [
        (2, "BronzeFilesMismatchError")
    ]
    assert _processed(delta_path) == set(INFORMATION)
    assert _stock_rows(delta_path) == 0


def test_events_share_the_runs_common_fields_from_start_to_finish(
    config: RunConfig, tmp_path: Path
) -> None:
    run(config)

    events = _events(tmp_path)
    assert events[0]["event"] == "run_started"
    assert events[-1]["event"] == "run_finished"
    assert {e["version"] for e in events} == {VERSION}
    assert len({e["run_id"] for e in events}) == 1
    assert {e["component"] for e in events} == {"pipeline"}


def test_duration_is_measured_with_the_runs_clock(
    config: RunConfig, tmp_path: Path
) -> None:
    instants = iter([NOW])

    def clock() -> datetime:
        return next(instants, NOW + timedelta(seconds=90))

    run(replace(config, clock=clock))

    assert _named(_events(tmp_path), "run_finished")[0]["duration_s"] == 90.0


def test_the_run_removes_its_work_folder(config: RunConfig) -> None:
    run(config)

    assert list(config.work_dir.iterdir()) == []


# Verifies d008 R20
# Verifies d014 R32
def test_a_batch_that_fails_a_rule_commits_nothing_and_stops_the_run(
    config: RunConfig, tmp_path: Path, bronze_folder: Path, delta_path: Path
) -> None:
    _rewrite(bronze_folder / BATCH_2[1], lambda stations: stations.append(stations[0]))

    outcome = run(config)

    events = _events(tmp_path)
    assert outcome == "failed"
    assert _processed(delta_path) == set(INFORMATION + BATCH_1)
    assert _stock_rows(delta_path) == _processed_stations(delta_path)
    failed = _named(events, "batch_failed")
    assert [(e["batch"], e["reason"]) for e in failed] == [(3, "nodes_failed")]
    assert failed[0]["error"] is None
    checked = {(e["rule"], e["status"]) for e in _named(events, "rule_checked")}
    assert ("DQR1", "fail") in checked
    assert not _named(events, "file_built")


# Verifies d014 R9
# Verifies d014 R10
def test_a_rule_that_could_not_be_checked_logs_its_cause_and_no_failing_rows(
    config: RunConfig, tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    cause = 'Binder Error: column "station_id" not found'

    # The real dbt project gives no test node in error, since a broken input
    # fails a model and dbt skips the tests on it.
    def build_with_dqr1_in_error(*args: Any, **kwargs: Any) -> list[NodeResult]:
        return [
            replace(result, status="error", failures=None, message=cause)
            if result.name == "DQR1"
            else result
            for result in dbt_build(*args, **kwargs)
        ]

    monkeypatch.setattr("bikesharing.shell.run.dbt_build", build_with_dqr1_in_error)

    run(config)

    checked = _named(_events(tmp_path), "rule_checked")
    assert [
        (e["status"], e["failures"], e["error"]) for e in checked if e["rule"] == "DQR1"
    ] == [("error", None, cause)]


# Verifies d014 R11
def test_a_rule_that_was_checked_logs_no_cause(
    config: RunConfig, tmp_path: Path
) -> None:
    run(config)

    checked = _named(_events(tmp_path), "rule_checked")
    assert {e["rule"] for e in checked} >= {"DQR1", "DQR2", "DQR14"}
    assert [e["error"] for e in checked] == [None] * len(checked)


# Verifies d008 R21
# Verifies d014 R29
# Verifies d014 R31
def test_a_batch_with_a_row_breaking_a_contract_commits_nothing_and_stops_the_run(
    config: RunConfig, tmp_path: Path, bronze_folder: Path, delta_path: Path
) -> None:
    def drop_station_id(stations: list[dict[str, Any]]) -> None:
        stations[0]["station_id"] = None

    _rewrite(bronze_folder / AMBICI[0], drop_station_id)

    outcome = run(config)

    events = _events(tmp_path)
    assert outcome == "failed"
    assert _processed(delta_path) == set(INFORMATION)
    assert _stock_rows(delta_path) == 0
    assert [e["batch"] for e in _named(events, "batch_started")] == [1, 2]
    failed = _named(events, "batch_failed")
    assert [e["reason"] for e in failed] == ["nodes_failed"]
    nodes = _named(events, "node_finished")
    stock = [e for e in nodes if e["node"].endswith(".station_stock")]
    assert [e["status"] for e in stock] == ["error"]
    assert "station_id" in stock[0]["error"]
    # The tests on the failed model are skipped, and the batch's cause names
    # only the node in error.
    assert "skipped" in {e["status"] for e in nodes}
    assert failed[0]["error"] == f"{stock[0]['node']}: {stock[0]['error']}"


# Verifies d014 R33
def test_a_failed_gold_build_logs_the_nodes_that_failed_it_with_their_causes(
    config: RunConfig, tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    cause = 'Binder Error: column "station_id" not found'

    # The published view has no data test, so the rule that fails and the node
    # dbt skips are made up beside its real model.
    def build_with_a_failed_gold(*args: Any, **kwargs: Any) -> list[NodeResult]:
        results = dbt_build(*args, **kwargs)
        if kwargs["select"] != "published_station_count":
            return results
        model = next(r for r in results if r.resource_type == "model")
        rule = replace(
            model,
            unique_id="test.bikesharing.gold_rule",
            name="gold_rule",
            resource_type="test",
            status="fail",
            severity="error",
            failures=3,
        )
        skipped = replace(
            rule,
            unique_id="test.bikesharing.skipped_rule",
            name="skipped_rule",
            status="skipped",
            failures=None,
        )
        return [replace(model, status="error", message=cause), rule, skipped]

    monkeypatch.setattr("bikesharing.shell.run.dbt_build", build_with_a_failed_gold)

    outcome = run(config)

    expected = (
        "the gold build failed on "
        "model.bikesharing.published_station_count, test.bikesharing.gold_rule | "
        f"model.bikesharing.published_station_count: {cause}"
    )
    assert outcome == "failed"
    assert [e["error"] for e in _named(_events(tmp_path), "run_finished")] == [expected]


# Verifies d008 R22
def test_a_batch_with_an_unreadable_object_commits_nothing_and_stops_the_run(
    config: RunConfig, tmp_path: Path, bronze_folder: Path, delta_path: Path
) -> None:
    (bronze_folder / AMBICI[1]).write_bytes(b"not a gzip object")

    outcome = run(config)

    events = _events(tmp_path)
    assert outcome == "failed"
    assert _processed(delta_path) == set(INFORMATION)
    assert _stock_rows(delta_path) == 0
    assert [e["batch"] for e in _named(events, "batch_failed")] == [2]
    assert not _named(events, "file_built")


def test_a_run_stopped_between_its_two_commits_is_completed_with_no_new_row(
    config: RunConfig,
    tmp_path: Path,
    delta_path: Path,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    def stop(*_: object) -> None:
        raise RuntimeError("stopped before recording the batch")

    with monkeypatch.context() as patch:
        patch.setattr("bikesharing.shell.run.record_processed", stop)
        stopped = run(config)
    stock_after_stop = _stock_rows(delta_path)

    completed = run(config)

    events = _events(tmp_path)
    assert stopped == "failed"
    assert _named(_runs(tmp_path)[0], "batch_failed")[0]["reason"] == "exception"
    assert stock_after_stop > 0
    assert completed == "succeeded"
    assert _processed(delta_path) == set(INFORMATION + AMBICI + BICING)
    assert _stock_rows(delta_path) == _processed_stations(delta_path)
    # The first batch of counts, after station_information's, adds no row.
    assert _named(events, "batch_committed")[1]["rows_inserted"] == 0


def _merged(events: list[dict[str, Any]]) -> list[tuple[str, int]]:
    return [(e["table"], e["rows"]) for e in _named(events, "table_merged")]


# Verifies d014 R5
def test_a_run_logs_the_rows_added_to_each_table_before_run_finished(
    config: RunConfig, tmp_path: Path, delta_path: Path
) -> None:
    run(config)

    events = _events(tmp_path)
    assert _merged(events) == [
        ("station_stock", _stock_rows(delta_path)),
        ("fct_system_capture", _capture_rows(delta_path)),
    ]
    assert [e["event"] for e in events][-3:] == [
        "table_merged",
        "table_merged",
        "run_finished",
    ]


# Verifies d014 R5
def test_a_run_with_nothing_pending_logs_0_rows_added(
    config: RunConfig, tmp_path: Path
) -> None:
    run(config)

    run(config)

    assert _merged(_runs(tmp_path)[1]) == [
        ("station_stock", 0),
        ("fct_system_capture", 0),
    ]


# Verifies d014 R6
def test_a_failed_run_logs_the_rows_its_committed_batches_added(
    config: RunConfig, tmp_path: Path, bronze_folder: Path, delta_path: Path
) -> None:
    _rewrite(bronze_folder / BATCH_2[1], lambda stations: stations.append(stations[0]))

    outcome = run(config)

    assert outcome == "failed"
    assert _stock_rows(delta_path) > 0
    assert _merged(_events(tmp_path)) == [
        ("station_stock", _stock_rows(delta_path)),
        ("fct_system_capture", len(BATCH_1)),
    ]


# Verifies d014 R6
def test_a_run_that_fails_before_any_commit_logs_0_rows_added(
    config: RunConfig, tmp_path: Path, bronze_folder: Path
) -> None:
    (bronze_folder / AMBICI[1]).write_bytes(b"not a gzip object")

    outcome = run(config)

    assert outcome == "failed"
    assert _merged(_events(tmp_path)) == [
        ("station_stock", 0),
        ("fct_system_capture", 0),
    ]


def test_an_excluded_object_is_never_processed(
    config: RunConfig, tmp_path: Path, delta_path: Path
) -> None:
    config.exclusion_list.write_text(
        f"{BICING[-1]} # unreadable in production\n", encoding="utf-8"
    )

    outcome = run(config)

    events = _events(tmp_path)
    assert outcome == "succeeded"
    assert _processed(delta_path) == set(INFORMATION + AMBICI + BICING[:-1])
    assert _named(events, "run_started")[0]["excluded_objects"] == 1
    discovered = {e["feed"]: e for e in _named(events, "objects_discovered")}
    assert discovered["station_status"]["bicing"] == {
        "listed": 4,
        "pending": 3,
        "full_sweep": True,
    }


def test_an_exception_outside_a_batch_fails_the_run_with_its_error(
    config: RunConfig, tmp_path: Path, bronze_folder: Path
) -> None:
    (bronze_folder / "raw" / "bicing" / "station_status" / "stray.json.gz").touch()

    outcome = run(config)

    finished = _named(_events(tmp_path), "run_finished")[0]
    assert outcome == "failed"
    assert finished["outcome"] == "failed"
    assert finished["error_type"] == "InvalidBronzeKey"
    assert "stray.json.gz" in finished["error"]


def test_a_drained_stage_with_nothing_processed_builds_no_file(
    config: RunConfig, tmp_path: Path, delta_path: Path
) -> None:
    end_instant = datetime(2026, 10, 1, tzinfo=UTC)

    outcome = run(replace(config, end_instant=end_instant))

    events = _events(tmp_path)
    assert outcome == "succeeded"
    assert (
        _named(events, "stage_drained")[0]["end_instant"] == "2026-10-01T00:00:00.000Z"
    )
    assert not _named(events, "batch_started")
    assert not _named(events, "file_built")
    assert _processed(delta_path) == set()


# Verifies d008 R6
def test_the_file_keeps_the_earlier_count_of_a_system_with_no_new_capture(
    config: RunConfig, tmp_path: Path, bronze_folder: Path
) -> None:
    publishing = _publishing(config, tmp_path)
    run(publishing)
    later = "raw/bicing/station_status/2026-10-22/20261022T080019Z.json.gz"
    shutil.copyfile(bronze_folder / BICING[-1], bronze_folder / later)

    outcome = run(publishing)

    assert publishing.publish is not None
    document = json.loads(
        (
            publishing.publish.web_dir / "public" / "latest-station-count.json"
        ).read_text()
    )
    captured = {(s["system"], s["captured_at"]) for s in document["stations"]}
    assert outcome == "succeeded"
    assert captured == {
        ("ambici", "2026-10-19T08:59:45Z"),
        ("bicing", "2026-10-22T08:00:19Z"),
    }
    assert document["data_instant"] == "2026-10-22T08:00:19Z"
    built = _named(_events(tmp_path), "file_built")[0]
    assert built["rows"] == len(document["stations"])


# Verifies d016 R2, d016 R33, d016 R34
def test_the_file_lists_a_station_out_of_the_latest_capture_as_absent(
    config: RunConfig, tmp_path: Path, bronze_folder: Path
) -> None:
    removed: list[str] = []

    def remove_the_first(stations: list[dict[str, Any]]) -> None:
        removed.append(str(stations.pop(0)["station_id"]))

    _rewrite(bronze_folder / BICING[-1], remove_the_first)
    publishing = _publishing(config, tmp_path)

    outcome = run(publishing)

    assert publishing.publish is not None
    document = json.loads(
        (
            publishing.publish.web_dir / "public" / "latest-station-count.json"
        ).read_text()
    )
    absent = {
        s["station_id"]: s
        for s in document["stations_absent_from_latest_capture"]
        if s["system"] == "bicing"
    }
    assert outcome == "succeeded"
    assert absent[removed[0]]["last_seen_at"] == "2026-10-22T07:44:19Z"
    assert removed[0] not in {
        s["station_id"] for s in document["stations"] if s["system"] == "bicing"
    }
    # The attributes come from each station's version in dim_station.
    assert all(s["name"] for s in document["stations"])
    assert any(s["capacity"] is not None for s in document["stations"])


# Verifies d014 R7
def test_a_built_file_logs_its_table_and_rows_once(
    config: RunConfig, tmp_path: Path
) -> None:
    publishing = _publishing(config, tmp_path)

    run(publishing)

    assert publishing.publish is not None
    document = json.loads(
        (
            publishing.publish.web_dir / "public" / "latest-station-count.json"
        ).read_text()
    )
    built = _named(_events(tmp_path), "file_built")
    assert [(e["table"], e["rows"]) for e in built] == [
        ("latest_station_count", len(document["stations"]))
    ]


# Verifies d014 R8
def test_a_file_that_breaks_its_schema_logs_no_rows_published(
    config: RunConfig, tmp_path: Path
) -> None:
    outcome = run(replace(config, file_schema={"not": {}}))

    events = _events(tmp_path)
    assert outcome == "failed"
    assert _named(events, "file_invalid")
    assert not _named(events, "file_built")


def test_a_published_file_is_deployed_tagged_with_the_code_version(
    config: RunConfig, tmp_path: Path
) -> None:
    publishing = _publishing(config, tmp_path)

    outcome = run(publishing)

    assert publishing.publish is not None
    calls = json.loads((publishing.publish.web_dir / "calls.json").read_text())
    assert outcome == "succeeded"
    assert calls == ["deploy", "--config", "wrangler.jsonc", "--tag", VERSION]
    assert _named(_events(tmp_path), "page_deployed")[0]["tag"] == VERSION


# Verifies d008 R31
def test_a_failed_deployment_keeps_the_commits_and_fails_the_run(
    config: RunConfig, tmp_path: Path, delta_path: Path
) -> None:
    outcome = run(_publishing(config, tmp_path, exit_code=1))

    events = _events(tmp_path)
    assert outcome == "failed"
    assert _processed(delta_path) == set(INFORMATION + AMBICI + BICING)
    assert [e["exit_code"] for e in _named(events, "page_deploy_failed")] == [1]
    assert _named(events, "run_finished")[0]["outcome"] == "failed"


# Verifies d008 R14
def test_a_run_that_succeeds_pings_start_then_success(
    config: RunConfig, check: _Check
) -> None:
    outcome = run(replace(config, heartbeat_url=check.url))

    assert outcome == "succeeded"
    assert [path for path, _ in check.requests] == [
        "/ping/check-id/start",
        "/ping/check-id",
    ]


# Verifies d008 R15
def test_a_run_that_fails_pings_fail_with_run_finished_and_the_failing_event(
    config: RunConfig, check: _Check, bronze_folder: Path
) -> None:
    (bronze_folder / AMBICI[1]).write_bytes(b"not a gzip object")

    outcome = run(replace(config, heartbeat_url=check.url))

    assert outcome == "failed"
    assert [path for path, _ in check.requests] == [
        "/ping/check-id/start",
        "/ping/check-id/fail",
    ]
    body = [json.loads(line) for line in check.requests[1][1].splitlines()]
    assert body[0]["event"] == "run_finished"
    assert "batch_failed" in {line["event"] for line in body[1:]}
    assert {line["level"] for line in body} == {"error"}


@dataclass
class _Grafana:
    """Grafana's OTLP endpoint stand-in: records each request and answers from a script."""

    port: int
    status: int = 200
    delay_s: float = 0.0
    requests: list[dict[str, Any]] = field(default_factory=list)

    @property
    def target(self) -> OtlpTarget:
        return OtlpTarget(
            endpoint=f"http://127.0.0.1:{self.port}/otlp/v1/logs", token=OTLP_TOKEN
        )

    def bodies(self) -> list[str]:
        """Return the body of every record received, in order."""
        return [
            record["body"]["stringValue"]
            for request in self.requests
            for resource in request["resourceLogs"]
            for scope in resource["scopeLogs"]
            for record in scope["logRecords"]
        ]


@pytest.fixture
def grafana() -> Iterator[_Grafana]:
    state = _Grafana(port=0)

    class Handler(BaseHTTPRequestHandler):
        def do_POST(self) -> None:
            length = int(self.headers.get("Content-Length", "0"))
            state.requests.append(json.loads(self.rfile.read(length)))
            time.sleep(state.delay_s)
            self.send_response(state.status)
            self.send_header("Content-Length", "0")
            self.end_headers()

        def log_message(self, format: str, *args: object) -> None:
            """Keep the test output free of the server's access log."""

    server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    server.daemon_threads = True
    state.port = server.server_address[1]
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    yield state
    server.shutdown()
    server.server_close()


def _stdout_events(capsys: pytest.CaptureFixture[str]) -> list[dict[str, Any]]:
    """Return the events written to stdout, leaving out any other output."""
    found: list[dict[str, Any]] = []
    for line in capsys.readouterr().out.splitlines():
        try:
            record = json.loads(line)
        except json.JSONDecodeError:
            continue
        if isinstance(record, dict) and "event" in record:
            found.append(record)
    return found


# Verifies d009 R1
def test_the_copy_holds_one_record_per_uploaded_line(
    config: RunConfig, tmp_path: Path, grafana: _Grafana
) -> None:
    run(replace(config, otlp=grafana.target))

    uploaded = [
        line
        for path in (tmp_path / "logs").rglob("*.jsonl")
        for line in path.read_text(encoding="utf-8").splitlines()
    ]
    assert len(grafana.requests) == 1
    assert grafana.bodies() == uploaded


# Verifies d009 R1
def test_the_copy_adds_log_upload_failed_and_heartbeat_failed_after_the_uploaded_lines(
    config: RunConfig,
    tmp_path: Path,
    grafana: _Grafana,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    def failing_upload(*_: object) -> None:
        raise OSError("bucket unreachable")

    def failing_ping(url: str, signal: Signal, **_: object) -> PingFailure:
        return PingFailure(signal=signal, attempts=3, error_type="URLError")

    monkeypatch.setattr("bikesharing.shell.run.upload_log", failing_upload)
    monkeypatch.setattr("bikesharing.shell.run.ping", failing_ping)

    run(replace(config, otlp=grafana.target, heartbeat_url="http://unused/ping"))

    names = [json.loads(body)["event"] for body in grafana.bodies()]
    # The start ping fails before run_started; the last two events follow the
    # upload and the success ping, which the R2 log cannot hold.
    assert names[:2] == ["heartbeat_failed", "run_started"]
    assert names[-3:] == ["run_finished", "log_upload_failed", "heartbeat_failed"]
    assert "otlp_send_failed" not in names


# Verifies d009 R3
@pytest.mark.parametrize("failure", ["status", "stall"])
def test_a_failing_or_stalling_target_changes_neither_the_outcome_nor_the_heartbeat(
    config: RunConfig,
    check: _Check,
    grafana: _Grafana,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
    failure: str,
) -> None:
    baseline = run(replace(config, heartbeat_url=check.url, otlp=grafana.target))
    baseline_pings = [path for path, _ in check.requests]
    check.requests.clear()
    capsys.readouterr()
    if failure == "status":
        grafana.status = 500
    else:
        grafana.delay_s = 1.0
        monkeypatch.setattr(
            "bikesharing.shell.run.send_logs",
            functools.partial(send_logs, timeout_s=0.2),
        )

    outcome = run(replace(config, heartbeat_url=check.url, otlp=grafana.target))

    assert outcome == baseline == "succeeded"
    assert [path for path, _ in check.requests] == baseline_pings
    failed = _named(_stdout_events(capsys), "otlp_send_failed")
    assert len(failed) == 1
    assert failed[0]["level"] == "warn"
    assert failed[0]["error_type"] in {"HTTPError", "TimeoutError"}


# Verifies d009 R3
def test_a_run_whose_clock_fails_while_reporting_the_copy_still_returns_its_outcome(
    config: RunConfig, grafana: _Grafana, monkeypatch: pytest.MonkeyPatch
) -> None:
    broken = False

    def failing_send(*_: object, **__: object) -> None:
        nonlocal broken
        broken = True
        raise OSError("unreachable")

    def clock() -> datetime:
        if broken:
            raise RuntimeError("clock failed")
        return NOW

    monkeypatch.setattr("bikesharing.shell.run.send_logs", failing_send)

    outcome = run(replace(config, otlp=grafana.target, clock=clock))

    assert outcome == "succeeded"


# Verifies d009 R3
def test_a_failed_run_still_fails_when_the_copy_fails(
    config: RunConfig, check: _Check, grafana: _Grafana, bronze_folder: Path
) -> None:
    (bronze_folder / AMBICI[1]).write_bytes(b"not a gzip object")
    grafana.status = 500

    outcome = run(replace(config, heartbeat_url=check.url, otlp=grafana.target))

    assert outcome == "failed"
    assert [path for path, _ in check.requests][-1] == "/ping/check-id/fail"


# Verifies d009 R4
def test_the_uploaded_log_is_byte_identical_whether_the_copy_succeeds_or_fails(
    config: RunConfig, tmp_path: Path, grafana: _Grafana
) -> None:
    # A second run would find nothing pending, so the failing send is compared
    # with the lines it carried: the copy of the same run, whose log is already
    # uploaded, holds exactly the log object's bytes.
    grafana.status = 500

    run(replace(config, otlp=grafana.target))

    (log_object,) = (tmp_path / "logs").rglob("*.jsonl")
    assert log_object.read_text(encoding="utf-8") == "".join(
        f"{body}\n" for body in grafana.bodies()
    )


def _at(config: RunConfig, start: datetime, **changes: Any) -> RunConfig:
    """Return the configuration of a run whose clock stays at ``start``."""
    return replace(config, clock=lambda: start, **changes)


def test_a_batch_that_closes_a_partition_compacts_it_in_each_table(
    config: RunConfig, tmp_path: Path, delta_path: Path
) -> None:
    # Batches of 2, after station_information's: AMBICI's day gets a file from
    # each of the first two batches of counts, and closes with the second,
    # which reaches BICING's day.
    outcome = run(replace(config, max_objects=2))

    events = _events(tmp_path)
    compacted = [
        (e["table"], e["partitions"], e["files_removed"], e["files_added"])
        for e in _named(events, "table_compacted")
    ]
    names = [e["event"] for e in events]
    second_counts_commit = [
        i for i, e in enumerate(events) if e["event"] == "batch_committed"
    ][2]
    assert outcome == "succeeded"
    assert compacted == [(table, 1, 2, 1) for table in COMPACTED_TABLES]
    assert (
        names[second_counts_commit + 1 : second_counts_commit + 4]
        == ["table_compacted"] * 3
    )
    assert _stock_rows(delta_path) == _processed_stations(delta_path)
    assert _processed(delta_path) == set(INFORMATION + AMBICI + BICING)


def test_the_maintenance_run_retains_vacuums_and_cleans_the_log_before_publishing(
    config: RunConfig, tmp_path: Path
) -> None:
    outcome = run(_at(config, MAINTENANCE_START))

    events = _events(tmp_path)
    maintenance = [
        (e["event"], e["table"])
        for e in events
        if e["event"] in {"retention_applied", "table_vacuumed", "log_cleaned"}
    ]
    names = [e["event"] for e in events]
    assert outcome == "succeeded"
    assert maintenance == [
        ("retention_applied", "station_stock"),
        *(("table_vacuumed", table) for table in TABLE_PATHS),
        *(("log_cleaned", table) for table in TABLE_PATHS),
    ]
    assert names.index("batch_committed") < names.index("retention_applied")
    assert names.index("log_cleaned") < names.index("file_built")


@pytest.mark.parametrize(
    ("start", "window"),
    [
        (MAINTENANCE_START + MAINTENANCE_WINDOW, MAINTENANCE_WINDOW),
        (MAINTENANCE_START - timedelta(seconds=1), MAINTENANCE_WINDOW),
        # A one-off run has no window, so not even its start at 04:00 runs it.
        (MAINTENANCE_START, None),
    ],
    ids=["after-the-window", "before-the-window", "one-off"],
)
def test_no_other_run_does_the_daily_maintenance(
    config: RunConfig, tmp_path: Path, start: datetime, window: timedelta | None
) -> None:
    outcome = run(_at(config, start, maintenance_window=window))

    names = {e["event"] for e in _events(tmp_path)}
    assert outcome == "succeeded"
    assert names.isdisjoint({"retention_applied", "table_vacuumed", "log_cleaned"})


# Verifies d010 R15
def test_the_daily_maintenance_keeps_every_row_of_processed_objects(
    config: RunConfig, tmp_path: Path, delta_path: Path
) -> None:
    run(config)
    stock_rows = _stock_rows(delta_path)
    # 04:00 in Europe/Madrid (CET) on 2027-12-01: the window starts on
    # 2026-12-01, so every partition of station_stock is outside it.
    year_later = datetime(2027, 12, 1, 3, 0, tzinfo=UTC)

    run(_at(config, year_later))

    retention = _named(_events(tmp_path), "retention_applied")
    assert [(e["table"], e["partitions_deleted"]) for e in retention] == [
        ("station_stock", 2)
    ]
    assert retention[0]["rows_deleted"] == stock_rows > 0
    assert _stock_rows(delta_path) == 0
    assert _processed(delta_path) == set(INFORMATION + AMBICI + BICING)


@pytest.mark.parametrize(
    ("function", "task", "tables"),
    [
        ("compact", "compaction", COMPACTED_TABLES),
        ("delete_partitions", "retention", ["station_stock"]),
        ("vacuum", "vacuum", list(TABLE_PATHS)),
        ("cleanup_log", "log_cleanup", list(TABLE_PATHS)),
    ],
)
def test_a_failing_maintenance_task_is_logged_and_leaves_the_outcome(
    config: RunConfig,
    tmp_path: Path,
    delta_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    function: str,
    task: str,
    tables: list[str],
) -> None:
    def fail(*_: object, **__: object) -> None:
        raise RuntimeError(f"{function} failed")

    monkeypatch.setattr(f"bikesharing.shell.run.{function}", fail)

    outcome = run(_at(config, MAINTENANCE_START, max_objects=2))

    events = _events(tmp_path)
    failed = _named(events, "maintenance_failed")
    assert outcome == "succeeded"
    assert {(e["table"], e["task"]) for e in failed} == {(t, task) for t in tables}
    assert {(e["level"], e["error_type"], e["error"]) for e in failed} == {
        ("warn", "RuntimeError", f"{function} failed")
    }
    assert _processed(delta_path) == set(INFORMATION + AMBICI + BICING)
    assert _named(events, "file_built")


# Verifies d010 R2
def test_every_event_of_a_maintenance_run_is_registered_at_its_level(
    config: RunConfig, tmp_path: Path
) -> None:
    registered = {
        e["event"]: set(e["levels"])
        for e in REGISTRY["events"]
        if e["component"] == "pipeline"
    }

    run(_at(config, MAINTENANCE_START, max_objects=2))

    written = {(e["event"], e["level"]) for e in _events(tmp_path)}
    assert {
        "table_compacted",
        "retention_applied",
        "table_vacuumed",
        "log_cleaned",
    } <= {event for event, _ in written}
    for event, level in written:
        assert level in registered.get(event, set()), f"{event} at {level}"


def test_only_the_scheduled_config_sets_a_maintenance_window() -> None:
    env = _environment()

    scheduled = scheduled_config(env, root=REPO, memory_request_mib=4096)
    one_off = one_off_config(env, root=REPO, memory_request_mib=4096)

    assert scheduled.maintenance_window == RUN_SETTINGS.cadence
    assert one_off.maintenance_window is None


# Verifies d009 R1
def test_a_run_without_a_target_sends_nothing(
    config: RunConfig, grafana: _Grafana
) -> None:
    run(config)

    assert grafana.requests == []


def _environment() -> dict[str, str]:
    return {
        "CODE_VERSION": VERSION,
        "BRONZE_R2_ACCESS_KEY_ID": "bronze-id",
        "BRONZE_R2_SECRET_ACCESS_KEY": "bronze-secret",
        "LAKEHOUSE_R2_ACCESS_KEY_ID": "lakehouse-id",
        "LAKEHOUSE_R2_SECRET_ACCESS_KEY": "lakehouse-secret",
        "CLOUDFLARE_API_TOKEN": "cloudflare-token",
        "HEARTBEAT_URL": "https://hc-ping.com/check-id",
        "OTLP_ENDPOINT": "https://otlp.example/otlp/v1/logs",
        "OTLP_TOKEN": "b3RscC10b2tlbg==",
    }


@pytest.mark.parametrize("version", [None, ""])
def test_the_scheduled_config_refuses_a_missing_code_version(
    version: str | None,
) -> None:
    env = _environment()
    if version is None:
        del env["CODE_VERSION"]
    else:
        env["CODE_VERSION"] = version

    with pytest.raises(ValueError, match="CODE_VERSION"):
        scheduled_config(env, root=REPO, memory_request_mib=4096)


def test_the_scheduled_config_writes_to_r2_publishes_and_pings() -> None:
    config = scheduled_config(_environment(), root=REPO, memory_request_mib=4096)

    assert config.version == VERSION
    assert config.lakehouse.uri == "s3://bikesharing-lakehouse"
    assert config.log_store is not None
    assert config.publish is not None
    assert config.publish.web_dir == REPO / "web"
    assert config.publish.api_token == "cloudflare-token"
    assert config.heartbeat_url == "https://hc-ping.com/check-id"
    assert config.otlp == OtlpTarget(
        endpoint="https://otlp.example/otlp/v1/logs", token="b3RscC10b2tlbg=="
    )
    assert config.file_schema == SCHEMA
    assert (
        config.exclusion_list == REPO / "pipeline" / "config" / "excluded_objects.txt"
    )
    assert config.dbt_project_dir == DBT_PROJECT
    assert config.memory_request_mib == 4096
    # Every value but the code version and the endpoint, which is no secret.
    env = _environment()
    assert set(env.values()) - {VERSION, env["OTLP_ENDPOINT"]} <= config.secrets


# Verifies d009 R3
@pytest.mark.parametrize(
    "missing", [["OTLP_TOKEN"], ["OTLP_ENDPOINT"], ["OTLP_ENDPOINT", "OTLP_TOKEN"]]
)
def test_the_scheduled_config_without_its_otlp_variables_runs_with_no_copy(
    missing: list[str],
) -> None:
    env = _environment()
    for name in missing:
        env[name] = ""

    config = scheduled_config(env, root=REPO, memory_request_mib=4096)

    assert config.otlp is None
    assert "" not in config.secrets


# Verifies d008 R26
def test_the_one_off_config_holds_only_bronze_and_writes_locally() -> None:
    env = {
        "BRONZE_R2_ACCESS_KEY_ID": "bronze-id",
        "BRONZE_R2_SECRET_ACCESS_KEY": "bronze-secret",
    }

    config = one_off_config(env, root=REPO, memory_request_mib=4096)

    assert config.version == "unreleased"
    assert config.lakehouse.uri.startswith(str(config.work_dir.resolve()))
    assert config.lakehouse.storage_options == {}
    assert config.log_store is None
    assert config.publish is None
    assert config.heartbeat_url is None
    assert config.otlp is None
    assert config.secrets == frozenset({"bronze-id", "bronze-secret"})
    assert config.file_schema == SCHEMA


def test_the_committed_exclusion_list_holds_only_valid_bronze_keys() -> None:
    # A key that breaks the bronze key contract would never match the object it
    # means to exclude, so the pipeline would stay halted after its deployment.
    text = (REPO / "pipeline" / "config" / "excluded_objects.txt").read_text(
        encoding="utf-8"
    )

    keys = parse_exclusion_list(text)

    for key in keys:
        parse_bronze_key(key)


def test_each_one_off_config_starts_from_its_own_empty_lakehouse() -> None:
    env = {
        "BRONZE_R2_ACCESS_KEY_ID": "bronze-id",
        "BRONZE_R2_SECRET_ACCESS_KEY": "bronze-secret",
    }

    first = one_off_config(env, root=REPO, memory_request_mib=4096)
    second = one_off_config(env, root=REPO, memory_request_mib=4096)

    assert first.work_dir != second.work_dir
    assert first.lakehouse.uri != second.lakehouse.uri
    assert not Path(first.lakehouse.uri).exists()
    assert not Path(second.lakehouse.uri).exists()


class _BuildReached(Exception):
    """Raised by the stand-in for dbt once it has seen the batch's inputs."""


# The versions of two stations in the lakehouse: ambici 1 has three, the first
# and the second ended before the captures, and bicing 1 has one inferred member.
_STORED_VERSIONS = [
    ("k1", "ambici", "1", 20, datetime(2026, 10, 1, tzinfo=UTC), datetime(2026, 10, 5, tzinfo=UTC)),
    ("k2", "ambici", "1", 22, datetime(2026, 10, 5, tzinfo=UTC), datetime(2026, 10, 10, tzinfo=UTC)),
    ("k3", "ambici", "1", 24, datetime(2026, 10, 10, tzinfo=UTC), None),
    ("k4", "bicing", "1", None, datetime(2026, 10, 20, tzinfo=UTC), None),
]  # fmt: skip


def _seed_station_versions(config: RunConfig) -> None:
    """Store ``_STORED_VERSIONS`` in ``dim_station``."""
    con = duckdb.connect()
    con.execute(
        "create table v (station_key varchar, system varchar, station_id varchar, "
        "name varchar, latitude double, longitude double, capacity integer, "
        "has_plus_p boolean, is_inferred boolean, valid_from timestamptz, "
        "valid_to timestamptz, run_id varchar, code_version varchar)"
    )
    for key, system, station_id, capacity, valid_from, valid_to in _STORED_VERSIONS:
        con.execute(
            "insert into v values (?, ?, ?, 'Station', 41.4, 2.1, ?, false, ?, ?, ?, "
            "'run-1', 'abc123')",
            [key, system, station_id, capacity, capacity is None, valid_from, valid_to],
        )
    merge_station_versions(ensure_tables(config.lakehouse), con.table("v"))


def _handed_over_keys(
    config: RunConfig, tmp_path: Path, monkeypatch: pytest.MonkeyPatch, keys: list[str]
) -> set[str]:
    """Commit one batch of ``keys`` and return the station keys dbt is handed.

    The stand-in for dbt reads ``dim_station_batch`` as it stands before the
    first build and stops the batch there, so no later step's work is needed.
    """
    seen: set[str] = set()

    def stop_at_the_build(*args: Any, **kwargs: Any) -> list[NodeResult]:
        path = kwargs["variables"]["dim_station_batch_file"]
        rows = duckdb.connect().execute(f"select station_key from '{path}'").fetchall()
        seen.update(row[0] for row in rows)
        raise _BuildReached

    monkeypatch.setattr("bikesharing.shell.run.dbt_build", stop_at_the_build)
    _seed_station_versions(config)
    work = tmp_path / "work"
    work.mkdir(parents=True)
    batch = Batch(
        number=1,
        feed=parse_bronze_key(keys[0]).feed,
        objects=tuple(parse_bronze_key(key) for key in keys),
    )
    state = _Run(
        config=config,
        run_id="run-test",
        log=EventLog(
            RunContext(run_id="run-test", version=VERSION), frozenset(), io.StringIO()
        ),
        paths=DbtPaths(
            project_dir=DBT_PROJECT,
            scratch_database=work / "scratch.duckdb",
            allowed_directory=work,
            temp_directory=work / "spill",
            duckdb_memory_limit_mib=256,
        ),
        inputs=_Inputs(
            bronze=work / "bronze",
            empty=work / "empty.json",
            processed_objects_recent=work / "processed_objects_recent.parquet",
            latest_station_count_all=work / "latest_station_count_all.parquet",
            dim_station_current=work / "dim_station_current.parquet",
            dim_station_batch=work / "dim_station_batch.parquet",
            station_stock_since=work / "station_stock_since.parquet",
            processed_objects_day=work / "processed_objects_day.parquet",
            station_stock_day=work / "station_stock_day.parquet",
            fct_system_capture_day=work / "fct_system_capture_day.parquet",
            dim_date_days=work / "dim_date_days.parquet",
            fct_episode_running=work / "fct_episode_running.parquet",
        ),
    )
    state.inputs.empty.touch()
    with pytest.raises(_BuildReached):
        _commit_batch(state, ensure_tables(config.lakehouse), batch)
    return seen


# Verifies d016 R20
@pytest.mark.parametrize("keys", [INFORMATION, BATCH_2], ids=["information", "status"])
def test_a_batch_of_either_feed_hands_dbt_every_stored_version(
    config: RunConfig,
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    keys: list[str],
) -> None:
    seen = _handed_over_keys(config, tmp_path, monkeypatch, keys)

    # k2 ended before the status batch's captures and is not its station's
    # first: the end of a version is read from the next one, so dbt needs them all.
    assert seen == {"k1", "k2", "k3", "k4"}


FIXED_TABLES: list[TableName] = [
    "dim_date",
    "dim_time_of_day",
    "dim_system",
    "plus_p_list",
]


def _rows(delta_path: Path, table: TableName, sql: str) -> list[tuple[Any, ...]]:
    """Return the rows ``sql`` selects from ``table``, registered as ``t``."""
    delta = DeltaTable(str(delta_path.resolve() / TABLE_PATHS[table]))
    result = Table.from_arrow(QueryBuilder().register("t", delta).execute(sql))
    columns = [result[name].to_pylist() for name in result.column_names]
    return sorted(zip(*columns, strict=True))


def _information_stations(bronze_folder: Path, key: str) -> set[str]:
    """Return the IDs of the stations a ``station_information`` object lists."""
    body = json.loads(gzip.decompress((bronze_folder / key).read_bytes()))
    return {str(station["station_id"]) for station in body["data"]["stations"]}


def test_a_run_writes_the_fixed_tables_once_per_code_version(
    config: RunConfig, tmp_path: Path, delta_path: Path
) -> None:
    run(config)
    run(config)

    first, second = _runs(tmp_path)
    assert [e["table"] for e in _named(first, "fixed_table_written")] == FIXED_TABLES
    assert _named(second, "fixed_table_written") == []
    for table in FIXED_TABLES:
        assert _rows(delta_path, table, "select distinct code_version from t") == [
            (VERSION,)
        ]


def test_a_run_processes_station_information_before_station_status(
    config: RunConfig, tmp_path: Path, bronze_folder: Path, delta_path: Path
) -> None:
    outcome = run(config)

    events = _events(tmp_path)
    assert outcome == "succeeded"
    assert _processed(delta_path) == set(INFORMATION + AMBICI + BICING)
    assert [e["feed"] for e in _named(events, "batch_started")] == [
        "station_information",
        "station_status",
        "station_status",
    ]
    attributed = _rows(
        delta_path,
        "dim_station",
        "select system, count(*) from t where not is_inferred group by system",
    )
    assert attributed == [
        (key.split("/")[1], len(_information_stations(bronze_folder, key)))
        for key in INFORMATION
    ]


# Verifies d016 R3
def test_a_station_missing_from_station_information_gets_an_inferred_version(
    config: RunConfig, bronze_folder: Path, delta_path: Path
) -> None:
    run(config)

    inferred = _rows(
        delta_path,
        "dim_station",
        "select system, station_id, name from t where is_inferred",
    )
    assert [(system, name) for system, _, name in inferred] == [
        ("ambici", "Unknown"),
        ("bicing", "Unknown"),
    ]
    for (system, station_id, _), key in zip(inferred, INFORMATION, strict=True):
        assert key.startswith(f"raw/{system}/")
        assert station_id not in _information_stations(bronze_folder, key)


def test_a_failed_station_information_batch_skips_its_feed_and_the_counts_go_on(
    config: RunConfig, tmp_path: Path, bronze_folder: Path, delta_path: Path
) -> None:
    (bronze_folder / INFORMATION[0]).write_bytes(b"not gzip")

    outcome = run(config)

    events = _events(tmp_path)
    assert outcome == "failed"
    assert [e["feed"] for e in _named(events, "batch_failed")] == [
        "station_information"
    ]
    assert _processed(delta_path) == set(AMBICI + BICING)
    assert _named(events, "file_built")
    # With no attributes stored, every counted station has an inferred version.
    assert _rows(delta_path, "dim_station", "select bool_and(is_inferred) from t") == [
        (True,)
    ]


def _system_captures(delta_path: Path) -> list[tuple[Any, ...]]:
    """Return ``fct_system_capture`` with no ``run_id``, which each run sets."""
    return _rows(
        delta_path,
        "fct_system_capture",
        "select system, captured_at, local_date, local_minute, num_stations, "
        "num_stations_frozen, num_stations_compared, num_stations_over_capacity, "
        "lateness_seconds, num_vehicles_at_stations, has_volume_drop, "
        "is_from_archive, code_version from t",
    )


def test_a_run_writes_one_system_capture_per_capture(
    config: RunConfig, delta_path: Path
) -> None:
    outcome = run(config)

    assert outcome == "succeeded"
    captures = _rows(
        delta_path,
        "fct_system_capture",
        "select system, captured_at, num_stations from t",
    )
    assert [(system, at.astimezone(UTC)) for system, at, _ in captures] == [
        (key.split("/")[1], _instant(key)) for key in AMBICI + BICING
    ]
    # Each row sums its own capture's stations, and no other's.
    assert captures == _rows(
        delta_path,
        "station_stock",
        "select system, captured_at, count(*) from t group by system, captured_at",
    )


def test_a_batch_cut_after_its_counts_writes_the_same_system_captures_when_run_again(
    config: RunConfig,
    tmp_path: Path,
    delta_path: Path,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    def stop(*_: object, **__: object) -> None:
        raise RuntimeError("stopped before fct_system_capture")

    uncut_path = tmp_path / "uncut"
    run(replace(config, lakehouse=local_lakehouse(uncut_path)))
    with monkeypatch.context() as patch:
        patch.setattr("bikesharing.shell.run.merge_system_captures", stop)
        stopped = run(config)
    counts_after_stop = _stock_rows(delta_path)
    captures_after_stop = _capture_rows(delta_path)

    completed = run(config)

    assert (stopped, completed) == ("failed", "succeeded")
    # The counts were committed before the cut, and the captures were not.
    assert counts_after_stop > 0
    assert captures_after_stop == 0
    assert _system_captures(delta_path) == _system_captures(uncut_path)


def _latest_counts(delta_path: Path) -> list[tuple[Any, ...]]:
    """Return ``latest_station_count`` with no ``run_id``, which each run sets.

    A null vehicle count, that of a station out of service, reads as -1, so that
    the rows can be sorted.
    """
    return _rows(
        delta_path,
        "latest_station_count",
        "select system, station_id, captured_at, "
        "coalesce(num_vehicles_available, -1) as num_vehicles_available, "
        "num_docks_available, is_renting, is_returning, last_reported, "
        "code_version from t",
    )


# Verifies TR82
def test_a_run_keeps_the_latest_count_of_each_station(
    config: RunConfig, delta_path: Path
) -> None:
    outcome = run(config)

    assert outcome == "succeeded"
    latest = _rows(
        delta_path,
        "latest_station_count",
        "select system, station_id, captured_at from t",
    )
    assert latest
    assert latest == _rows(
        delta_path,
        "station_stock",
        "select system, station_id, max(captured_at) as captured_at from t "
        "group by system, station_id",
    )


def test_a_batch_cut_after_its_counts_keeps_the_same_latest_counts_when_run_again(
    config: RunConfig,
    tmp_path: Path,
    delta_path: Path,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    def stop(*_: object, **__: object) -> None:
        raise RuntimeError("stopped before latest_station_count")

    uncut_path = tmp_path / "uncut"
    run(replace(config, lakehouse=local_lakehouse(uncut_path)))
    with monkeypatch.context() as patch:
        patch.setattr("bikesharing.shell.run.merge_latest_station_counts", stop)
        stopped = run(config)
    counts_after_stop = _stock_rows(delta_path)
    latest_after_stop = _latest_counts(delta_path)

    completed = run(config)

    assert (stopped, completed) == ("failed", "succeeded")
    # The counts were committed before the cut, and the latest ones were not.
    assert counts_after_stop > 0
    assert latest_after_stop == []
    assert _latest_counts(delta_path) == _latest_counts(uncut_path)


# A station_information object captured between AMBICI's first and second counts,
# and one captured after its last.
LATE_INFORMATION = "raw/ambici/station_information/2026-10-19/20261019T085815Z.json.gz"
UP_TO_DATE_INFORMATION = (
    "raw/ambici/station_information/2026-10-19/20261019T091745Z.json.gz"
)


def _add_changed_information(bronze_folder: Path, key: str) -> str:
    """Add an AMBici ``station_information`` object that changes one station's capacity.

    The object is the fixture's with that change alone. Return the ID of the
    station, which every AMBICI object counts.
    """
    counted = json.loads(gzip.decompress((bronze_folder / AMBICI[0]).read_bytes()))
    counted_ids = {str(s["station_id"]) for s in counted["data"]["stations"]}
    changed: list[str] = []

    def change(stations: list[dict[str, Any]]) -> None:
        station = next(s for s in stations if str(s["station_id"]) in counted_ids)
        station["capacity"] += 1
        changed.append(str(station["station_id"]))

    shutil.copyfile(bronze_folder / INFORMATION[0], bronze_folder / key)
    _rewrite(bronze_folder / key, change)
    return changed[0]


def _stock_version(delta_path: Path) -> int:
    """Return the version of ``station_stock``."""
    return DeltaTable(
        str(delta_path.resolve() / TABLE_PATHS["station_stock"])
    ).version()


def _count_keys(delta_path: Path) -> dict[tuple[str, str, datetime], str]:
    """Return the ``station_key`` of every count, by its natural key."""
    rows = _rows(
        delta_path,
        "station_stock",
        "select system, station_id, captured_at, station_key from t",
    )
    return {(row[0], row[1], row[2].astimezone(UTC)): row[3] for row in rows}


def _versions_of(delta_path: Path, station_id: str) -> list[str]:
    """Return the keys of an AMBici station's versions, oldest first."""
    rows = _rows(
        delta_path,
        "dim_station",
        "select valid_from, station_key from t "
        f"where system = 'ambici' and station_id = '{station_id}'",
    )
    return [key for _, key in rows]


def _instant(key: str) -> datetime:
    """Return the capture instant of a bronze key."""
    return parse_bronze_key(key).captured_at


# Verifies d016 R37
def test_a_station_change_processed_after_the_counts_it_affects_relinks_them(
    config: RunConfig, tmp_path: Path, bronze_folder: Path, delta_path: Path
) -> None:
    run(config)
    before = _count_keys(delta_path)
    station_id = _add_changed_information(bronze_folder, LATE_INFORMATION)

    outcome = run(config)

    assert outcome == "succeeded"
    old, new = _versions_of(delta_path, station_id)
    after = _count_keys(delta_path)
    assert [after["ambici", station_id, _instant(key)] for key in AMBICI] == [
        old,
        new,
        new,
    ]
    # Every other count keeps its key, and no count is added.
    relinked = {("ambici", station_id, _instant(key)) for key in AMBICI[1:]}
    assert after == before | dict.fromkeys(relinked, new)
    committed = _named(_events(tmp_path), "batch_committed")
    assert [e["rows_inserted"] for e in committed] == [0]


# Verifies d016 R37
def test_a_batch_cut_after_its_station_versions_relinks_when_processed_again(
    config: RunConfig,
    bronze_folder: Path,
    delta_path: Path,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    def stop(*_: object, **__: object) -> None:
        raise RuntimeError("stopped before the relink")

    run(config)
    station_id = _add_changed_information(bronze_folder, LATE_INFORMATION)
    with monkeypatch.context() as patch:
        patch.setattr("bikesharing.shell.run.relink_station_stock", stop)
        stopped = run(config)
    old, new = _versions_of(delta_path, station_id)
    cut = _count_keys(delta_path)

    completed = run(config)

    assert (stopped, completed) == ("failed", "succeeded")
    # The versions were committed before the cut, and the counts were not.
    assert {cut["ambici", station_id, _instant(key)] for key in AMBICI} == {old}
    after = _count_keys(delta_path)
    assert {after["ambici", station_id, _instant(key)] for key in AMBICI[1:]} == {new}
    assert _versions_of(delta_path, station_id) == [old, new]


# Verifies d016 R37
def test_a_relinked_batch_processed_again_writes_no_count(
    config: RunConfig,
    bronze_folder: Path,
    delta_path: Path,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    def stop(*_: object) -> None:
        raise RuntimeError("stopped before recording the batch")

    run(config)
    unlinked = _stock_version(delta_path)
    _add_changed_information(bronze_folder, LATE_INFORMATION)
    with monkeypatch.context() as patch:
        patch.setattr("bikesharing.shell.run.record_processed", stop)
        run(config)
    relinked = _stock_version(delta_path)

    completed = run(config)

    assert completed == "succeeded"
    assert LATE_INFORMATION in _processed(delta_path)
    assert relinked == unlinked + 1
    assert _stock_version(delta_path) == relinked


def test_station_information_up_to_date_reads_no_count_to_relink(
    config: RunConfig,
    bronze_folder: Path,
    delta_path: Path,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    calls: list[object] = []

    def record(_: object, since: object) -> None:
        calls.append(since)
        raise RuntimeError("no count should be read")

    run(config)
    before = _count_keys(delta_path)
    station_id = _add_changed_information(bronze_folder, UP_TO_DATE_INFORMATION)
    monkeypatch.setattr("bikesharing.shell.run.station_keys_since", record)

    outcome = run(config)

    assert outcome == "succeeded"
    assert calls == []
    assert len(_versions_of(delta_path, station_id)) == 2
    assert _count_keys(delta_path) == before


# 05:00 in Europe/Madrid (CEST) on the day after BICING's captures: the first of
# the day's four attempts at the daily update, a cadence apart.
DAILY_START = datetime(2026, 10, 23, 3, 0, tzinfo=UTC)
LAST_ATTEMPT = DAILY_START + 3 * RUN_SETTINGS.cadence
# The last day each system has computed. With AMBICI's captures of the two days
# after its fixtures, the days still missing are the 19th and the 20th; BICING's
# only one is the 21st, with no capture.
COMPUTED: dict[System, date] = {
    "ambici": date(2026, 10, 18),
    "bicing": date(2026, 10, 20),
}
DAILY_TABLES: list[TableName] = ["fct_daily_fleet", "fct_episode"]


def _miss_closed_days(config: RunConfig, bronze_folder: Path) -> None:
    """Leave closed days with no row in ``computed_days``, for the run to compute."""
    for days in (1, 2):
        captured_at = _instant(AMBICI[0]) + timedelta(days=days)
        folder = bronze_folder / (
            f"raw/ambici/station_status/{captured_at.date().isoformat()}"
        )
        folder.mkdir()
        copy = folder / f"{captured_at:%Y%m%dT%H%M%SZ}.json.gz"
        shutil.copyfile(bronze_folder / AMBICI[0], copy)
        _rewrite(copy, functools.partial(_report_later, days=days))
    tables = ensure_tables(config.lakehouse)
    for system, local_date in COMPUTED.items():
        for table in DAILY_TABLES:
            record_computed_day(
                tables,
                table=table,
                system=system,
                local_date=local_date,
                computed_at=NOW,
                run_id="run-0",
                code_version=VERSION,
            )


def _report_later(stations: list[dict[str, Any]], *, days: int) -> None:
    """Move each station's last report, so that its count is not a frozen one."""
    for station in stations:
        station["last_reported"] += days * 86_400


def _gold_days(events: list[dict[str, Any]], name: str) -> list[tuple[str, str, str]]:
    """Return the table, system and day of each event ``name``, in their order."""
    return [(e["table"], e["system"], e["local_date"]) for e in _named(events, name)]


def _computed_days(delta_path: Path) -> set[tuple[str, str, str]]:
    """Return the days the runs recorded, without those of ``COMPUTED``."""
    rows = _rows(
        delta_path,
        "computed_days",
        "select table_name, system, local_date from t where run_id <> 'run-0'",
    )
    return {(table, system, day.isoformat()) for table, system, day in rows}


def _episodes(delta_path: Path) -> list[tuple[Any, ...]]:
    """Return ``fct_episode`` with no ``run_id``, which each run sets."""
    return _rows(
        delta_path,
        "fct_episode",
        "select system, station_id, episode_type, started_at, local_date, "
        "ended_at, is_running, code_version from t",
    )


# Verifies d016 R19
def test_a_run_in_the_daily_window_computes_each_missing_closed_day_oldest_first(
    config: RunConfig, tmp_path: Path, bronze_folder: Path, delta_path: Path
) -> None:
    _miss_closed_days(config, bronze_folder)

    outcome = run(_at(config, DAILY_START))

    events = _events(tmp_path)
    computed = _gold_days(events, "gold_day_computed")
    assert outcome == "succeeded"
    # The captures of the 21st and the 22nd are those of a day still open.
    assert computed == [
        ("fct_daily_fleet", "ambici", "2026-10-19"),
        ("fct_daily_fleet", "ambici", "2026-10-20"),
        ("fct_episode", "ambici", "2026-10-19"),
        ("fct_episode", "ambici", "2026-10-20"),
        ("fct_daily_fleet", "bicing", "2026-10-21"),
        ("fct_episode", "bicing", "2026-10-21"),
    ]
    assert _computed_days(delta_path) == set(computed)
    # The episode of the 19th is ended by the day after it, which starts one
    # more; a day with no capture is recorded with no row.
    assert [e["rows"] for e in _named(events, "gold_day_computed")] == [
        1, 1, 1, 2, 0, 0,
    ]  # fmt: skip
    assert _rows(
        delta_path,
        "fct_daily_fleet",
        "select system, local_date, is_complete from t",
    ) == [
        ("ambici", date(2026, 10, 19), False),
        ("ambici", date(2026, 10, 20), False),
    ]
    assert [(day, running) for *_, day, _, running, _ in _episodes(delta_path)] == [
        (date(2026, 10, 19), False),
        (date(2026, 10, 20), True),
    ]
    names = [e["event"] for e in events]
    assert names.index("batch_committed") < names.index("gold_day_computed")
    assert names.index("gold_day_computed") < names.index("file_built")


@pytest.mark.parametrize(
    ("start", "budget"),
    [
        (DAILY_START - timedelta(seconds=1), timedelta(hours=1)),
        (LAST_ATTEMPT + RUN_SETTINGS.cadence, timedelta(hours=1)),
        # In the window, but with no time left once its batches are done.
        (DAILY_START, timedelta(0)),
    ],
    ids=["before-the-window", "after-the-window", "no-time-left"],
)
def test_a_run_outside_the_daily_window_or_its_time_computes_no_day(
    config: RunConfig,
    tmp_path: Path,
    bronze_folder: Path,
    delta_path: Path,
    start: datetime,
    budget: timedelta,
) -> None:
    _miss_closed_days(config, bronze_folder)
    run(config)

    outcome = run(_at(config, start, time_budget=budget))

    assert outcome == "succeeded"
    names = {e["event"] for e in _events(tmp_path)}
    assert names.isdisjoint({"gold_day_computed", "gold_day_failed"})
    assert _computed_days(delta_path) == set()


@pytest.mark.parametrize(
    ("start", "status", "level", "expected"),
    [
        (DAILY_START, "retrying", "warn", "succeeded"),
        (LAST_ATTEMPT, "given_up", "error", "failed"),
    ],
    ids=["first-attempt", "last-attempt"],
)
def test_a_failed_day_stops_its_table_and_system_and_nothing_else(
    config: RunConfig,
    tmp_path: Path,
    bronze_folder: Path,
    delta_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    start: datetime,
    status: str,
    level: str,
    expected: str,
) -> None:
    cause = "Binder Error: the first day fails"
    fleet_builds = 0

    def fail_the_first_fleet_day(*args: Any, **kwargs: Any) -> list[NodeResult]:
        nonlocal fleet_builds
        results = dbt_build(*args, **kwargs)
        if kwargs["select"] != "fct_daily_fleet":
            return results
        fleet_builds += 1
        if fleet_builds > 1:
            return results
        return [replace(result, status="error", message=cause) for result in results]

    monkeypatch.setattr("bikesharing.shell.run.dbt_build", fail_the_first_fleet_day)
    _miss_closed_days(config, bronze_folder)

    outcome = run(_at(config, start))

    events = _events(tmp_path)
    assert outcome == expected
    assert _gold_days(events, "gold_day_failed") == [
        ("fct_daily_fleet", "ambici", "2026-10-19")
    ]
    failed = _named(events, "gold_day_failed")[0]
    assert (failed["status"], failed["level"]) == (status, level)
    assert failed["error_type"] == "GoldBuildFailed"
    assert cause in failed["error"]
    computed = _gold_days(events, "gold_day_computed")
    assert computed == [
        ("fct_episode", "ambici", "2026-10-19"),
        ("fct_episode", "ambici", "2026-10-20"),
        ("fct_daily_fleet", "bicing", "2026-10-21"),
        ("fct_episode", "bicing", "2026-10-21"),
    ]
    assert _computed_days(delta_path) == set(computed)
    assert _named(events, "file_built")


ALL_MISSING_DAYS = {
    ("fct_daily_fleet", "ambici", "2026-10-19"),
    ("fct_daily_fleet", "ambici", "2026-10-20"),
    ("fct_episode", "ambici", "2026-10-19"),
    ("fct_episode", "ambici", "2026-10-20"),
    ("fct_daily_fleet", "bicing", "2026-10-21"),
    ("fct_episode", "bicing", "2026-10-21"),
}


@pytest.mark.parametrize(
    ("start", "computed_before", "status", "expected"),
    [
        (DAILY_START, False, "retrying", "succeeded"),
        (LAST_ATTEMPT, False, "given_up", "failed"),
        # The run cannot tell that no day was missing, so it fails too.
        (LAST_ATTEMPT, True, "given_up", "failed"),
    ],
    ids=["first-attempt", "last-attempt", "last-attempt-with-no-day-missing"],
)
def test_a_failed_read_of_the_computed_days_stops_its_table_and_system_alone(
    config: RunConfig,
    tmp_path: Path,
    bronze_folder: Path,
    delta_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    start: datetime,
    computed_before: bool,
    status: str,
    expected: str,
) -> None:
    def fail_for_ambici_fleet(
        tables: Tables, table: TableName, system: System
    ) -> list[date]:
        if (table, system) == ("fct_daily_fleet", "ambici"):
            raise OSError("R2 did not answer")
        return computed_local_dates(tables, table, system)

    _miss_closed_days(config, bronze_folder)
    if computed_before:
        run(_at(config, DAILY_START))
    with monkeypatch.context() as patch:
        patch.setattr(
            "bikesharing.shell.run.computed_local_dates", fail_for_ambici_fleet
        )
        outcome = run(_at(config, start))
    events = _events(tmp_path)
    computed_after_failure = _computed_days(delta_path)

    run(_at(config, DAILY_START + timedelta(days=1)))

    assert outcome == expected
    # With the missing days unknown, the failure is that of the last closed one.
    assert _gold_days(events, "gold_day_failed") == [
        ("fct_daily_fleet", "ambici", "2026-10-20")
    ]
    assert _named(events, "gold_day_failed")[0]["status"] == status
    assert _named(events, "file_built")
    unread = {
        day for day in ALL_MISSING_DAYS if day[:2] == ("fct_daily_fleet", "ambici")
    }
    assert computed_after_failure == (
        ALL_MISSING_DAYS if computed_before else ALL_MISSING_DAYS - unread
    )
    # The next day's update leaves no day missing.
    assert _computed_days(delta_path) == ALL_MISSING_DAYS


def test_a_day_cut_before_its_record_gives_the_same_rows_when_computed_again(
    config: RunConfig,
    tmp_path: Path,
    bronze_folder: Path,
    delta_path: Path,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    def stop(*_: object, **__: object) -> None:
        raise RuntimeError("stopped before computed_days")

    uncut = replace(config, lakehouse=local_lakehouse(tmp_path / "uncut"))
    _miss_closed_days(config, bronze_folder)
    shutil.copytree(delta_path, tmp_path / "uncut")
    run(_at(uncut, DAILY_START))
    with monkeypatch.context() as patch:
        patch.setattr("bikesharing.shell.run.record_computed_day", stop)
        run(_at(config, DAILY_START))
    recorded_after_stop = _computed_days(delta_path)
    episodes_after_stop = _episodes(delta_path)

    run(_at(config, DAILY_START + RUN_SETTINGS.cadence))

    # The first day's rows were committed before the cut, and its record was not.
    assert recorded_after_stop == set()
    assert len(episodes_after_stop) == 1
    assert _computed_days(delta_path) == _computed_days(tmp_path / "uncut")
    assert _episodes(delta_path) == _episodes(tmp_path / "uncut")


def _store_episode(config: RunConfig, station_id: str) -> None:
    """Store an ended BICING episode of the 18th, in a commit and a file of its own."""
    started_at = datetime(2026, 10, 18, 10, 0, tzinfo=UTC)
    rows = duckdb.connect().sql(
        "select 'bicing' as system, $station_id as station_id, "
        "'Empty' as episode_type, $started_at::timestamptz as started_at, "
        "'k1' as station_key, date '2026-10-18' as local_date, "
        "720::smallint as local_minute, "
        "$started_at::timestamptz + interval 5 minutes as ended_at, "
        "5::double as duration_minutes, true as is_start_seen, "
        "false as is_duration_minimum, false as is_running, "
        "'run-0' as run_id, 'abc123' as code_version",
        params={"station_id": station_id, "started_at": started_at},
    )
    merge_episodes(
        ensure_tables(config.lakehouse),
        rows,
        system="bicing",
        start_dates=[started_at.date()],
    )


def test_the_daily_update_compacts_a_partition_of_fct_episode_with_two_files(
    config: RunConfig, tmp_path: Path, delta_path: Path
) -> None:
    _store_episode(config, "1")
    _store_episode(config, "2")

    outcome = run(_at(config, DAILY_START))

    compacted = [
        (e["partitions"], e["files_removed"], e["files_added"])
        for e in _named(_events(tmp_path), "table_compacted")
        if e["table"] == "fct_episode"
    ]
    assert outcome == "succeeded"
    assert compacted == [(1, 2, 1)]
    assert [row[1] for row in _episodes(delta_path)] == ["1", "2"]
