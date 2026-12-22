"""Tests of the acceptance script's month and command line."""

from datetime import date
from pathlib import Path
from typing import Any

import pytest
import run_question_acceptance
from run_question_acceptance import last_whole_month


@pytest.mark.parametrize(
    ("today", "first", "last", "days"),
    [
        pytest.param(
            date(2026, 11, 15), date(2026, 10, 1), date(2026, 10, 31), 31, id="31-days"
        ),
        pytest.param(
            date(2027, 1, 1), date(2026, 12, 1), date(2026, 12, 31), 31, id="new-year"
        ),
        pytest.param(
            date(2027, 3, 31), date(2027, 2, 1), date(2027, 2, 28), 28, id="february"
        ),
    ],
)
def test_last_whole_month_gives_every_day_of_the_month_before(
    today: date, first: date, last: date, days: int
) -> None:
    month = last_whole_month(today)

    assert (month[0], month[-1]) == (first, last)
    assert len(set(month)) == len(month) == days


@pytest.fixture
def asked(monkeypatch: pytest.MonkeyPatch) -> list[date]:
    """The ``today`` of each call to ``answer_questions``, which answers one row."""
    calls: list[date] = []

    def answer(
        lakehouse: object, work_folder: Path, *, today: date
    ) -> dict[str, list[tuple[Any, ...]]]:
        calls.append(today)
        return {"q1_latest_station_count": [("bicing", "1")]}

    monkeypatch.setattr(run_question_acceptance, "answer_questions", answer)
    monkeypatch.setattr(run_question_acceptance, "_today", lambda: date(2027, 1, 1))
    for name in (
        "CLOUDFLARE_ACCOUNT_ID",
        "LAKEHOUSE_READ_R2_ACCESS_KEY_ID",
        "LAKEHOUSE_READ_R2_SECRET_ACCESS_KEY",
    ):
        monkeypatch.setenv(name, "test")
    # main sets the level when missing; set here, it is undone after the test.
    monkeypatch.setenv("DBT_LOG_LEVEL", "warn")
    return calls


@pytest.mark.parametrize(
    ("month", "today"),
    [("2026-12", date(2027, 1, 1)), ("2026-10", date(2026, 11, 1))],
)
def test_main_with_a_month_asks_from_the_first_day_of_the_next(
    monkeypatch: pytest.MonkeyPatch, asked: list[date], month: str, today: date
) -> None:
    monkeypatch.setattr("sys.argv", ["run_question_acceptance.py", "--month", month])

    assert run_question_acceptance.main() == 0
    assert asked == [today]


@pytest.mark.parametrize("month", ["2027-01", "2027-02"])
def test_main_refuses_a_month_that_has_not_ended(
    monkeypatch: pytest.MonkeyPatch,
    asked: list[date],
    capsys: pytest.CaptureFixture[str],
    month: str,
) -> None:
    monkeypatch.setattr("sys.argv", ["run_question_acceptance.py", "--month", month])

    with pytest.raises(SystemExit) as refused:
        run_question_acceptance.main()

    assert refused.value.code != 0
    assert f"{month} has not ended yet" in capsys.readouterr().err
    assert asked == []


def test_main_returns_1_if_a_query_returns_no_rows(
    monkeypatch: pytest.MonkeyPatch,
    asked: list[date],
    capsys: pytest.CaptureFixture[str],
) -> None:
    monkeypatch.setattr("sys.argv", ["run_question_acceptance.py"])
    monkeypatch.setattr(
        run_question_acceptance,
        "answer_questions",
        lambda *_, **__: {"q2_feed_quality[bicing]": [], "q1": [("bicing",)]},
    )

    assert run_question_acceptance.main() == 1
    assert "q2_feed_quality[bicing]" in capsys.readouterr().err
