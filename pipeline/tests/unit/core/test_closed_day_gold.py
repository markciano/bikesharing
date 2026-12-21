"""Tests of the decisions of the daily update: its window and the missing days."""

from datetime import UTC, date, datetime, time, timedelta
from zoneinfo import ZoneInfo

import pytest

from bikesharing.core.closed_day_gold import (
    is_daily_update_run,
    is_last_attempt,
    missing_days,
)
from bikesharing.core.delta_maintenance import first_open_day

MADRID = ZoneInfo("Europe/Madrid")
UPDATE_TIME = time(5, 0)
ATTEMPTS = 4
CADENCE = timedelta(minutes=15)
LOOKBACK = timedelta(minutes=15)


# 05:00 in Madrid is 04:00 UTC in winter and 03:00 UTC in summer. The clocks
# change on 2026-10-25, back to winter, and on 2027-03-28, forward to summer.
@pytest.mark.parametrize(
    ("started_at", "is_update"),
    [
        (datetime(2026, 11, 27, 3, 59, 59, 999999, tzinfo=UTC), False),
        (datetime(2026, 11, 27, 4, 0, tzinfo=UTC), True),
        (datetime(2026, 11, 27, 4, 45, tzinfo=UTC), True),
        (datetime(2026, 11, 27, 4, 59, 59, 999999, tzinfo=UTC), True),
        (datetime(2026, 11, 27, 5, 0, tzinfo=UTC), False),
        (datetime(2026, 7, 27, 3, 0, tzinfo=UTC), True),
        (datetime(2026, 7, 27, 4, 0, tzinfo=UTC), False),
        (datetime(2026, 10, 25, 3, 0, tzinfo=UTC), False),
        (datetime(2026, 10, 25, 4, 0, tzinfo=UTC), True),
        (datetime(2027, 3, 28, 3, 0, tzinfo=UTC), True),
        (datetime(2027, 3, 28, 4, 0, tzinfo=UTC), False),
    ],
    ids=[
        "before-window",
        "window-start",
        "last-slot",
        "just-before-end",
        "window-end",
        "summer-window-start",
        "summer-an-hour-late",
        "clocks-back-an-hour-early",
        "clocks-back-window-start",
        "clocks-forward-window-start",
        "clocks-forward-an-hour-late",
    ],
)
def test_is_daily_update_run_holds_only_within_the_local_window(
    started_at: datetime, is_update: bool
) -> None:
    result = is_daily_update_run(
        started_at,
        local_time=UPDATE_TIME,
        attempts=ATTEMPTS,
        cadence=CADENCE,
        timezone=MADRID,
    )

    assert result is is_update


@pytest.mark.parametrize(
    ("started_at", "is_last"),
    [
        (datetime(2026, 11, 27, 4, 0, tzinfo=UTC), False),
        (datetime(2026, 11, 27, 4, 44, 59, 999999, tzinfo=UTC), False),
        (datetime(2026, 11, 27, 4, 45, tzinfo=UTC), True),
        (datetime(2026, 11, 27, 4, 59, 59, 999999, tzinfo=UTC), True),
        (datetime(2026, 11, 27, 5, 0, tzinfo=UTC), False),
        (datetime(2026, 7, 27, 3, 45, tzinfo=UTC), True),
        (datetime(2026, 10, 25, 3, 45, tzinfo=UTC), False),
        (datetime(2026, 10, 25, 4, 45, tzinfo=UTC), True),
        (datetime(2027, 3, 28, 3, 45, tzinfo=UTC), True),
        (datetime(2027, 3, 28, 4, 45, tzinfo=UTC), False),
    ],
    ids=[
        "first-slot",
        "just-before-last-slot",
        "last-slot-start",
        "just-before-end",
        "window-end",
        "summer-last-slot",
        "clocks-back-an-hour-early",
        "clocks-back-last-slot",
        "clocks-forward-last-slot",
        "clocks-forward-an-hour-late",
    ],
)
def test_is_last_attempt_holds_only_within_the_windows_last_slot(
    started_at: datetime, is_last: bool
) -> None:
    result = is_last_attempt(
        started_at,
        local_time=UPDATE_TIME,
        attempts=ATTEMPTS,
        cadence=CADENCE,
        timezone=MADRID,
    )

    assert result is is_last


# A cadence of 10 min closes the window at 05:40 local time, 04:40 UTC.
@pytest.mark.parametrize(
    ("started_at", "is_update", "is_last"),
    [
        (datetime(2026, 11, 27, 4, 20, tzinfo=UTC), True, False),
        (datetime(2026, 11, 27, 4, 30, tzinfo=UTC), True, True),
        (datetime(2026, 11, 27, 4, 40, tzinfo=UTC), False, False),
    ],
    ids=["third-slot", "last-slot", "window-end"],
)
def test_the_window_lasts_as_many_cadences_as_attempts(
    started_at: datetime, is_update: bool, is_last: bool
) -> None:
    cadence = timedelta(minutes=10)

    update = is_daily_update_run(
        started_at,
        local_time=UPDATE_TIME,
        attempts=ATTEMPTS,
        cadence=cadence,
        timezone=MADRID,
    )
    last = is_last_attempt(
        started_at,
        local_time=UPDATE_TIME,
        attempts=ATTEMPTS,
        cadence=cadence,
        timezone=MADRID,
    )

    assert (update, last) == (is_update, is_last)


def test_missing_days_is_empty_when_no_day_was_computed() -> None:
    assert missing_days([], first_open_day=date(2026, 11, 27)) == []


def test_missing_days_gives_the_gaps_and_the_days_after_the_last_oldest_first() -> None:
    computed = [date(2026, 11, 24), date(2026, 11, 21), date(2026, 11, 22)]

    days = missing_days(computed, first_open_day=date(2026, 11, 27))

    assert days == [date(2026, 11, 23), date(2026, 11, 25), date(2026, 11, 26)]


def test_missing_days_is_empty_when_every_closed_day_was_computed() -> None:
    computed = [date(2026, 11, 25), date(2026, 11, 26)]

    assert missing_days(computed, first_open_day=date(2026, 11, 27)) == []


# Verifies d016 R19
# Madrid is one hour ahead of UTC, so both captures fall after its midnight; the
# earlier one is still within the lookback of the day before.
@pytest.mark.parametrize(
    ("latest_capture", "days"),
    [
        (datetime(2026, 12, 22, 23, 10, tzinfo=UTC), [date(2026, 12, 21)]),
        (
            datetime(2026, 12, 22, 23, 20, tzinfo=UTC),
            [date(2026, 12, 21), date(2026, 12, 22)],
        ),
    ],
    ids=["day-not-ended", "day-ended"],
)
def test_missing_days_never_gives_a_day_not_ended_in_the_systems_time_zone(
    latest_capture: datetime, days: list[date]
) -> None:
    open_day = first_open_day(latest_capture, lookback=LOOKBACK, timezone=MADRID)

    assert missing_days([date(2026, 12, 20)], first_open_day=open_day) == days
