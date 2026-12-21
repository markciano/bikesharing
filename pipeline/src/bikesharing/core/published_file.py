"""Builds the published file from gold's rows and validates it against its schema.

The file ``latest-station-count.json`` is the contract between the pipeline
and the page, declared as a JSON Schema in ``contracts/``. The run deploys a
file only if it passes that schema, and logs each violation with its path in
the file otherwise (d008, Publishing).
"""

from collections.abc import Iterable, Mapping, Sequence
from dataclasses import dataclass
from datetime import UTC, datetime, timedelta
from typing import Final

from jsonschema import Draft202012Validator

# The file is built only from these lists, so that a column the view gains, such
# as a key or the lineage of a dimension, reaches the public file only when it is
# added here and to the schema (d016 D11, Security threats).
STATION_FIELDS: Final = (
    "system",
    "station_id",
    "num_vehicles_available",
    "num_docks_available",
    "is_renting",
    "is_returning",
    "last_reported",
    "captured_at",
    "name",
    "latitude",
    "longitude",
    "capacity",
    "has_plus_p",
    "is_frozen",
)
ABSENT_STATION_FIELDS: Final = (
    "system",
    "station_id",
    "name",
    "latitude",
    "longitude",
    "capacity",
    "has_plus_p",
    "last_seen_at",
)


@dataclass(frozen=True, slots=True)
class Violation:
    """A rule of the schema that the file breaks.

    Attributes
    ----------
    path : str
        Where in the file, as a JSON Pointer (RFC 6901); ``""`` is the whole
        file.
    message : str
        What the schema rejects there, as ``jsonschema`` words it.
    """

    path: str
    message: str


def build_published_file(
    stations: Sequence[Mapping[str, object]], *, absence_limit: timedelta
) -> dict[str, object]:
    """Build the published document from the rows of ``published_station_count``.

    A station is in ``stations`` when its ``captured_at`` is its system's
    latest, the greatest ``captured_at`` among that system's rows. Otherwise it
    is absent, and is listed without its count while it was last seen less than
    ``absence_limit`` before that latest capture.

    Parameters
    ----------
    stations : Sequence[Mapping[str, object]]
        One row per station, with the fields of ``STATION_FIELDS``: ``system``,
        ``station_id`` and ``name`` (str), ``num_vehicles_available`` and
        ``num_docks_available`` (int or None), ``is_renting``,
        ``is_returning``, ``has_plus_p`` and ``is_frozen`` (bool),
        ``latitude`` and ``longitude`` (float or None), ``capacity`` (int or
        None), ``last_reported`` and ``captured_at`` (datetime with a time
        zone). Any other field is left out.
    absence_limit : timedelta
        The absence from which a station is no longer published.

    Returns
    -------
    dict[str, object]
        ``data_instant``, the latest ``captured_at`` of ``stations``;
        ``stations``, with ``STATION_FIELDS``; and
        ``stations_absent_from_latest_capture``, with
        ``ABSENT_STATION_FIELDS``, empty when none is absent. Both lists are
        sorted by system and ``station_id``, and every instant is written in
        RFC 3339, in UTC with ``Z``.

    Raises
    ------
    ValueError
        If there are no rows, or an instant has no time zone.
    """
    if not stations:
        raise ValueError("the published file needs at least one station")
    latest: dict[object, datetime] = {}
    for row in stations:
        captured_at = _aware(row["captured_at"])
        latest[row["system"]] = max(captured_at, latest.get(row["system"], captured_at))

    present: list[dict[str, object]] = []
    absent: list[dict[str, object]] = []
    for row in sorted(
        stations, key=lambda row: (str(row["system"]), str(row["station_id"]))
    ):
        captured_at = _aware(row["captured_at"])
        absence = latest[row["system"]] - captured_at
        if not absence:
            present.append(_serialized(row, STATION_FIELDS))
        elif absence < absence_limit:
            seen = {**row, "last_seen_at": captured_at}
            absent.append(_serialized(seen, ABSENT_STATION_FIELDS))
    return {
        "data_instant": _rfc3339(max(latest.values())),
        "stations": present,
        "stations_absent_from_latest_capture": absent,
    }


def validate_published_file(
    document: object, schema: Mapping[str, object]
) -> list[Violation]:
    """Validate the published document against its JSON Schema (DQR14).

    Parameters
    ----------
    document : object
        The document to publish.
    schema : Mapping[str, object]
        The contents of ``contracts/latest-station-count.schema.json``.

    Returns
    -------
    list[Violation]
        Every violation, with its path in the document; empty when the
        document passes.
    """
    validator = Draft202012Validator(schema)
    return [
        Violation(path=_json_pointer(error.absolute_path), message=error.message)
        for error in validator.iter_errors(document)
    ]


def _serialized(row: Mapping[str, object], fields: Sequence[str]) -> dict[str, object]:
    values = {field: row[field] for field in fields}
    return {
        field: _rfc3339(_aware(value)) if isinstance(value, datetime) else value
        for field, value in values.items()
    }


def _aware(value: object) -> datetime:
    # An instant with no time zone cannot be placed in UTC without a guess,
    # and the file states every instant in UTC.
    if not isinstance(value, datetime) or value.utcoffset() is None:
        raise ValueError(f"expected a datetime with a time zone, not {value!r}")
    return value


def _rfc3339(instant: datetime) -> str:
    return instant.astimezone(UTC).isoformat().replace("+00:00", "Z")


def _json_pointer(path: Iterable[str | int]) -> str:
    return "".join(
        "/" + str(part).replace("~", "~0").replace("/", "~1") for part in path
    )
