"""The dbt docs site: what a reader finds in the page the script generates.

The script runs as a reader of the repository runs it, and the tests read the two
documents inside the page it writes, the data the site shows (d015, Completeness
test).
"""

import json
import re
import subprocess
import sys
from collections.abc import Callable
from copy import deepcopy
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import pytest
from dbt.task.docs import DOCS_INDEX_FILE_PATH
from generate_docs_site import CATALOG_MARKER, MANIFEST_MARKER

SCRIPT = Path(__file__).resolve().parents[2] / "scripts" / "generate_docs_site.py"


@dataclass(frozen=True)
class Page:
    """The two dbt documents inside the generated page."""

    manifest: dict[str, Any]
    catalog: dict[str, Any]


def read_page(html: str) -> Page:
    """Read the two documents from where dbt's own page has their markers."""
    template = Path(DOCS_INDEX_FILE_PATH).read_text(encoding="utf-8")
    before, rest = template.split(MANIFEST_MARKER)
    between, _ = rest.split(CATALOG_MARKER)
    decoder = json.JSONDecoder()
    manifest, end = decoder.raw_decode(html, len(before))
    catalog, _ = decoder.raw_decode(html, end + len(between))
    return Page(manifest=manifest, catalog=catalog)


# Module-scoped, not function-scoped as the other fixtures: it runs dbt, which takes
# seconds, and the tests only read its result.
@pytest.fixture(scope="module")
def page(tmp_path_factory: pytest.TempPathFactory) -> Page:
    output = tmp_path_factory.mktemp("docs") / "site"
    completed = subprocess.run(
        [sys.executable, str(SCRIPT), str(output)],
        capture_output=True,
        text=True,
        check=False,
    )
    assert completed.returncode == 0, completed.stderr
    assert [path.name for path in output.iterdir()] == ["index.html"]
    return read_page((output / "index.html").read_text(encoding="utf-8"))


def models(page: Page) -> dict[str, dict[str, Any]]:
    """Return the page's models by name."""
    return {
        node["name"]: node
        for node in page.manifest["nodes"].values()
        if node["resource_type"] == "model"
    }


def sources(page: Page) -> dict[str, dict[str, Any]]:
    """Return the page's sources by ``<source>.<table>``."""
    return {
        f"{source['source_name']}.{source['name']}": source
        for source in page.manifest["sources"].values()
    }


# Verifies d015 R1
def test_latest_station_count_depends_on_silver_and_on_its_extract(page: Page) -> None:
    depends_on = models(page)["latest_station_count"]["depends_on"]["nodes"]

    assert set(depends_on) == {
        "model.bikesharing.station_stock",
        "source.bikesharing.lakehouse_extracts.station_stock_day",
    }


# Verifies d015 R5
def test_each_node_has_the_colour_and_tags_of_its_role(page: Page) -> None:
    nodes = models(page) | sources(page) | exposures(page)

    shown = {
        name: (node.get("docs", {}).get("node_color"), set(node["tags"]))
        for name, node in nodes.items()
    }

    # None is dbt's own colour for that type of node.
    bronze = ("#b08d57", {"bronze"})
    extract = (None, {"extract"})
    silver = ("#4b5563", {"silver"})
    quality = ("#7c3aed", {"silver", "quality"})
    assert shown == {
        "bronze_ambici.station_information": bronze,
        "bronze_ambici.station_status": bronze,
        "bronze_ambici.station_status_schemaless": bronze,
        "bronze_bicing.station_information": bronze,
        "bronze_bicing.station_status": bronze,
        "bronze_bicing.station_status_schemaless": bronze,
        "lakehouse_extracts.processed_objects_recent": extract,
        "lakehouse_extracts.latest_station_count_all": extract,
        "lakehouse_extracts.dim_station_current": extract,
        "lakehouse_extracts.dim_station_batch": extract,
        "lakehouse_extracts.station_stock_since": extract,
        "lakehouse_extracts.processed_objects_day": extract,
        "lakehouse_extracts.station_stock_day": extract,
        "lakehouse_extracts.fct_system_capture_day": extract,
        "lakehouse_extracts.dim_date_days": extract,
        "lakehouse_extracts.fct_episode_running": extract,
        "lakehouse_extracts.fct_system_capture_month": extract,
        "lakehouse_extracts.fct_episode_month": extract,
        "lakehouse_extracts.fct_daily_fleet_all": extract,
        "stg_ambici__station_information": silver,
        "stg_ambici__station_status": silver,
        "stg_bicing__station_information": silver,
        "stg_bicing__station_status": silver,
        "dim_date": silver,
        "dim_time_of_day": silver,
        "dim_system": silver,
        "dim_station": silver,
        "station_stock": silver,
        "station_stock_relink": silver,
        "capture_volume": quality,
        "schema_drift": quality,
        "latest_station_count": ("#d4a017", {"gold"}),
        "published_station_count": ("#d4a017", {"gold"}),
        "fct_system_capture": ("#d4a017", {"gold"}),
        "fct_daily_fleet": ("#d4a017", {"gold"}),
        "fct_episode": ("#d4a017", {"gold"}),
        "latest_fleet_use": ("#d4a017", {"gold"}),
        "latest_station_count_file": (None, {"published"}),
    }


