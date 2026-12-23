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
- Current: Questions, 1.2 Decided at framing: D1 and D2 written. Pending, in order: D3 layers, D4 guards against full reads, D5 SQL client, D6 delivery. If none leaves a question that only a run can settle, the spike closes with its decisions, without Method or Steps

## 1. Questions — what we need to know

### 1.1 Context

<!-- 2–4 sentences: the decisions this spike takes, which of them depend on evidence and why, and the spikes or designs it builds on. -->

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

#### D`<N>`. `<Title of decision N>`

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
| `<ADR, requirement, source card or task>` | `<e.g. D1, F3>` | `<document and section>` | `<Done, or Pending>` |

## 6. Sources

<!-- Optional. Earlier spikes, benchmarks and documentation used. -->

Read on 2026-12-23:

- [DuckDB: Delta extension](https://duckdb.org/docs/2.0/core_extensions/delta.html), [S3 and R2 API](https://duckdb.org/docs/2.0/core_extensions/httpfs/s3api.html), [release calendar](https://duckdb.org/release_calendar) and [DBeaver guide](https://duckdb.org/docs/2.0/guides/sql_editors/dbeaver.html)
- [DuckDB discussion 24530](https://github.com/duckdb/duckdb/discussions/24530): `IN` and `OR` skip no files
- [DuckDB secrets manager](https://duckdb.org/docs/2.0/configuration/secrets_manager.html)
- [R2 pricing](https://developers.cloudflare.com/r2/pricing/) and [R2 API tokens](https://developers.cloudflare.com/r2/api/tokens/)
