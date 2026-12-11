<!--
Design doc template. A design doc is the working document of one task: Spec (what and why), Plan (how), Steps (implementation), Close (what was delivered).
It is detailed enough that Code can implement it without making design decisions.
Sections marked Optional are kept only when they apply.
Kind: a build task builds code or configuration and has every block. A document-only task delivers documents only, written during the Spec and the Plan, and has no Steps block. A parent is a document-only task with children (`TNNN.M`): it holds what its children share, and its Children section.
-->

# Design: Pipeline data volume by table and failing rows by rule

- **Task:** T084
- **Kind:** build
- **ADRs:** [ADR-0052](../decisions/0052-delta-maintenance-and-access-pattern.md), [ADR-0054](../decisions/0054-monitoring-rules-bounded-by-window-and-cadence.md)
- **New ADRs from this doc:** none

## Status

<!-- State: Draft 📝 · Ready for implementation 🎬 · In progress 🔄 · Complete ✅. A document-only task goes from Draft to Complete.
Phase: the blocks and reviews completed. A document-only task shows only Spec · Plan · Plan review.
Current: where work resumes (the step being implemented, or the block and section of the design; — when complete), plus only what the next session cannot derive from the document, such as an instruction from the owner. Nothing it can re-derive: options, recommendations, files to read, later sections. A document-only task names the section. -->

- State: Draft 📝
- Phase: [x] Spec · [x] Plan · [x] Plan review · [ ] Steps · [ ] Steps review
- Current: Steps — Prerequisites.

## 1. Spec — what and why

<!-- What the result does seen from outside, not how it is built. The test: if whoever uses the result would notice a change, it belongs here; if not, it belongs to the Plan. External systems and their data (feeds, fields) may be named. -->

### 1.1 Context

<!-- 2–4 sentences for a reader with no prior context: the problem or need and why it matters now; who or what uses the result; where things stand today, including any design or spike this builds on. No solution here: it starts in Decided at framing. For a correction: current vs expected behaviour and how to reproduce it. -->

The owner reads DSH4 Pipeline's Data row to follow the rows the pipeline writes to its tables and the outcome of its data quality rules. Two of its needs are only partly covered: no panel shows the rows of each table, since `node_finished` always carries `rows` null and its rule and panel were retired ([d012 › DI13](d012-metrics-based-monitoring.md#43-decisions-taken-during-implementation)), and Failing rows per test reads only the rules checked as dbt tests, labelled by dbt's node ID instead of the rule's ID. [s021](../spikes/s021-dbt-model-rows.md#12-decided-at-framing) decided the approach: two volume measures shared by kind of table, rows added per run and rows published, each labelled by table, with no alert; and failing rows read from `rule_checked`, by rule. This design builds it and reviews what each panel of the Data row shows, whether Rows per run still adds to the per-table volume, and whether any of the row's signals needs an alert within the Free tier's limits. It also makes DSH2's Passes, DSH3's Operations by response status and DSH4's Discovery backlog, which count things, show whole numbers on their axis.

### 1.2 Decided at framing

<!-- Optional. One heading per decision about what the result does. In this order, so the reader finds what matters first:
1. The decision and why, in one short paragraph. A decision with several parts (rules, cases, steps) follows it with them as a list, or a numbered list for steps in order, each with its reason.
2. What would change it, and what would not, each with the action to take. Only when a later event could reopen it.
3. The options rejected that a later reader could propose again, each with why it lost: it meets the requirements and the ADRs in force, and lost on a trade-off this project weighed. An option that breaks an ADR or a requirement, only varies a parameter of the chosen one, or merely shapes the choice is left out; with none such, this item is omitted.
4. The artefact that fixes it, in whatever form the decision needs (e.g. a mapping table, a page map, a weighted matrix). An artefact that does not fit here or must outlive the design goes in its own file: the Plan decides where it lives and its format, File layout lists it, and this decision links to it.

A security decision lists its threats in this table, with IDs `TH1`, `TH2`… per document:

| # | Threat (STRIDE) | Impact | Control | Requirement |
|---|---|---|---|---|
| `TH1` | | | | |
-->

#### D1. Volume is labelled by table, not by system

