"""Integration tests of the acceptance queries, on local Delta tables.

The rows are written by hand in the tables of the lakehouse, and dbt builds and
compiles for real, so the lakehouse is answered once per module.
"""

from collections.abc import Iterator
from datetime import UTC, date, datetime, timedelta
from typing import Any

import duckdb
import pytest
from arro3.core import Table
from deltalake import write_deltalake
from run_question_acceptance import answer_questions

from bikesharing.core.settings import (
    LOCAL_TIMEZONE,
    SYSTEMS,
    TABLE_PATHS,
    System,
    TableName,
)
from bikesharing.shell.delta import (
    TABLE_SCHEMAS,
    Lakehouse,
    ensure_tables,
    local_lakehouse,
)

TODAY = date(2026, 11, 5)
# October 2026 has the 25 h day of the clock change.
MINUTES_OF_OCTOBER = (31 * 24 + 1) * 60
IN_OCTOBER = datetime(2026, 10, 20, 10, 0, tzinfo=UTC)
# The latest complete day, after the month asked.
COMPLETE_DAY = date(2026, 11, 3)
ON_COMPLETE_DAY = datetime(2026, 11, 3, 9, 30, tzinfo=UTC)

type Answers = dict[str, list[tuple[Any, ...]]]


def add_rows(
    lakehouse: Lakehouse, table: TableName, rows: list[dict[str, object]]
) -> None:
    """Append rows to a table, with a lineage of their own."""
    lineage = {"run_id": "run-1", "code_version": "abc123"}
    with duckdb.connect() as con:
        con.from_arrow(
            Table.from_batches([], schema=TABLE_SCHEMAS[table].to_arrow())
        ).create("new_rows")
        for row in rows:
            values = row | lineage
            columns = ", ".join(f"${column} as {column}" for column in values)
            con.execute(f"insert into new_rows by name select {columns}", values)
        write_deltalake(
            lakehouse.table_uri(TABLE_PATHS[table]),
            con.table("new_rows"),
            mode="append",
        )


def local_keys(instant: datetime) -> dict[str, object]:
    """The local day and minute of an instant."""
    local = instant.astimezone(LOCAL_TIMEZONE)
    return {"local_date": local.date(), "local_minute": local.hour * 60 + local.minute}


def capture(
    system: System,
    captured_at: datetime,
    *,
    frozen: int | None = None,
    over_capacity: int = 0,
    lateness: float = 1.0,
    is_from_archive: bool = False,
) -> dict[str, object]:
    """A row of fct_system_capture, with 10 stations compared and 60 vehicles."""
    return {
        "system": system,
        "captured_at": captured_at,
        **local_keys(captured_at),
        "num_stations": 10,
        "num_stations_frozen": frozen,
        "num_stations_compared": 10,
        "num_stations_over_capacity": over_capacity,
        "lateness_seconds": lateness,
        "num_vehicles_at_stations": 60,
        "has_volume_drop": False,
        "is_from_archive": is_from_archive,
    }


def episode(system: System, started_at: datetime, minutes: int) -> dict[str, object]:
    """An empty episode of the station 1."""
    return {
        "system": system,
        "station_id": "1",
        "episode_type": "Empty",
        "started_at": started_at,
        "station_key": f"{system}-1",
        **local_keys(started_at),
        "ended_at": started_at + timedelta(minutes=minutes),
        "duration_minutes": float(minutes),
        "is_start_seen": True,
        "is_duration_minimum": False,
        "is_running": False,
    }


def fill(lakehouse: Lakehouse) -> None:
    """Write one station per system, with its counts, captures and episodes."""
    ensure_tables(lakehouse)
    minute = timedelta(minutes=1)
    for system in SYSTEMS:
        add_rows(
            lakehouse,
            "dim_station",
            [
                {
                    "station_key": f"{system}-1",
                    "system": system,
                    "station_id": "1",
                    "name": f"Station of {system}",
                    "latitude": 41.4,
                    "longitude": 2.2,
                    "capacity": 20,
                    "has_plus_p": False,
                    "is_inferred": False,
                    "valid_from": IN_OCTOBER,
                    "valid_to": None,
                }
            ],
        )
        add_rows(
            lakehouse,
            "latest_station_count",
            [
                {
                    "system": system,
                    "station_id": "1",
                    "num_vehicles_available": 7,
                    "num_docks_available": 13,
                    "is_renting": True,
                    "is_returning": True,
                    "last_reported": ON_COMPLETE_DAY,
                    "captured_at": ON_COMPLETE_DAY,
                }
            ],
        )
        add_rows(
            lakehouse,
            "fct_daily_fleet",
            [
                {
                    "system": system,
                    "local_date": COMPLETE_DAY,
                    "is_complete": True,
                    "estimated_fleet": 80,
                    "peak_use_captured_at": ON_COMPLETE_DAY,
                    "peak_num_vehicles_in_use": 20,
                }
            ],
        )
        add_rows(lakehouse, "fct_system_capture", [capture(system, ON_COMPLETE_DAY)])
        add_rows(
            lakehouse,
            "fct_episode",
            [
                episode(system, IN_OCTOBER, 30),
                episode(system, IN_OCTOBER + timedelta(days=1), 90),
                # In November by its local start, though not yet in UTC.
                episode(system, datetime(2026, 10, 31, 23, 30, tzinfo=UTC), 600),
            ],
        )
    add_rows(lakehouse, "fct_system_capture", [capture("ambici", IN_OCTOBER)])
    add_rows(
        lakehouse,
        "fct_system_capture",
        [
            capture("bicing", IN_OCTOBER, frozen=4, over_capacity=1),
            # Many captures of one minute count it once, and are enough for one
            # bad capture to move the maximum and not the 99th percentile.
            *(
                capture("bicing", IN_OCTOBER + timedelta(milliseconds=n), frozen=2)
                for n in range(1, 201)
            ),
            capture("bicing", IN_OCTOBER + minute, frozen=0, lateness=5.0),
            capture("bicing", IN_OCTOBER + 2 * minute, frozen=1, is_from_archive=True),
            capture("bicing", datetime(2026, 10, 31, 23, 30, tzinfo=UTC), frozen=9),
        ],
    )


