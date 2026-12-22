"""Unit tests for the run's sizing: the settings file and the requests to Modal.

The requests sit in the Modal modules, which the checks cannot import, so they are
read from the source.
"""

import ast
import json
from datetime import timedelta
from pathlib import Path

from bikesharing.shell.run_settings import RUN_SETTINGS

PIPELINE_DIR = Path(__file__).resolve().parents[3]


def _nodes(module: str) -> list[ast.AST]:
    return list(ast.walk(ast.parse((PIPELINE_DIR / module).read_text("utf-8"))))


def test_scheduled_function_requests_two_cpu_cores() -> None:
    cpu = [
        ast.literal_eval(node.value)
        for node in _nodes("modal_app.py")
        if isinstance(node, ast.keyword) and node.arg == "cpu"
    ]

    assert cpu == [2.0]


def test_memory_request_is_4096_mib() -> None:
    request = [
        ast.literal_eval(node.value)
        for node in _nodes("modal_image.py")
        if isinstance(node, ast.Assign)
        and any(
            isinstance(target, ast.Name) and target.id == "MEMORY_REQUEST_MIB"
            for target in node.targets
        )
    ]

    assert request == [4096]


def test_run_settings_equal_the_repository_file() -> None:
    path = (
        Path(__file__).resolve().parents[3]
        / "src"
        / "bikesharing"
        / "core"
        / "run_settings.json"
    )
    data = json.loads(path.read_text(encoding="utf-8"))

    assert RUN_SETTINGS.cadence == timedelta(minutes=data["cadence_min"])
    assert RUN_SETTINGS.time_budget == timedelta(seconds=data["time_budget_s"])
    assert RUN_SETTINGS.timeout == timedelta(seconds=data["timeout_s"])
    assert RUN_SETTINGS.container_memory_mib == data["container_memory_mib"]