# Verifies d015 R6
def test_the_page_shows_no_unit_tests(page: Page) -> None:
    assert page.manifest["unit_tests"] == {}


# Verifies d015 R12
def test_each_table_is_in_the_schema_of_its_layer(page: Page) -> None:
    schemas = {
        name: node["schema"] for name, node in (models(page) | sources(page)).items()
    }
    quality_folders = {
        Path(models(page)[name]["original_file_path"]).parent.as_posix()
        for name in ("capture_volume", "schema_drift")
    }

    assert schemas == {
        "bronze_ambici.station_information": "bronze_ambici",
        "bronze_ambici.station_status": "bronze_ambici",
        "bronze_ambici.station_status_schemaless": "bronze_ambici",
        "bronze_bicing.station_information": "bronze_bicing",
        "bronze_bicing.station_status": "bronze_bicing",
        "bronze_bicing.station_status_schemaless": "bronze_bicing",
        "lakehouse_extracts.processed_objects_recent": "lakehouse_extracts",
        "lakehouse_extracts.latest_station_count_all": "lakehouse_extracts",
        "lakehouse_extracts.dim_station_current": "lakehouse_extracts",
        "lakehouse_extracts.dim_station_batch": "lakehouse_extracts",
        "lakehouse_extracts.station_stock_since": "lakehouse_extracts",
        "lakehouse_extracts.processed_objects_day": "lakehouse_extracts",
        "lakehouse_extracts.station_stock_day": "lakehouse_extracts",
        "lakehouse_extracts.fct_system_capture_day": "lakehouse_extracts",
        "lakehouse_extracts.dim_date_days": "lakehouse_extracts",
        "lakehouse_extracts.fct_episode_running": "lakehouse_extracts",
        "lakehouse_extracts.fct_system_capture_month": "lakehouse_extracts",
        "lakehouse_extracts.fct_episode_month": "lakehouse_extracts",
        "lakehouse_extracts.fct_daily_fleet_all": "lakehouse_extracts",
        "stg_ambici__station_information": "silver",
        "stg_ambici__station_status": "silver",
        "stg_bicing__station_information": "silver",
        "stg_bicing__station_status": "silver",
        "dim_date": "silver",
        "dim_time_of_day": "silver",
        "dim_system": "silver",
        "dim_station": "silver",
        "station_stock": "silver",
        "station_stock_relink": "silver",
        "capture_volume": "quality",
        "schema_drift": "quality",
        "latest_station_count": "gold",
        "published_station_count": "gold",
        "fct_system_capture": "gold",
        "fct_daily_fleet": "gold",
        "fct_episode": "gold",
        "latest_fleet_use": "gold",
    }
    assert quality_folders == {"models/silver/quality"}


# Verifies d015 R13
def test_each_source_shows_its_column_types_and_loader(page: Page) -> None:
    untyped = [
        f"{name}.{column}"
        for name, source in sources(page).items()
        for column in source["columns"]
        if not page.catalog["sources"]
        .get(source["unique_id"], {})
        .get("columns", {})
        .get(column, {})
        .get("type")
    ]
    loaders = {
        source["source_name"]: source["loader"] for source in sources(page).values()
    }

    assert untyped == []
    assert loaders == {
        "bronze_ambici": "Capture Worker",
        "bronze_bicing": "Capture Worker",
        "lakehouse_extracts": "Pipeline",
    }


def exposures(page: Page) -> dict[str, dict[str, Any]]:
    """Return the page's exposures by name."""
    return {
        exposure["name"]: exposure for exposure in page.manifest["exposures"].values()
    }