@pytest.fixture(scope="module")
def answers(tmp_path_factory: pytest.TempPathFactory) -> Iterator[Answers]:
    """The answers of the script, whose dbt writes in folders of the module."""
    folder = tmp_path_factory.mktemp("acceptance")
    lakehouse = local_lakehouse(folder / "lakehouse")
    fill(lakehouse)
    work = folder / "work"
    work.mkdir()
    with pytest.MonkeyPatch.context() as patch:
        patch.setenv("DBT_TARGET_PATH", str(folder / "target"))
        patch.setenv("DBT_LOG_PATH", str(folder / "logs"))
        patch.setenv("DBT_LOG_LEVEL", "warn")
        yield answer_questions(lakehouse, work, today=TODAY)


def test_each_query_answers_once_or_once_per_system(answers: Answers) -> None:
    assert set(answers) == {
        "q1_latest_station_count",
        "q2_feed_quality[ambici]",
        "q2_feed_quality[bicing]",
        "q3_empty_and_full_episodes[ambici]",
        "q3_empty_and_full_episodes[bicing]",
        "q5_fleet_in_use[ambici]",
        "q5_fleet_in_use[bicing]",
    }
    assert all(answers.values())


def test_q1_gives_the_latest_count_of_every_station(answers: Answers) -> None:
    rows = [row[:5] for row in answers["q1_latest_station_count"]]

    assert rows == [
        ("ambici", "1", "Station of ambici", 7, 13),
        ("bicing", "1", "Station of bicing", 7, 13),
    ]


# Verifies d016 R29
def test_q2_gives_the_share_of_minutes_with_a_real_time_capture(
    answers: Answers,
) -> None:
    value = {name: value for _, name, value in answers["q2_feed_quality[bicing]"]}

    assert value["share_of_minutes_captured"] == pytest.approx(2 / MINUTES_OF_OCTOBER)


# Verifies d016 R29
def test_q2_gives_the_other_indicators_of_the_month(answers: Answers) -> None:
    value = {name: value for _, name, value in answers["q2_feed_quality[bicing]"]}

    assert value["max_stations_frozen"] == 4
    assert value["p99_stations_frozen"] == 2
    assert value["max_lateness_seconds"] == 5
    assert value["p99_lateness_seconds"] == 1
    # One station of the 10 compared in each of the 203 captures.
    assert value["share_of_stations_over_capacity"] == pytest.approx(1 / 2030)


# Verifies d016 R29
def test_q2_gives_no_frozen_stations_for_ambici(answers: Answers) -> None:
    names = {name for _, name, _ in answers["q2_feed_quality[ambici]"]}

    assert names == {
        "share_of_minutes_captured",
        "max_lateness_seconds",
        "p99_lateness_seconds",
        "share_of_stations_over_capacity",
    }


@pytest.mark.parametrize("system", SYSTEMS)
def test_q3_sums_the_episodes_that_started_in_the_month(
    answers: Answers, system: System
) -> None:
    # Both start at 12:00 in Barcelona.
    assert answers[f"q3_empty_and_full_episodes[{system}]"] == [
        (system, "1", f"Station of {system}", "Empty", 2, 2.0, 60.0, 90.0, 0, 12)
    ]


@pytest.mark.parametrize("system", SYSTEMS)
def test_q5_gives_the_share_in_use_by_hour_of_the_latest_complete_day(
    answers: Answers, system: System
) -> None:
    assert answers[f"q5_fleet_in_use[{system}]"] == [
        (system, COMPLETE_DAY, 10, 80, 20.0, 0.25)
    ]
