"""Builds each function's configuration from its environment and runs the pipeline end to end.

A run first writes the fixed tables a new code version has not written (d016,
Storage of the new tables). It then discovers the pending bronze objects of each
feed, processes them oldest first in bounded batches of one feed, those of
station_information before those of station_status, compacting the tables after
each, and builds, validates and deploys the published file from the
lakehouse's committed state (d008, Bronze reading and Publishing; d010,
Compaction). The run that starts in the daily maintenance window then applies
retention, vacuums and cleans the tables' logs before publishing (d010, Daily
maintenance), and the runs that start in the daily update's window compute the
closed days the daily tables of gold miss (d016, When gold is updated). A batch
of station_information that does not commit skips the rest of its feed (d016,
Reading station_information); one of station_status stops the run with no
further batch and no publishing, so the next run retries it (d008 D9, A failed
batch halts the pipeline until T060.5).
The run logs every step as an event, uploads its log at its end, pings its
heartbeat check and copies its events to Grafana, and it never raises: every failure ends as a failed outcome
(d008, Observability).
"""

import contextlib
import functools
import gzip
import json
import resource
import shutil
import sys
import tempfile
import uuid
from collections.abc import Callable, Iterator, Mapping, Sequence
from dataclasses import dataclass, field
from datetime import UTC, date, datetime, timedelta
from pathlib import Path
from typing import Final, Literal, cast

from obstore.store import ObjectStore

from bikesharing.core import events, settings
from bikesharing.core.batching import (
    Batch,
    may_start_batch,
    plan_batches,
    stage_drained,
    within_end_instant,
)
from bikesharing.core.closed_day_gold import (
    is_daily_update_run,
    is_last_attempt,
    missing_days,
)
from bikesharing.core.delta_maintenance import (
    first_open_day,
    is_maintenance_run,
    partitions_to_compact,
    partitions_to_delete,
    retention_start,
    table_due,
)
from bikesharing.core.discovery import (
    BronzeObject,
    parse_exclusion_list,
    pending_objects,
    plan_listing,
)
from bikesharing.core.events import (
    Event,
    MaintenanceTask,
    RunContext,
    SystemDiscovery,
)
from bikesharing.core.published_file import (
    build_published_file,
    validate_published_file,
)
from bikesharing.core.read_schema import (
    STATION_FIELDS,
    STATION_INFORMATION_COLUMNS,
    STATION_STATUS_COLUMNS,
)
from bikesharing.core.settings import SYSTEMS, TABLE_PATHS, System, TableName
from bikesharing.core.verdict import (
    NodeResult,
    failure_cause,
    is_insert_only,
    judge_batch,
    rule_id,
)
from bikesharing.shell import duckdb_session
from bikesharing.shell.dbt_runner import DbtPaths, dbt_build
from bikesharing.shell.delta import (
    DATE_PARTITION,
    Lakehouse,
    ProcessedObject,
    Tables,
    cleanup_log,
    compact,
    compact_table,
    computed_local_dates,
    current_station_versions,
    dates,
    delete_partitions,
    ensure_tables,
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
    running_episodes,
    stale_fixed_tables,
    station_keys_since,
    station_stock_day,
    station_versions,
    system_captures,
    table_files,
    table_partitions,
    vacuum,
)
from bikesharing.shell.event_log import EventLog
from bikesharing.shell.heartbeat import Signal, ping
from bikesharing.shell.otlp_exporter import OtlpTarget, send_logs
from bikesharing.shell.publishing import deploy_page, write_published_file
from bikesharing.shell.r2 import download_batch, list_keys, r2_store, upload_log
from bikesharing.shell.run_settings import RUN_SETTINGS

# The paths a run reads under its root: the repository locally and in tests,
# /repo in Modal's image, which holds the same relative paths.
_DBT_PROJECT: Final = Path("pipeline") / "dbt"
_EXCLUSION_LIST: Final = Path("pipeline") / "config" / "excluded_objects.txt"
_WEB: Final = Path("web")
_FILE_SCHEMA: Final = Path("contracts") / "latest-station-count.schema.json"

# The Worker's assets directory, as web/wrangler.jsonc declares it.
_ASSETS_DIR: Final = "public"
# The window over which capture_volume takes each capture's median, so the
# history holds the captures before the batch's first one in that window
# (d008 #14, Transformation in dbt). The description of processed_objects_recent
# in dbt's sources states these days, so both change together.
_VOLUME_WINDOW: Final = timedelta(days=7)
_CHECKED_STATUSES: Final = frozenset({"pass", "warn", "fail", "error"})
# Each feed's read schema, per system, which its bronze sources read with.
_READ_COLUMNS: Final[Mapping[str, Mapping[System, Mapping[str, str]]]] = {
    "station_information": STATION_INFORMATION_COLUMNS,
    "station_status": STATION_STATUS_COLUMNS,
}
# The tables each feed's batch writes, compacted after it commits (d016, run.py).
_BATCH_TABLES: Final[Mapping[str, tuple[TableName, ...]]] = {
    "station_information": ("dim_station", "station_stock", "processed_objects"),
    "station_status": (
        "dim_station",
        "station_stock",
        "fct_system_capture",
        "latest_station_count",
        "processed_objects",
    ),
}
# The daily tables of gold, computed in this order for each system.
_DAILY_TABLES: Final[tuple[TableName, ...]] = ("fct_daily_fleet", "fct_episode")
# Each feed's batch builds the models it hands inputs to and their parents; a
# batch of counts also builds dim_station, for the inferred members of the
# stations it counts before their attributes arrive (d016, dbt_runner).
_BATCH_SELECTION: Final[Mapping[str, str]] = {
    "station_information": "+dim_station",
    "station_status": (
        "+station_stock capture_volume schema_drift +dim_station "
        "fct_system_capture latest_station_count"
    ),
}
# The model a batch of station_information also builds when it may change the
# version of counts already stored; otherwise its input is not written (d016,
# run.py).
_RELINK_MODEL: Final = "station_stock_relink"


class GoldBuildFailed(RuntimeError):
    """The gold layer's build ended with a node in ``fail`` or ``error``."""


@dataclass(frozen=True, slots=True)
class PublishTarget:
    """Where and how a run deploys the page with the published file.

    Attributes
    ----------
    web_dir : Path
        The page's component, holding ``wrangler.jsonc`` and the locked
        ``wrangler``.
    account_id : str
        The Cloudflare account the page is deployed to.
    api_token : str
        The pipeline's Cloudflare token; a secret.
    """

    web_dir: Path
    account_id: str
    api_token: str


