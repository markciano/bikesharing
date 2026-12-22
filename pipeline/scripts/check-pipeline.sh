#!/usr/bin/env bash
# The pipeline's checks, fastest first, stopping at the first failure: ruff, mypy,
# import-linter, SQLFluff, dbt's parse and unit tests, and pytest, after installing
# the locked dbt packages. It is the check of
# every code step and the command of the pipeline's CI job (d008, Tests and CI).
# Runs from any folder.
set -euo pipefail

cd "$(dirname "$0")/.."

# dbt's profile reads the scratch database's paths and memory limit from these
# variables; a throwaway folder stands in for the run's work folder.
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export BIKESHARING_ALLOWED_DIRECTORY="$work"
export BIKESHARING_SCRATCH_DATABASE="$work/scratch.duckdb"
export BIKESHARING_TEMP_DIRECTORY="$work/spill"
export BIKESHARING_MEMORY_LIMIT="1GiB"

dbt_dirs=(--project-dir dbt --profiles-dir dbt)

# Outside CI each tool prints only its warnings, errors and closing lines; in CI
# (`CI` set and not empty) every tool prints as usual (d017 D5, Minimal output
# locally, full output in CI). dbt's `--log-level warn` is used instead of
# `--quiet`, which would hide warnings. Expanded as `${flags[@]+"${flags[@]}"}`
# because bash before 4.4 treats an empty array as unset under `set -u`.
if [[ -n "${CI:-}" ]]; then
  dbt_quiet=()
  ruff_quiet=()
  mypy_quiet=()
  lint_imports_quiet=()
  sqlfluff_quiet=()
  pytest_quiet=()
else
  dbt_quiet=(--log-level warn)
  ruff_quiet=(--quiet)
  mypy_quiet=(--no-error-summary)
  lint_imports_quiet=(--no-logo)
  sqlfluff_quiet=(--quiet)
  pytest_quiet=(-q --no-header --cov-report=term-missing:skip-covered)
fi

# An exact sync from the lockfile, as in CI: `uv run` alone would keep packages a
# previous `--group platform` run installed, such as Modal's SDK, which the package
# must load without.
echo "== uv sync"
uv sync --locked

# The locked dbt packages, before SQLFluff's dbt templater and dbt itself load the
# project, which fail without them.
echo "== dbt deps"
uv run dbt ${dbt_quiet[@]+"${dbt_quiet[@]}"} deps "${dbt_dirs[@]}"

# dbt's variables, as the shell passes them, over the bronze fixtures copied to the
# throwaway work folder and empty Parquet inputs.
dbt_dirs+=(--vars "$(uv run python scripts/dbt_check_vars.py "$work")")

echo "== ruff format"
uv run ruff format --check ${ruff_quiet[@]+"${ruff_quiet[@]}"} .
echo "== ruff check"
uv run ruff check ${ruff_quiet[@]+"${ruff_quiet[@]}"} .
echo "== mypy"
uv run mypy ${mypy_quiet[@]+"${mypy_quiet[@]}"} src tests modal_image.py modal_app.py modal_one_off.py scripts/smoke_test.py scripts/generate_docs_site.py scripts/run_question_acceptance.py scripts/backfill/link_station_stock.py scripts/backfill/load_gold.py
echo "== import-linter"
uv run lint-imports ${lint_imports_quiet[@]+"${lint_imports_quiet[@]}"}
echo "== sqlfluff"
uv run sqlfluff lint ${sqlfluff_quiet[@]+"${sqlfluff_quiet[@]}"} dbt
echo "== dbt parse"
uv run dbt ${dbt_quiet[@]+"${dbt_quiet[@]}"} parse "${dbt_dirs[@]}"
# Unit tests need their upstream relations, which dbt builds with no rows; a model
# that reads a seed needs the seed loaded first, which `run` does not do.
echo "== dbt seed"
uv run dbt ${dbt_quiet[@]+"${dbt_quiet[@]}"} seed "${dbt_dirs[@]}"
echo "== dbt run --empty"
uv run dbt ${dbt_quiet[@]+"${dbt_quiet[@]}"} run --empty "${dbt_dirs[@]}"
echo "== dbt unit tests"
uv run dbt ${dbt_quiet[@]+"${dbt_quiet[@]}"} test --select "test_type:unit" "${dbt_dirs[@]}"
echo "== pytest"
uv run pytest ${pytest_quiet[@]+"${pytest_quiet[@]}"} --cov
