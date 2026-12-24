"""Tests of the pure functions of the dbt docs site generator."""

import json
from typing import Any

import pytest
from generate_docs_site import assemble_page, colour_bronze

BRONZE_COLOUR = "#b08d57"
MANIFEST_MARKER = '"MANIFEST.JSON INLINE DATA"'
CATALOG_MARKER = '"CATALOG.JSON INLINE DATA"'


def _manifest() -> dict[str, Any]:
    return {
        "sources": {
            "source.p.bronze.a": {"tags": ["bronze"], "config": {}},
            "source.p.bronze.b": {
                "tags": ["bronze", "other"],
                "docs": {"show": True},
            },
            "source.p.other.c": {"tags": ["other"], "config": {}},
        }
    }


# Verifies d015 R8
def test_colour_bronze_colours_each_source_tagged_bronze() -> None:
    result = colour_bronze(_manifest())

    assert result["sources"]["source.p.bronze.a"]["docs"]["node_color"] == BRONZE_COLOUR
    assert result["sources"]["source.p.bronze.b"]["docs"] == {
        "show": True,
        "node_color": BRONZE_COLOUR,
    }


# Verifies d015 R8
def test_colour_bronze_leaves_other_sources_as_they_were() -> None:
    result = colour_bronze(_manifest())

    assert (
        result["sources"]["source.p.other.c"]
        == _manifest()["sources"]["source.p.other.c"]
    )


# Verifies d015 R8
def test_colour_bronze_raises_with_no_source_tagged_bronze() -> None:
    manifest: dict[str, Any] = {"sources": {"s": {"tags": ["other"]}}}

    with pytest.raises(ValueError, match="bronze"):
        colour_bronze(manifest)


# Verifies d015 R8
def test_assemble_page_puts_each_document_in_place_of_its_marker() -> None:
    template = f"<script>m={MANIFEST_MARKER};c={CATALOG_MARKER};</script>"

    page = assemble_page(template, {"a": 1}, {"b": 2})

    assert page == '<script>m={"a": 1};c={"b": 2};</script>'


def test_assemble_page_keeps_the_script_open_with_a_script_tag_in_a_document() -> None:
    document = {"name": '<script>alert("x")</script><!--'}
    template = f"<script>[{MANIFEST_MARKER},{CATALOG_MARKER}]</script>"

    page = assemble_page(template, document, document)

    # A browser ends the script at the first closing tag, wherever it is.
    script = page.removeprefix("<script>").partition("</script>")[0]
    assert "<" not in script
    assert json.loads(script) == [document, document]


# Verifies d015 R8
@pytest.mark.parametrize("missing", [MANIFEST_MARKER, CATALOG_MARKER])
def test_assemble_page_raises_with_a_marker_missing(missing: str) -> None:
    template = f"{MANIFEST_MARKER}{CATALOG_MARKER}".replace(missing, "")

    with pytest.raises(ValueError, match="marker"):
        assemble_page(template, {}, {})


# Verifies d015 R8
@pytest.mark.parametrize("repeated", [MANIFEST_MARKER, CATALOG_MARKER])
def test_assemble_page_raises_with_a_marker_repeated(repeated: str) -> None:
    template = f"{MANIFEST_MARKER}{CATALOG_MARKER}{repeated}"

    with pytest.raises(ValueError, match="marker"):
        assemble_page(template, {}, {})