Each volume measure carries the table as its only label, as [s021 › D2](../spikes/s021-dbt-model-rows.md#d2-two-shared-volume-measures-one-per-kind-of-table) set. A system can only bring fewer rows to `station_stock` in three ways, and each is already monitored per system, with an alert, at the point closest to its cause, as data observability places each check:

| If a system… | Caught by | Shown in |
|---|---|---|
| is not captured | Its error budget, ALR6 | DSH2, captured and missed minutes per feed |
| is captured with fewer stations than usual | DQR12, against that system's 7-day median (ALR2) | DSH4, Failing rules and batches |
| reaches bronze but loses rows on the way to silver | DQR13, rows added against items read from bronze; a loss in one system breaks the total (ALR1) | DSH4, Failing rules and batches |

Rejected: a `system` label on the volume measures. It doubles their series for a panel that repeats, without an alert, what the checks above already catch per system.

#### D2. REC7 is retired, replaced by rows added per run

REC7 and DSH4's Rows per run panel are retired; rows added per run, by table, takes their place in the Data row, and covers [s020 › D1](../spikes/s020-grafana-monitoring-approach.md#d1-monitoring-needs-by-component-and-signal)'s need "Rows per run follow their trend". This follows Prometheus's naming practice, one metric for one meaning:

- **Today it repeats a series:** REC7 reads `run_finished.rows_inserted`, the rows the MERGE into `station_stock` inserts, summed over the run's batches; rows added per run reads the same count for `station_stock`, so both panels draw the same line.
- **Later it would mix meanings:** once the quarantine table T060.5 plans grows with each run, the run's total adds rejected rows to accepted ones, so a rise could mean more data or more rejected data. Where a total is wanted, the panel of rows added per run stacks or sums its series in its query, which adds no recording rule.

REC7 keeps its row in the catalog, marked retired, and its ID is not reused. `run_finished.rows_inserted` stays: the run's verdict reads it. **refines [s021 › D3](../spikes/s021-dbt-model-rows.md#d3-the-volume-measures-have-no-alert-and-rec7-stays)**

Rejected: keeping REC7 as the run's total, as s021 › D3 planned. It costs one more rule reading the pipeline's stream every 5 min for a line that repeats `station_stock`'s today and mixes meanings later.

#### D3. A rule that could not be checked has no failing rows count

A rule in `status` `error` could not be checked, so its failing rows are unknown, not 0. Its `rule_checked` carries `failures` empty (null) instead of the 0 the shell writes today, and Failing rows per rule shows no value for it; Failing rules and batches shows its `error`, with ALR1. This follows the convention of Prometheus and OpenTelemetry that a missing value means unknown and 0 means measured zero, applied at the source, so the panel, a later query and the logs archived in R2 all read the same fact. Logs written before the change carry 0 for these events, so the panel also leaves out every event in `error`, whatever its `failures`. This closes [s021 › Not verified](../spikes/s021-dbt-model-rows.md#22-not-verified).

Rejected: writing 0 and leaving out the events in `error` only on the panel. The panel reads right, but the archived log keeps stating 0 failing rows for a rule that was not checked.

#### D4. A rule that could not be checked logs its cause

A `rule_checked` in `status` `error` carries the cause of the error, as `batch_failed`, `maintenance_failed` and `run_finished` already do; for a rule checked as a dbt test, the cause is the message dbt reports for the node, which the pipeline drops today. The owner then finds why a rule could not be checked in the event that ALR1's notification links, as [ALR1's Check](../observability.md#alerts) states, instead of in Modal's logs. Events of the other statuses carry no cause. Every `error` field the pipeline logs, this cause and those of `batch_failed`, `maintenance_failed` and `run_finished`, is truncated beyond one fixed bound and marked as truncated, so that one event stays within the log line's size. **#4**

#### D5. DSH4's Data row: quality, then volume

The Data row holds four panels in two lines, each line answering one question. Quality comes first, since its signals alert:

| Line | Panel | Shows |
|---|---|---|
| Is the data right? | Failing rules and batches (ALR1, ALR2) | Unchanged: per hour, the `rule_checked` in `warn`, `fail` or `error` by rule and rule severity, and the failed batches and invalid files |
| | Failing rows per rule | Per hour, the failing rows of each data quality rule, by its ID, as bars; no value for a rule in `error` (D3). Replaces Failing rows per test |
| How much data? | Rows added per run | One point per run, one series per data table that grows with each run, each with its own colour and legend entry. Replaces Rows per run (D2) |
| | Rows published | One point per run, one series per published file, each with its own colour and legend entry |

The two quality panels are read together, as [s021 › D4](../spikes/s021-dbt-model-rows.md#d4-node_finished-records-a-nodes-run-and-rule_checked-its-failing-rows) set: the first tells which rule failed, the second how many rows its failure held.

#### D6. Count panels show whole numbers on their axis

DSH2's Passes, DSH3's Operations by response status and DSH4's Discovery backlog count things, passes, requests and objects, yet show decimals on their axis today; all three show only whole numbers. The other panels already read well and keep their axis. **#3** **#5**

#### D7. The Data row adds no alert

Each likely cause of a change in the Data row's signals is already alerted at the point closest to it, as D1 places each check, so an alert on these panels would repeat one and add evaluations to the Free tier's metrics queried:

| Panel | Alert it could hold | Already caught by |
|---|---|---|
| Failing rules and batches | — | ALR1 and ALR2 |
| Failing rows per rule | Too many failing rows | ALR1 and ALR2, which fire on a single failing row; the count tells the size of a failure while diagnosing it |
| Rows added per run | Few or no rows added | ALR6 for a system not captured, DQR12 (ALR2) for fewer stations, DQR13 (ALR1) for rows lost on the way to silver, the pipeline's heartbeat check for a stopped pipeline |
| Rows published | A smaller published file | DQR12 (ALR2) for fewer stations, DQR14 (ALR1) for an invalid file, ALR4 for a file not read or stale |

The volume panels are read for diagnosis, as [s021 › D3](../spikes/s021-dbt-model-rows.md#d3-the-volume-measures-have-no-alert-and-rec7-stays) set; an alert on volume would also need a threshold per table or weeks of history, beyond the 14 days metrics are kept. An alert added later follows [ADR-0054](../decisions/0054-monitoring-rules-bounded-by-window-and-cadence.md)'s limits and reads these series.

#### D8. What must not break

The changes to `rule_checked`, `node_finished`, REC7, REC9 and the Data row leave these behaviours as they are:

1. **ALR1 and ALR2 fire as before:** they count `rule_checked` by `status` through REC4, and read neither `failures` nor the cause D4 adds.
2. **The dbt models' and tests' time:** REC5 keeps reading `node_finished`'s `node` and `duration_s`, which stay.
3. **The run's verdict and DQR13:** `run_finished.rows_inserted` stays when REC7 is retired (D2).
4. **The notifications' links to their panels:** they cite a panel's fixed ID; Failing rules and batches keeps its ID, and Failing rows per rule keeps Failing rows per test's.
5. **REC9's series name:** only its label changes, from `node` to `rule`; its history by `node` expires with the metrics' 14 days, as [s021 › D4](../spikes/s021-dbt-model-rows.md#d4-node_finished-records-a-nodes-run-and-rule_checked-its-failing-rows) accepted.
6. **Queries over logs written before the change:** logs are not rewritten, so `docs/observability.md` records the version and date from which `node_finished`, `rule_checked` and `file_built` change their fields, and the fields before it. **#1**

#### D9. Each run reports its volume once, at its end

Each run reports its volume once, when it ends, as `run_finished` and `file_built` report theirs today, so that one run is one point on each volume panel. A count reported per batch would split a run across two of the recording rule's 5-minute windows whenever it crosses one, which a catch-up run of several minutes always does.

- **Rows added per run:** the rows the run added to each data table that grows with each run, 0 included, since a run that added nothing was measured; a 0 on `station_stock` tells a run with no new captures from a run that did not happen.
- **A run that fails:** reports the rows its committed batches added, since each batch commits on its own and those rows stay in the table.
- **A run that ends abruptly** (timeout, out of memory): reports nothing, as `run_finished` does not reach the log either; the pipeline's heartbeat alerts on it, and the rows its batches committed are in the table.
- **Rows published:** only a run that built a valid file reports it; a run that publishes no file reports no rows published, since 0 would read as an empty file, and ALR1 and ALR4 already cover a file not built.

Rejected: reporting the rows per batch, as `batch_committed` does. It keeps the rows of a run that ends abruptly on the panel, but splits a run into two points whenever it crosses a window of the recording rule.

#### D10. Security: what the new fields and labels carry

The design adds no endpoint, credential or permission: it changes the fields of existing events, adds two volume events, and changes recording rules and panels. Spoofing, repudiation and elevation of privilege therefore gain no new path; the threats left concern what reaches the logs, in Loki and in the archive on R2.

| # | Threat (STRIDE) | Impact | Control | Requirement |
|---|---|---|---|---|
| `TH1` | Information disclosure: the cause of a rule in `error` (D4) copies dbt's message, which can hold SQL, paths or row values; a secret in it would reach Loki and R2 | A secret exposed in the logs | The cause passes through the secret redaction every event gets when it is written ([d008 › `bikesharing.core.events`](d008-pipeline-platform-and-walking-skeleton.md#bikesharingcoreevents)), and DuckDB holds no R2 credential; row values are the stations' public data, with no personal data | R13; [d008 › R28, R29](d008-pipeline-platform-and-walking-skeleton.md#13-requirements) |
| `TH2` | Denial of service: an unbounded cause, or labels whose values come from input, inflate log lines or the number of series beyond the Free tier's limits | Log lines rejected, or billable series beyond the limit | Every `error` field is truncated to a fixed bound (D4); the `table` and `rule` labels take their values from the code and the quality catalog, never from input data, so their values are bounded | R12, R14 |

### 1.3 Requirements

<!-- Optional. The acceptance criteria, cited by number in the Test plan and the steps. They translate Decided at framing and cite the decision they come from; nothing is decided here.
One behaviour per requirement, verifiable, with a measurable threshold where one applies. Written in EARS:
- Ubiquitous: The <system> shall <response>.
- Event: When <trigger>, the <system> shall <response>.
- State: While <state>, the <system> shall <response>.
- Unwanted: If <condition>, then the <system> shall <response>.
- Optional: Where <feature is included>, the <system> shall <response>.
Only requirements specific to this task; project-wide rules (CLAUDE.md, ADRs) are not repeated. -->

Volume:

- **R1** The pipeline shall label each count of rows added and of rows published with its table as its only label. (D1)
- **R2** The monitoring shall write rows added per run and rows published each from one recording rule. (D1, [s021 › D2](../spikes/s021-dbt-model-rows.md#d2-two-shared-volume-measures-one-per-kind-of-table))
- **R3** The monitoring shall not evaluate REC7. (D2)
- **R4** The observability catalog shall keep REC7's row, marked retired, and shall not reuse its ID. (D2)
- **R5** When a run ends without failing, the pipeline shall log once, for each data table that grows with each run, the rows the run added to it, 0 included. (D9)
- **R6** If a run fails, then the pipeline shall log once, for each data table that grows with each run, the rows its committed batches added, 0 included. (D9)
- **R7** When a run builds a valid published file, the pipeline shall log the file's rows once, with its table. (D1, D9)
- **R8** If a run builds no valid published file, then the pipeline shall log no rows published. (D9)

Rule outcomes:

- **R9** If a rule's status is `error`, then the pipeline shall log its `rule_checked` with `failures` empty (null). (D3)
- **R10** If a rule's status is `error`, then the pipeline shall log in its `rule_checked` the cause of the error, which for a rule checked as a dbt test is the message dbt reports for its node. (D4)
- **R11** The pipeline shall log no cause in a `rule_checked` whose status is not `error`. (D4)
- **R12** If an event's `error` field is longer than its fixed bound, then the pipeline shall truncate it to the bound and mark it as truncated. (D4, D10, #4)
- **R13** The pipeline shall redact secrets from the cause as it does from every string value of an event. (D10)
- **R14** The pipeline shall take the values of the `table` and `rule` labels from its code and the quality catalog only, never from input data. (D10)
- **R15** The pipeline shall log `node_finished` with `node`, `status` and `duration_s`, and without `rows` or `num_failures`. ([s021 › D4](../spikes/s021-dbt-model-rows.md#d4-node_finished-records-a-nodes-run-and-rule_checked-its-failing-rows), D8)
- **R16** The monitoring shall compute REC9 from `rule_checked.failures`, labelled by `rule`, under its current series name. ([s021 › D4](../spikes/s021-dbt-model-rows.md#d4-node_finished-records-a-nodes-run-and-rule_checked-its-failing-rows), D8)

Dashboards:

- **R17** DSH4's Data row shall show a first line with Failing rules and batches and Failing rows per rule, and a second line with Rows added per run and Rows published. (D5)
- **R18** DSH4 shall show no Rows per run panel. (D2, D5)
- **R19** Failing rows per rule shall show, per hour, the failing rows of each data quality rule, by its ID, as bars. (D5)
- **R20** Failing rows per rule shall leave out every `rule_checked` in `error`, whatever its `failures`. (D3)
- **R21** Rows added per run shall show one point per run and one series per data table that grows with each run, and Rows published one point per run and one series per published file, each series with its own colour and legend entry. (D5, D9)
- **R22** Failing rules and batches shall keep its query and its panel ID, and Failing rows per rule shall take Failing rows per test's panel ID. (D5, D8)
- **R23** DSH2's Passes, DSH3's Operations by response status and DSH4's Discovery backlog shall show only whole numbers on their axis. (D6, #3, #5)
- **R24** The monitoring shall add no alert rule on the Data row's series. (D7)

What must not break:

- **R25** ALR1 and ALR2 shall fire on the same `rule_checked` statuses as before the change, reading neither `failures` nor the cause. (D8)
- **R26** REC5 shall keep reading `node_finished`'s `node` and `duration_s`. (D8)
- **R27** `run_finished` shall keep carrying `rows_inserted`. (D8)
- **R28** `docs/observability.md` shall record the version and date from which `node_finished`, `rule_checked` and `file_built` change their fields, and their fields before it. (D8) **#1**

### 1.4 Done when

<!-- Optional. Only what closes this task and Requirements cannot express: operational actions, checks on real data, understanding. The general closing rule is checked in `.claude/skills/implement/review.md`. -->

- After the change is deployed, the owner checks DSH4's Data row over at least 1 h of production runs (4 runs): Rows added per run shows one point per run for `station_stock`, Rows published one point per run for the published file, and Failing rows per rule labels its series by rule ID (`DQR…`).

### 1.5 Out of scope

<!-- Optional. What someone could expect and will not be done, each item pointing to the task that covers it. -->

- The quarantine's own monitoring: batches set aside and awaiting redrive, the age of the oldest, and an alert when a batch is set aside while the pipeline goes on with the next ones. The quarantine table's rows reach Rows added per run with no further work; T060.5 places its series on the panel's secondary axis, since its few rows per run would lie flat beside `station_stock`'s thousands. TODO(T060.5): monitor the quarantined batches and alert when one is set aside, and show the quarantine table on Rows added per run's secondary axis — T060.5 **#2**

## 2. Plan — how

<!-- 2-3 sentences -->

### 2.1 Approach

<!-- Detailed plan organized by #### blocks.
Block `3. Steps` is written using this plan. In a document-only task, Approach lists the main and supporting deliverables instead, each already written.
A block may end with `Options considered`, with pros and cons, only for a decision asked of the owner, and listing only the alternatives that Decided at framing's item 3 keeps; a decision with none such has no Options considered.
-->

#### Volume events

Each volume measure reads one event, logged once per table and run, with the table in `table` and its row count in `rows`: a recording rule takes one numeric field as its value and the other fields as labels, so one line per table gives one series per table under one rule ([s021 › D2](../spikes/s021-dbt-model-rows.md#d2-two-shared-volume-measures-one-per-kind-of-table)). Each event is named after how its kind of table is written, as the registry names its events, subject then past verb.

| Measure | Event | Fields | Logged |
|---|---|---|---|
| Rows added per run | `table_merged` (new), at `info` | `table`, `rows` | At the run's end, before `run_finished`, once per data table that grows with each run, whatever the run's outcome; `rows` is the sum of the rows its committed batches inserted into the table, 0 included (D9) |
| Rows published | `file_built` (changed), at `info` | `table`, `rows`, `data_instant` | As today, once per valid published file; it gains `table`, and `stations` becomes `rows` |

- **Tables today:** `station_stock` for `table_merged`, `latest_station_count` for `file_built`. The values come from constants in the code, never from input data (R14).
- **No other fields:** each field holds a fact no other event holds. The run's batches and outcome are in `run_finished`; the MERGE's updated and deleted rows, which must be 0, in DQR13's `rule_checked`.
- **Why a new event for rows added:** `batch_committed` is logged per batch, which D9 rejects, and `run_finished` once per run, so it could hold one table's rows per field only, each needing its own rule.

Options considered:

- **Two new events, `table_merged` and `rows_published`, with `file_built` unchanged.** Pro: the two measures stay apart from the event that marks the file as built. Con: the published file's size is logged twice, in `file_built.stations` and `rows_published.rows`, one fact in two events, which s021 › D4 rejected for `num_failures`.

#### Counting and logging rows added

- **The tables that grow with each run** are a constant of the code, not the tables the run's batches touched, so a run with no batches still logs `table_merged` with `rows` 0 for each (R5, R6).
- **Counting:** the run's state sums, per table, the rows each committed batch's MERGE inserted, as reported by `shell.delta`'s merge metrics, the package's only way to Delta ([ADR-0052](../decisions/0052-delta-maintenance-and-access-pattern.md)). `run_finished.rows_inserted` becomes the sum of these per-table counts (R27).
- **Logging:** the run's closing step, which logs `run_finished` whatever the run's outcome, logs one `table_merged` per table first. A run that ends abruptly reaches no closing step and logs neither (D9).

#### Rule outcomes and dbt nodes

`rule_checked` changes two fields, and `node_finished` drops two:

| Event | Field | Change |
|---|---|---|
| `rule_checked` | `failures` | `int` or null: null when `status` is `error` (D3); the shell stops writing 0 for a missing count |
| `rule_checked` | `error` (new) | The cause, a string when `status` is `error` and null otherwise (D4), named as the message field of `batch_failed`, `maintenance_failed` and `run_finished`; redacted on writing, as every string value is (R13) |
| `node_finished` | `rows`, `num_failures` | Removed ([s021 › D4](../spikes/s021-dbt-model-rows.md#d4-node_finished-records-a-nodes-run-and-rule_checked-its-failing-rows)); `node`, `status` and `duration_s` stay |

- **Where `error` comes from:** only the rules checked as dbt tests reach `status` `error`. The rules checked in Python, DQR2 and DQR14, end in `pass` or `fail`, and an exception in them fails the batch or the run, which `batch_failed` or `run_finished` logs. The cause is therefore the message dbt reports for the test's node, which the dbt runner keeps in the node's result instead of dropping it. dbt reports no exception type, so `rule_checked` carries no `error_type`.
- **Bound of `error`:** 1,000 characters, one named constant passed to the code as a parameter and applied to the `error` field of every event, as OpenTelemetry applies one attribute length limit to every attribute. A cut is marked (R12), so the owner sees when a cause reaches the bound. **#4**
- **Mark of a cut:** an `error` longer than the bound is cut and ends with the suffix `… [truncated]`, the whole within the bound, so it reads as cut and a line filter on the suffix finds every cut cause in Loki. No field is added for it.
- **Redact, then cut:** an `error` is cut when the event is serialized, after its secrets are redacted. Cut first, a secret split by the cut would no longer match the redaction, and its first part would reach the log (TH1).
- **The count dbt reports:** the node's result keeps its failing rows for the shell to build `rule_checked`, though `node_finished` no longer logs them.

#### Event registry and field history

- **Registry:** `contracts/log-events.registry.json` adds `table_merged` and changes the fields of `file_built`, `rule_checked` and `node_finished` as above; the pipeline's existing check that every event it writes is registered covers them.
- **Field history (R28):** `docs/observability.md` › Level and field names records, for each of the three changed events, the version and date of the deploy from which its fields change and its fields before it, as it already does for `rule_severity`. The version and date are known only once the change is deployed, so the step that follows the deploy writes them.

#### Recording rules

Each rule is an entry of the `recording_rules` local, whose expression is derived from its attributes, as `.claude/rules/code/terraform.md` sets; the pipeline's interval and offset stay those of its other rules.

| Rule | Change | Metric | Attributes |
|---|---|---|---|
| REC18 Rows added (new) | Rows added per run, by table (R2) | `pipeline:table_rows_added:max5m` | `kind` `measure`, `events` `["table_merged"]`, `field` `rows`, `labels` `["table"]` |
| REC19 Rows published (new) | Rows published, by table (R2) | `pipeline:table_rows_published:max5m` | `kind` `measure`, `events` `["file_built"]`, `field` `rows`, `labels` `["table"]` |
| REC7 Rows inserted | Retired: removed from the local, as REC8 was, and kept in the catalog marked retired (R3, R4) | — | — |
| REC9 Failing rows | Reads `rule_checked` by rule (R16) | `pipeline:test_failing_rows:max5m`, unchanged (D8) | `events` `["rule_checked"]`, `field` `failures`, `labels` `["rule"]`, `filters` `["status!=\"error\""]` |

- **`filters` (new attribute):** a list of LogQL label filters the expression applies after `| json`, empty for every other rule. REC9's leaves out every `rule_checked` in `error` (R20): those logged before the change with `failures` 0, and those logged after it with `failures` null, which `unwrap` could not convert.
- **Catalog:** `docs/observability.md` › Recording rules adds REC18 and REC19, marks REC7 retired and updates REC9; Query costs › Cost per rule adds the two rules and removes REC7.

#### DSH4's Data row

The Data row (row ID 15) holds two lines, `[Failing rules and batches, Failing rows per rule]` and `[Rows added per run, Rows published]` (R17). Each panel is a local of `monitoring/pipeline.tf`, shaped as the row's panels are today:

| Panel | ID | Query | Form |
|---|---|---|---|
| Failing rules and batches (ALR1, ALR2) | 16 | Unchanged (R22) | Unchanged |
| Failing rows per rule | 17, Failing rows per test's (R22) | `max by (rule) (max_over_time(<REC9>[$__interval]))`, legend `{{rule}}`; REC9 already leaves out the rules in `error` (R20) | Bars per hour (`dsh4_count_interval`), colour by label (R19) |
| Rows added per run | 18, Rows per run's, which it replaces and no alert links | `max by (table) (max_over_time(<REC18>[$__interval]))`, legend `{{table}}` | Points per rule interval (`dsh4_measure_interval`), colour by label (R21) |
| Rows published | 19, the next free | `max by (table) (max_over_time(<REC19>[$__interval]))`, legend `{{table}}` | As Rows added per run (R21) |

Rows per run's local is removed (R18). A failing rule reports its rows in every run until it is fixed, so Failing rows per rule shows each hour's largest count, not the sum of its runs, as Failing rows per test does.

#### Whole numbers on count axes

DSH2's Passes (`monitoring/capture.tf`), DSH3's Operations by response status (`monitoring/storage.tf`) and DSH4's Discovery backlog (`monitoring/pipeline.tf`) set Grafana's `decimals` to 0 in their field defaults (R23). The setting is one attribute, written in each panel, with no shared local. **#3** **#5**

### 2.2 Decision summary

<!-- It logs decisions about the plan, including changes. Oldest first.
Entries follow .claude/rules/docs/decision-log.md (log only, change links).
- Applies to: anchor link(s) to the section where the decision is applied, named in one or two words.
- Decided at: the Status phase where it was decided (Plan, Steps), or `<phase> review` when decided while reviewing that phase.
- R: Requirement affected.
-->

| # | Applies to | Decision | Reason | R | Decided at |
|---|---|---|---|---|---|
| #1 | [Volume events](#volume-events), [D8](#d8-what-must-not-break), R28 | Rows published is logged by `file_built`, which gains `table` and renames `stations` to `rows`, instead of a new event; its field change is recorded with the others | One fact in one event, as s021 › D4 kept failing rows in `rule_checked` only | R7, R28 | Plan |
| #2 | [Out of scope](#15-out-of-scope) | The quarantine table's series on Rows added per run's secondary axis is set by T060.5, not prepared here | YAGNI: the override needs the table's name, which T060.5 sets, and can be tested only once the table logs | R21 | Plan |
| #3 | [D6](#d6-count-panels-show-whole-numbers-on-their-axis), [Count axes](#whole-numbers-on-count-axes) | Only DSH2's Passes and DSH4's Discovery backlog set `decimals` to 0, not every count panel **refines D6** **→ #5** | The owner sees decimals only on those two; the other panels read well as they are | R23 | Plan |
| #4 | [D4](#d4-a-rule-that-could-not-be-checked-logs-its-cause), [Rule outcomes](#rule-outcomes-and-dbt-nodes) | Every event's `error` is cut to one bound of 1,000 characters, not only `rule_checked`'s **refines D4** | One rule in one place, as OpenTelemetry's attribute length limit | R12 | Plan |
| #5 | [D6](#d6-count-panels-show-whole-numbers-on-their-axis), [Count axes](#whole-numbers-on-count-axes) | DSH3's Operations by response status also sets `decimals` to 0 **extends #3** | It counts requests and the owner sees decimals on its axis too | R23 | Plan review |

### 2.3 Architecture

<!-- Optional. One diagram and 2–3 sentences. -->

### 2.4 File layout

<!-- Every file and folder the task creates or modifies, documents included, as a tree: (new) or (modified), and its purpose or change in one line. A task that adds a component also lists its CI job in `.github/workflows/ci.yml` (recipe in `.claude/rules/code/ci.md`), and its version files, manifest and lockfile (`.claude/rules/code/dependencies.md`). -->

```text
contracts/
└── log-events.registry.json          (modified)  Adds table_merged; changes the fields of file_built, rule_checked and node_finished
pipeline/
├── src/bikesharing/
│   ├── core/
│   │   ├── events.py                 (modified)  table_merged builder; file_built takes table and rows; rule_checked takes nullable failures and error; node_finished drops rows and num_failures; to_json_line cuts every error after redacting
│   │   ├── settings.py               (modified)  The data tables that grow with each run, the published table and the bound of error, as named constants
│   │   └── verdict.py                (modified)  NodeResult drops rows and gains message
│   └── shell/
│       ├── dbt_runner.py             (modified)  Keeps a node in error's message, and no longer turns its missing count into 0
│       ├── event_log.py              (modified)  Passes the bound of error to to_json_line
│       └── run.py                    (modified)  Sums rows inserted per table; logs one table_merged per growing table before run_finished; file_built with table
└── tests/
    ├── unit/core/
    │   ├── test_events.py            (modified)  New and changed event fields; cut and its mark, redaction before the cut
    │   └── test_verdict.py           (modified)  Its NodeResult values without rows and with message
    └── integration/
        ├── test_dbt_runner.py        (modified)  The node's message is kept
        └── test_run.py               (modified)  table_merged per table, 0 included and on failed runs; rows_inserted as the sum; file_built fields
monitoring/
├── locals.tf                         (modified)  REC18 and REC19 added, REC7 removed, REC9 reads rule_checked; filters attribute in the derived expression
├── pipeline.tf                       (modified)  Data row's panels 17–19; Rows per run's local removed; Discovery backlog with decimals 0
├── capture.tf                        (modified)  Passes with decimals 0
├── storage.tf                        (modified)  Operations by response status with decimals 0
└── tests/
    ├── recording_rules.tftest.hcl    (modified)  REC18, REC19 and REC9's expressions; REC7 gone
    ├── dsh4_pipeline.tftest.hcl      (modified)  Data row's lines, queries and forms; Discovery backlog's decimals
    ├── dsh2_capture.tftest.hcl       (modified)  Passes' decimals
    └── dsh3_storage.tftest.hcl       (modified)  Operations by response status' decimals
docs/
└── observability.md                  (modified)  Recording rules (REC18, REC19 added, REC7 retired, REC9), Query costs, DSH4's Data row, event fields and their history (R28)
```

### 2.5 Components

<!-- Optional. One subsection per component. The contract is exact, in the component's own language, never pseudocode. -->

#### `NodeResult`

- **Responsibility:** the pipeline's value for one node of `dbt build`; it drops `rows`, which dbt-duckdb never reports, and carries the cause of a node in error.
- **Location:** `pipeline/src/bikesharing/core/verdict.py`
- **Contract:** `failures` is None for a model and for a node in `error`, and the failing rows otherwise, 0 included; `message` is dbt's message for a node in `error`, and None otherwise.

```python
@dataclass(frozen=True, slots=True)
class NodeResult:
    unique_id: str
    name: str
    resource_type: Literal["model", "test", "unit_test"]
    status: NodeStatus
    severity: Severity | None
    failures: int | None
    message: str | None
    duration_s: float
```

#### dbt runner

- **Responsibility:** builds each `NodeResult` from dbt's report of the node; the only place where dbt's values become the pipeline's.
- **Location:** `pipeline/src/bikesharing/shell/dbt_runner.py`
- **Contract:** `_node_result` takes dbt's `message` and sets `failures` and `message` as `NodeResult` states.

```python
def _node_result(
    manifest: Any,
    *,
    unique_id: str,
    name: str,
    resource_type: str,
    status: str,
    failures: int | None,
    message: str | None,
    duration_s: float,
) -> NodeResult: ...
```

#### Event builders and serialization

- **Responsibility:** build the changed and new events as values, and bound every `error` field when serializing.
- **Location:** `pipeline/src/bikesharing/core/events.py`
- **Contract:** `node_finished` keeps its signature and writes `node`, `status` and `duration_s` only. `to_json_line` redacts every string first, then cuts every top-level `error` field longer than `max_error_chars` to that length, ending with `… [truncated]`.

```python
def table_merged(ts: datetime, *, table: TableName, rows: int) -> Event: ...

def file_built(
    ts: datetime, *, table: str, rows: int, data_instant: datetime
) -> Event: ...

def rule_checked(
    ts: datetime,
    *,
    rule: str,
    severity: Severity,
    status: Literal["pass", "warn", "fail", "error"],
    failures: int | None,
    error: str | None,
) -> Event: ...

def to_json_line(
    event: Event,
    context: RunContext,
    secrets: Collection[str],
    *,
    max_error_chars: int,
) -> str: ...
```

#### Settings

- **Responsibility:** the tables each volume event names and the bound of `error`, as constants beside the run's other settings.
- **Location:** `pipeline/src/bikesharing/core/settings.py`

```python
MERGED_TABLES: Final[tuple[TableName, ...]] = ("station_stock",)
PUBLISHED_TABLE: Final = "latest_station_count"
MAX_ERROR_CHARS: Final = 1000
```

#### Run state

- **Responsibility:** the run's count of rows added, per table.
- **Location:** `pipeline/src/bikesharing/shell/run.py`
- **Contract:** the state's `rows_inserted: int` becomes `rows_added`, which starts at 0 for each of `MERGED_TABLES`; each committed batch adds its MERGE's `rows_inserted` to `station_stock`'s count. The closing step emits one `table_merged` per entry, in `MERGED_TABLES`' order, then `run_finished` with `rows_inserted=sum(rows_added.values())`. `rule_checked` takes `failures` and `error` from the node's `failures` and `message`, as they are.

```python
rows_added: dict[TableName, int]
```

### 2.6 Test plan

<!-- Optional. Every requirement has at least one verification method (IADT: Inspection, Analysis, Demonstration, Test). Test is the default, at the lowest level that can verify the requirement. Another method only when no test can: Inspection for configuration or documents, Analysis for production data or measurements, Demonstration for behaviour observed end to end, such as a third-party service. -->

| R | Method | What is verified | Level |
|---|---|---|---|
| R1 | Test | `table_merged` and `file_built` carry `table` (`test_events.py`); REC18 and REC19 aggregate by `table` only (`recording_rules.tftest.hcl`) | unit |
| R2 | Test | REC18 and REC19's expressions, one rule each (`recording_rules.tftest.hcl`) | unit |
| R3 | Test | No planned recording rule REC7 (`recording_rules.tftest.hcl`) | unit |
| R4 | Test, Inspection | Test: a retired ID has no artefact in the plan (`catalog.tftest.hcl`, unchanged). Inspection: REC7's row stays in `observability.md`, marked `Retired:` | unit; — |
| R5 | Test | A run that ends without failing logs one `table_merged` per table in `MERGED_TABLES`, before `run_finished`, with 0 when no batch adds rows (`test_run.py`) | integration |
| R6 | Test | A run that fails after committing batches logs one `table_merged` per table with the rows of its committed batches, 0 included (`test_run.py`) | integration |
| R7 | Test | A run that builds a valid published file logs one `file_built` with `table` and the file's `rows` (`test_run.py`) | integration |
| R8 | Test | A run that builds no valid published file logs no `file_built` (`test_run.py`) | integration |
| R9 | Test | A test node in `error` gives `failures` None (`test_dbt_runner.py`), and its `rule_checked` has `failures` null (`test_run.py`) | integration |
| R10 | Test | A test node in `error` keeps dbt's message (`test_dbt_runner.py`), and its `rule_checked` carries it in `error` (`test_run.py`) | integration |
| R11 | Test | A node not in `error` gives `message` None (`test_dbt_runner.py`), and its `rule_checked` has `error` null (`test_run.py`) | integration |
| R12 | Test | An `error` longer than `max_error_chars` is cut to the bound and ends with `… [truncated]`; one at the bound is left whole (`test_events.py`) | unit |
| R13 | Test | A secret in `error` is redacted before the cut, so a secret across the bound leaves no fragment (`test_events.py`) | unit |
| R14 | Inspection | `table` comes only from `MERGED_TABLES` and `PUBLISHED_TABLE`, and `rule` only from the quality catalog, in `run.py` | — |
| R15 | Test | `node_finished` writes `node`, `status` and `duration_s`, without `rows` or `num_failures` (`test_events.py`) | unit |
| R16 | Test | REC9 reads `rule_checked`, unwraps `failures`, aggregates by `rule`, under `pipeline:test_failing_rows:max5m` (`recording_rules.tftest.hcl`) | unit |
| R17 | Test | The Data row's two lines and their panels, in order (`dsh4_pipeline.tftest.hcl`) | unit |
| R18 | Test | No Rows per run panel in DSH4 (`dsh4_pipeline.tftest.hcl`) | unit |
| R19 | Test | Failing rows per rule's query (hourly, by rule ID) and bar form (`dsh4_pipeline.tftest.hcl`) | unit |
| R20 | Test | REC9's expression applies `status!="error"`, with a comment citing `events.rule_checked`, whose `status` type holds that value (`recording_rules.tftest.hcl`) | unit |
| R21 | Test | Rows added per run and Rows published: one point per run, one series per `table`, legend by table (`dsh4_pipeline.tftest.hcl`) | unit |
| R22 | Test | Failing rules and batches keeps its query and panel ID; Failing rows per rule has Failing rows per test's former ID (`dsh4_pipeline.tftest.hcl`) | unit |
| R23 | Test | Passes, Operations by response status and Discovery backlog with `decimals` 0 (`dsh2_capture.tftest.hcl`, `dsh3_storage.tftest.hcl`, `dsh4_pipeline.tftest.hcl`) | unit |
| R24 | Inspection | `pipeline.tf`'s alert rules and the alert rows of `observability.md` gain no rule on REC9, REC18 or REC19 | — |
| R25 | Test | ALR1 and ALR2's queries and thresholds as planned (`alerting_pipeline.tftest.hcl`, unchanged) | unit |
| R26 | Test | REC5's expression (`recording_rules.tftest.hcl`, unchanged run) | unit |
| R27 | Test | `run_finished.rows_inserted` is the sum of `rows_added` (`test_run.py`) | integration |
| R28 | Inspection | `observability.md` records the version and date of the change and the fields of `node_finished`, `rule_checked` and `file_built` before it | — |

### 2.7 Breaking changes

<!-- Optional. Shared models or interfaces this design changes, and how their dependants are handled. -->

| File | Why it breaks | Strategy |
|---|---|---|
| `contracts/log-events.registry.json` | `node_finished` drops `rows` and `num_failures`, which REC9 reads today; `rule_checked` logs `failures` null for a rule in `error` | REC9 moves to `rule_checked` under its series name (R16) and leaves out `error` (R20); REC5, ALR1 and ALR2 read fields that stay (R25, R26); `observability.md` records the fields before the change (R28) |

### 2.8 What does not change

<!-- Optional. Code or documents that must not be modified. Out of scope limits the what; this section limits the how. -->

- ALR1 and ALR2's definitions in `monitoring/pipeline.tf`.
- The tests the Test plan relies on unchanged: `monitoring/tests/alerting_pipeline.tftest.hcl`, `monitoring/tests/catalog.tftest.hcl` and `pipeline/tests/integration/test_log_events_registry_contract.py`.

## 3. Steps

<!-- Build tasks only; a document-only task removes this block.
Each step is one reviewable result and one commit, touching at most 2–3 files.
- Status: where the step is: 💤 todo · 🎬 ready · 🔄 in progress · ⛔ blocked · ✅ done
- Who: Owner (manual actions: dashboards, accounts, deploys, runs, checks) or Claude (code and documents).
- R: the requirements the step implements or tests, or —.
- Commit: the proposed message, following the Git conventions in CLAUDE.md.
- Model: the model and effort the step's session runs with, fitted to the step: the lightest that does it well, never more than it needs nor less (e.g. sonnet · medium). For an Owner step, those of the session that guides the owner, or — when the owner works alone.
- Review: `code`, `security`, `code and security`, or `no`. A review goes on the step that completes a reviewable unit (a flow or action, usually built over several steps); the last code step has at least `code`.
- Records: only for a step whose result cannot be obtained again later, such as a measure on production over its window, the output of an owner's run, or logs that expire: what it writes in 4.1 Implemented (each measure with its result, threshold, window and source). Omitted otherwise; a test run is not recorded, since it can run again. -->

### 3.1 Prerequisites

<!-- Owner actions outside the repo, each with its exact version or value and how to verify it. Write "None" when empty. -->

### Step 1 — `<Title>`

- **Status:** 💤 todo
- **Who:** Owner
- **Commit:** following the Git conventions in CLAUDE.md, with the design and step ID first in the description: `<type>: dNNN.sN <description>`.
- **R:** R1, R3 (or —)
- **Model:** `<model · effort>` (or —)
- **Review:** `<code | security | code and security | no>`
- **Records:** `<what the step writes in 4.1 Implemented>` (optional)

#### Scope

<!-- The result of the step. List the components, the files created or changed (code, tests, docs), and the tests from the Test plan that cover it. A reviewer should know what the diff will contain from this section alone. -->

#### Reads

<!-- List of reads containing what to read (be specific with paragraph or line), what contains the read, and why it is interesting here.  -->

#### Do

<!-- Numbered actions in execution order, one verb each (write, implement, update, run). Every file named here must appear in Scope; add nothing Scope does not list. -->

#### Check

<!-- command/s or verification with a yes/no result. -->

## 4. Close

<!-- The record of what the task delivered, for whoever opens this design later. -->

### 4.1 Implemented

<!-- Component — what was delivered; tests passing. In a document-only task: Deliverable — what it holds. A parent also names the children's issues created at its close; this block is not updated as they progress, since their state lives in their issues and their own working documents. The results of steps with Records are written here by those steps, when they run. -->

### 4.2 Known gaps at close

<!-- What the task leaves undone or imperfect, each with its `TODO(TNNN)` marker, which names the task that covers it (CLAUDE.md › Pending items): requirements not fully met, File layout items not delivered, TODOs citing this task. "None" is valid. -->

- `<gap>` — TNNN

### 4.3 Decisions taken during implementation

<!-- Decisions made after the Plan was approved, including deviations from Scope approved by the owner. Oldest first; "None" is valid.
- #: `DI1`, `DI2`… (decision during implementation).
- Applies to: anchor link(s) to the design section the decision changes, or the path of a file outside the design.
- Decision and Reason: one line each; the content goes where it applies.
- Decided at: the step where it was decided (`Step N`).
-->

| # | Applies to | Decision | Reason | Decided at |
|---|---|---|---|---|
| | | | | |
