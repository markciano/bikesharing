"""Generate the dbt docs site as one self-contained page.

The site is built from the dbt project and the bronze fixtures (d015, dbt docs
site). This module holds, for now, the two pure steps of the generation: the colour
of bronze and the assembly of the page, so that their failures are tested without
running dbt.
"""

import copy
import json
from typing import Any

BRONZE_TAG = "bronze"
BRONZE_COLOUR = "#b08d57"

# Placeholders in dbt's own index.html, which `dbt docs generate --static` replaces
# with the two documents. They include their quotes.
MANIFEST_MARKER = '"MANIFEST.JSON INLINE DATA"'
CATALOG_MARKER = '"CATALOG.JSON INLINE DATA"'


def colour_bronze(manifest: dict[str, Any]) -> dict[str, Any]:
    """Return the manifest with bronze's colour on each source tagged ``bronze``.

    The colour goes in ``docs.node_color`` of the source, where the site reads it
    for every node. The sources without the tag are left as they were.

    Parameters
    ----------
    manifest : dict[str, Any]
        dbt's ``manifest.json``. It is not modified.

    Returns
    -------
    dict[str, Any]
        A copy of the manifest with the colour set.

    Raises
    ------
    ValueError
        If no source has the ``bronze`` tag.
    """
    result = copy.deepcopy(manifest)
    tagged = [
        source
        for source in result.get("sources", {}).values()
        if BRONZE_TAG in source.get("tags", [])
    ]
    if not tagged:
        raise ValueError(f"no source is tagged '{BRONZE_TAG}'")
    for source in tagged:
        source.setdefault("docs", {})["node_color"] = BRONZE_COLOUR
    return result


def assemble_page(
    template: str, manifest: dict[str, Any], catalog: dict[str, Any]
) -> str:
    """Return dbt's page with the two documents in place of their markers.

    Parameters
    ----------
    template : str
        Contents of dbt's ``index.html``.
    manifest : dict[str, Any]
        dbt's ``manifest.json``.
    catalog : dict[str, Any]
        dbt's ``catalog.json``.

    Returns
    -------
    str
        The self-contained page.

    Raises
    ------
    ValueError
        If a marker does not appear exactly once.
    """
    for marker in (MANIFEST_MARKER, CATALOG_MARKER):
        if template.count(marker) != 1:
            raise ValueError(
                f"marker {marker} appears {template.count(marker)} times, expected 1"
            )
    return template.replace(MANIFEST_MARKER, json.dumps(manifest)).replace(
        CATALOG_MARKER, json.dumps(catalog)
    )
