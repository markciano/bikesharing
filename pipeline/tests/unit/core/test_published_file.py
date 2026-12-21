"""Tests of the published file: built from gold's rows and validated (DQR14)."""

import json
from collections.abc import Sequence
from datetime import UTC, datetime, timedelta, timezone
from pathlib import Path
from typing import Any, cast

import pytest

from bikesharing.core.published_file import (
    build_published_file,
    validate_published_file,
)

SCHEMA = json.loads(
    (
        Path(__file__).parents[4] / "contracts" / "latest-station-count.schema.json"
    ).read_text()
)
NOON = datetime(2026, 10, 18, 12, 0, tzinfo=UTC)
ABSENCE_LIMIT = timedelta(days=30)


def _build(rows: Sequence[dict[str, object]]) -> dict[str, object]:
    return build_published_file(rows, absence_limit=ABSENCE_LIMIT)


def _stations(rows: Sequence[dict[str, object]]) -> list[dict[str, object]]:
    return cast(list[dict[str, object]], _build(rows)["stations"])


def _absent(rows: Sequence[dict[str, object]]) -> list[dict[str, object]]:
    return cast(
        list[dict[str, object]], _build(rows)["stations_absent_from_latest_capture"]
    )


def _row(
    system: str = "bicing",
    station_id: str = "1",
    captured_at: datetime = NOON,
    **overrides: object,
) -> dict[str, object]:
    return {
        "system": system,
        "station_id": station_id,
        "num_vehicles_available": 7,
        "num_docks_available": 13,
        "is_renting": True,
        "is_returning": True,
        "last_reported": captured_at - timedelta(seconds=30),
        "captured_at": captured_at,
        "name": "GRAN VIA, 760",
        "latitude": 41.3979779,
        "longitude": 2.1801069,
        "capacity": 46,
        "has_plus_p": False,
        "is_frozen": False,
        **overrides,
    }


def _document(**station_overrides: object) -> dict[str, Any]:
    station: dict[str, object] = {
        "system": "bicing",
        "station_id": "1",
        "num_vehicles_available": 7,
        "num_docks_available": 13,
        "is_renting": True,
        "is_returning": True,
        "last_reported": "2026-10-18T11:59:30Z",
        "captured_at": "2026-10-18T12:00:00Z",
        "name": "GRAN VIA, 760",
        "latitude": 41.3979779,
        "longitude": 2.1801069,
        "capacity": 46,
        "has_plus_p": False,
        "is_frozen": False,
    }
    station.update(station_overrides)
    return {
        "data_instant": "2026-10-18T12:00:00Z",
        "stations": [station],
        "stations_absent_from_latest_capture": [],
    }


def test_build_published_file_sorts_stations_by_system_and_station_id() -> None:
    rows = [
        _row("bicing", "2"),
        _row("ambici", "9"),
        _row("bicing", "10"),
        _row("ambici", "1"),
    ]

    assert [(s["system"], s["station_id"]) for s in _stations(rows)] == [
        ("ambici", "1"),
        ("ambici", "9"),
        ("bicing", "10"),
        ("bicing", "2"),
    ]


def test_build_published_file_sorts_absent_stations_by_system_and_station_id() -> None:
    earlier = NOON - timedelta(days=1)
    rows = [
        _row("bicing", "1"),
        _row("ambici", "1"),
        _row("bicing", "3", captured_at=earlier),
        _row("bicing", "20", captured_at=earlier),
        _row("ambici", "4", captured_at=earlier),
    ]

    assert [(s["system"], s["station_id"]) for s in _absent(rows)] == [
        ("ambici", "4"),
        ("bicing", "20"),
        ("bicing", "3"),
    ]


def test_build_published_file_sets_data_instant_to_the_latest_capture() -> None:
    rows = [
        _row("ambici", "1", captured_at=NOON - timedelta(minutes=10)),
        _row("bicing", "1", captured_at=NOON),
        _row("bicing", "2", captured_at=NOON - timedelta(minutes=5)),
    ]

    assert _build(rows)["data_instant"] == "2026-10-18T12:00:00Z"


def test_build_published_file_writes_instants_in_rfc_3339_utc_with_z() -> None:
    madrid_summer = timezone(timedelta(hours=2))
    rows = [
        _row(
            captured_at=datetime(2026, 10, 18, 14, 0, tzinfo=madrid_summer),
            last_reported=datetime(2026, 10, 18, 11, 59, 30, 500000, tzinfo=UTC),
        ),
        _row(
            station_id="2",
            captured_at=datetime(2026, 10, 18, 13, 0, tzinfo=madrid_summer),
        ),
    ]

    station = _stations(rows)[0]

    assert (station["captured_at"], station["last_reported"]) == (
        "2026-10-18T12:00:00Z",
        "2026-10-18T11:59:30.500000Z",
    )
    assert _absent(rows)[0]["last_seen_at"] == "2026-10-18T11:00:00Z"


# Verifies d016 R33
def test_build_published_file_gives_each_station_its_count_and_attributes() -> None:
    row = _row(num_vehicles_available=None, has_plus_p=True, is_frozen=True)

    assert _stations([row]) == [
        {
            "system": "bicing",
            "station_id": "1",
            "num_vehicles_available": None,
            "num_docks_available": 13,
            "is_renting": True,
            "is_returning": True,
            "last_reported": "2026-10-18T11:59:30Z",
            "captured_at": "2026-10-18T12:00:00Z",
            "name": "GRAN VIA, 760",
            "latitude": 41.3979779,
            "longitude": 2.1801069,
            "capacity": 46,
            "has_plus_p": True,
            "is_frozen": True,
        }
    ]


