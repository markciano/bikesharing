<!--
Spike doc template. A spike is a time-boxed investigation of one task: it reaches the decisions a task needs, by analysis where possible and with evidence only where an unknown would change the choice. Its output is knowledge (decisions, answers, a verdict, inputs for designs and ADRs); its code is throwaway and lives in spikes/<name>/.
Blocks: Questions (what we need to know), Method (how we find out), Steps, Findings (filled during execution), Conclusion (filled after the last step).
Sections marked Optional are kept only when they apply.
-->

# Spike: SQL access to the lakehouse from the owner's computer

- **Task:** T090
- **ADRs:** [ADR-0023](../decisions/0023-storage-security-baseline.md), [ADR-0052](../decisions/0052-delta-maintenance-and-access-pattern.md)
- **Code:** `spikes/lakehouse-sql-access/`

## Status

<!-- State: Draft 📝 · Ready 🎬 · Running 🔄 · Concluded ✅.
Phase: the blocks and the review completed.
Started / Finished: UTC dates of the first step executed and of the Conclusion.
Current: where work resumes, with only the context the next session needs: the step being executed, or the section of the report; — when concluded. -->

- State: Draft 📝
- Phase: [ ] Questions · [ ] Method · [ ] Steps · [ ] Steps review · [ ] Conclusion
- Started: — · Finished: —
- Current: D1 to D6 decided, with no question left for a run, so Method and Steps do not apply. Next, in order: remove the sections that do not apply; deliver the records of 5.6, the ADR first; the owner runs the script and the first real query (D6 › Acceptance); write the Conclusion and close

## 1. Questions — what we need to know

### 1.1 Context

<!-- 2–4 sentences: the decisions this spike takes, which of them depend on evidence and why, and the spikes or designs it builds on. -->

The lakehouse tables are Delta files on R2, with no database to connect to. This spike decides how the owner queries them with SQL from their own computer: securely, with bounded reads and nothing new to operate. Every decision is taken at framing, from documentation and arithmetic: no unknown left would change a choice, so nothing is measured.

### 1.2 Decided at framing

#### D1. Engine: DuckDB on the owner's computer, reading R2

DuckDB runs on the owner's computer and reads the Delta tables from R2 with its `delta` extension.

- **Why DuckDB:** it is the only engine reviewed with documented support for both R2 and DBeaver, with no server. The pipeline already uses it.
- **Why no test:** a date filter may not always skip files, but even a full read costs almost nothing.