def data_tests(page: Page) -> dict[str, dict[str, Any]]:
    """Return the page's data tests by name."""
    return {
        node["name"]: node
        for node in page.manifest["nodes"].values()
        if node["resource_type"] == "test"
    }


def descriptions(page: Page) -> dict[str, str]:
    """Return every description of the page by the name of its item or column."""
    tables = models(page) | sources(page)
    found = {
        name: item["description"]
        for name, item in (tables | data_tests(page) | exposures(page)).items()
    }
    for source in sources(page).values():
        found[source["source_name"]] = source["source_description"]
    catalog = page.catalog["nodes"] | page.catalog["sources"]
    for name, table in tables.items():
        # The catalog lists the columns the table has, so one that the YAML leaves out
        # counts as not described.
        for column in catalog[table["unique_id"]]["columns"].keys() | table["columns"]:
            described = table["columns"].get(column, {})
            found[f"{name}.{column}"] = described.get("description", "")
    return found


def missing_descriptions(page: Page) -> list[str]:
    """Return a message for each item and column with no description."""
    return [
        f"{name}: no description"
        for name, description in descriptions(page).items()
        if not description.strip()
    ]


# The IDs of rules, designs, spikes, tasks and ADRs. Those of requirements are left out:
# R2 is also the name of the storage service.
INTERNAL_CODE = re.compile(
    r"(?<![A-Za-z0-9])(?:(?:DQR|TR|REC)\d+|[ds]\d{3}|T\d{3}|ADR-\d+)(?![A-Za-z0-9])"
)


def internal_codes(page: Page) -> list[str]:
    """Return a message for each internal code in a description."""
    return [
        f"{name}: internal code {code} in its description"
        for name, description in descriptions(page).items()
        for code in INTERNAL_CODE.findall(description)
    ]


def missing_model_dependencies(page: Page) -> list[str]:
    """Return a message for each model that reads an extract but not its model.

    An extract is named after its table, so it belongs to the model whose name starts
    its own. One of a table that dbt does not build belongs to none. A model that
    reads its own table's extract, such as ``dim_station``, needs no dependency,
    which would be on itself.
    """
    ids = {name: model["unique_id"] for name, model in models(page).items()}
    extracts = {
        source["unique_id"]: source["name"]
        for source in sources(page).values()
        if source["source_name"] == "lakehouse_extracts"
    }
    messages = []
    for name, model in models(page).items():
        depends_on = model["depends_on"]["nodes"]
        for extract in (extracts[node] for node in depends_on if node in extracts):
            owners = [owner for owner in ids if extract.startswith(f"{owner}_")]
            owner = max(owners, key=len, default=None)
            if owner and owner != name and ids[owner] not in depends_on:
                messages.append(
                    f"{name}: no dependency on {owner}, "
                    f"whose extract {extract} it reads"
                )
    return messages


def missing_loaders(page: Page) -> list[str]:
    """Return a message for each source with no loader."""
    return [
        f"{name}: no loader"
        for name, source in sources(page).items()
        if not source["loader"].strip()
    ]


ROLE_TAGS = {"bronze", "extract", "silver", "quality", "gold", "published"}


def missing_role_tags(page: Page) -> list[str]:
    """Return a message for each source, model and exposure with no tag of a role."""
    return [
        f"{name}: no tag of its role"
        for name, item in (sources(page) | models(page) | exposures(page)).items()
        if ROLE_TAGS.isdisjoint(item["tags"])
    ]


def telemetry_on(page: Page) -> list[str]:
    """Return a message if the page would load dbt's tracking script."""
    if page.manifest["metadata"]["send_anonymous_usage_stats"] is False:
        return []
    return ["dbt_project.yml: send_anonymous_usage_stats is not false"]


# Verifies d015 R11, R20 and R24
@pytest.mark.parametrize(
    "check",
    [
        missing_descriptions,
        internal_codes,
        missing_model_dependencies,
        missing_loaders,
        missing_role_tags,
        telemetry_on,
    ],
)
def test_the_page_is_complete(page: Page, check: Callable[[Page], list[str]]) -> None:
    assert check(page) == []


@pytest.fixture
def broken_page(page: Page) -> Page:
    """Return a copy of the page's data for a test to break."""
    return deepcopy(page)