# Verifies d016 R2, d016 R34
def test_build_published_file_lists_a_station_absent_for_29_days_without_its_count() -> (
    None
):
    seen = NOON - timedelta(days=29)
    rows = [_row(), _row(station_id="2", captured_at=seen, has_plus_p=True)]

    assert [s["station_id"] for s in _stations(rows)] == ["1"]
    assert _absent(rows) == [
        {
            "system": "bicing",
            "station_id": "2",
            "name": "GRAN VIA, 760",
            "latitude": 41.3979779,
            "longitude": 2.1801069,
            "capacity": 46,
            "has_plus_p": True,
            "last_seen_at": "2026-09-19T12:00:00Z",
        }
    ]


# Verifies d016 R2
def test_build_published_file_leaves_out_a_station_absent_for_30_days() -> None:
    rows = [_row(), _row(station_id="2", captured_at=NOON - timedelta(days=30))]

    document = _build(rows)

    assert [s["station_id"] for s in _stations(rows)] == ["1"]
    assert document["stations_absent_from_latest_capture"] == []


# Verifies d016 R2
def test_build_published_file_judges_absence_against_the_stations_own_system() -> None:
    # AMBici's capture stopped 40 days ago: its stations are those of its latest
    # capture, however old it is, and the one missing from it was seen a day before.
    ambici_latest = NOON - timedelta(days=40)
    rows = [
        _row("bicing", "1"),
        _row("ambici", "1", captured_at=ambici_latest),
        _row("ambici", "2", captured_at=ambici_latest - timedelta(days=1)),
    ]

    assert [(s["system"], s["station_id"]) for s in _stations(rows)] == [
        ("ambici", "1"),
        ("bicing", "1"),
    ]
    assert [(s["system"], s["station_id"]) for s in _absent(rows)] == [("ambici", "2")]


# Verifies d016 R34
def test_build_published_file_keeps_the_unknown_attributes_in_both_lists() -> None:
    unknown: dict[str, object] = {
        "name": "Unknown",
        "latitude": None,
        "longitude": None,
        "capacity": None,
    }
    rows = [
        _row() | unknown,
        _row(station_id="2", captured_at=NOON - timedelta(days=1)) | unknown,
    ]

    for station in (*_stations(rows), *_absent(rows)):
        assert {field: station[field] for field in unknown} == unknown


# Verifies d016 R35
def test_build_published_file_leaves_out_every_field_not_listed() -> None:
    internal: dict[str, object] = {
        "station_key": "k1",
        "valid_from": NOON - timedelta(days=90),
        "valid_to": None,
        "is_inferred": False,
        "run_id": "run-1",
        "code_version": "abc123",
    }
    earlier = NOON - timedelta(days=1)
    plain = [_row(), _row(station_id="2", captured_at=earlier)]
    rows = [row | internal for row in plain]

    assert _build(rows) == _build(plain)


# Verifies d016 R36
def test_build_published_file_publishes_a_name_with_markup_and_sql_unchanged() -> None:
    name = """<script>alert("x")</script> & 'Rambla'; drop table t; --"""
    rows = [
        _row(name=name),
        _row(station_id="2", captured_at=NOON - timedelta(days=1), name=name),
    ]

    assert _stations(rows)[0]["name"] == name
    assert _absent(rows)[0]["name"] == name


def test_build_published_file_raises_on_no_rows() -> None:
    with pytest.raises(ValueError):
        _build([])


@pytest.mark.parametrize("field", ["captured_at", "last_reported"])
def test_build_published_file_raises_on_an_instant_without_time_zone(
    field: str,
) -> None:
    with pytest.raises(ValueError):
        _build([_row() | {field: datetime(2026, 10, 18, 12, 0)}])


# Verifies DQR14
def test_build_published_file_from_gold_rows_passes_the_schema() -> None:
    rows = [
        _row("ambici", "1"),
        _row("bicing", "1", num_docks_available=None),
        _row("bicing", "2", captured_at=NOON - timedelta(days=1), capacity=None),
    ]

    assert validate_published_file(_build(rows), SCHEMA) == []


# Verifies DQR14
@pytest.mark.parametrize(
    ("document", "path"),
    [
        (_document(is_renting="true"), "/stations/0/is_renting"),
        (_document(num_docks_available=-1), "/stations/0/num_docks_available"),
        (_document(station_key="k1"), "/stations/0"),
        ({k: v for k, v in _document().items() if k != "data_instant"}, ""),
        ([], ""),
    ],
    ids=[
        "wrong type",
        "below minimum",
        "field outside the list",
        "missing field",
        "not an object",
    ],
)
def test_validate_published_file_reports_a_violation_with_its_json_pointer(
    document: object, path: str
) -> None:
    violations = validate_published_file(document, SCHEMA)

    assert [v.path for v in violations] == [path]
    assert violations[0].message


def test_validate_published_file_reports_every_violation() -> None:
    document = _document(is_renting="true", captured_at="2026-10-18 12:00:00")

    violations = validate_published_file(document, SCHEMA)

    assert {v.path for v in violations} == {
        "/stations/0/is_renting",
        "/stations/0/captured_at",
    }


def test_validate_published_file_returns_no_violation_for_a_valid_file() -> None:
    assert validate_published_file(_document(), SCHEMA) == []