@dataclass(frozen=True, slots=True)
class RunConfig:
    """Everything a run needs, built by ``scheduled_config`` or ``one_off_config``.

    Attributes
    ----------
    version : str
        The code version every row and event carries.
    bronze : ObjectStore
        The bronze bucket's store.
    lakehouse : Lakehouse
        Where the Delta tables live.
    log_store : ObjectStore or None
        The store the run's log object is uploaded to; None uploads nothing.
    publish : PublishTarget or None
        Where the page is deployed; None deploys nothing.
    heartbeat_url : str or None
        The heartbeat check's ping URL, a secret; None pings nothing.
    secrets : frozenset[str]
        The value of every secret the run holds, redacted from its events.
    file_schema : Mapping[str, object]
        The published file's JSON Schema, which every run validates against.
    dbt_project_dir : Path
        The dbt project.
    exclusion_list : Path
        The list of bronze objects never processed.
    work_dir : Path
        The folder under which each run creates its own work folder.
    memory_request_mib : int
        The memory the scheduled run is guaranteed, in MiB, which DuckDB's
        memory limit is taken from in every run, so that a one-off run spills at
        the same point as production.
    end_instant : datetime or None
        The end of the first load's current stage, or None for no stage.
    max_objects : int
        The batch bound.
    time_budget : timedelta
        The time after which the run opens no further batch.
    lookback : timedelta
        How far before the latest processed capture a listing starts.
    clock : Callable[[], datetime]
        The current instant, timezone-aware.
    maintenance_window : timedelta or None
        How long after ``MAINTENANCE_LOCAL_TIME`` a run that starts does the
        daily maintenance; None never does it.
    otlp : OtlpTarget or None
        Where the run's events are copied to Grafana at its end; None sends
        nothing.
    """

    version: str
    bronze: ObjectStore
    lakehouse: Lakehouse
    log_store: ObjectStore | None
    publish: PublishTarget | None
    heartbeat_url: str | None
    secrets: frozenset[str]
    file_schema: Mapping[str, object]
    dbt_project_dir: Path
    exclusion_list: Path
    work_dir: Path
    memory_request_mib: int
    end_instant: datetime | None
    max_objects: int
    time_budget: timedelta
    lookback: timedelta
    clock: Callable[[], datetime]
    maintenance_window: timedelta | None
    otlp: OtlpTarget | None = None


def _now() -> datetime:
    return datetime.now(UTC)


def _required(env: Mapping[str, str], name: str) -> str:
    """Return a variable of the environment, raising if it is missing or empty."""
    value = env.get(name, "")
    if not value:
        raise ValueError(f"{name} is missing or empty")
    return value


def _config(
    *,
    root: Path,
    memory_request_mib: int,
    work_dir: Path,
    version: str,
    bronze: ObjectStore,
    lakehouse: Lakehouse,
    log_store: ObjectStore | None,
    publish: PublishTarget | None,
    heartbeat_url: str | None,
    otlp: OtlpTarget | None,
    secrets: frozenset[str],
    maintenance_window: timedelta | None,
) -> RunConfig:
    """Return a run's configuration, with the core's constants and the paths under ``root``."""
    schema = json.loads((root / _FILE_SCHEMA).read_text(encoding="utf-8"))
    return RunConfig(
        version=version,
        bronze=bronze,
        lakehouse=lakehouse,
        log_store=log_store,
        publish=publish,
        heartbeat_url=heartbeat_url,
        secrets=secrets,
        file_schema=schema,
        dbt_project_dir=root / _DBT_PROJECT,
        exclusion_list=root / _EXCLUSION_LIST,
        work_dir=work_dir,
        memory_request_mib=memory_request_mib,
        end_instant=settings.END_INSTANT,
        max_objects=settings.MAX_OBJECTS_PER_BATCH,
        time_budget=RUN_SETTINGS.time_budget,
        lookback=settings.LISTING_LOOKBACK,
        clock=_now,
        maintenance_window=maintenance_window,
        otlp=otlp,
    )


def _work_dir() -> Path:
    return Path(tempfile.gettempdir()) / "bikesharing"


def scheduled_config(
    env: Mapping[str, str], *, root: Path, memory_request_mib: int
) -> RunConfig:
    """Build the scheduled function's configuration: R2's lakehouse, the page, the heartbeat and the copy to Grafana.

    Parameters
    ----------
    env : Mapping[str, str]
        The function's environment, holding ``CODE_VERSION`` and its secrets.
    root : Path
        The folder that holds ``pipeline/``, ``web/`` and ``contracts/``.
    memory_request_mib : int
        The memory the scheduled run is guaranteed, in MiB, which DuckDB's
        memory limit is taken from in every run, so that a one-off run spills at
        the same point as production.

    Returns
    -------
    RunConfig
        A run that writes the lakehouse and its log to ``bikesharing-lakehouse``,
        deploys the page, pings the heartbeat and sends its events to Grafana.

    Raises
    ------
    ValueError
        If ``CODE_VERSION`` or any secret but the OTLP pair is missing or empty:
        a run never starts without its code version (d008 #20, Environments
        and configuration). Without ``OTLP_ENDPOINT`` or ``OTLP_TOKEN`` the
        run starts and sends no copy.
    """
    version = _required(env, "CODE_VERSION")
    bronze_id = _required(env, "BRONZE_R2_ACCESS_KEY_ID")
    bronze_secret = _required(env, "BRONZE_R2_SECRET_ACCESS_KEY")
    lakehouse_id = _required(env, "LAKEHOUSE_R2_ACCESS_KEY_ID")
    lakehouse_secret = _required(env, "LAKEHOUSE_R2_SECRET_ACCESS_KEY")
    api_token = _required(env, "CLOUDFLARE_API_TOKEN")
    heartbeat_url = _required(env, "HEARTBEAT_URL")
    # The copy to Grafana is best effort: without both variables the run goes
    # on with no copy, and Grafana's silence alert reports it (d009 D2, The
    # copy to Grafana never affects a run).
    otlp_endpoint = env.get("OTLP_ENDPOINT", "")
    otlp_token = env.get("OTLP_TOKEN", "")
    otlp = (
        OtlpTarget(endpoint=otlp_endpoint, token=otlp_token)
        if otlp_endpoint and otlp_token
        else None
    )
    account_id = settings.CLOUDFLARE_ACCOUNT_ID
    return _config(
        root=root,
        memory_request_mib=memory_request_mib,
        work_dir=_work_dir(),
        version=version,
        bronze=r2_store(
            settings.BRONZE_BUCKET,
            account_id=account_id,
            access_key_id=bronze_id,
            secret_access_key=bronze_secret,
        ),
        lakehouse=r2_lakehouse(
            account_id=account_id,
            access_key_id=lakehouse_id,
            secret_access_key=lakehouse_secret,
        ),
        log_store=r2_store(
            settings.LAKEHOUSE_BUCKET,
            account_id=account_id,
            access_key_id=lakehouse_id,
            secret_access_key=lakehouse_secret,
        ),
        publish=PublishTarget(
            web_dir=root / _WEB, account_id=account_id, api_token=api_token
        ),
        heartbeat_url=heartbeat_url,
        otlp=otlp,
        secrets=frozenset(
            {
                bronze_id,
                bronze_secret,
                lakehouse_id,
                lakehouse_secret,
                api_token,
                heartbeat_url,
                *({otlp.token} if otlp is not None else ()),
            }
        ),
        # One scheduled run a day starts within a cadence of the maintenance
        # time (d010, Daily maintenance).
        maintenance_window=RUN_SETTINGS.cadence,
    )


