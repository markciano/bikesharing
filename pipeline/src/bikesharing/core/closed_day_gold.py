"""Decides when the daily update of gold runs and which days it still misses.

The daily tables of gold hold whole local days, so they are computed once a day,
inside a scheduled run, for the days no later batch can add a capture to (d016,
When gold is updated). No counter is stored: the attempt follows from the run's
start time.
"""

from collections.abc import Collection
from datetime import date, datetime, time, timedelta, tzinfo


def is_daily_update_run(
    started_at: datetime,
    *,
    local_time: time,
    attempts: int,
    cadence: timedelta,
    timezone: tzinfo,
) -> bool:
    """Return whether a run tries the daily update.

    Parameters
    ----------
    started_at : datetime
        The run's start instant, timezone-aware.
    local_time : time
        The local time the window opens, naive.
    attempts : int
        The runs a day that try the update.
    cadence : timedelta
        Time between the starts of two runs.
    timezone : tzinfo
        The timezone of ``local_time``.

    Returns
    -------
    bool
        Whether ``started_at``, in ``timezone``, falls within
        ``[local_time, local_time + attempts * cadence)`` of its day.
    """
    since_opening = _since_opening(started_at, local_time, timezone)
    return timedelta(0) <= since_opening < attempts * cadence


def is_last_attempt(
    started_at: datetime,
    *,
    local_time: time,
    attempts: int,
    cadence: timedelta,
    timezone: tzinfo,
) -> bool:
    """Return whether a run makes the day's last attempt of the daily update.

    Its failure is the one ALR1 counts: nothing is left to fix it on its own.

    Parameters
    ----------
    started_at : datetime
        The run's start instant, timezone-aware.
    local_time : time
        The local time the window opens, naive.
    attempts : int
        The runs a day that try the update.
    cadence : timedelta
        Time between the starts of two runs.
    timezone : tzinfo
        The timezone of ``local_time``.

    Returns
    -------
    bool
        Whether ``started_at``, in ``timezone``, falls within the window's last
        slot, ``[local_time + (attempts - 1) * cadence,
        local_time + attempts * cadence)``.
    """
    since_opening = _since_opening(started_at, local_time, timezone)
    return (attempts - 1) * cadence <= since_opening < attempts * cadence


def missing_days(computed: Collection[date], *, first_open_day: date) -> list[date]:
    """Return the closed days one table and system still misses.

    Parameters
    ----------
    computed : Collection[date]
        The local days the table holds for the system.
    first_open_day : date
        The earliest local day a later batch of the system can still write to.

    Returns
    -------
    list[date]
        Every day from the earliest in ``computed`` up to the day before
        ``first_open_day`` that is not in ``computed``, oldest first; empty when
        ``computed`` is empty, since the first load of gold sets each table's
        first day.
    """
    if not computed:
        return []
    held = set(computed)
    first = min(held)
    days = (first + timedelta(n) for n in range((first_open_day - first).days))
    return [day for day in days if day not in held]


def _since_opening(
    started_at: datetime, local_time: time, timezone: tzinfo
) -> timedelta:
    """Return how long after the window opened on its local day a run started."""
    local = started_at.astimezone(timezone)
    # Both are in the same timezone, so this subtracts wall-clock times.
    return local - datetime.combine(local.date(), local_time, tzinfo=timezone)
