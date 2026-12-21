---
paths:
  - "pipeline/dbt/**/*.sql"
  - "pipeline/dbt/**/*.yml"
  - "pipeline/dbt/**/*.md"
---

# SQL and dbt rules

## Code comments

General comment rules are in `general.md`.

- Every source, model, column, data test and exposure is documented with its `description` in its YAML file, dbt's standard format, from which dbt generates the public documentation site; how to write it is in [Site documentation](#site-documentation).
- Inline comments in SQL use `--`, for the *why* only.

## Style

- SQL follows [dbt Labs' SQL style guide](https://docs.getdbt.com/best-practices/how-we-style/2-how-we-style-our-sql).
- SQLFluff checks it with the `duckdb` dialect, its default rules and the dbt templater, configured in `[tool.sqlfluff]` of `pipeline/pyproject.toml`. A hook fixes and reports after every edit of a `.sql` file, and `check-pipeline.sh` fails on what remains; never run it by hand, the hook output is the result.
- A subquery is written as a CTE, never inside `from` or `join`; SQLFluff checks it in the models (ST05). A scalar subquery, which returns a single value, may stay in `select`.

## Models

- One model per file, named after the model. Staging models are named `stg_<system>__<entity>`, as dbt Labs' project structure guide sets.
- A fact table is named `fct_<name>` and a dimension `dim_<name>`, in the singular; a table that is neither, such as reference data or the rows of a published file, has no prefix. `station_stock` is the exception: it is a fact table in production since before this rule, and keeps its name.
- Sources are read only through `source()`, declared in `models/sources.yml`; models only through `ref()`. No relation name is written by hand.
- Every model the shell or a consumer reads has an enforced model contract, with every column's `data_type`.
- Each model goes to the schema of its layer, set by folder in `dbt_project.yml`. A model that only checks quality goes to the schema `quality`, in `models/silver/quality/`: inside `silver/`, since the pipeline builds silver by folder and would otherwise stop running it with no error.
- A model that reads a lakehouse extract of a table another model builds declares that table's model with `-- depends_on: {{ ref('<model>') }}`, so that the lineage graph is not cut at the lakehouse. Its unit tests declare that input with `rows: []`.

## Sources

- **Bronze:** the source is named `bronze_<system>`. A second reading of the same files with no schema adds the suffix `_schemaless` to the table's name.
- **Lakehouse extracts:** they go in the source `lakehouse_extracts`, each named after its table and then the part of it that it holds, joined by one underscore (e.g. `station_stock_latest`). A figure that can change, such as a number of days, goes in the description, not in the name. The same name is used in the Python code, the dbt variable and the temporary file.

## Site documentation

The site's reader works with data but may not know dbt or this project.

- **Description of a source, model or exposure:** it answers, in this order:
  1. what a row is and what the table holds; for a published file, what the file holds;
  2. what it is for: the main flow, a supporting calculation or a quality check, and who reads it next;
  3. where it ends up, when it leaves the run's temporary database;
  4. what would surprise the reader, only when there is something.
- **Description of a data test:** what it checks and what happens when it fails, in plain words.
- **No description contains** an internal code (`DQR13`, `TR9`, `d008`), the name of an internal part such as the shell or the core, how the table is calculated, or a link to the repository's documents. The rule is stated in words; the comment above a unit test keeps the trace to the rule it verifies.
- **Tags:** every source, model and exposure has the tag of its role: `bronze`, `extract`, `silver`, `gold` or `published`; a quality model also has `quality`. Models take theirs, and their colour, by folder in `dbt_project.yml`.
- **Loader:** every source states its `loader`, what brings the data before dbt reads it.
- **Front page** (`models/overview.md`): it gives no figures and does not list every table. It is updated in the same commit that adds or changes a layer, a colour or a schema, or moves a document it links to.

## Testing

General principles are in `testing.md`; reasons and detail in the [testing strategy](../../../docs/testing-strategy.md) (SQL in dbt section).

- Data tests: each one's `name` is its rule's ID in [data-quality.md](../../../docs/data-quality.md) (e.g. `DQR13`).
- Unit tests: dbt unit tests in the model's YAML file, on hand-written rows that replace its inputs, one or more per model's logic. dbt builds the upstream relations first with `dbt seed` and `dbt run --empty`, since `dbt run` loads no seed.