def one_off_config(
    env: Mapping[str, str], *, root: Path, memory_request_mib: int
) -> RunConfig:
    """Build the one-off function's configuration: bronze only, a local lakehouse.

    Parameters
    ----------
    env : Mapping[str, str]
        The function's environment, holding bronze's read-only credentials.
    root : Path
        The folder that holds ``pipeline/`` and ``contracts/``.
    memory_request_mib : int
        The memory the scheduled run is guaranteed, in MiB, which DuckDB's
        memory limit is taken from in every run, so that a one-off run spills at
        the same point as production.

    Returns
    -------
    RunConfig
        A run with the version ``unreleased`` that writes its tables under a
        work folder created for this configuration, so it starts from empty
        tables, and uploads no log, deploys nothing and pings nothing (d008
        #20, Environments and configuration).

    Raises
    ------
    ValueError
        If a bronze credential is missing or empty.
    """
    bronze_id = _required(env, "BRONZE_R2_ACCESS_KEY_ID")
    bronze_secret = _required(env, "BRONZE_R2_SECRET_ACCESS_KEY")
    # A folder of its own, so that a run in a reused container, or a second
    # local run, never starts from an earlier run's tables.
    work_dir = Path(tempfile.mkdtemp(prefix="bikesharing-one-off-"))
    return _config(
        root=root,
        memory_request_mib=memory_request_mib,
        work_dir=work_dir,
        version=settings.UNRELEASED_VERSION,
        bronze=r2_store(
            settings.BRONZE_BUCKET,
            account_id=settings.CLOUDFLARE_ACCOUNT_ID,
            access_key_id=bronze_id,
            secret_access_key=bronze_secret,
        ),
        lakehouse=local_lakehouse(work_dir / "lakehouse"),
        log_store=None,
        publish=None,
        heartbeat_url=None,
        otlp=None,
        secrets=frozenset({bronze_id, bronze_secret}),
        maintenance_window=None,
    )


@dataclass(frozen=True, slots=True)
class _Inputs:
    """The files of the run's work folder that dbt reads, fixed at the run's start.

    ``bronze`` is the folder that holds the current batch's bronze files.
    """

    bronze: Path
    empty: Path
    processed_objects_recent: Path
    latest_station_count_all: Path
    dim_station_current: Path
    dim_station_batch: Path
    station_stock_since: Path
    processed_objects_day: Path
    station_stock_day: Path
    fct_system_capture_day: Path
    dim_date_days: Path
    fct_episode_running: Path


@dataclass
class _Run:
    """A run's configuration, log and running totals."""

    config: RunConfig
    run_id: str
    log: EventLog
    paths: DbtPaths
    inputs: _Inputs
    batches: int = 0
    rows_added: dict[TableName, int] = field(
        default_factory=lambda: dict.fromkeys(settings.MERGED_TABLES, 0)
    )
    failed: bool = False
    failing: list[str] = field(default_factory=list)
    # Each system's latest processed station_status capture: that of discovery,
    # moved forward by each batch of station_status committed.
    latest_status: dict[System, datetime] = field(default_factory=dict)

    def emit(self, event: Event) -> None:
        """Log an event, keeping it for the failure ping when it is an error."""
        line = self.log.emit(event)
        if event.level == "error":
            self.failing.append(line)

    def fail(self, event: Event) -> None:
        """Log the event that fails the run."""
        self.failed = True
        self.emit(event)

    def now(self) -> datetime:
        return self.config.clock()


def run(config: RunConfig) -> Literal["succeeded", "failed"]:
    """Run the pipeline end to end and return its outcome; it never raises.

    In order: it creates the run's work folder, pings ``start`` and logs
    ``run_started``; writes the stale fixed tables, ending there if one fails;
    discovers the pending objects; applies the end instant; processes each
    batch while the time budget allows, compacting the tables after each,
    skipping the rest of a dimension feed whose batch does not commit and
    stopping at the first batch of a fact feed that does not commit; in the
    maintenance run, applies retention, vacuums and cleans the logs; in the runs
    of the daily update's window, computes the closed days the daily tables of
    gold miss; unless a batch of a fact feed failed, builds, validates and
    deploys the published file; and finally removes the work folder, logs the
    rows added to each merged table and ``run_finished``, uploads the log and
    pings ``success`` or ``fail``. A failed maintenance task, or a failed day of
    gold that a later run tries again, is logged and changes neither the outcome
    nor what follows.

    Parameters
    ----------
    config : RunConfig
        The run's configuration.

    Returns
    -------
    {"succeeded", "failed"}
        ``failed`` when a fixed table or a batch does not commit, a day of gold
        fails on its last attempt, the file breaks its schema, the deployment
        fails, or any exception is raised.
    """
    started_at = config.clock()
    run_id = str(uuid.uuid7())
    work = config.work_dir / run_id
    state = _new_run(config, run_id, work)
    error: Exception | None = None
    try:
        work.mkdir(parents=True)
        _ping(state, "start")
        _execute(state, started_at)
    # Any exception fails the run and goes into run_finished's error, so that
    # the log and the failure ping carry its cause (d008, Observability).
    except Exception as raised:  # noqa: BLE001
        error = raised
    finally:
        shutil.rmtree(work, ignore_errors=True)
    return _finish(state, started_at, error)


