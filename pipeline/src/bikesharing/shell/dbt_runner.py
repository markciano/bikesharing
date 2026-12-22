"""Runs dbt in process and returns its results as values.

The shell passes the batch's variables and the run's paths; dbt builds and audits
the batch in the run's scratch database, and each node's outcome comes back as a
``NodeResult``, for the core to judge (d008 #12, #16, Transformation in dbt).
dbt is parsed once per call: the manifest gives each data test's configured
severity, which dbt's events do not carry. It also compiles nodes that build
nothing, such as the acceptance queries (d016, dbt_runner).
"""

import gc
import json
import os
from collections.abc import Callable, Iterator, Mapping
from contextlib import contextmanager
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Literal, cast

from dbt.adapters.duckdb.connections import DuckDBConnectionManager
from dbt.adapters.factory import reset_adapters
from dbt.cli.main import dbtRunner, dbtRunnerResult
from dbt.contracts.graph.manifest import Manifest
from dbt_common.events.base_types import EventMsg

from bikesharing.core.verdict import NodeResult, NodeStatus, Severity

_RESOURCE_TYPES = frozenset({"model", "test", "unit_test"})
_NODE_FINISHED = "NodeFinished"


class DbtInvocationError(RuntimeError):
    """A dbt invocation that failed outside its nodes, such as a parse error."""


@dataclass(frozen=True, slots=True)
class DbtPaths:
    """The folders and limits of a run's dbt invocations.

    Attributes
    ----------
    project_dir : Path
        The dbt project, which holds ``profiles.yml``.
    scratch_database : Path
        The run's scratch DuckDB file, inside ``allowed_directory``.
    allowed_directory : Path
        The run's work folder, the only folder DuckDB may read or write.
    temp_directory : Path
        The folder DuckDB spills to, inside ``allowed_directory``.
    duckdb_memory_limit_mib : int
        DuckDB's memory limit, in MiB.
    """

    project_dir: Path
    scratch_database: Path
    allowed_directory: Path
    temp_directory: Path
    duckdb_memory_limit_mib: int


@contextmanager
def _dbt_environment(paths: DbtPaths) -> Iterator[None]:
    """Set the variables ``profiles.yml`` reads; on exit, restore them and release dbt.

    dbt-duckdb keeps its DuckDB instance open, with its configuration locked, after
    an invocation returns; it only drops its reference to it (s017 F8). Dropping
    the adapters and collecting makes DuckDB close the file, so that the shell
    opens the scratch database again with ``connect`` and its own sandbox.
    """
    values = {
        "BIKESHARING_SCRATCH_DATABASE": str(paths.scratch_database),
        "BIKESHARING_ALLOWED_DIRECTORY": str(paths.allowed_directory),
        "BIKESHARING_TEMP_DIRECTORY": str(paths.temp_directory),
        "BIKESHARING_MEMORY_LIMIT": f"{paths.duckdb_memory_limit_mib}MiB",
    }
    previous = {name: os.environ.get(name) for name in values}
    os.environ.update(values)
    try:
        yield
    finally:
        reset_adapters()
        DuckDBConnectionManager.close_all_connections()
        gc.collect()
        for name, value in previous.items():
            if value is None:
                os.environ.pop(name, None)
            else:
                os.environ[name] = value


def _common_arguments(paths: DbtPaths, variables: Mapping[str, object]) -> list[str]:
    """Return the arguments every dbt command takes: the project's folder and variables."""
    return [
        "--project-dir",
        str(paths.project_dir),
        "--profiles-dir",
        str(paths.project_dir),
        "--vars",
        json.dumps(variables),
    ]


def _fail_on_invocation_error(result: dbtRunnerResult, command: str) -> None:
    """Raise if dbt failed outside its nodes; a failing node is not an invocation error."""
    if result.exception is not None:
        raise DbtInvocationError(f"dbt {command} failed: {result.exception}")
    if not result.success and result.result is None:
        raise DbtInvocationError(f"dbt {command} failed with no result")


def _severity(manifest: Any, unique_id: str, resource_type: str) -> Severity | None:
    """Return the severity configured on a data test, ``None`` for other nodes."""
    if resource_type != "test":
        return None
    node = manifest.nodes.get(unique_id)
    if node is None:
        return None
    return cast(Severity, str(node.config.severity).lower())


def _node_result(
    manifest: Any,
    *,
    unique_id: str,
    name: str,
    resource_type: str,
    status: str,
    failures: int | None,
    message: str | None,
    duration_s: float,
) -> NodeResult:
    """Build the pipeline's value for a node, from either of dbt's reports of it."""
    kind = cast(Literal["model", "test", "unit_test"], resource_type)
    # Only the status tells a node in error: dbt reports 0 failing rows for it,
    # and an empty message, not None, for a node it has nothing to say about.
    in_error = status == "error"
    counted = resource_type != "model" and not in_error
    return NodeResult(
        unique_id=unique_id,
        name=name,
        resource_type=kind,
        status=cast(NodeStatus, status),
        severity=_severity(manifest, unique_id, resource_type),
        failures=(failures or 0) if counted else None,
        message=message if in_error else None,
        duration_s=duration_s,
    )