**Cost of the worst case,** a full read of [`station_stock`](../lakehouse.md#station_stock) (estimate):

| Item | Value | Source |
|---|---|---|
| Files | About 500 | One per closed day over 12 months, plus the current month |
| Requests per file | About 40 | [duckdb-delta #141](https://github.com/duckdb/duckdb-delta/issues/141): 974 requests for 25 files |
| Requests per full read | About 20,000 | 500 × 40 |
| Free each month | 10 million | R2 pricing, Class B |
| Used by the pipeline each month | 1 to 2 million | [d010](../designs/d010-delta-maintenance-and-access.md): 400 to 700 per run; later tables not included |

A full read takes 0.2% of the free requests. Beyond them, it costs less than $0.01.

**How to filter:**

| Filter on the partition column | Skips files | Note |
|---|---|---|
| `BETWEEN`, or `>=` with `<` | Yes | The form to use |
| `IN`, `OR` | No | The result is correct |
| A function, e.g. `year(local_date) = 2026` | No | The result is correct |
| Only `LIMIT` | No | Open regression in DuckDB 2.0.0 ([duckdb-delta #438](https://github.com/duckdb/duckdb-delta/issues/438)) |

**What would change it:** queries with a date range that are too slow in real use. `EXPLAIN ANALYZE` shows the files read. Then, in order:

1. Use DuckDB 1.5.5, supported until 2027-03-01.
2. Open the tables with `deltalake` in Python and query them with DuckDB. This keeps SQL but loses DBeaver.

**Rejected:**

- **Query service** (e.g. MotherDuck, Trino): one more element to operate.
- **Local copy:** a download before querying, and data that ages.
- **Other local engines:** none has documented support for both needs (reviewed on 2026-12-23), so no weighted matrix was used.

| Engine | Delta on R2 | Usual SQL client with no server |
|---|---|---|
| DuckDB | Yes, with open issues | Yes, DBeaver |
| ClickHouse Local, chDB | R2 not found in its documentation | Not found |
| Polars SQL | Unconfirmed | Not found; used from Python |
| DataFusion | Not found in its command line | Only through a server |
| Spark local | R2 not found in its documentation | Not found |

#### D2. Credentials: a read-only token kept as a DuckDB persistent secret

- **Token:** its own, Object Read only, on the `bikesharing-lakehouse` bucket (least privilege, [ADR-0023](../decisions/0023-storage-security-baseline.md)).
- **Storage:** registered once as a DuckDB persistent secret, in `~/.duckdb/stored_secrets`. Every DuckDB client on the computer can use it.

**Departures from ADR-0023,** to be recorded in a new ADR:

| ADR-0023 | This access | Reason |
|---|---|---|
| The owner has no access to the lakehouse bucket | Read only | It is what the task needs |
| Secrets live in `.env` | This key lives in DuckDB's folder | DBeaver, opened from the desktop, does not load `.env` |

The protection is similar: both are plain text on the same disk. The secret's file is readable only by its user and sits outside the repository.

**Threats:**

| # | Threat (STRIDE) | Impact | Control | Requirement |
|---|---|---|---|---|
| TH1 | The key leaks (information disclosure, denial of service) | Data is read and requests are spent | Token for one bucket, revocable on its own | [d002/R15](../designs/d002-requirements.md#requirements) |
| TH2 | A mistaken query or a leaked key changes data (tampering) | Silver and gold are damaged | Token with no write access | [d002/R15](../designs/d002-requirements.md#requirements) |
| TH3 | The key reaches the public repository (information disclosure) | As TH1 | Key outside the repository, never in a committed SQL file | [ADR-0023](../decisions/0023-storage-security-baseline.md) |

**Rejected:** the key in `.env`. DBeaver would have to be opened from a terminal with the variables loaded every time.

#### D3. Scope: every table of the lakehouse

The access covers the 12 tables of the [lakehouse catalog](../lakehouse.md#tables), in one schema per layer:

| Schema | Tables | Useful for |
|---|---|---|
| `gold` | `latest_station_count`, `fct_system_capture`, `fct_daily_fleet`, `fct_episode` | Analysis |
| `silver` | `station_stock`, `dim_station`, `dim_date`, `dim_time_of_day`, `dim_system`, `plus_p_list` | Dimensions, and the detail behind a gold figure |
| `control` | `processed_objects`, `computed_days` | What the pipeline has processed |

- **Security:** leaving a layer out protects nothing, since R2 tokens scope to a whole bucket and the three layers share one.
- **Cost:** the worst case of D1 is already a silver table.

**Rejected:**

- **Gold only:** a gold figure could not be traced to its detail.
- **Bronze:** it holds captured files, not tables, in a bucket the token cannot read.

#### D4. Guards: macros with required dates for the large tables

The large tables are read through table macros, which are saved queries with parameters. A call without its dates fails and reads nothing, so the filter cannot be forgotten. This applies the rule of [ADR-0052](../decisions/0052-delta-maintenance-and-access-pattern.md) that each read states its range.

| Tables | Access | Parameters |
|---|---|---|
| `station_stock`, `fct_system_capture`, `fct_episode` | Macro | First and last `local_date` |
| `processed_objects` | Macro | `system`, `feed`, first and last `utc_date` |
| The other 8 | View | None; they are small |

- **Where they live:** in a DuckDB file on the owner's computer, which holds definitions and no data. They affect neither R2 nor the pipeline.
- **Changes:** a macro is replaced or dropped with one statement.
- **Freshness:** each query reads the latest version of the table.
- **Cache:** DuckDB's own, in memory while the session is open. Repeated work on the same days uses a temporary table.

**Not documented:** whether the dates of a macro skip files as a written filter does. If they did not, the cost is the worst case of D1. `EXPLAIN ANALYZE` shows it in the first real query.

**Rejected:**

- **Views for every table:** closer to a usual database, but a forgotten filter reads the whole table. DuckDB has no setting that requires one.
- **Disk cache extension:** one more element, for reads that already cost almost nothing.

#### D5. Client: DBeaver

The owner queries from DBeaver, through a connection to the local DuckDB file of D4. It is already installed and known to the owner, and DuckDB documents the connection.

| Limit | What to do |
|---|---|
| Only one program can open the file for writing | Close the connection before using another client |
| Versions before DuckDB 2.0 cannot open a 2.0 file | Use a 2.0 driver in DBeaver |
| Macros may not show in its navigator (not documented) | Call them from the editor all the same |

**Not chosen as the main client,** though both can open the same file later:

- **DuckDB's web interface:** a second tool to learn. The data stays on the computer, but its page loads from the internet.
- **Terminal:** uncomfortable for exploring large results.

#### D6. Delivery: one SQL script in the repository, within T090

One script creates the local DuckDB file's schemas, views and macros. The file can then be recreated on any computer.

| What | Where |
|---|---|
| Script with the 3 schemas, 8 views and 4 macros | `pipeline/scripts/create_lakehouse_access.sql`, since the pipeline owns the tables |
| How to connect, register the key and query | A new section of `docs/lakehouse.md` |
| Reminder to add each new table to the script | `docs/lakehouse.md` › Adding a table |
| `lakehouse.duckdb` | The owner's computer, outside the repository |

- **The key:** neither the script nor the instructions contain it, and registering it must leave no copy in a client's history. How is checked in DuckDB's documentation before the instructions are written.
- **Acceptance:** the owner's first real query with a macro returns data, and `EXPLAIN ANALYZE` shows how many files it read.

**Departure from the repository's rules:** code worth keeping goes through a design. This script is built here without one, since it only defines reads of existing tables, and T090 allows a small script.

**Rejected:**

- **Script only on the owner's computer:** it would be lost with the computer, and new tables would not reach it.
- **A separate task:** another branch and PR for one small script.

<!-- In this order, so the reader finds what matters first:
1. The decision and why, in one short paragraph. If it depends on a Q, name it and what happens if its Gate fails.
2. What would change it, and what would not, each with the action to take. Only when a later event could reopen it.
3. The options rejected and how robust the result is.
4. The evaluation behind it: the table or weighted matrix (needs, cuts, anchors and scores) if one was used. A security decision lists its threats in a table: `| # | Threat (STRIDE) | Impact | Control | Requirement |`, with IDs `TH1`, `TH2`… per document. -->

### 1.3 Questions

<!-- The main question, answered by the Verdict. Then Q1..Qn, each answerable with evidence.
"Observe only": things to note during the run with no dedicated effort. -->

Main question: `<one sentence>`

- **Q1.** `<question>`
- **Observe only:** `<item>`

### 1.4 Exit criteria

<!-- Fixed before the first run; a later change is recorded in the Decision log.
Derived from the standard that applies to this kind of question, named in the first line: e.g. DAMA data quality dimensions for a data source, a weighted decision matrix for a technology choice.
Each criterion is measurable and says whether it is a hard cut or a guide. The timebox says what ends the run. State whether one variant meeting the criteria is enough. -->

- **Standard:** `<standard or pattern applied>`
- **Timebox:** `<window, and what ends it>`
- `<criterion>` — `<threshold>` — hard cut | guide

### 1.5 Out of scope

<!-- Optional. What someone could expect this spike to answer and it will not, each item pointing to the task that covers it. -->

- `<item>` — TNNN

### 1.6 Open questions

<!-- Optional. Unresolved questions about what to find out. Questions about how belong to Method. -->

| Question | Notes |
|---|---|
| | |

## 2. Method — how we find out

### 2.1 Approach

<!-- The variants, options or probes compared, and what each one tells that the others do not. -->

| Variant | What it is | What it tells |
|---|---|---|
| | | |

#### 2.1.1 Shared behaviour

<!-- Optional. Rules every variant follows (schedules, formats, key layouts, logs), stated once so the steps can cite them. -->

-

#### `<A>`. `<Title of variant, option or probe A>`

<!-- Detailed description -->

### 2.3 Decision log

<!-- It logs decisions about the method, before and during the run, including changes of course. Oldest first.
Entries follow .claude/rules/docs/decision-log.md (log only, change links).
- Column Applies to: anchor link(s) to the section where the decision is applied, named in one or two words (e.g. Q1, Probe A, File layout).
- Column Decided at: the Status phase where it was decided (Method, Steps), `<phase> review` when decided while reviewing that phase, or `Running step N` when decided during the run.
-->

| # | Applies to | Decision | Reason | Decided at |
|---|---|---|---|---|
| `<N>` |  |  |  |  |

### 2.4 File layout

<!-- Every file and folder the spike creates, as a tree with its purpose in one line. Captured data and outputs are marked as ignored by Git. The README is always included. -->

```text
spikes/<name>/
├── README.md        Question, setup and commands, what each script does, link to the report
└── <file>           <purpose>
```

## 3. Steps
<!-- Each step is one reviewable result, touching at most 2–3 files.
- Status: where the step is: 💤 todo · 🎬 ready · 🔄 in progress · ⛔ blocked · ✅ done
- Who: Owner (manual actions: dashboards, accounts, deploys, runs, checks) or Claude (code and documents).
- Commit: only in a step that changes committed files: the proposed message, following the Git conventions in CLAUDE.md.
- Model: the model and effort the step's session runs with (e.g. sonnet · medium), or — when Who is Owner.
- Gate: optional. <condition> → <consequence if it fails: variants or steps dropped or re-decided>. -->

### 3.1 Prerequisites

<!-- Owner actions outside the repo, each with its exact version or value and how to verify it. Write "None" when empty. -->

### Step 1 — `<title>`

- **Status:** 💤 todo
- **Who:** Owner
- **Commit:** following the Git conventions in CLAUDE.md.
- **Model:** `<model · effort>` (or —)
- **Gate:** `<condition>` → `<consequence>`

#### Scope

<!-- The result of the step. List the components and the files created or changed (code, tests, docs). A reviewer should know what the diff will contain from this section alone. -->

#### Reads

<!-- List of reads containing what to read (be specific with paragraph or line), what contains the read, and why it is interesting here.  -->

#### Do

<!-- Numbered actions in execution order, one verb each (write, implement, update, run). Every file named here must appear in Scope; add nothing Scope does not list. -->

#### Check

<!-- command/s or verification with a yes/no result. -->

## 4. Findings

<!-- Filled during the run, in the step that produces the evidence. One fact per finding: what was observed, the evidence (figures, tables) and its consequence for the spike. Numbering is never reused. An earlier finding is not rewritten to fit a later result; the later one says which finding it corrects. -->

### F1. `<one-line statement>`

Step N · YYYY-MM-DD · `<source of evidence>`

- `<evidence>`
- Consequence: `<for variants, steps or questions>`

## 5. Conclusion

<!-- Filled after the last step. Covers only the observed window. -->

Observed window: `<from–to, UTC; what it does not cover>`

### 5.1 Answers

- **Q1. Title** `<answer>` (FN)

### 5.2 Exit criteria

<!-- One result per criterion and variant. -->

| Criterion | Kind | Result | Findings |
|---|---|---|---|

### 5.3 Verdict

<!-- The answer to the main question in 2–3 sentences. -->

### 5.4 Not verified

<!-- What the evidence does not cover, each with its risk and mitigation. "None" is valid. -->

- `<item>` — `<risk>` — `<mitigation>`

### 5.5 Production inputs

<!-- Optional. What a later task must take into account when it builds, from any part of the spike: done when that task runs. Each one has a Destination: the `TODO(TNNN)` marker (CLAUDE.md › Pending items), or discarded with a reason. -->

| P | Input | Origin | Destination |
|---|---|---|---|
| P1 | | `<e.g. D1, #2, F3>` | |

### 5.6 Records

<!-- Documents this spike updates before it closes: ADRs from Decided at framing (each in its own commit), architecture, requirements, source cards and new tasks agreed with the owner. A decision that updates no document has no row. Commit: "Done", or "Pending" until delivered; the spike closes when every row is Done. Production inputs are not repeated here. -->

| Output | From | Destination | Commit |
|---|---|---|---|
| ADR: the owner's read access to the lakehouse, and where its key lives | D2 | `docs/decisions/`, next free number | Pending |
| Access script | D3, D4, D6 | `pipeline/scripts/create_lakehouse_access.sql` | Pending |
| Connection and query instructions, with the filter table of D1 | D1, D2, D4, D5 | `docs/lakehouse.md`, new section | Pending |
| Reminder for new tables | D6 | `docs/lakehouse.md` › Adding a table | Pending |

## 6. Sources

<!-- Optional. Earlier spikes, benchmarks and documentation used. -->

Read on 2026-12-23:

- [DuckDB: Delta extension](https://duckdb.org/docs/2.0/core_extensions/delta.html), [S3 and R2 API](https://duckdb.org/docs/2.0/core_extensions/httpfs/s3api.html), [release calendar](https://duckdb.org/release_calendar) and [DBeaver guide](https://duckdb.org/docs/2.0/guides/sql_editors/dbeaver.html)
- [DuckDB discussion 24530](https://github.com/duckdb/duckdb/discussions/24530): `IN` and `OR` skip no files
- [DuckDB secrets manager](https://duckdb.org/docs/2.0/configuration/secrets_manager.html)
- [R2 pricing](https://developers.cloudflare.com/r2/pricing/) and [R2 API tokens](https://developers.cloudflare.com/r2/api/tokens/)