# Verifies d015 R20
@pytest.mark.parametrize(
    ("items", "name"),
    [
        (sources, "bronze_ambici.station_status"),
        (models, "station_stock"),
        (data_tests, "DQR13"),
        (exposures, "latest_station_count_file"),
    ],
)
def test_an_item_with_no_description_is_named(
    broken_page: Page,
    items: Callable[[Page], dict[str, dict[str, Any]]],
    name: str,
) -> None:
    items(broken_page)[name]["description"] = " "

    assert missing_descriptions(broken_page) == [f"{name}: no description"]


# Verifies d015 R20
def test_a_source_group_with_no_description_is_named(broken_page: Page) -> None:
    for source in sources(broken_page).values():
        if source["source_name"] == "bronze_ambici":
            source["source_description"] = ""

    assert missing_descriptions(broken_page) == ["bronze_ambici: no description"]


# Verifies d015 R20
@pytest.mark.parametrize(
    ("items", "name"),
    [(sources, "bronze_ambici.station_status"), (models, "station_stock")],
)
def test_a_column_with_no_description_is_named(
    broken_page: Page,
    items: Callable[[Page], dict[str, dict[str, Any]]],
    name: str,
) -> None:
    columns = items(broken_page)[name]["columns"]
    column = next(iter(columns))
    columns[column]["description"] = ""

    assert missing_descriptions(broken_page) == [f"{name}.{column}: no description"]


# Verifies d015 R20
def test_a_column_missing_from_the_yaml_is_named(broken_page: Page) -> None:
    del models(broken_page)["station_stock"]["columns"]["captured_at"]

    assert missing_descriptions(broken_page) == [
        "station_stock.captured_at: no description"
    ]


# Verifies d015 R11 and R20
@pytest.mark.parametrize(
    "code", ["DQR13", "TR9", "REC5", "d008", "s022", "T088", "ADR-0055"]
)
def test_an_internal_code_in_a_description_is_named(
    broken_page: Page, code: str
) -> None:
    models(broken_page)["station_stock"]["description"] = f"One row ({code})."

    assert internal_codes(broken_page) == [
        f"station_stock: internal code {code} in its description"
    ]


# Verifies d015 R11 and R20
def test_an_internal_code_in_a_column_is_named(broken_page: Page) -> None:
    column = models(broken_page)["station_stock"]["columns"]["captured_at"]
    column["description"] = "When it was captured, as TR9 sets."

    assert internal_codes(broken_page) == [
        "station_stock.captured_at: internal code TR9 in its description"
    ]


# Verifies d015 R11
def test_the_name_of_the_storage_service_is_not_an_internal_code(
    broken_page: Page,
) -> None:
    models(broken_page)["station_stock"]["description"] = "One row per file in R2."

    assert internal_codes(broken_page) == []


# Verifies d015 R20
def test_a_model_cut_from_the_model_of_its_extract_is_named(broken_page: Page) -> None:
    depends_on = models(broken_page)["latest_station_count"]["depends_on"]
    depends_on["nodes"].remove("model.bikesharing.station_stock")

    message = (
        "latest_station_count: no dependency on station_stock, "
        "whose extract station_stock_day it reads"
    )
    assert missing_model_dependencies(broken_page) == [message]


# Verifies d015 R20
def test_a_source_with_no_loader_is_named(broken_page: Page) -> None:
    sources(broken_page)["bronze_ambici.station_status"]["loader"] = ""

    assert missing_loaders(broken_page) == ["bronze_ambici.station_status: no loader"]


# Verifies d015 R20
@pytest.mark.parametrize(
    ("items", "name"),
    [
        (sources, "bronze_ambici.station_status"),
        (models, "station_stock"),
        (exposures, "latest_station_count_file"),
    ],
)
def test_an_item_with_no_tag_of_its_role_is_named(
    broken_page: Page,
    items: Callable[[Page], dict[str, dict[str, Any]]],
    name: str,
) -> None:
    items(broken_page)[name]["tags"] = ["other"]

    assert missing_role_tags(broken_page) == [f"{name}: no tag of its role"]


# Verifies d015 R20 and R24
def test_the_telemetry_turned_on_is_named(broken_page: Page) -> None:
    broken_page.manifest["metadata"]["send_anonymous_usage_stats"] = True

    assert telemetry_on(broken_page) == [
        "dbt_project.yml: send_anonymous_usage_stats is not false"
    ]