def dbt_build(
    paths: DbtPaths,
    *,
    select: str,
    variables: Mapping[str, object],
    on_node: Callable[[NodeResult], None],
) -> list[NodeResult]:
    """Run ``dbt build`` over the selected nodes and return every node's outcome.

    The build has no fail-fast, so a failing data test does not stop the other
    nodes, and it leaves out dbt's unit tests, which run in CI. It runs only the
    data tests whose parents are all selected, dbt's cautious indirect
    selection.

    Parameters
    ----------
    paths : DbtPaths
        The dbt project and the run's folders and limits; they reach
        ``profiles.yml`` through environment variables for the call's duration.
    select : str
        Any node selection of dbt, passed as is to ``--select``, such as
        ``"+station_stock capture_volume"``: each phase of the run builds only the
        models it hands inputs to, and their parents (d016, dbt_runner).
    variables : Mapping[str, object]
        The batch's dbt variables, as JSON-serialisable values.
    on_node : Callable[[NodeResult], None]
        Called once for each node, as it finishes.

    Returns
    -------
    list[NodeResult]
        Every node dbt reported, in the order dbt reported them.

    Raises
    ------
    DbtInvocationError
        If dbt fails outside its nodes, such as on a parse error.
    """
    common = _common_arguments(paths, variables)
    with _dbt_environment(paths):
        parsed = dbtRunner().invoke(["parse", *common])
        _fail_on_invocation_error(parsed, "parse")
        manifest = cast(Manifest, parsed.result)
        reported: set[str] = set()

        def on_event(msg: EventMsg) -> None:
            if msg.info.name != _NODE_FINISHED:
                return
            data = cast(Any, msg.data)
            node = data.node_info
            if node.resource_type not in _RESOURCE_TYPES:
                return
            result = _node_result(
                manifest,
                unique_id=node.unique_id,
                name=node.node_name,
                resource_type=node.resource_type,
                status=data.run_result.status,
                failures=data.run_result.num_failures,
                message=data.run_result.message,
                duration_s=data.run_result.execution_time,
            )
            reported.add(result.unique_id)
            on_node(result)

        built = dbtRunner(manifest=manifest, callbacks=[on_event]).invoke(
            [
                "build",
                *common,
                "--select",
                select,
                # A phase builds only part of the graph, so a test that also
                # reads a model the phase does not build is left out instead of
                # failing on a missing table (d016, dbt_runner).
                "--indirect-selection",
                "cautious",
                "--exclude-resource-type",
                "unit_test",
            ]
        )
        _fail_on_invocation_error(built, "build")

    results = []
    for run_result in cast(Any, built.result).results:
        node = run_result.node
        result = _node_result(
            manifest,
            unique_id=node.unique_id,
            name=node.name,
            resource_type=node.resource_type.value,
            status=run_result.status.value,
            failures=run_result.failures,
            message=run_result.message,
            duration_s=run_result.execution_time,
        )
        results.append(result)
        # A node dbt skips may fire no event; the callback still reports it.
        if result.unique_id not in reported:
            on_node(result)
    return results


def dbt_compile(
    paths: DbtPaths, *, select: str, variables: Mapping[str, object]
) -> dict[str, str]:
    """Compile the selected nodes, such as analyses, and return their SQL.

    It builds nothing: the SQL names the relations of ``paths.scratch_database``,
    where an earlier ``dbt_build`` left them.

    Parameters
    ----------
    paths : DbtPaths
        The dbt project and the run's folders and limits, as in ``dbt_build``.
    select : str
        Any node selection of dbt, passed as is to ``--select``. The tests of a
        selected model are left out.
    variables : Mapping[str, object]
        The dbt variables, as JSON-serialisable values.

    Returns
    -------
    dict[str, str]
        Each node's compiled SQL by node name, with every ref, source and
        variable resolved.

    Raises
    ------
    DbtInvocationError
        If dbt fails, such as on a parse error or on a node it cannot compile.
    """
    with _dbt_environment(paths):
        compiled = dbtRunner().invoke(
            [
                "compile",
                *_common_arguments(paths, variables),
                "--select",
                select,
                # Selecting a model also selects its tests, and `dbt compile`
                # has no option for the indirect selection.
                "--exclude",
                "resource_type:test",
                "resource_type:unit_test",
            ]
        )
        _fail_on_invocation_error(compiled, "compile")
    return {
        result.node.name: result.node.compiled_code
        for result in cast(Any, compiled.result).results
    }
