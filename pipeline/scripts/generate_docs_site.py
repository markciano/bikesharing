"""Generate the dbt docs site as one self-contained page.

The site is built from the dbt project and the bronze fixtures, with no credentials
or access to production (d015, Generation of the site); the network serves only the
download of the locked dbt packages. It is the only way to generate it, so that a PR,
the publication and a personal computer give the same page. Everything dbt writes
goes to a temporary folder, deleted at the end, the installed packages included.

The colour of bronze and the assembly of the page are pure functions, so that their
failures are tested without running dbt.

Usage: ``uv run python scripts/generate_docs_site.py <output folder>``, from
``pipeline/``.
"""

import argparse
import copy
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path
from string import Template
from typing import Any

import duckdb
from dbt_check_vars import check_vars

DBT_PROJECT = Path(__file__).resolve().parent.parent / "dbt"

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
    # The documents go inside a <script>, which the browser ends at the first closing
    # tag, even within a string. In JSON, `<` only appears within strings, where its
    # escape reads back as the same character.
    manifest_json, catalog_json = (
        json.dumps(document).replace("<", "\\u003c") for document in (manifest, catalog)
    )
    return template.replace(MANIFEST_MARKER, manifest_json).replace(
        CATALOG_MARKER, catalog_json
    )


def run_dbt(command: list[str], work: Path, variables: dict[str, object]) -> None:
    """Run a dbt command over the project, with everything it writes in ``work``.

    dbt runs in its own process: inside this one it would keep the scratch database
    open, and the sources' tables could not be created between two commands.

    Parameters
    ----------
    command : list[str]
        The dbt command and its own flags, such as ``["run", "--empty"]``.
    work : Path
        The temporary work folder, which holds the scratch database.
    variables : dict[str, object]
        The dbt variables, as JSON-serialisable values.

    Raises
    ------
    SystemExit
        If dbt fails, with its output, so that the cause reaches stderr.
    """
    completed = subprocess.run(
        [
            str(Path(sys.executable).parent / "dbt"),
            "--no-use-colors",
            *command,
            "--project-dir",
            str(DBT_PROJECT),
            "--profiles-dir",
            str(DBT_PROJECT),
            "--vars",
            json.dumps(variables),
        ],
        # The target and log folders go as dbt's environment variables, not flags, since
        # `dbt deps` rejects `--target-path`; a command without that setting ignores it.
        # The packages' folder is the project's own variable (`dbt_project.yml`): the
        # install must not replace the `dbt_packages/` that the tests read in parallel.
        env=os.environ
        | {
            "DBT_TARGET_PATH": str(work / "target"),
            "DBT_LOG_PATH": str(work / "logs"),
            "DBT_PACKAGES_INSTALL_PATH": str(work / "dbt_packages"),
            "BIKESHARING_ALLOWED_DIRECTORY": str(work),
            "BIKESHARING_SCRATCH_DATABASE": str(work / "scratch.duckdb"),
            "BIKESHARING_TEMP_DIRECTORY": str(work / "spill"),
            "BIKESHARING_MEMORY_LIMIT": "1GiB",
        },
        capture_output=True,
        text=True,
        check=False,
    )
    if completed.returncode != 0:
        raise SystemExit(
            f"dbt {' '.join(command)} failed:\n{completed.stdout}{completed.stderr}"
        )


def create_source_tables(manifest: dict[str, Any], database: Path) -> None:
    """Create an empty table per source, with its schema, name and columns.

    The sources are files, and dbt reads the column types that the site shows only
    from the tables of its database. Each table comes from the source's own reading
    expression, so a new source needs no change here.

    Parameters
    ----------
    manifest : dict[str, Any]
        dbt's ``manifest.json``, with the sources' ``external_location`` rendered.
    database : Path
        The scratch database that dbt reads the types from.
    """
    with duckdb.connect(str(database)) as con:
        for source in manifest["sources"].values():
            # The sources set dbt-duckdb's `template` formatter, which fills in $name.
            location = Template(source["meta"]["external_location"]).substitute(source)
            con.execute(f'create schema if not exists "{source["schema"]}"')
            con.execute(
                f'create table "{source["schema"]}"."{source["identifier"]}" as '
                f"select * from {location} limit 0"
            )


def generate_site(output: Path) -> None:
    """Generate the site and write it as ``index.html``, its only file.

    Parameters
    ----------
    output : Path
        The output folder, created if it does not exist. An earlier ``index.html``
        is replaced, and only once the new page is complete.
    """
    with tempfile.TemporaryDirectory() as folder:
        work = Path(folder)
        target = work / "target"
        # The site hides the unit tests, which dbt would draw as tables (d015 D4,
        # Colours and tags tell the layers and the quality checks apart).
        variables = check_vars(work) | {"unit_tests_enabled": False}

        # The locked packages, which every later command needs to load the project.
        run_dbt(["deps"], work, variables)
        run_dbt(["parse"], work, variables)
        parsed = json.loads((target / "manifest.json").read_text(encoding="utf-8"))
        create_source_tables(parsed, work / "scratch.duckdb")
        # A model that reads a seed needs the seed loaded, which `run` does not do.
        run_dbt(["seed"], work, variables)
        run_dbt(["run", "--empty"], work, variables)
        run_dbt(["docs", "generate"], work, variables)

        page = assemble_page(
            (target / "index.html").read_text(encoding="utf-8"),
            colour_bronze(
                json.loads((target / "manifest.json").read_text(encoding="utf-8"))
            ),
            json.loads((target / "catalog.json").read_text(encoding="utf-8")),
        )
    output.mkdir(parents=True, exist_ok=True)
    (output / "index.html").write_text(page, encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Generate the dbt docs site.")
    parser.add_argument("output", type=Path, help="folder to write index.html to")
    generate_site(parser.parse_args().output)
