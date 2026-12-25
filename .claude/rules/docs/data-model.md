---
paths:
  - "docs/data-model/**"
---

# Data model worksheet rules

A worksheet is the detailed design of one silver or gold table, after Kimball's detailed dimensional design worksheet: the table's dictionary and its source-to-target mapping at once. One file per table, named after it, linked from `docs/data-model.md`; the source fields it maps are described in the field dictionary of their source card.

- **Sections**, in this order and with these names in every worksheet; a cell or item that does not apply holds `—`:
  - `# <table>`: the table's physical name.
  - `## Table`: these list items, in this order:
    - **Layer:** silver or gold.
    - **Type:** dimension; fact: transaction, periodic snapshot or accumulating snapshot; reference data (a dbt seed): a CSV under version control that the pipeline loads as a table and that feeds a dimension; or current state: one row per entity with its latest value, kept by an upsert, with no history.
    - **Description:** what the table represents, in one or two sentences.
    - **Grain:** what one row is (e.g. one row per station and capture).
    - **Keys:** primary key, natural key, and foreign keys, each linked to the worksheet of its dimension.
    - **History:** in a dimension, how it keeps changes to its attributes (slowly changing dimension); the type per attribute goes in Columns.
    - **Business process and questions:** its row in `docs/data-model.md` › Business processes and the questions of d002 it answers, as links.
    - **Sources:** the feeds it reads, linked to their section in the source cards.
    - **Table rules:** the IDs of the rules on the table as a whole: its transformation specs, in plain text when they are on this table alone, since Mapping holds them, and linked to `docs/data-model.md` › Transformation rules when several tables share them; and its runtime rules, such as its grain and invariants, linked to `docs/data-quality.md`.
    - **Size:** estimated rows per day and growth per year.
    - **Load:** frequency, full or incremental, and the incremental key.
    - **Partitioning:** the partition column or columns.
  - `## Columns`: one row per column, with these columns; Type, Nullable and Accepted values are the column's schema, checked in every run, and carry no ID:
    - **Column:** physical name.
    - **Description:** its meaning in one sentence.
    - **Type:** logical type (integer, string, boolean, date, timestamp in UTC…).
    - **Nullable:** yes or no.
    - **Accepted values:** the closed list of values the column takes, each in backticks; `—` when its type alone bounds it.
    - **Example:** one real value.
    - **SCD:** in a dimension, the slowly changing dimension type of the attribute.
    - **Additivity:** in a fact's measure, additive, semi-additive or non-additive.
  - `## Mapping`: how the table is built, in two parts. Each transformation spec is written once, in EARS, led by its ID in bold and citing the decision it applies.
    - `### Table rules`: a list of the specs on this table as a whole, such as which rows it holds; a column that one of them fills holds its ID in Column rules.
    - `### Column rules`: one row per column, with these columns:
      - **Column:** as in Columns.
      - **AMBici:** feed and field path, linked to the feed's field dictionary.
      - **Bicing:** as AMBici; when real time and the archive differ, both, each named.
      - **Rule:** the column's transformation spec; a spec that covers several columns is written in the first one's row, and the others hold its ID.
- **What the model's documents hold:** RDM1 and RDM2 state facts of the model, in `docs/data-model.md`; these are for whoever writes the documents:
  - **RDM3** Each table of silver and gold has a worksheet that names the business process or conformed dimension of the bus matrix it belongs to, or the one it serves as reference data or as the review table.
  - **RDM4** Each gold table's worksheet names the guiding question the table answers and the business process it reads.
  - **RDM5** Each column of silver and gold has a row in its table's worksheet, with everything Columns and Mapping ask for.
  - **RDM6** Each source field the model reads has an entry in the field dictionary of its feed in the source card, with a link to its definition in the GBFS version the source publishes and the values observed.
- **Rule IDs:** a rule's ID tells its class: `TR` for a transformation spec, kept when it moves; `RDM` for a documentation item; `DQR` and `DQM` for a runtime rule and a quality indicator, in `docs/data-quality.md`. A new item takes the next free ID of its class, and an ID is never reused.
- **Where a transformation spec lives:** in `docs/data-model.md` › Transformation rules when several tables share it, in the plain style of `system-documents.md`; in its table's worksheet, in EARS, when it is on one table. A spec on a table or column not built yet waits in `docs/data-model.md` › Rules waiting for their table, under a pending marker for the task that builds it, which moves it: a transformation to Mapping, a rule on nullability or accepted values to the column's schema.
- **One behaviour per rule:** each is a table rule or a column rule; a rule split in two keeps its ID in its table part, and its column part takes the next free ID of its class.