def _new_run(config: RunConfig, run_id: str, work: Path) -> _Run:
    """Return the state of a run on its work folder: its log, dbt's paths and the
    files of ``_Inputs``. It writes nothing.
    """
    log = EventLog(
        RunContext(run_id=run_id, version=config.version), config.secrets, sys.stdout
    )
    return _Run(
        config=config,
        run_id=run_id,
        log=log,
        paths=DbtPaths(
            project_dir=config.dbt_project_dir,
            scratch_database=work / "scratch.duckdb",
            allowed_directory=work,
            temp_directory=work / "spill",
            # DuckDB, which can spill to disk, is capped within the memory the
            # scheduled run is guaranteed, leaving the rest to Python, the Arrow
            # hand-off and dbt (d011 D2, Memory request of 2 GiB under the 4 GiB
            # limit).
            duckdb_memory_limit_mib=int(
                settings.DUCKDB_MEMORY_FRACTION * config.memory_request_mib
            ),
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


def _execute(state: _Run, started_at: datetime) -> None:
    """Run the phases in order: the stale fixed tables, discovery, the batches
    with their compaction, the daily maintenance, the daily update and
    publishing.

    A failed fixed table ends the run before the batches; a failed batch of a
    dimension feed skips the rest of that feed; one of a fact feed ends the
    batches and skips publishing (d016, run.py).
    """
    config = state.config
    excluded = parse_exclusion_list(config.exclusion_list.read_text(encoding="utf-8"))
    state.emit(
        events.run_started(
            state.now(),
            end_instant=config.end_instant,
            excluded_objects=len(excluded),
        )
    )
    tables = ensure_tables(config.lakehouse)
    state.inputs.empty.touch()
    # The model of dim_station reads plus_p_list, so no batch is built on a
    # stale fixed table; the next run tries the failed one again (d016, run.py).
    if not _write_fixed_tables(state, tables):
        return
    pending = _discover(state, tables, excluded)
    if config.end_instant is not None and stage_drained(pending, config.end_instant):
        state.emit(events.stage_drained(state.now(), end_instant=config.end_instant))
    batches = plan_batches(
        within_end_instant(pending, config.end_instant),
        feeds=settings.FEEDS,
        max_objects=config.max_objects,
    )
    committed = True
    skipped: set[str] = set()
    for batch in batches:
        if batch.feed in skipped:
            continue
        if not may_start_batch(
            run_started=started_at, now=state.now(), budget=config.time_budget
        ):
            break
        if not _process_batch(state, tables, batch):
            # The counts keep the latest attributes known, so a failed batch of
            # a dimension feed skips only that feed (d016, Reading
            # station_information); one of counts halts the run, with no
            # publishing, so the next run retries it (d008 D9, A failed batch
            # halts the pipeline until T060.5).
            if batch.feed in settings.DIMENSION_FEEDS:
                skipped.add(batch.feed)
                continue
            committed = False
            break
        _compact(
            state, tables, _BATCH_TABLES[batch.feed], last_capture=batch.last_capture
        )
    _daily_maintenance(state, tables, started_at)
    # Even after a failed batch: a closed day already has all its captures
    # processed (d016, When gold is updated).
    _daily_update(state, tables, started_at)
    if committed:
        _publish(state, tables)


def _write_fixed_tables(state: _Run, tables: Tables) -> bool:
    """Build and overwrite each fixed table the deployed version did not write.

    Each table is built on its own, so that a failure names its table; each
    one written emits ``fixed_table_written``. At the first that fails, the run
    fails with ``fixed_table_failed`` and this returns False.
    """
    for table in stale_fixed_tables(tables, state.config.version):
        began = state.now()
        try:
            verdict = judge_batch(_build(state, table))
            if not verdict.commit:
                cause = failure_cause(verdict.blocking)
                raise RuntimeError(f"the build of {table} failed on {cause}")
            with _connection(state.paths) as con:
                rows = duckdb_session.fixed_table(
                    con, table, run_id=state.run_id, code_version=state.config.version
                )
                count = int(rows.aggregate("count(*)").fetchall()[0][0])
                overwrite_fixed_table(tables, table, rows)
        # Any exception fails the table, logged with its type and message.
        except Exception as error:  # noqa: BLE001
            state.fail(
                events.fixed_table_failed(
                    state.now(),
                    table=table,
                    error_type=type(error).__name__,
                    error=str(error),
                )
            )
            return False
        state.emit(
            events.fixed_table_written(
                state.now(), table=table, rows=count, duration_s=_since(state, began)
            )
        )
    return True


def _discover(
    state: _Run, tables: Tables, excluded: frozenset[str]
) -> list[BronzeObject]:
    """List each system and feed and return the pending objects, logging what was found.

    It also sets ``state.latest_status``, from the same read of what is
    processed.
    """
    config = state.config
    latest = latest_processed(tables)
    state.latest_status = {
        system: captured_at
        for (system, feed), captured_at in latest.items()
        if feed in settings.FACT_FEEDS
    }
    # Each feed's keys are read from its latest capture minus the lookback, the
    # instant its listing starts after (d010 D3, Discovery keeps a watermark per
    # system and feed).
    feeds = [(system, feed) for system in SYSTEMS for feed in settings.FEEDS]
    processed = processed_keys(
        tables,
        {feed: latest[feed] - config.lookback for feed in feeds if feed in latest},
    )
    pending: list[BronzeObject] = []
    found: dict[str, dict[System, SystemDiscovery]] = {}
    for system, feed in feeds:
        plan = plan_listing(
            system, feed, latest.get((system, feed)), lookback=config.lookback
        )
        listed = list_keys(config.bronze, plan)
        objects = pending_objects(listed, processed, excluded)
        pending.extend(objects)
        found.setdefault(feed, {})[system] = SystemDiscovery(
            listed=len(listed), pending=len(objects), full_sweep=plan.full_sweep
        )
    for feed, systems in found.items():
        state.emit(events.objects_discovered(state.now(), feed=feed, systems=systems))
    return pending


def _process_batch(state: _Run, tables: Tables, batch: Batch) -> bool:
    """Process one batch, emptying the bronze folder after it; return whether it
    committed.
    """
    state.emit(events.batch_started(state.now(), batch=batch))
    try:
        return _commit_batch(state, tables, batch)
    # Any exception inside a batch fails it, logged with its type and message.
    except Exception as error:  # noqa: BLE001
        state.fail(
            events.batch_failed(
                state.now(),
                batch=batch.number,
                feed=batch.feed,
                reason="exception",
                error_type=type(error).__name__,
                error=str(error),
            )
        )
        return False
    finally:
        shutil.rmtree(state.inputs.bronze, ignore_errors=True)


def _commit_batch(state: _Run, tables: Tables, batch: Batch) -> bool:
    """Build, judge and commit one batch; return whether it committed."""
    config = state.config
    files = download_batch(config.bronze, batch, state.inputs.bronze)
    bronze_files: dict[System, list[Path]] = {}
    for bronze_object, path in zip(batch.objects, files, strict=True):
        bronze_files.setdefault(bronze_object.system, []).append(path)
    history = processed_objects_recent(
        tables,
        feeds={(obj.system, obj.feed) for obj in batch.objects},
        since=batch.first_capture - _VOLUME_WINDOW,
        until=batch.first_capture,
    )
    selection = _BATCH_SELECTION[batch.feed]
    relink_since = _relink_since(state, batch)
    if relink_since:
        selection = f"{selection} {_RELINK_MODEL}"
    with _connection(state.paths) as con:
        duckdb_session.write_parquet(
            con, history, state.inputs.processed_objects_recent
        )
        # capture_volume also takes captures already stored as its own, which only
        # the first load of gold hands over: a run gives it none, in a file that
        # must exist (d016, First load of gold).
        duckdb_session.write_parquet(
            con,
            processed_objects_recent(
                tables, feeds=(), since=batch.first_capture, until=batch.first_capture
            ),
            state.inputs.processed_objects_day,
        )
        # fct_system_capture and latest_station_count also take counts already
        # stored, which only the first load of gold hands over: a batch gives them
        # none, so that they read its own counts alone (d016, First load of gold).
        if batch.feed in settings.FACT_FEEDS:
            duckdb_session.write_parquet(
                con,
                station_stock_day(tables, batch.first_capture.date(), systems=()),
                state.inputs.station_stock_day,
            )
        # A batch of either feed reads every stored version: the end of a
        # version is the start of the next, so a partial history would give a
        # stored version a wrong end (d016 DI3, delta).
        duckdb_session.write_parquet(
            con, station_versions(tables), state.inputs.dim_station_batch
        )
        if relink_since:
            duckdb_session.write_parquet(
                con,
                station_keys_since(tables, relink_since),
                state.inputs.station_stock_since,
            )

    verdict = judge_batch(_build(state, selection, bronze_files, feed=batch.feed))
    if not verdict.commit:
        state.fail(
            events.batch_failed(
                state.now(),
                batch=batch.number,
                feed=batch.feed,
                reason="nodes_failed",
                error_type=None,
                # Only a node in error has a cause to repeat: one in fail ran,
                # and found rows that break it.
                error=failure_cause(
                    node for node in verdict.blocking if node.status == "error"
                ),
            )
        )
        return False

    # Each write is its own commit, dimensions before the facts that reference
    # them and processed_objects last, so a batch cut between two commits is
    # processed again with the same result (d016, run.py).
    counts_before = state.rows_added["station_stock"]
    if batch.feed in settings.DIMENSION_FEEDS:
        _write_station_information(state, tables, batch)
        with _connection(state.paths) as con:
            listed = duckdb_session.information_station_counts(con)
        # A capture that lists no station has no staged row, so it counts 0.
        station_counts = {
            (obj.system, obj.captured_at): listed.get((obj.system, obj.captured_at), 0)
            for obj in batch.objects
        }
    else:
        if not _write_station_status(state, tables, batch):
            return False
        with _connection(state.paths) as con:
            station_counts = dict(duckdb_session.station_counts(con))

    record_processed(
        tables,
        [
            ProcessedObject(
                key=bronze_object.key,
                system=bronze_object.system,
                feed=bronze_object.feed,
                captured_at=bronze_object.captured_at,
                station_count=station_counts[
                    (bronze_object.system, bronze_object.captured_at)
                ],
                status="processed",
                run_id=state.run_id,
                code_version=config.version,
            )
            for bronze_object in batch.objects
        ],
    )
    if batch.feed in settings.FACT_FEEDS:
        for obj in batch.objects:
            state.latest_status[obj.system] = max(
                state.latest_status.get(obj.system, obj.captured_at), obj.captured_at
            )
    state.batches += 1
    state.emit(
        events.batch_committed(
            state.now(),
            batch=batch.number,
            rows_inserted=state.rows_added["station_stock"] - counts_before,
            objects=len(batch.objects),
        )
    )
    return True


def _write_station_information(state: _Run, tables: Tables, batch: Batch) -> None:
    """Merge the new or completed versions dbt built into ``dim_station``, then
    relink the stored counts that a change processed late affects.

    ``dim_station`` goes first, since the counts take its keys. The relink is
    derived from the data, not from what the batch changed, so a batch cut
    between both commits relinks when processed again (d016, run.py).
    """
    with _connection(state.paths) as con:
        versions = duckdb_session.dim_station(con)
        # A table for which dbt returns no row gets no commit (d016, Storage of
        # the new tables).
        if versions.limit(1).fetchall():
            merge_station_versions(tables, versions)
        # Without counts to read, this batch did not build the model, whose view
        # may be left over from an earlier one.
        if not _relink_since(state, batch):
            return
        relink = con.table(f"silver.{_RELINK_MODEL}")
        ((first_capture, last_capture, local_dates),) = relink.aggregate(
            "min(captured_at), max(captured_at), list(distinct local_date)"
        ).fetchall()
        if first_capture is None:
            return
        relink_station_stock(
            tables,
            relink,
            first_capture=first_capture,
            last_capture=last_capture,
            local_dates=local_dates,
            run_id=state.run_id,
            code_version=state.config.version,
        )


def _relink_since(state: _Run, batch: Batch) -> dict[System, datetime]:
    """Return, per system, the instant from which a batch of a dimension feed may
    change the version of the counts stored: its first capture of the system.

    A system is left out when its latest processed count precedes that capture,
    since then every stored count precedes the change; with
    ``station_information`` up to date, as in most runs, none is left (d016,
    run.py).
    """
    if batch.feed not in settings.DIMENSION_FEEDS:
        return {}
    since: dict[System, datetime] = {}
    for obj in batch.objects:
        since[obj.system] = min(since.get(obj.system, obj.captured_at), obj.captured_at)
    return {
        system: first_capture
        for system, first_capture in since.items()
        if system in state.latest_status
        and state.latest_status[system] >= first_capture
    }


def _write_station_status(state: _Run, tables: Tables, batch: Batch) -> bool:
    """Merge the inferred members into ``dim_station``, the counts into
    ``station_stock`` and, once DQR2 is checked, the captures into
    ``fct_system_capture`` and each station's last count into
    ``latest_station_count``.

    ``dim_station`` goes first, since ``station_stock`` carries their keys.
    Return False, with ``batch_failed``, when DQR2 fails, before gold is written.
    """
    with _connection(state.paths) as con:
        for capture in duckdb_session.volume_not_evaluated(con):
            state.emit(
                events.volume_not_evaluated(
                    state.now(),
                    system=capture.system,
                    captured_at=capture.captured_at,
                    captures_in_window=capture.captures_in_window,
                )
            )
        for drift in duckdb_session.schema_drift_fields(con):
            state.emit(
                events.schema_drift_field(
                    state.now(),
                    system=drift.system,
                    field=drift.field,
                    change=drift.change,
                )
            )
        versions = duckdb_session.dim_station(con)
        if versions.limit(1).fetchall():
            merge_station_versions(tables, versions)
        metrics = merge_station_stock(
            tables,
            duckdb_session.station_stock(con),
            first_capture=batch.first_capture,
            last_capture=batch.last_capture,
            local_dates=duckdb_session.station_stock_local_dates(con),
        )

    # The fact table keeps every row once written: DQR2 holds when the MERGE
    # inserted only (d008 D3, Runtime rules checked by the skeleton).
    insert_only = is_insert_only(metrics)
    state.emit(
        events.rule_checked(
            state.now(),
            rule="DQR2",
            severity="error",
            status="pass" if insert_only else "fail",
            failures=metrics.rows_updated + metrics.rows_deleted,
            error=None,
        )
    )
    if not insert_only:
        state.fail(
            events.batch_failed(
                state.now(),
                batch=batch.number,
                feed=batch.feed,
                reason="not_insert_only",
                error_type=None,
                error=None,
            )
        )
        return False
    state.rows_added["station_stock"] += metrics.rows_inserted

    with _connection(state.paths) as con:
        captures = con.table("gold.fct_system_capture")
        # Captures that list no station have no row, and a table for which dbt
        # returns none gets no commit (d016, Storage of the new tables).
        if captures.limit(1).fetchall():
            merged = merge_system_captures(
                tables,
                captures,
                first_capture=batch.first_capture,
                last_capture=batch.last_capture,
                local_dates=duckdb_session.station_stock_local_dates(con),
            )
            state.rows_added["fct_system_capture"] += merged.rows_inserted
        latest = con.table("gold.latest_station_count")
        if latest.limit(1).fetchall():
            merge_latest_station_counts(tables, latest)
    return True


def _compact(
    state: _Run,
    tables: Tables,
    written: Sequence[TableName],
    *,
    last_capture: datetime,
) -> None:
    """Compact, in each written table, what its rule leaves due.

    ``last_capture`` sets the first open day of a table in ``DATE_PARTITION``.
    """
    for table in written:
        _maintain(
            state,
            table,
            "compaction",
            functools.partial(
                _compact_table, state, tables, table, last_capture=last_capture
            ),
        )


def _compact_table(
    state: _Run, tables: Tables, table: TableName, *, last_capture: datetime
) -> Event | None:
    """Compact one table's due partitions; return its event, or None with none due.

    A table in ``DATE_PARTITION`` takes ``partitions_to_compact``; one with no
    partitions takes ``table_due``, since any batch may write it, so it is one
    partition always open (d016, run.py).
    """
    began = state.now()
    threshold = settings.COMPACTION_THRESHOLD.get(table)
    if table not in DATE_PARTITION:
        if not table_due(table_files(tables, table), threshold=threshold):
            return None
        metrics = compact_table(tables, table)
        return events.table_compacted(
            state.now(), table=table, metrics=metrics, duration_s=_since(state, began)
        )
    _, timezone = DATE_PARTITION[table]
    # A partition before the day a later batch can still reach is closed and
    # compacted into one file; an open one only at its table's threshold
    # (d010, Compaction).
    due = partitions_to_compact(
        table_partitions(tables, table),
        first_open_day=first_open_day(
            last_capture, lookback=state.config.lookback, timezone=timezone
        ),
        threshold=threshold,
    )
    if not due:
        return None
    metrics = compact(tables, table, due)
    return events.table_compacted(
        state.now(), table=table, metrics=metrics, duration_s=_since(state, began)
    )


def _daily_maintenance(state: _Run, tables: Tables, started_at: datetime) -> None:
    """In the maintenance run only: retention, vacuum and log cleanup, in that order.

    The run decides from its own start, so no state records whether the
    maintenance ran; each task acts on the tables' state, so the next day's
    does what a failed or skipped one left (d010, Daily maintenance).
    """
    window = state.config.maintenance_window
    if window is None or not is_maintenance_run(
        started_at,
        local_time=settings.MAINTENANCE_LOCAL_TIME,
        window=window,
        timezone=settings.LOCAL_TIMEZONE,
    ):
        return
    today = started_at.astimezone(settings.LOCAL_TIMEZONE).date()
    for table, months in settings.RETENTION_MONTHS.items():
        start = retention_start(today, months=months)
        _maintain(
            state,
            table,
            "retention",
            functools.partial(_retain, state, tables, table, start),
        )
    for table in TABLE_PATHS:
        _maintain(
            state, table, "vacuum", functools.partial(_vacuum, state, tables, table)
        )
    for table in TABLE_PATHS:
        _maintain(
            state,
            table,
            "log_cleanup",
            functools.partial(_clean_log, state, tables, table),
        )


def _retain(state: _Run, tables: Tables, table: TableName, start: date) -> Event:
    """Delete the table's partitions before ``start``; return its event."""
    began = state.now()
    due = partitions_to_delete(table_partitions(tables, table), start=start)
    metrics = delete_partitions(tables, table, due)
    return events.retention_applied(
        state.now(), table=table, metrics=metrics, duration_s=_since(state, began)
    )


def _vacuum(state: _Run, tables: Tables, table: TableName) -> Event:
    """Delete the data files the table removed before the vacuum retention."""
    began = state.now()
    deleted = vacuum(tables, table, retention=settings.VACUUM_RETENTION)
    return events.table_vacuumed(
        state.now(), table=table, files_deleted=deleted, duration_s=_since(state, began)
    )


def _clean_log(state: _Run, tables: Tables, table: TableName) -> Event:
    """Delete the table's log files older than the log's retention."""
    began = state.now()
    cleanup_log(tables, table)
    return events.log_cleaned(state.now(), table=table, duration_s=_since(state, began))


def _maintain(
    state: _Run,
    table: TableName,
    task: MaintenanceTask,
    action: Callable[[], Event | None],
) -> None:
    """Run one maintenance task on one table, logging its event or its failure.

    A failure writes ``maintenance_failed`` and leaves the run's outcome: the
    batch's data is already committed and the next run does what this one left,
    following graceful degradation of non-critical work (d010, Maintenance
    events).
    """
    try:
        event = action()
    # Any failure of a task, whatever its cause, must leave the run going on.
    except Exception as error:  # noqa: BLE001
        state.emit(
            events.maintenance_failed(
                state.now(),
                table=table,
                task=task,
                error_type=type(error).__name__,
                error=str(error),
            )
        )
        return
    if event is not None:
        state.emit(event)


def _daily_update(state: _Run, tables: Tables, started_at: datetime) -> None:
    """In a run of the daily window only: compute the closed days gold still misses.

    Each table and system is computed on its own, oldest day first, so that a
    failure in one, or a system behind in its captures, holds back no other. Its
    first day that fails stops it there, since a day's episodes go on from those
    of the day before: ``gold_day_failed`` is ``given_up`` on the day's last
    attempt, which fails the run, and ``retrying`` otherwise. A day not started
    for lack of time stays missing for the next attempt. The tables written are
    then compacted (d016, When gold is updated).
    """
    if not is_daily_update_run(
        started_at,
        local_time=settings.DAILY_UPDATE_LOCAL_TIME,
        attempts=settings.DAILY_UPDATE_ATTEMPTS,
        cadence=RUN_SETTINGS.cadence,
        timezone=settings.LOCAL_TIMEZONE,
    ):
        return
    # With no capture processed, no day is closed.
    if not state.latest_status:
        return
    for system in SYSTEMS:
        if system not in state.latest_status:
            continue
        open_day = first_open_day(
            state.latest_status[system],
            lookback=state.config.lookback,
            timezone=settings.LOCAL_TIMEZONE,
        )
        for table in _DAILY_TABLES:
            # A failure to read which days are missing is that of the last
            # closed day, the one this update is due for.
            local_date = open_day - timedelta(days=1)
            try:
                computed = computed_local_dates(tables, table, system)
                for local_date in missing_days(computed, first_open_day=open_day):
                    began = state.now()
                    if not may_start_batch(
                        run_started=started_at,
                        now=began,
                        budget=state.config.time_budget,
                    ):
                        break
                    rows = _compute_day(state, tables, table, system, local_date)
                    state.emit(
                        events.gold_day_computed(
                            state.now(),
                            table=table,
                            system=system,
                            local_date=local_date,
                            rows=rows,
                            duration_s=_since(state, began),
                        )
                    )
            # Any failure, whatever its cause, stops this table and system alone.
            except Exception as error:  # noqa: BLE001
                given_up = is_last_attempt(
                    started_at,
                    local_time=settings.DAILY_UPDATE_LOCAL_TIME,
                    attempts=settings.DAILY_UPDATE_ATTEMPTS,
                    cadence=RUN_SETTINGS.cadence,
                    timezone=settings.LOCAL_TIMEZONE,
                )
                failed = events.gold_day_failed(
                    state.now(),
                    table=table,
                    system=system,
                    local_date=local_date,
                    status="given_up" if given_up else "retrying",
                    error_type=type(error).__name__,
                    error=str(error),
                )
                if given_up:
                    state.fail(failed)
                else:
                    state.emit(failed)
    # Every day the update writes is closed for its system, so the latest
    # capture of any of them leaves its partition closed.
    _compact(
        state,
        tables,
        (*_DAILY_TABLES, "computed_days"),
        last_capture=max(state.latest_status.values()),
    )


def _compute_day(
    state: _Run, tables: Tables, table: TableName, system: System, local_date: date
) -> int:
    """Compute one system and closed local day of a daily table of gold.

    It writes the inputs of the table's model, builds that model alone, merges
    its rows and records the day in ``computed_days``, last, so that a day cut
    between both commits stays missing and gives the same rows again (d016,
    When gold is updated).

    Returns
    -------
    int
        The rows merged; 0 for a day with no capture, which is recorded too.

    Raises
    ------
    GoldBuildFailed
        If a node of the build ends in ``fail`` or ``error``.
    """
    inputs = state.inputs
    with _connection(state.paths) as con:
        if table == "fct_daily_fleet":
            duckdb_session.write_parquet(
                con,
                system_captures(tables, system, [local_date]),
                inputs.fct_system_capture_day,
            )
            duckdb_session.write_parquet(
                con, dates(tables, [local_date]), inputs.dim_date_days
            )
        else:
            # An episode's start is judged by the station's previous count, which
            # for the day's first ones lies in the day before (d016, Storage of
            # the new tables).
            duckdb_session.write_parquet(
                con,
                station_stock_day(
                    tables,
                    local_date,
                    systems=[system],
                    lookback=settings.EPISODE_MAX_GAP,
                ),
                inputs.station_stock_day,
            )
            duckdb_session.write_parquet(
                con,
                running_episodes(tables, system, local_date),
                inputs.fct_episode_running,
            )

    verdict = judge_batch(_build(state, table))
    if not verdict.commit:
        cause = failure_cause(verdict.blocking)
        raise GoldBuildFailed(f"the build of {table} failed on {cause}")

    merged = 0
    with _connection(state.paths) as con:
        rows = con.table(f"gold.{table}")
        # A table for which dbt returns no row gets no commit (d016, Storage of
        # the new tables).
        if rows.limit(1).fetchall():
            if table == "fct_daily_fleet":
                metrics = merge_daily_fleet(
                    tables, rows, system=system, local_date=local_date
                )
            else:
                ((start_dates,),) = rows.aggregate(
                    "list(distinct local_date)"
                ).fetchall()
                metrics = merge_episodes(
                    tables, rows, system=system, start_dates=start_dates
                )
            merged = metrics.rows_inserted + metrics.rows_updated
    record_computed_day(
        tables,
        table=table,
        system=system,
        local_date=local_date,
        computed_at=state.now(),
        run_id=state.run_id,
        code_version=state.config.version,
    )
    return merged


def _since(state: _Run, began: datetime) -> float:
    """Return the seconds since ``began``, from the run's clock."""
    return (state.now() - began).total_seconds()


def _publish(state: _Run, tables: Tables) -> None:
    """Build the file from the lakehouse, validate it and deploy it.

    With no station counted yet, there is no file to build.
    """
    config = state.config
    latest = state.inputs.latest_station_count_all
    with _connection(state.paths) as con:
        duckdb_session.write_parquet(con, latest_station_counts(tables), latest)
        if not con.read_parquet(str(latest)).limit(1).fetchall():
            return
        duckdb_session.write_parquet(
            con, current_station_versions(tables), state.inputs.dim_station_current
        )
    verdict = judge_batch(_build(state, "published_station_count"))
    if not verdict.commit:
        cause = failure_cause(verdict.blocking)
        raise GoldBuildFailed(f"the gold build failed on {cause}")
    with _connection(state.paths) as con:
        rows = duckdb_session.latest_station_count(con)

    document = build_published_file(rows, absence_limit=settings.ABSENCE_LIMIT)
    violations = validate_published_file(document, config.file_schema)
    state.emit(
        events.rule_checked(
            state.now(),
            rule="DQR14",
            severity="error",
            status="fail" if violations else "pass",
            failures=len(violations),
            error=None,
        )
    )
    if violations:
        # A file that breaks its schema is not deployed: the last file that
        # passed stays published (d008 D9, A failed batch halts the pipeline
        # until T060.5).
        state.fail(events.file_invalid(state.now(), violations=violations))
        return
    state.emit(
        events.file_built(
            state.now(),
            table=settings.PUBLISHED_TABLE,
            # The stations with a count, those of table; the absent ones have none.
            rows=len(cast(list[object], document["stations"])),
            data_instant=max(cast(datetime, row["captured_at"]) for row in rows),
        )
    )
    if config.publish is None:
        return
    target = config.publish
    write_published_file(document, target.web_dir / _ASSETS_DIR)
    deployed = deploy_page(
        target.web_dir,
        tag=config.version,
        account_id=target.account_id,
        api_token=target.api_token,
    )
    if deployed.exit_code == 0:
        state.emit(
            events.page_deployed(
                state.now(),
                tag=config.version,
                deploy_peak_memory_mb=deployed.peak_memory_mb,
            )
        )
    else:
        state.fail(
            events.page_deploy_failed(
                state.now(), exit_code=deployed.exit_code, output=deployed.output
            )
        )


class BronzeFilesMismatchError(RuntimeError):
    """The bronze folder does not hold exactly the files the build must read."""


def _bronze_pattern(system: System, feed: str) -> str:
    """Return the glob, inside the bronze folder, of a feed's files: its keys' layout."""
    return f"raw/{system}/{feed}/*/*.json.gz"


def _prepare_bronze(
    folder: Path, feed: str | None, batch_files: Mapping[System, Sequence[Path]]
) -> None:
    """Leave in the bronze folder exactly the files the next build must read.

    DuckDB fails on a glob that matches no file, so a feed and system with no
    object gets an empty file, which reads as no rows. One with objects gets
    none, so that files the glob does not reach never read as no rows.

    Raises
    ------
    BronzeFilesMismatchError
        If a glob matches other files than the batch's: DuckDB would skip a
        missing one, or read one left over, with no error.
    """
    for each_feed in settings.FEEDS:
        for system in SYSTEMS:
            expected = set(batch_files.get(system, ())) if each_feed == feed else set()
            empty = folder / "raw" / system / each_feed / "none" / "empty.json.gz"
            if expected:
                empty.unlink(missing_ok=True)
            else:
                empty.parent.mkdir(parents=True, exist_ok=True)
                empty.write_bytes(gzip.compress(b""))
                expected = {empty}
            found = set(folder.glob(_bronze_pattern(system, each_feed)))
            if found != expected:
                raise BronzeFilesMismatchError(
                    f"{system} {each_feed}: "
                    f"missing {sorted(path.name for path in expected - found)}, "
                    f"left over {sorted(path.name for path in found - expected)}"
                )


def _build(
    state: _Run,
    select: str,
    bronze_files: Mapping[System, Sequence[Path]] | None = None,
    *,
    feed: str | None = None,
) -> list[NodeResult]:
    """Run ``dbt build`` on a node selection, logging each node and each rule it checks.

    Each phase selects the models it hands inputs to and their parents, never a
    whole folder, whose other models read inputs the phase does not write (d016,
    dbt_runner). ``bronze_files`` are the batch's files of its ``feed``, already in
    the bronze folder; a build with none reads no bronze row.

    dbt parses the whole project again when any variable changes its value, so
    every value is fixed for the run: what changes between builds is the content
    of the files they name.
    """
    inputs = state.inputs
    _prepare_bronze(inputs.bronze, feed, bronze_files or {})
    variables = {
        "bronze_files": {
            each_feed: {
                system: [str(inputs.bronze / _bronze_pattern(system, each_feed))]
                for system in SYSTEMS
            }
            for each_feed in settings.FEEDS
        },
        "read_columns": {
            each_feed: {system: dict(columns) for system, columns in schema.items()}
            for each_feed, schema in _READ_COLUMNS.items()
        },
        "station_fields": {
            system: sorted(fields) for system, fields in STATION_FIELDS.items()
        },
        "processed_objects_recent_file": str(inputs.processed_objects_recent),
        "latest_station_count_all_file": str(inputs.latest_station_count_all),
        "dim_station_current_file": str(inputs.dim_station_current),
        # dbt renders every source's location when it parses the project, so
        # each invocation names the file, even one whose selection does not
        # read it (d016, Reading station_information).
        "dim_station_batch_file": str(inputs.dim_station_batch),
        "station_stock_since_file": str(inputs.station_stock_since),
        "processed_objects_day_file": str(inputs.processed_objects_day),
        "station_stock_day_file": str(inputs.station_stock_day),
        "fct_system_capture_day_file": str(inputs.fct_system_capture_day),
        "dim_date_days_file": str(inputs.dim_date_days),
        "fct_episode_running_file": str(inputs.fct_episode_running),
        # Only the acceptance queries read these three extracts, and no phase of
        # the run selects them (d016, Tests).
        "fct_system_capture_month_file": str(inputs.empty),
        "fct_episode_month_file": str(inputs.empty),
        "fct_daily_fleet_all_file": str(inputs.empty),
        # The model's cut and the counts read before the day share one value.
        "episode_max_gap_minutes": settings.EPISODE_MAX_GAP // timedelta(minutes=1),
        "run_id": state.run_id,
        "code_version": state.config.version,
    }
    results = dbt_build(
        state.paths,
        select=select,
        variables=variables,
        on_node=lambda result: state.emit(
            events.node_finished(state.now(), result=result)
        ),
    )
    for result in results:
        rule = rule_id(result)
        # A test dbt skips checked nothing: node_finished already logs it.
        if (
            rule is None
            or result.severity is None
            or result.status not in _CHECKED_STATUSES
        ):
            continue
        state.emit(
            events.rule_checked(
                state.now(),
                rule=rule,
                severity=result.severity,
                status=cast(Literal["pass", "warn", "fail", "error"], result.status),
                failures=result.failures,
                error=result.message,
            )
        )
    return results


class _connection:
    """Open the scratch database with the run's sandbox, and close it on exit.

    dbt opens the same file between the shell's uses, so the shell never keeps
    a connection across a build (d008, ``bikesharing.shell.dbt_runner``).
    """

    def __init__(self, paths: DbtPaths) -> None:
        self._paths = paths

    def __enter__(self) -> duckdb_session.DuckDBPyConnection:
        self._con = duckdb_session.connect(
            self._paths.scratch_database,
            allowed_directories=[self._paths.allowed_directory],
            temp_directory=self._paths.temp_directory,
            duckdb_memory_limit_mib=self._paths.duckdb_memory_limit_mib,
        )
        return self._con

    def __exit__(self, *_: object) -> None:
        self._con.close()


def _ping(state: _Run, signal: Signal, body: str = "") -> None:
    """Ping the heartbeat check, if set, logging a ping that could not be delivered."""
    url = state.config.heartbeat_url
    if url is None:
        return
    failure = ping(url, signal, body=body)
    if failure is not None:
        state.emit(
            events.heartbeat_failed(
                state.now(),
                signal=failure.signal,
                attempts=failure.attempts,
                error_type=failure.error_type,
            )
        )


def _finish(
    state: _Run, started_at: datetime, error: Exception | None
) -> Literal["succeeded", "failed"]:
    """Log the rows added and ``run_finished``, upload the log and ping the outcome.

    These are the run's last actions. One ``table_merged`` per merged table
    precedes ``run_finished``, whether the run failed or not.
    """
    outcome: Literal["succeeded", "failed"] = (
        "failed" if state.failed or error is not None else "succeeded"
    )
    for table, rows in state.rows_added.items():
        state.emit(events.table_merged(state.now(), table=table, rows=rows))
    finished = state.log.emit(
        events.run_finished(
            state.now(),
            outcome=outcome,
            batches=state.batches,
            # The run's wall-clock time, from the clock it is given, so that
            # tests fix it (d008, Observability).
            duration_s=(state.now() - started_at).total_seconds(),
            peak_memory_mb=events.peak_memory_mb(
                resource.getrusage(resource.RUSAGE_SELF).ru_maxrss
            ),
            error_type=type(error).__name__ if error is not None else None,
            error=str(error) if error is not None else None,
        )
    )
    log_store = state.config.log_store
    if log_store is not None:
        try:
            upload_log(
                log_store,
                events.log_object_key(state.run_id, started_at),
                state.log.body(),
            )
        # A lost log object changes neither the outcome nor its signal.
        except Exception as raised:  # noqa: BLE001
            state.emit(
                events.log_upload_failed(state.now(), error_type=type(raised).__name__)
            )
    if outcome == "succeeded":
        _ping(state, "success")
    else:
        _ping(state, "fail", body="".join(_lines(finished, state.failing)))
    _copy(state)
    return outcome


def _copy(state: _Run) -> None:
    """Send the run's events to Grafana, if a target is set, as the run's very last action.

    The copy is best effort: a failure is logged to stdout and changes neither
    the outcome nor the heartbeat, which are already set (d009 D2, The copy to
    Grafana never affects a run).
    """
    target = state.config.otlp
    if target is None:
        return
    try:
        send_logs(target, state.log.lines())
    # Any failure of the copy, whatever its cause, must leave the run unchanged.
    except Exception as raised:  # noqa: BLE001
        # Reporting the failure is as best effort as the copy: the run never
        # raises, so a failure here, such as a clock that fails, is dropped.
        with contextlib.suppress(Exception):
            state.emit(
                events.otlp_send_failed(state.now(), error_type=type(raised).__name__)
            )


def _lines(first: str, rest: Sequence[str]) -> Iterator[str]:
    """Yield the failure ping's body: ``run_finished`` first, then the failing events."""
    for line in (first, *rest):
        yield f"{line}\n"
