"""The dbt docs site: what a reader finds in the page the script generates.

The script runs as a reader of the repository runs it, and the tests read the two
documents inside the page it writes, the data the site shows (d015, Completeness
test).
"""

import json
import subprocess
import sys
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
        "source.bikesharing.lakehouse_extracts.station_stock_latest",
    }


# Verifies d015 R5
def test_each_node_has_the_colour_and_tags_of_its_role(page: Page) -> None:
    nodes = models(page) | sources(page)
    exposures = {
        exposure["name"]: exposure for exposure in page.manifest["exposures"].values()
    }

    shown = {
        name: (node.get("docs", {}).get("node_color"), set(node["tags"]))
        for name, node in (nodes | exposures).items()
    }

    # None is dbt's own colour for that type of node.
    bronze = ("#b08d57", {"bronze"})
    extract = (None, {"extract"})
    silver = ("#4b5563", {"silver"})
    quality = ("#7c3aed", {"silver", "quality"})
    assert shown == {
        "bronze_ambici.station_status": bronze,
        "bronze_ambici.station_status_schemaless": bronze,
        "bronze_bicing.station_status": bronze,
        "bronze_bicing.station_status_schemaless": bronze,
        "lakehouse_extracts.processed_objects_recent": extract,
        "lakehouse_extracts.station_stock_latest": extract,
        "stg_ambici__station_status": silver,
        "stg_bicing__station_status": silver,
        "station_stock": silver,
        "capture_volume": quality,
        "schema_drift": quality,
        "latest_station_count": ("#d4a017", {"gold"}),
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
        "bronze_ambici.station_status": "bronze_ambici",
        "bronze_ambici.station_status_schemaless": "bronze_ambici",
        "bronze_bicing.station_status": "bronze_bicing",
        "bronze_bicing.station_status_schemaless": "bronze_bicing",
        "lakehouse_extracts.processed_objects_recent": "lakehouse_extracts",
        "lakehouse_extracts.station_stock_latest": "lakehouse_extracts",
        "stg_ambici__station_status": "silver",
        "stg_bicing__station_status": "silver",
        "station_stock": "silver",
        "capture_volume": "quality",
        "schema_drift": "quality",
        "latest_station_count": "gold",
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
