<!--
Design doc template. A design doc is the working document of one task: Spec (what and why), Plan (how), Steps (implementation), Close (what was delivered).
It is detailed enough that Code can implement it without making design decisions.
Sections marked Optional are kept only when they apply.
Kind: a build task builds code or configuration and has every block. A document-only task delivers documents only, written during the Spec and the Plan, and has no Steps block. A parent is a document-only task with children (`TNNN.M`): it holds what its children share, and its Children section.
-->

# Design: dbt docs site

- **Task:** T088
- **Kind:** build
- **ADRs:** [ADR-0013](../decisions/0013-github-flow-with-rebase-merge.md), [ADR-0018](../decisions/0018-medallion-architecture.md), [ADR-0043](../decisions/0043-lineage-at-four-levels.md), [ADR-0044](../decisions/0044-deployments-tagged-with-their-commit.md), [ADR-0047](../decisions/0047-dbt-builds-and-audits-the-pipeline-sql.md), [ADR-0055](../decisions/0055-dbt-docs-published-on-github-pages.md)
- **New ADRs from this doc:** none

## Status

<!-- State: Draft 📝 · Ready for implementation 🎬 · In progress 🔄 · Complete ✅. A document-only task goes from Draft to Complete.
Phase: the blocks and reviews completed. A document-only task shows only Spec · Plan · Plan review.
Current: where work resumes (the step being implemented, or the block and section of the design; — when complete), plus only what the next session cannot derive from the document, such as an instruction from the owner. Nothing it can re-derive: options, recommendations, files to read, later sections. A document-only task names the section. -->

- State: Complete ✅
- Phase: [x] Spec · [x] Plan · [x] Plan review · [x] Steps · [x] Steps review
- Current: — (the last PR, of documents only, carries the Close and `Closes #156`)

## 1. Spec — what and why

<!-- What the result does seen from outside, not how it is built. The test: if whoever uses the result would notice a change, it belongs here; if not, it belongs to the Plan. External systems and their data (feeds, fields) may be named. -->

### 1.1 Context

<!-- 2–4 sentences for a reader with no prior context: the problem or need and why it matters now; who or what uses the result; where things stand today, including any design or spike this builds on. No solution here: it starts in Decided at framing. For a correction: current vs expected behaviour and how to reproduce it. -->

[ADR-0055](../decisions/0055-dbt-docs-published-on-github-pages.md) and [s022](../spikes/s022-dbt-docs.md) decide that the pipeline's dbt documentation is published as a public site on GitHub Pages. Its main reader is a recruiter or reviewer who works with data but may never have used dbt, and who should understand at a glance how data flows through the project, what each layer holds and what each table is for.

The site dbt generates from the project today does not achieve that, even for the project's owner:

- the lineage graph is cut between silver and gold, since the pipeline's Python code carries the data from one to the other through the lakehouse;
- nothing tells the layers apart, nor the main tables from those that only support quality checks;
- some names and descriptions are ambiguous or wrong: `lakehouse.latest_captures` and `lakehouse.capture_history` read as lakehouse tables that do not exist there, and the description of `capture_history` states a history of 24 h, while the pipeline reads 7 days;
- several fields show empty or with a default value, such as tags, loader, column types and contracts.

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

#### D1. The lineage graph runs unbroken from bronze to the published file

The graph shows `latest_station_count` as derived from `station_stock`, so that a reader follows one path from the bronze sources to the file the public page reads. That is the real origin of the data: gold is built from rows of `station_stock` that the pipeline has committed to the lakehouse and read back.

- **How it is declared:** as a dependency in dbt (`depends_on`) that the model's SQL does not read, dbt's standard way to state a relation it cannot infer. What the pipeline computes does not change.
- **What stays visible:** the extract that gold does read remains in the graph as its other input, and its description explains the step through the lakehouse.
- **Later slices:** any model that reads an extract of a table dbt builds declares that table's model in the same way. It becomes a project rule for dbt models.
- **Rejected:** explaining the cut only in the text of the site, which leaves the graph, the first thing a reader looks at, showing gold with no link to silver.

#### D2. Lakehouse extracts are named after their table, in dbt and in the code alike

The two inputs that the pipeline extracts from the lakehouse for each run are renamed, so that a name states what it holds: the group says that they are extracts, not lakehouse tables, and each extract carries the name of the table it comes from.

| Today | New name | What it holds |
|---|---|---|
| `lakehouse.latest_captures` | `lakehouse_extracts.station_stock_latest` | The rows of `silver/station_stock` of each system's latest capture |
| `lakehouse.capture_history` | `lakehouse_extracts.processed_objects_recent` | The rows of `control/processed_objects` captured in the 7 days before the batch |

- **How a name is formed:** the table first, then what part of it the extract holds, joined by a single underscore; dbt's double underscore separates a source from its entity, as in `stg_bicing__station_status`. A figure that can change, such as the 7 days, goes in the description, not in the name.
- **Later slices:** every new extract follows the same form, in the same group. It becomes a project rule for dbt sources.
- **Where:** everywhere the name is used today: the dbt sources, the models and unit tests that read them, the Python functions, the variables and temporary files that pass them to dbt, the tests and the living documents. One thing keeps one name.
- **What keeps its name:** the lakehouse tables and their data, the dbt models, the published file, and the closed designs and spikes, which record what was true when they closed.
- **Rejected:** renaming in dbt only, which needs no deployment of the pipeline but leaves two names for the same thing, one in the site and another in the code.

#### D3. The front page is a guide to reading the site

The front page gives a reader used to data engineering, but not to dbt, what they need to read the rest of the site on their own. It explains how to read; what each table holds stays in the catalog, in the table's own description, so that nothing is written twice.

1. **A guide to the lineage graph:**
   - the layers of the lakehouse, and which part of the graph belongs to each;
   - where the lakehouse takes part in the flow, since the graph shows what dbt builds in a run, not the step that commits silver to the lakehouse and reads it back (D1);
   - which tables carry the main flow, and which only support calculations, quality rules or metrics.
2. **A guide to the menus:**
   - what the Project and Database views show, and that they are two views of the same tables;
   - that the Database view shows the temporary database of a run, not the lakehouse;
   - the dbt terms the menus use, such as source, model and exposure, each in one line.
3. **Links to the project's documents,** mainly its catalogs, such as the [data quality catalog](../data-quality.md) where a reader finds each `DQR` rule. They are only here, not in the descriptions (D6).

#### D4. Colours and tags tell the layers and the quality checks apart

Each node of the graph has the colour of its role, and a tag that the filters under the graph use. A reader then sees the layers at a glance, and the main flow apart from what only checks quality. **refines [s022 › D4](../spikes/s022-dbt-docs.md#d4-configuration-of-the-generated-site)**

| Node | Colour | Tags |
|---|---|---|
| Bronze sources | Light brown | `bronze` |
| Lakehouse extracts | Green, dbt's colour for a source | `extract` |
| Silver models | Dark grey | `silver` |
| Quality models, `capture_volume` and `schema_drift` | Purple | `silver`, `quality` |
| Gold models | Gold | `gold` |
| Published file | Orange, dbt's colour for an exposure | `published` |

- **Unit tests are hidden, in the site only:** dbt draws them as if they were tables, in the models' default colour, and they are 16 of the graph's 29 nodes. They check the SQL in CI and never run in production, where the data tests check the data; each model's page shows those. They stay in the repository and keep running in CI.
- **Bronze's brown is set outside dbt's configuration,** which gives every source the same green. The colour is added to the data dbt generates before the page is assembled, a deviation from dbt's standard that the owner accepts with no ADR: without it, bronze and the extracts look alike, the confusion D2 removes from the names. The publication fails if the page cannot be assembled; if dbt's site stops reading the colour, bronze shows green again and nothing else changes.
- **What reopens it:** an upgrade to dbt v2, whose site is built differently (T086).
- **Rejected:** showing the unit tests, which dbt can neither colour apart nor leave unselected in its filter by default.

#### D5. The bronze sources read with no schema are named `station_status_schemaless`

Each system has two sources over the same bronze files: `station_status` reads them with the declared schema, and `station_status_raw` reads each file as one JSON value, so that `schema_drift` sees the fields the schema does not declare. The second one is renamed to `station_status_schemaless`, in both systems: all of bronze is raw, so the old name suggests that only one of the two holds the original data, while the new one states the only difference between them.

- **How the name is formed:** as in D2, the table first, then what tells this reading of it apart.
- **Where:** only in dbt, in the sources, in `schema_drift` and in its unit tests. The bronze files, what `schema_drift` computes and the pipeline's Python code do not change.
- **Later slices:** every bronze source read with no schema, next to one of the same files read with it, takes the same suffix. It becomes a project rule for dbt sources.
- **Rejected:** keeping the name and explaining it in the description, since the graph shows only names.

#### D6. Every description states what a row is, what it is for and where it ends up

The description is the first thing a reader sees on the page of a source, a model or the published file, and D3 leaves to it what each table holds. Each one is written for a reader who does not know the project, and answers in this order:

1. **What a row is**, its grain, and what it holds. For the published file, what the file holds.
2. **What it is for:** whether it carries the main flow, supports a calculation or checks quality, and who reads it next.
3. **Where it ends up**, when it leaves the temporary database of the run: the lakehouse table or the published file.
4. **What would surprise the reader**, only when there is something, such as a count that is null at a Bicing station out of service.

- **What it leaves out:** how the table is calculated, which its SQL shows on the same page, and the names of the pipeline's internal parts, such as the shell or the core.
- **Each quality rule is explained on its own page:** a model's page lists its data tests by name only, such as `DQR13`, and each name opens the test's page, which has its own description, empty today. That description says in plain words what the test checks and what happens when it fails.
- **No internal code appears in a description,** neither the quality rules (`DQR13`), the transformation rules (`TR9`) nor the designs (`d008`), in tables and columns alike. The description states the rule in words, and the comment above each unit test keeps the trace to the rule it verifies.
- **No description links to the repository's documents:** those links are on the front page (D3).
- **Example,** for `station_stock`: "One row per station and capture, for AMBici and Bicing together: how many vehicles and docks the station had at that moment. It is the main table of silver: each run saves its rows in the lakehouse table `silver/station_stock`, from which gold is built."
- **Later slices:** every new source, model, data test and exposure is described in the same way. It becomes a project rule for dbt.
- **Rejected:**
  - explaining the quality rules in the description of their table, which saves a click but lengthens the text and leaves the test's page undocumented;
  - keeping every code with a link to its document, which loads the pages with references, nine in `station_stock` alone, for rules the text already states in words.

#### D7. Schemas and source names state the layer

The Database view groups tables by schema, and today every model is in `main`, DuckDB's default, which mixes silver, gold and quality checks. Each model goes to the schema of its role, with dbt's custom schemas, and the bronze sources carry their layer in their name, so that the menus tell the same story as the colours of the graph (D4).

| Schema | What it holds | Today |
|---|---|---|
| `bronze_ambici`, `bronze_bicing` | The bronze sources of each system | `ambici`, `bicing` |
| `lakehouse_extracts` | The lakehouse extracts (D2) | `lakehouse` |
| `silver` | Both staging models and `station_stock` | `main` |
| `quality` | `capture_volume` and `schema_drift` | `main` |
| `gold` | `latest_station_count` | `main` |

- **The bronze sources are renamed, not only their schema:** a source's schema takes the source's name by default, so the graph, both menus and the SQL show the same name.
- **The quality models get their own folder,** so that the Project view, which follows the folders, shows the same division.
- **What keeps its name:** the systems, `ambici` and `bicing`, in the data, in the Python code and in the staging models, where they name the system and not the layer; the lakehouse tables; and the published file. These schemas exist only in the temporary database of each run.
- **Later slices:** every new model goes to the schema of its layer or to `quality`, and every bronze source is named `bronze_<system>`. It becomes a project rule for dbt.
- **Rejected:**
  - keeping `main` and explaining it on the front page, which describes in text what the structure can show;
  - naming the extracts by the layer of their table, `silver_extracts` and `control_extracts`, which leaves two groups of one table each and a term, control, that tells the reader nothing.

#### D8. A field is filled in only when it tells the reader something true and useful

Some fields of the site are empty or show dbt's default value. Those that help the reader are filled in; the rest stay as they are, since filling them in would add checks that are duplicated or cannot be applied, only to make the page look complete.

| Field | Where | Result | Why |
|---|---|---|---|
| Column types | Sources | Shown | Every model shows them; without them the sources look half documented |
| Loader | Sources | The capture Worker for bronze; the pipeline for the lakehouse extracts | It says where the data comes from before dbt, which the graph does not show |
| Tag | Published file | `published` | It is not a table of gold, but what leaves gold for the public page (D4) |
| Contract | Both staging models | Stays without one | Only `station_stock` reads them, and its own contract fails on a wrong type |
| Constraints | Every model except `station_stock` | Stay empty | They are views, which store no rows for the database to check |
| Data tests | Sources | Stay empty | The input is already checked: the read schema fails on a changed type, and the `quality` models find new or missing fields and volume drops |
| dbt's other defaults, such as version, access and package | All | Stay by default | They are options for projects with several teams, and state nothing false |

- **Later slices:** every new source states its loader. It becomes a project rule for dbt.

#### D9. The front page goes from the general to the detail, in six short sections

The front page presents the content of D3 in the order a newcomer needs it, so that whoever reads only what shows on opening the site, the first two sections, already understands what the project does and how its data flows. The rest is there to consult while browsing. The whole page reads in about two minutes, some 400 words.

| # | Section | What it answers | Form |
|---|---|---|---|
| 1 | What this is | What the pipeline does and what this site documents | 2–3 sentences |
| 2 | How the data flows | What each layer holds, and where the lakehouse takes part | A table that is also the legend of the graph, and one paragraph |
| 3 | How to read the graph | Where it opens, what carries the main flow and what supports it | 3–4 points |
| 4 | How to read the menus | What the Project and Database views show, and dbt's terms | A short list |
| 5 | What to keep in mind | What would lead the reader to a wrong conclusion | 2 points |
| 6 | To know more | Where to find what this site does not explain | A list of links |

- **The legend:** one row per colour of D4, marked with a square emoji of a similar colour, the name of the layer and what it holds.
- **The step through the lakehouse:** section 2 states that silver is saved in the lakehouse and gold is built by reading it back, and that the graph joins them directly because it shows only what dbt builds.
- **What section 5 warns of:**
  - the file paths in the SQL of the sources belong to test data, not to production;
  - the SQL also has unit tests, which run in CI on every change and are not shown because the graph would draw them as tables (D4). Their number is not given, since it changes.
- **What it does not mention:** the fields left empty (D8), which state nothing false, and whose explanation needs dbt concepts that the reader can do without.
- **The links,** each with the question it answers: the repository, [architecture](../architecture.md), [data model](../data-model.md), [lakehouse](../lakehouse.md) and [data quality](../data-quality.md). The documents on how the project is operated, tested or decided are reached from the repository.
- **How it stays current:** it is the only text of the site that is not generated from the code or kept next to it, so it tells only what seldom changes: it gives no figures and does not list every table, and a new table in an existing layer leaves it as it is. Whoever adds or changes a layer, a colour or a schema, or moves a linked document, updates it in the same commit. It becomes a project rule for dbt. The links open the documents in `main`, so they always show the current version.
- **Rejected:** a diagram of the flow, which repeats the graph and has to be maintained next to it; D1, D4 and D7 make the graph clear on its own.

#### D10. What the pipeline does stays the same, shown by its tests and by one production run

D2 and D7 change code that runs in production, but only the names it uses inside: it is a refactoring, and whoever uses the pipeline's results notices nothing.

- **What must not change:**
  - the rows and columns of `station_stock` and `processed_objects` in the lakehouse;
  - the published file;
  - the quality rules: the same ones, with the same severity and the same effect when they fail;
  - the log events, with their names, fields and values, on which the alerts and dashboards depend, with two exceptions:
    - the free text of an error message that cites a table;
    - the identifier of `DQR13`, in `node_finished` and in the error texts that name the test, which dbt computes from the test's arguments, among them the sources that D7 renames. Its series in the duration panel (`REC5`) is cut on the day of the deployment and goes on under the new identifier; no alert uses it, and avoiding it would mean giving up the names of D7.
- **How it is known before the deployment:** the existing tests pass with only names changed in them, never an expected result. The integration tests already run whole batches, with their commits, rules, events and file. The unit tests of `latest_station_count` also declare the input that D1 adds, with no rows.
- **How it is known after it:** the first scheduled run in production with the change succeeds, evaluates the same rules as before and publishes the file.
- **Rejected:** also running the old and the new version on the same data and comparing their results, which would catch a silent change that no test looks at, at the cost of a single-use script. A wrong name fails loudly, since the table is not found and the run stops.

#### D11. A change that breaks the site is stopped in its PR, and a failed publication leaves the previous site online

The site is generated in the PR as it will be in its publication, so that an error is found before the merge and not once it is in `main`. This is continuous integration applied to the site: what will be deployed is built first.

- **In a PR:** the site is generated, and not published, when the PR changes something the pipeline's CI filter covers ([ADR-0013](../decisions/0013-github-flow-with-rebase-merge.md)). If it cannot be generated, the PR cannot be merged.
- **After a merge:** the site is generated again and published on every merge to `main`, whatever it changes, as [ADR-0055](../decisions/0055-dbt-docs-published-on-github-pages.md) sets. A publication that failed because of GitHub is thus repaired by the next merge, or by running it again by hand.
- **If the publication fails:** the previous site stays online, whole but out of date. The failed workflow run is the notice; no alert is added to the monitoring, since neither the pipeline nor the public page depends on the site.
- **Rejected:** generating the site in a PR only when the dbt folder changes. The site also depends on files outside it, such as the locked version of dbt, the read schema of bronze and the test fixtures, and a file missing from a list of its own would go unnoticed.

#### D12. A PR that leaves the site incomplete fails

dbt generates the site without a warning when a new table lacks something that the decisions above ask for, and the reader would be the first to find it. A test in the pipeline's suite checks it in every PR that runs that suite, and names the field missing and where. **#1**

| What it requires | Where | What the reader would see without it |
|---|---|---|
| A description (D6) | Every source, model, column, data test and exposure | An empty page or field |
| No internal code (D6) | Every description | A code, such as `DQR13`, that tells them nothing |
| The dependency on the table's model (D1) | Every model that reads an extract of a table dbt builds | The graph cut again between silver and gold |
| A loader (D8) | Every source | An empty field |
| A tag of its role (D4) | Every source, model and exposure | A node that the filters leave out |
| dbt's telemetry off (D13) | The project | Nothing, while a third party's script tracks their visit |

- **What it does not check:** that a description is true and clear, which is left to the review of the PR.
- **Rejected:** only the written rule, which needs nothing built but leaves an omission to be noticed by eye.

#### D13. Security threats of the site

The site has no users, forms or private data, and the baseline that [ADR-0055](../decisions/0055-dbt-docs-published-on-github-pages.md) sets for it applies as it stands and is not repeated. One STRIDE pass over D1–D12 leaves the threats below, all in how the site is generated and published. Their controls follow least privilege.

| # | Threat (STRIDE) | Impact | Control | Requirement |
|---|---|---|---|---|
| `TH1` | Tampering: a compromised dependency or action runs while the site is generated and uses the permission to publish | Content that is not the project's, under its address | Two separate jobs: one generates the site, with read-only permission and locked dependencies; the other publishes it, and runs no code of the project or its dependencies | R21, R22 |
| `TH2` | Elevation of privilege: a PR or a branch publishes its own version of the site | Content that nobody reviewed goes online | A PR generates the site with read-only permission, and GitHub accepts publications only from `main` | R17, R21, R23 |
| `TH3` | Information disclosure: the page loads a third party's tracking script, which dbt's site includes and activates when the project's telemetry is on | A third party receives data of the visitors, against [d002 › R33](d002-requirements.md#requirements) | dbt's telemetry stays off, and the test of D12 fails if it is turned on | R20, R24 |
| `TH4` | Information disclosure: the site includes paths or credentials of the environment that generates it | Personal data or a secret becomes public | The published site is always generated in CI, from the test fixtures and with no secrets, never on a personal computer | R25 |

- **Residual risk, accepted:** a compromised dependency could still alter the page it generates, which is then published. Locked versions make it unlikely, since a dependency changes only through a PR, and it is repaired by reverting the change and publishing again.

### 1.3 Requirements

<!-- Optional. The acceptance criteria, cited by number in the Test plan and the steps. They translate Decided at framing and cite the decision they come from; nothing is decided here.
One behaviour per requirement, verifiable, with a measurable threshold where one applies. Written in EARS:
- Ubiquitous: The <system> shall <response>.
- Event: When <trigger>, the <system> shall <response>.
- State: While <state>, the <system> shall <response>.
- Unwanted: If <condition>, then the <system> shall <response>.
- Optional: Where <feature is included>, the <system> shall <response>.
Only requirements specific to this task; project-wide rules (CLAUDE.md, ADRs) are not repeated. -->

- **R1** The lineage graph shall show `latest_station_count` as derived from both `station_stock` and `station_stock_latest`. (D1)
- **R2** The dbt project, the pipeline's code and configuration, its tests and the living documents shall use the names that D2, D5 and D7 set, with no use of the former names left, except where the decision says that a name stays. (D2, D5, D7)
- **R3** The front page shall present the six sections of D9, in that order, with the content that D3 and D9 set for them, including the links to the repository and to the four documents in `main`, each with the question it answers. (D3, D9)
- **R4** The front page shall take some 400 words, give no figures, not list every table and not mention the fields that D8 leaves empty. (D9)
- **R5** The lineage graph shall show each node with the colour that the table of D4 sets for its role, and its filters shall select the node by the tags set there. (D4, D8)
- **R6** The site shall not show the unit tests. (D4)
- **R7** When CI runs the pipeline's tests, dbt shall run every unit test. (D4)
- **R8** If the page cannot be assembled with the colour of bronze, then the publication shall fail. (D4)
- **R9** The description of every source, model and exposure shall give the answers of D6, in its order; that of `station_stock_latest` shall also explain the step through the lakehouse, and that of `processed_objects_recent` shall state the 7 days it covers. (D1, D2, D6)
- **R10** The description of every data test shall state in plain words what the test checks and what happens when it fails. (D6)
- **R11** No description of a source, model, column, data test or exposure shall contain an internal code, such as `DQR13`, `TR9` or `d008`, the name of an internal part of the pipeline, such as the shell or the core, how a table is calculated, or a link to the repository's documents. (D6)
- **R12** The Database view shall group the sources and models in the schemas that the table of D7 sets, and the Project view shall show the quality models in their own folder. (D7)
- **R13** The page of every source shall show the type of each column and the loader that the table of D8 sets. (D8)
- **R14** The dbt project shall leave without a contract, constraints or data tests the sources and models that the table of D8 leaves without them. (D8)
- **R15** The pipeline shall write the same data to the lakehouse and the same published file, evaluate the same quality rules with the same severity and effect, and emit the same log events as before the change, with only the exceptions of D10. (D10)
- **R16** The pipeline's existing tests shall pass with no expected result changed: only names change in them, and the unit tests of `latest_station_count` also declare `station_stock` with no rows. (D10)
- **R17** When a PR changes something the pipeline's CI filter covers, CI shall generate the site without publishing it, and a failed generation shall block the merge. (D11)
- **R18** When a PR is merged to `main`, whatever it changes, or the publication is run by hand, the publishing workflow shall generate the site and publish it. (D11)
- **R19** If a publication fails, then the workflow run shall end as failed and the previous site shall stay online. (D11)
- **R20** If an item that the table of D12 requires is missing, a description contains an internal code, or dbt's telemetry is on, then the pipeline's test suite shall fail and name the field and where. (D12) **#1**
- **R21** Every job that generates the site, in a PR or for its publication, shall run with read-only permission and locked dependencies. (D13)
- **R22** The job that publishes the site shall run no code of the project or its dependencies. (D13)
- **R23** If a publication comes from a branch other than `main`, then GitHub shall reject it. (D13)
- **R24** The site shall load no third party's tracking script. (D13)
- **R25** The published site shall be generated only in CI, from the test fixtures and with no secrets. (D13)

### 1.4 Done when

<!-- Optional. Only what closes this task and Requirements cannot express: operational actions, checks on real data, understanding. The general closing rule is checked in `.claude/skills/implement/review.md`. -->

- Before the first publication, the owner reads the site generated locally and confirms that its first two sections show what the project does and how its data flows, and that the front page is enough to follow the graph and the menus (D3, D9).
- The first scheduled run in production with the change succeeds, evaluates the same quality rules as the runs before it and publishes the file (D10).

### 1.5 Out of scope

<!-- Optional. What someone could expect and will not be done, each item pointing to the task that covers it. -->

- A custom domain for the site — T041
- The upgrade to dbt v2, whose documentation site is generated differently — T086
- The link that leads a visitor of the repository to the site — `TODO(T010)`: the README links to the dbt docs site. **#2**

## 2. Plan — how

<!-- 2-3 sentences -->

### 2.1 Approach

<!-- Detailed plan organized by #### blocks.
Block `3. Steps` is written using this plan. In a document-only task, Approach lists the main and supporting deliverables instead, each already written.
A block may end with `Options considered`, with pros and cons, only for a decision asked of the owner, and listing only the alternatives that Decided at framing's item 3 keeps; a decision with none such has no Options considered.
-->

#### Carried-over inputs

From [s022 › P2](../spikes/s022-dbt-docs.md#55-production-inputs):

- The publishing workflow carries a pending marker for T086: an upgrade to dbt v2 reviews the published file list and the site's configuration.

From the Spec:

- **Node names in the log events (D10):** the events carry dbt's `unique_id`, such as `model.bikesharing.station_stock`, which holds the project and the model but not the schema, so D7 does not change that of a model. That of a data test ends in a hash of its name and arguments, and `DQR13` takes the bronze sources as arguments, so its hash changes. Read in dbt's code (`schema_generic_tests.py`), not tried.

From a prototype on a copy of the dbt project, with dbt-core 1.12.7 and dbt-duckdb 1.11.1, run during the Spec:

- **Filters under the graph:** they work in Chrome; in the browser the owner tried first they show template code instead of their labels.

#### Names of the extracts and sources

The renames of D2, D5 and D7 reach every place that uses the old name. Each extract has one name, from the Python function that reads it to the dbt source:

| Where | `capture_history` becomes | `latest_captures` becomes |
|---|---|---|
| dbt source, in the group `lakehouse_extracts` | `processed_objects_recent` | `station_stock_latest` |
| Function in `delta.py`, field of the run's inputs in `run.py`, CTE in the model that reads it | `processed_objects_recent` | `station_stock_latest` |
| dbt variable, in `run.py`, `dbt_check_vars.py` and `pyproject.toml` | `processed_objects_recent_file` | `station_stock_latest_file` |
| Temporary file of the run | `processed_objects_recent.parquet` | `station_stock_latest.parquet` |
| Constants and test names | The same name, in the case of each | The same name, in the case of each |

- **Bronze sources:** `ambici` and `bicing` become `bronze_ambici` and `bronze_bicing`, and `station_status_raw` becomes `station_status_schemaless`, in `sources.yml`, the models that read them, their unit tests and the arguments of `DQR13`.
- **Systems:** the keys `ambici` and `bicing` of the dbt variables `bronze_files`, `read_columns` and `station_fields` name the system and stay.

#### Schemas and folders

- **Macro:** `generate_schema_name`, dbt's extension point for custom schemas, is overridden in `pipeline/dbt/macros/` to use the schema as the project states it, `silver`, and not prefixed with the default one, `main_silver`. A model with no schema of its own keeps the default.
- **Models:** `+schema` is set by folder in `dbt_project.yml`: `silver`, `quality` and `gold`.
- **Sources:** they declare no schema, since dbt takes the source's name.
- **Folder of the quality models:** `models/silver/quality/`, inside silver and not next to it. The pipeline builds silver with `--select silver`, which selects by folder: outside it, `capture_volume`, `schema_drift` and their rules would stop running with no error. Their YAML moves with them, to `quality.yml`.
- **Python:** the six reads of dbt's tables in `duckdb_session.py` name the schema, such as `silver.station_stock`. A search path set on the connection would hide where each table is.
- **Tests:** those in `test_duckdb_session.py` that create a table of dbt by hand create it in its schema.

#### Dependency of gold on silver

`latest_station_count.sql` starts with `-- depends_on: {{ ref('station_stock') }}` and a comment that states why: its rows come from `station_stock` through the lakehouse. Its two unit tests declare the input `ref('station_stock')` with `rows: []`. `--select gold` builds only gold, so the dependency does not build silver again.

#### Colours, tags and fields of the nodes

| Node | Colour | Colour set in | Tags and loader set in |
|---|---|---|---|
| Bronze sources | `#b08d57` | The site's generation, since dbt has no setting for it | `sources.yml`: `config: {tags: [bronze]}`, `loader: Capture Worker` |
| Lakehouse extracts | dbt's default | — | `sources.yml`: `config: {tags: [extract]}`, `loader: Pipeline` |
| Silver models | `#4b5563` | `dbt_project.yml`, by folder | `dbt_project.yml`, by folder |
| Quality models | `#7c3aed` | `dbt_project.yml`, by folder | `dbt_project.yml`, by folder: they inherit `silver` and add `quality` |
| Gold models | `#d4a017` | `dbt_project.yml`, by folder | `dbt_project.yml`, by folder |
| Published file | dbt's default | — | `exposures.yml`: `config: {tags: [published]}` |

- **Unit tests:** `unit_tests: +enabled` in `dbt_project.yml` reads the variable `unit_tests_enabled`, true by default. Only the site's generation sets it to false, so CI keeps running them.

A prototype on a copy of the pipeline, run during the Plan, applied these changes except the names in the Python code and its variables. Whole batches ran layer by layer in the sandbox, the 16 unit tests of dbt passed, and the only tests that failed were the six that create dbt's tables with no schema.

#### Texts of the site

- **Front page:** `pipeline/dbt/models/overview.md`, in a docs block named `__overview__`, dbt's mechanism to replace its default front page. The site renders GitHub's Markdown and removes raw HTML, so the page uses only tables, lists, links and emojis.
- **Descriptions:** in the `description` of each source, model, column, data test and exposure, in the YAML file that declares it. That of a data test goes next to its `name`.

#### Generation of the site

`pipeline/scripts/generate_docs_site.py <output folder>` generates the whole site. It is the only way to do so, in a PR, for the publication and on a personal computer, so that the three give the same page. It needs no network, credentials or access to production.

1. Create a temporary work folder and set dbt's variables with `check_vars`, the function the pipeline's checks already use, over the bronze fixtures. `unit_tests_enabled` is false.
2. Parse the project, and create in the scratch database an empty table per source, with its schema, name and columns. The sources are files, and dbt reads types only from the tables of its database.
3. Run `dbt run --empty` and `dbt docs generate`.
4. Add the colour of bronze to the sources tagged `bronze` in `manifest.json`.
5. Assemble one page as `dbt docs generate --static` does: the contents of `manifest.json` and `catalog.json` replace their two markers in dbt's `index.html`. If a marker does not appear exactly once, or no source is tagged `bronze`, the script fails.
6. Write `index.html`, the only file of the site, to the output folder.

#### Completeness test

`pipeline/tests/integration/test_dbt_docs_site.py` runs the script once and checks the page it writes, the same one a reader opens. It reads the two JSON documents inside the page, with no new dependency. Each failure names the field missing and the item that lacks it.

| Check | How |
|---|---|
| Descriptions | None is empty. The columns are those of the catalog, so that a column missing from the YAML fails too |
| Internal codes | No description contains the ID of a rule (`DQR13`, `TR9`, `REC5`), a design or spike (`d008`, `s022`), a task (`T088`) or an ADR (`ADR-0055`), each found by its prefix and number. The IDs of requirements are left out, since `R2` is also the name of the storage service |
| Dependency on the table's model | An extract belongs to the model whose name starts its own (D2): a model that reads `station_stock_latest` also depends on `station_stock`. An extract of a table that dbt does not build, such as `processed_objects_recent`, requires none |
| Loader | None is empty |
| Tag of its role | Each source, model and exposure has at least one of the tags of D4 |
| Telemetry | `send_anonymous_usage_stats` is false in the metadata of the manifest, the value that the page reads to load the tracking script |

Each check also runs on a copy of the page's data that breaks it, to show that it fails and names what is missing. The same file verifies on the page the other requirements that the [Test plan](#25-test-plan) assigns to an integration test of the site, such as the colours and the schemas.

`dbt_project.yml` already turns the telemetry off; its comment also states the site's reason.

A prototype of the script, run during the Plan, wrote a page with the colours, tags, loaders, column types and front page above, and no unit tests. It was checked in the page's data, not in a browser.

#### Generation in a PR

The completeness test is part of the pipeline's suite, so the `pipeline` job of `ci.yml` generates the site in every PR that its filter covers, with the read-only permission of that workflow and the locked dependencies. A site that cannot be generated fails the job, and with it `ci-passed`, the check that blocks the merge. `ci.yml` does not change.

The publishing workflow stays out of the filter, since the job does not read it: an error in that file appears in its first run after the merge, and the previous site stays online.

#### Publishing workflow

`.github/workflows/dbt-docs.yml` runs on every push to `main` and by hand (`workflow_dispatch`). Its two jobs separate what runs the project's code from what can publish (D13):

| Job | What it does | Permissions |
|---|---|---|
| `generate` | Installs the locked dependencies with `uv sync --locked`, runs `generate_docs_site.py` and uploads its output folder with `actions/upload-pages-artifact@v5` | `contents: read` |
| `publish` | Runs only `actions/deploy-pages@v5`, in the environment `github-pages` | `pages: write`, `id-token: write` |

- **Permissions:** the workflow's default is `contents: read`, and `publish` replaces it with its own two. No secret is stored or read.
- **Runs at the same time:** `concurrency` with one group per branch, `pages-${{ github.ref }}`, and `cancel-in-progress: false`, adapted from GitHub's starter workflow, which uses a single group: one publication of `main` runs at a time and is never cut short; of those waiting, only the latest runs ([GitHub's documentation](https://docs.github.com/en/actions/using-jobs/using-concurrency)). A run by hand from another branch, which cannot publish, does not replace a waiting one of `main`. **DI1**
- **Versions of the actions:** `deploy-pages` from v4 on takes the artifacts of `upload-pages-artifact` from v3 on ([deploy-pages](https://github.com/actions/deploy-pages/releases), [upload-pages-artifact](https://github.com/actions/upload-pages-artifact/releases)). GitHub does not name the pair of v5 used here, so the first publication confirms it (R18).
- **Commit of each publication:** GitHub records it in the repository's deployments, so no tag of its own is needed (ADR-0044).
- **Repairing a failed publication:** the next merge does it, or a new run started by hand from `main`. Running an old run again is not a way to repair, since it publishes the commit of that run.
- **Upgrade to dbt v2:** the workflow carries the marker `TODO(T086)` of the carried-over inputs.
- **Settings of the repository,** made by the owner before the workflow reaches `main`:
  - Settings › Pages › Source: GitHub Actions;
  - Settings › Environments › `github-pages` › Deployment branches: only `main`. It is set by hand and checked, since GitHub's documentation is not consistent on whether it is the default.

GitHub does not document that the previous site stays online when a publication fails (R19); [one public case](https://github.com/martonpaulo/batuque/issues/70) reports that it does.

#### Delivery in two PRs

The change that production runs and the site are delivered apart, so that a failure in production points to the names alone and is reverted alone:

1. **Names:** the names, the schemas, the folder of the quality models and the dependency of gold on silver. After the merge, the owner deploys the pipeline and checks the first scheduled run (D10).
2. **Site:** the descriptions, colours, tags and loaders, the front page, the script, the completeness test and the publishing workflow, with the record of the check of the first PR. Before the merge, the owner reads the site generated locally and sets the repository's settings; the merge publishes it. It needs no deployment of the pipeline: what it changes in the dbt project only documents it.

Both carry `Refs #N`, since part of R18, R19, R23 and R24 can be checked only on the published site. A last PR, of documents only, records those checks, fills Close and carries `Closes #N`. **#3**

#### Project rules for dbt

`.claude/rules/code/sql.md` gains the conventions that the Spec sets for later slices, so that a new table is documented like those of today:

- **Names:** an extract is named after its table and what part of it it holds, in `lakehouse_extracts` (D2); a bronze source is `bronze_<system>`, and its reading with no schema ends in `_schemaless` (D5, D7).
- **Structure:** each model goes to the schema of its layer, and a quality model to `quality`, in `models/silver/quality/` (D7); a model that reads an extract of a table dbt builds declares that table's model with `depends_on` (D1).
- **Documentation:** the four answers of a description, what it leaves out, and the description of each data test (D6); the tag of its role (D4) and, for a source, its loader (D8).
- **Front page:** updated in the same commit that adds or changes a layer, a colour or a schema, or moves a linked document (D9).

### 2.2 Decision summary

<!-- It logs decisions about the plan, including changes. Oldest first.
Entries follow .claude/rules/docs/decision-log.md (log only, change links).
- Applies to: anchor link(s) to the section where the decision is applied, named in one or two words.
- Decided at: the Status phase where it was decided (Plan, Steps), or `<phase> review` when decided while reviewing that phase.
- R: Requirement affected.
-->

| # | Applies to | Decision | Reason | R | Decided at |
|---|---|---|---|---|---|
| 1 | [D12](#d12-a-pr-that-leaves-the-site-incomplete-fails), [Completeness test](#completeness-test) | The completeness test also fails on an internal code in a description, following the practice of automating every check that can be mechanical | A code has a fixed format, and one that slips past a review is published | R11, R20 | Plan |
| 2 | [Out of scope](#15-out-of-scope) | The site is linked from the README, written in T010, as [ADR-0007](../decisions/0007-repository-presentation-to-externals.md) sets for what a visitor sees first | The README is the landing page of the repository; until it exists, nothing links to the site | — | Plan |
| 3 | [Delivery](#delivery-in-two-prs) | A last PR of documents only records the checks on the published site and closes the task, as CLAUDE.md › Git sets for checks in production | Those checks are possible only after the PR of the site is merged, which would otherwise close the task without them | R18, R19, R23, R24 | Plan review |

### 2.3 File layout

<!-- Every file and folder the task creates or modifies, documents included, as a tree: (new) or (modified), and its purpose or change in one line. A task that adds a component also lists its CI job in `.github/workflows/ci.yml` (recipe in `.claude/rules/code/ci.md`), and its version files, manifest and lockfile (`.claude/rules/code/dependencies.md`). -->

Each file states where it is delivered ([Delivery in two PRs](#delivery-in-two-prs)): `[1]` the PR of the names, `[2]` the PR of the site, `[P]` written during this Plan.

```text
.
├── .claude/rules/code/
│   ├── python.md                           (modified) [P]    The unit tests of scripts/ go in unit/scripts/
│   └── sql.md                              (modified) [P]    Project rules for dbt; its paths also cover the Markdown of pipeline/dbt/, for the front page
├── .github/workflows/
│   └── dbt-docs.yml                        (new)      [2]    Generates and publishes the site on every push to main and by hand
├── docs/
│   ├── architecture.md                     (modified) [2]    Deployment view: the site on GitHub Pages; Cross-cutting concepts: its lineage and its security
│   ├── lakehouse.md                        (modified) [1]    The two reads under their new names
│   └── testing-strategy.md                 (modified) [1][2] [1] the YAML of the quality models; [2] the completeness test and the folder unit/scripts/
└── pipeline/
    ├── pyproject.toml                      (modified) [1][2] [1] SQLFluff's dbt variables under their new names; [2] pytest finds the modules of scripts/
    ├── dbt/
    │   ├── dbt_project.yml                 (modified) [1][2] [1] schema per folder; [2] colours and tags per folder, the variable unit_tests_enabled, the comment on telemetry
    │   ├── macros/
    │   │   └── generate_schema_name.sql    (new)      [1]    Uses each schema as the project states it, with no prefix
    │   └── models/
    │       ├── overview.md                 (new)      [2]    The front page
    │       ├── sources.yml                 (modified) [1][2] [1] source names; [2] descriptions, tags and loaders
    │       ├── exposures.yml               (modified) [2]    Description and tag of the published file
    │       ├── silver/
    │       │   ├── silver.yml              (modified) [1][2] [1] source names, and the quality models and their unit tests move out; [2] descriptions
    │       │   ├── stg_ambici__station_status.sql   (modified) [1] Source name
    │       │   ├── stg_bicing__station_status.sql   (modified) [1] Source name
    │       │   └── quality/
    │       │       ├── quality.yml         (new)      [1][2] [1] the quality models and their unit tests, from silver.yml, with the source names; [2] descriptions
    │       │       ├── capture_volume.sql  (moved)    [1]    From silver/; source names and CTE
    │       │       └── schema_drift.sql    (moved)    [1]    From silver/; source names
    │       └── gold/
    │           ├── gold.yml                (modified) [1][2] [1] source name, and station_stock as an input of the unit tests; [2] descriptions
    │           └── latest_station_count.sql (modified) [1]   Source name, CTE and the dependency on station_stock
    ├── scripts/
    │   ├── check-pipeline.sh               (modified) [2]    mypy also checks generate_docs_site.py
    │   ├── dbt_check_vars.py               (modified) [1]    Constants, variables and files of the two extracts
    │   └── generate_docs_site.py           (new)      [2]    Generates the whole site into a folder
    ├── src/bikesharing/shell/
    │   ├── delta.py                        (modified) [1]    The two functions that read the extracts, and their constants
    │   ├── duckdb_session.py               (modified) [1]    The reads of dbt's tables name their schema
    │   └── run.py                          (modified) [1]    Fields of the run's inputs, temporary files and dbt variables; a comment on _VOLUME_WINDOW: the description of processed_objects_recent states its days, so both change together
    └── tests/
        ├── integration/
        │   ├── test_dbt_docs_site.py       (new)      [2]    The completeness test, and the other checks of the page
        │   ├── test_dbt_runner.py          (modified) [1]    Constants, variables and files of the two extracts
        │   ├── test_delta.py               (modified) [1]    Functions, files and test names of the two extracts
        │   └── test_duckdb_session.py      (modified) [1]    Tables created in their schema; file of the extract
        └── unit/scripts/
            ├── __init__.py                 (new)      [2]    Package of the tests, as in every test folder
            └── test_generate_docs_site.py  (new)      [2]    The colour of bronze and the assembly of the page
```

### 2.4 Components

<!-- Optional. One subsection per component. The contract is exact, in the component's own language, never pseudocode. -->

#### `generate_docs_site.py`

- **Responsibility:** generate the whole site as one self-contained page, from the dbt project and the bronze fixtures ([Generation of the site](#generation-of-the-site)).
- **Location:** `pipeline/scripts/generate_docs_site.py`
- **Contract:** run from `pipeline/`:

```bash
uv run python scripts/generate_docs_site.py <output folder>
```

- **Output:** `<output folder>/index.html`, and no other file. The folder is created if it does not exist, and an earlier `index.html` is replaced.
- **Side effects:** none outside the output folder: dbt's database, artefacts and logs go to the temporary work folder, which is deleted at the end.
- **Environment:** it sets by itself the variables that dbt's profile reads, so the caller sets none.
- **Exit code:** 0 when the page is written. Otherwise it is not 0, the cause goes to stderr and no page is written: a dbt command fails, a marker of dbt's `index.html` does not appear exactly once, or no source is tagged `bronze`.
- **Functions:** steps 4 and 5 are pure functions, so that their failures are tested without running dbt:

```python
def colour_bronze(manifest: dict[str, Any]) -> dict[str, Any]:
    """Return the manifest with bronze's colour on each source tagged ``bronze``.

    Raises ``ValueError`` if no source has the tag.
    """


def assemble_page(
    template: str, manifest: dict[str, Any], catalog: dict[str, Any]
) -> str:
    """Return dbt's page with the two documents in place of their markers.

    Raises ``ValueError`` if a marker does not appear exactly once.
    """
```

#### `generate_schema_name`

- **Responsibility:** give each model the schema that the project states for it ([Schemas and folders](#schemas-and-folders)).
- **Location:** `pipeline/dbt/macros/generate_schema_name.sql`
- **Contract:** dbt calls it by its name for each model, with the signature that dbt sets:

```sql
{% macro generate_schema_name(custom_schema_name, node) -%}
    {%- if custom_schema_name is none -%}
        {{ target.schema }}
    {%- else -%}
        {{ custom_schema_name | trim }}
    {%- endif -%}
{%- endmacro %}
```

### 2.5 Test plan

<!-- Optional. Every requirement has at least one verification method (IADT: Inspection, Analysis, Demonstration, Test). Test is the default, at the lowest level that can verify the requirement. Another method only when no test can: Inspection for configuration or documents, Analysis for production data or measurements, Demonstration for behaviour observed end to end, such as a third-party service. -->

| R | Method | What is verified | Level |
|---|---|---|---|
| R1 | Test | In the page's data, `latest_station_count` depends on `station_stock` and on `station_stock_latest` | integration |
| R2 | Inspection | A search for each former name outside the closed designs and spikes finds only the uses that D2, D5 and D7 keep | — |
| R3 | Inspection | The six sections of the front page, in order, against D3 and D9; each link opens its document in `main` | — |
| R4 | Inspection | The word count of the front page, and its text against what D9 leaves out | — |
| R5 | Test, Demonstration | In the page's data, each node has the colour and the tags of its role; in the site generated locally, the graph shows the colours and its filters select by tag | integration; — |
| R6 | Test | In the page's data, `unit_tests` is empty; dbt lists the disabled ones under `disabled`, which the page does not read | integration |
| R7 | Inspection | In the PR's run, `dbt test` reports as many unit tests as the YAML files declare | — |
| R8 | Test | `colour_bronze` fails with no source tagged `bronze`, and `assemble_page` with a marker missing or repeated | unit |
| R9 | Inspection | Each description of a source, model and exposure against the four answers of D6 | — |
| R10 | Inspection | Each description of a data test: what it checks and what happens when it fails, against its severity | — |
| R11 | Test, Inspection | No description in the page's data holds an internal code; none names an internal part, a calculation or a document of the repository | integration; — |
| R12 | Test | In the page's data, each source and model has the schema of D7, and the quality models are in `silver/quality/` | integration |
| R13 | Test | In the page's data, every column of every source has a type, and each source the loader of D8 | integration |
| R14 | Inspection | The YAML files add no contract, constraint or data test where D8 leaves none | — |
| R15 | Test, Analysis | The existing integration tests of whole batches pass; the first scheduled run in production after the deployment succeeds, evaluates the same rules as the runs before it and publishes the file | integration; — |
| R16 | Test, Inspection | The whole suite passes; the diff of the existing tests changes only names, the schemas of the tables created by hand and the input `station_stock` | unit, integration; — |
| R17 | Test, Inspection | The completeness test runs the script, so a failed generation fails the suite; in `ci.yml`, the `pipeline` job runs the suite, `ci-passed` depends on it, and no job publishes | integration; — |
| R18 | Demonstration | The merge of the second PR publishes the site, and so does a run started by hand from `main` | — |
| R19 | Demonstration | The rejected run of R23 ends as failed, and the site stays online as it was | — |
| R20 | Test | Each check of the completeness test passes on the page and, on a copy of its data with one item missing, an internal code or the telemetry on, fails naming the field and where | integration |
| R21 | Inspection | In `ci.yml` and `dbt-docs.yml`, the jobs that generate the site have only `contents: read` and install with `uv sync --locked` | — |
| R22 | Inspection | In `dbt-docs.yml`, the only step of `publish` is `actions/deploy-pages` | — |
| R23 | Inspection, Demonstration | The environment `github-pages` accepts only `main`; with the workflow in `main`, a run started by hand from another branch is rejected in `publish` | — |
| R24 | Test, Demonstration | The telemetry is off in the page's data; the browser's network panel shows no request of the published site to a third party's tracker | integration; — |
| R25 | Inspection | `dbt-docs.yml` is the only workflow that publishes, uses no secret and generates the site with the script, whose only input is the fixtures | — |

R19 is shown with a publication that GitHub rejects. One that fails inside GitHub cannot be caused on purpose, so that case rests on one public report ([Publishing workflow](#publishing-workflow)).

### 2.6 What does not change

<!-- Optional. Code or documents that must not be modified. Out of scope limits the what; this section limits the how. -->

- **Names that stay:** those that D2, D5 and D7 keep, among them the lakehouse tables, the dbt models, the published file and the keys `ambici` and `bicing` of the dbt variables.
- **Signatures and queries:** the two functions renamed in `delta.py` keep their parameters, the columns they return and the range they read; the SQL of the models changes only in names and in the `depends_on` comment.
- **Rules in production:** the arguments, severity and thresholds of the data tests, except the source names that `DQR13` takes.
- **Contracts and monitoring:** `contracts/` and `monitoring/`, since no event or series that an alert reads changes (D10).
- **CI:** `.github/workflows/ci.yml` ([Generation in a PR](#generation-in-a-pr)).
- **Closed documents:** the closed designs and spikes, and the ADRs in force.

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

None.

Steps 1–7 are the first PR, the names; the rest are the second, the site ([Delivery in two PRs](#delivery-in-two-prs)). A rename reaches every use of a name in one commit, so that the checks pass in each, even when it touches more than three files.

### Step 1 — Rename the functions that read the extracts

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `refactor: d015.s1 name the extract functions after their tables`
- **R:** R2, R15, R16
- **Model:** sonnet · medium
- **Review:** no

#### Scope

The Python names of the two extracts, with the same parameters, columns and range read. The dbt variables and the temporary files keep their names until Step 2.

- `pipeline/src/bikesharing/shell/delta.py`: `capture_history` becomes `processed_objects_recent` and `latest_captures` becomes `station_stock_latest`; their constants become `_PROCESSED_OBJECTS_RECENT_COLUMNS` and `_STATION_STOCK_LATEST_COLUMNS`.
- `pipeline/src/bikesharing/shell/run.py`: the imports, the calls and the two fields of the run's inputs; a comment on `_VOLUME_WINDOW`.
- `pipeline/tests/integration/test_delta.py`: the imports, the calls, the names of the tests and their files.
- `docs/lakehouse.md`: the two reads.

Covered by the existing tests of `test_delta.py` and `test_run.py`, with no expected result changed.

#### Reads

- [Names of the extracts and sources](#names-of-the-extracts-and-sources): the new name in each place.
- `delta.py`, lines 204–240, 467–507 and 658–690: the constants and the two functions, with their docstrings.
- `run.py`, lines 75–115, 415–425, 500–510, 612–630, 862–882 and 955–965: every use of the names, and `_VOLUME_WINDOW`.
- `docs/lakehouse.md`, lines 50–75: the reads of the two tables.

#### Do

1. Update `test_delta.py` to the new names and run it: it fails on the import.
2. Rename the functions, the constants and the comments that name them in `delta.py`.
3. Rename the imports, the calls, the two fields and the local names taken from them in `run.py`. Leave the keys `capture_history_file` and `latest_captures_file` and the two `.parquet` file names as they are.
4. Extend the comment on `_VOLUME_WINDOW`: the description of `processed_objects_recent` in dbt's sources states these days, so both change together.
5. Update the two names in `docs/lakehouse.md`.

#### Check

- `bash pipeline/scripts/check-pipeline.sh` passes.
- `grep -rnE "capture_history|latest_captures" pipeline/src docs/lakehouse.md` finds only the two variable keys and the two file names in `run.py`.

### Step 2 — Rename the extracts in dbt

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `refactor: d015.s2 name the lakehouse extracts after their tables in dbt`
- **R:** R2, R15, R16
- **Model:** sonnet · medium
- **Review:** no

#### Scope

The dbt source `lakehouse_extracts` with its tables `processed_objects_recent` and `station_stock_latest`, and the variables and temporary files that feed them.

- `pipeline/dbt/models/sources.yml`: the source, its two tables and the variables they read. The descriptions change in Step 9.
- `pipeline/dbt/models/silver/capture_volume.sql`, `pipeline/dbt/models/gold/latest_station_count.sql`: the source and the CTE that reads it.
- `pipeline/dbt/models/silver/silver.yml`, `pipeline/dbt/models/gold/gold.yml`: the inputs of the unit tests.
- `pipeline/src/bikesharing/shell/run.py`: the keys of the variables and the file names.
- `pipeline/scripts/dbt_check_vars.py`, `pipeline/pyproject.toml`: the variables, the files and the constants.
- `pipeline/tests/integration/test_dbt_runner.py`, `pipeline/tests/integration/test_duckdb_session.py`: the constants, the variables and the files.

Covered by the existing dbt unit tests and by `test_dbt_runner.py` and `test_run.py`, with no expected result changed.

#### Reads

- [Names of the extracts and sources](#names-of-the-extracts-and-sources): the new name in each place.
- `sources.yml`, lines 91–128: the source and its two tables.
- `capture_volume.sql` and `latest_station_count.sql`, whole: the CTEs and where they are used.

#### Do

1. Rename the source, the tables and their variables in `sources.yml`.
2. Rename the source and the CTE in the two models; a CTE takes the name of its extract.
3. Update the `input:` of the unit tests in `silver.yml` (four) and `gold.yml` (two).
4. Rename the two variable keys and the two file names in `run.py`.
5. Rename the variables, files and constants in `dbt_check_vars.py` and `pyproject.toml`.
6. Rename the same in `test_dbt_runner.py` and `test_duckdb_session.py`.

#### Check

- `bash pipeline/scripts/check-pipeline.sh` passes.
- `grep -rniE "capture_history|latest_captures|'lakehouse'" pipeline/src pipeline/dbt/models pipeline/scripts pipeline/tests pipeline/pyproject.toml` finds nothing.

### Step 3 — Rename the bronze sources

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `refactor: d015.s3 name the bronze sources after their layer`
- **R:** R2, R12, R16
- **Model:** sonnet · medium
- **Review:** no

#### Scope

The sources `bronze_ambici` and `bronze_bicing`, each with `station_status` and `station_status_schemaless`.

- `pipeline/dbt/models/sources.yml`: the two sources and their schemaless tables.
- `pipeline/dbt/models/silver/stg_ambici__station_status.sql`, `stg_bicing__station_status.sql`, `capture_volume.sql`, `schema_drift.sql`: the sources they read.
- `pipeline/dbt/models/silver/silver.yml`: the arguments of `DQR13` and the inputs of the unit tests.

The keys `ambici` and `bicing` of the dbt variables, the values of the column `system` and the names of the staging models stay. Covered by the existing dbt unit tests and by `test_dbt_runner.py`, with no expected result changed.

#### Reads

- [D5](#d5-the-bronze-sources-read-with-no-schema-are-named-station_status_schemaless) and [D7](#d7-schemas-and-source-names-state-the-layer): the names, and what keeps its own.
- `sources.yml`, lines 1–90: the two sources and the variables that stay.
- `silver.yml`, lines 55–72: the arguments of `DQR13`.

#### Do

1. Rename the two sources and their `station_status_raw` tables in `sources.yml`.
2. Update every `source()` in the four models.
3. Update the arguments of `DQR13` and every `input: source(...)` in `silver.yml`.

#### Check

- `bash pipeline/scripts/check-pipeline.sh` passes.
- `grep -rnE "source\('(ambici|bicing)'|station_status_raw" pipeline/dbt/models pipeline/src pipeline/tests pipeline/scripts` finds nothing.

### Step 4 — Move the quality models to their folder

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `refactor: d015.s4 move the quality models to their own folder`
- **R:** R12, R15, R16
- **Model:** sonnet · medium
- **Review:** no

#### Scope

`capture_volume` and `schema_drift` in `models/silver/quality/`, still selected by `--select silver`.

- `pipeline/dbt/models/silver/quality/capture_volume.sql`, `schema_drift.sql`: moved from `silver/`, with no change.
- `pipeline/dbt/models/silver/quality/quality.yml` (new): the entries of both models and of their seven unit tests, moved with no change.
- `pipeline/dbt/models/silver/silver.yml`: without those entries.
- `docs/testing-strategy.md`: the SQL in dbt section names `silver/quality/quality.yml` as a layer's YAML split by folder.

Covered by `test_dbt_runner.py`, which lists the nodes that each selection runs.

#### Reads

- [Schemas and folders](#schemas-and-folders): why the folder is inside `silver/`.
- `silver.yml`, lines 1–3, 139–206 and 469 to the end: the entries that move, with the comments above each unit test.
- `docs/testing-strategy.md`, line 30: where the dbt tests live.

#### Do

1. Move the two SQL files to `silver/quality/` with `mv`.
2. Write `quality.yml` with the two models and their seven unit tests, each with its comments.
3. Remove those entries from `silver.yml`.
4. Update the line of `docs/testing-strategy.md`.

#### Check

- `bash pipeline/scripts/check-pipeline.sh` passes, and its dbt unit tests report `PASS=16`.

### Step 5 — Give each model the schema of its layer

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `refactor: d015.s5 build each model in the schema of its layer`
- **R:** R12, R15, R16
- **Model:** sonnet · medium
- **Review:** no

#### Scope

The schemas `silver`, `quality` and `gold` in the run's scratch database, and the shell's reads of them.

- `pipeline/dbt/macros/generate_schema_name.sql` (new): the macro of [Components](#generate_schema_name).
- `pipeline/dbt/dbt_project.yml`: `+schema` by folder.
- `pipeline/src/bikesharing/shell/duckdb_session.py`: the six reads of dbt's tables name the schema.
- `pipeline/tests/integration/test_duckdb_session.py`: the five tables created by hand, in their schema.

Covered by `test_duckdb_session.py` and by the whole batches of `test_run.py`, with no expected result changed.

#### Reads

- [Schemas and folders](#schemas-and-folders) and [`generate_schema_name`](#generate_schema_name): the schemas and the exact macro.
- `duckdb_session.py`, lines 213–345: the six reads.
- `test_duckdb_session.py`, lines 186–295: the tables created by hand.

#### Do

1. Update `test_duckdb_session.py`: each test creates the schema and its table in it (`silver.station_stock`, `quality.capture_volume`, `quality.schema_drift`, `gold.latest_station_count`). Run it: it fails because the table is not found.
2. Name the schema in the six reads of `duckdb_session.py`: `station_stock` (two), `capture_volume` (two), `schema_drift` and `latest_station_count`.
3. Write the macro, with a comment that states why it overrides dbt's: dbt would prefix the schema with the default one.
4. Set `+schema: silver` in `silver`, `+schema: quality` in `silver.quality` and `+schema: gold` in `gold`, in `dbt_project.yml`.

#### Check

- `bash pipeline/scripts/check-pipeline.sh` passes.

### Step 6 — Declare that gold depends on silver

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d015.s6 join gold to silver in the lineage graph`
- **R:** R1, R2, R16
- **Model:** sonnet · medium
- **Review:** code

#### Scope

The dependency of `latest_station_count` on `station_stock`, which its SQL does not read.

- `pipeline/dbt/models/gold/latest_station_count.sql`: the `depends_on` comment and its reason.
- `pipeline/dbt/models/gold/gold.yml`: the input `ref('station_stock')`, with no rows, in the two unit tests.

Covered by the two unit tests of the model and by `test_run.py`; Step 13 tests the dependency in the page's data. The review covers Steps 1–6.

#### Reads

- [Dependency of gold on silver](#dependency-of-gold-on-silver): the exact line and the reason to state.
- `latest_station_count.sql`, lines 1–12: the comment that opens the model.
- `gold.yml`, from line 35: the two unit tests.

#### Do

1. Add `-- depends_on: {{ ref('station_stock') }}` at the start of the model, with the comment that states why.
2. Add `- input: ref('station_stock')` with `rows: []` to the two unit tests.

#### Check

- `bash pipeline/scripts/check-pipeline.sh` passes, and its dbt unit tests report `PASS=16`.
- `git diff origin/main -- pipeline/tests` shows only names, schemas and file names changed, and no expected result (R16).
- `grep -rniE "capture_history|latest_captures|station_status_raw|source\('(ambici|bicing|lakehouse)'" pipeline docs .claude monitoring contracts --exclude-dir=.venv --exclude-dir=target --exclude-dir=designs --exclude-dir=spikes` finds nothing (R2).

### Step 7 — Deploy the names and check the first scheduled run

- **Status:** ✅ done
- **Who:** Owner
- **Commit:** `docs: d015.s7 record the first production run with the new names`
- **R:** R15
- **Model:** sonnet · medium
- **Review:** no
- **Records:** the run's ID, code version and end instant, its outcome, the rules it evaluated with their severity, the same of the last scheduled run before the deployment, and the instant of the published file.

#### Scope

The first PR merged and in production. `docs/designs/d015-dbt-docs-site.md`: the record in 4.1 Implemented, committed on the branch of the second PR.

#### Reads

- [D10](#d10-what-the-pipeline-does-stays-the-same-shown-by-its-tests-and-by-one-production-run): what must not change, and its two exceptions.
- [Delivery in two PRs](#delivery-in-two-prs): what each PR carries.

#### Do

1. Open the first PR, `refactor: name dbt's sources, extracts and schemas after their layer (T088)`, with `Refs #N`, and wait for its checks.
2. Merge it by rebase and update the local `main`.
3. Deploy with `bash pipeline/scripts/deploy.sh` from `main`. Its smoke test is one run, which does not count as the scheduled one.
4. After the next scheduled run, open Grafana › Explore and run on the logs, over a range that holds that run and the last one before the deployment:

   ```text
   {service_name="pipeline"} | event=~"run_finished|batch_failed|rule_checked|file_built|page_deployed"
   ```

5. Create the branch `t088-dbt-docs` again from `main`, and give Claude the events of both runs, to write the record.

#### Check

- `run_finished` of the scheduled run has the new version and the same `outcome` as the run before the deployment, a success, and there is no `batch_failed`.
- `rule_checked` names the same rules in both runs, DQR1, DQR11, DQR12 and DQR13, each with the same `rule_severity`.
- `file_built` and `page_deployed` are present.

If the run fails, the first PR is reverted with another PR and deployed; the second PR waits.

### Step 8 — Set the colours, tags and loaders

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d015.s8 colour and tag the nodes of the lineage graph`
- **R:** R5, R6, R7, R13, R14
- **Model:** sonnet · medium
- **Review:** no

#### Scope

What dbt's configuration sets for each node of the graph. Bronze's colour comes in Step 12.

- `pipeline/dbt/dbt_project.yml`: colour and tags by folder, `unit_tests: +enabled` with the variable `unit_tests_enabled`, true by default, and the comment on telemetry.
- `pipeline/dbt/models/sources.yml`: the tag and the loader of the three sources.
- `pipeline/dbt/models/exposures.yml`: the tag of the published file.

Step 13 tests the result in the page's data.

#### Reads

- [Colours, tags and fields of the nodes](#colours-tags-and-fields-of-the-nodes): each value and where it is set.
- [D8](#d8-a-field-is-filled-in-only-when-it-tells-the-reader-something-true-and-useful): the fields that stay empty.

#### Do

1. Add `+docs: {node_color: ...}` and `+tags` to `silver`, `silver.quality` and `gold` in `dbt_project.yml`.
2. Add the variable and `unit_tests: +enabled`, with a comment that states why: the site hides the unit tests, which dbt would draw as tables, and CI runs them.
3. Extend the comment on telemetry: with it on, the site would load a third party's tracking script.
4. Add `loader` and `config: {tags: [...]}` to each source, and the tag to the exposure.

#### Check

- `bash pipeline/scripts/check-pipeline.sh` passes, and its dbt unit tests report `PASS=16`.
- The diff adds no contract, constraint or data test to the sources and models that the table of D8 leaves without them (R14).

### Step 9 — Describe the sources, gold and the published file

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `docs: d015.s9 describe the sources, gold and the published file for the site`
- **R:** R9, R11
- **Model:** opus · medium
- **Review:** no

#### Scope

Every description of three files, tables and columns alike, for a reader who does not know the project.

- `pipeline/dbt/models/sources.yml`: the three sources and their six tables. That of `processed_objects_recent` states 7 days, not 24 h, and that of `station_stock_latest` explains the step through the lakehouse.
- `pipeline/dbt/models/gold/gold.yml`: `latest_station_count`.
- `pipeline/dbt/models/exposures.yml`: the published file.

The descriptions of the unit tests do not change, since the site hides them.

#### Reads

- [D6](#d6-every-description-states-what-a-row-is-what-it-is-for-and-where-it-ends-up): the four answers, what a description leaves out, and the example.
- `.claude/rules/code/sql.md` › Site documentation: the same as a rule.
- `docs/lakehouse.md`, the entries of `station_stock` and `processed_objects`: what the two extracts come from.

#### Do

1. Rewrite the descriptions of `sources.yml`: each table answers D6 in order, and no column names a rule or an internal part.
2. Rewrite those of `gold.yml`.
3. Rewrite that of `exposures.yml`.

#### Check

- `bash pipeline/scripts/check-pipeline.sh` passes.
- `grep -nE "(TR|DQR|REC)[0-9]|ADR-[0-9]|[ds]0[0-9]{2}|shell|core" pipeline/dbt/models/sources.yml pipeline/dbt/models/exposures.yml pipeline/dbt/models/gold/gold.yml` finds only comments and the unit tests.
- Each description of a source, model and exposure, read one by one, gives the answers of D6 in its order (R9), and none, columns included, says how a table is calculated or links to a document of the repository (R11).

### Step 10 — Describe silver, the quality models and the data tests

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `docs: d015.s10 describe silver, its quality models and data tests for the site`
- **R:** R9, R10, R11
- **Model:** opus · medium
- **Review:** no

#### Scope

Every description of two files, with those of the four data tests, which are new.

- `pipeline/dbt/models/silver/silver.yml`: the two staging models, `station_stock`, their columns, `DQR1` and `DQR13`.
- `pipeline/dbt/models/silver/quality/quality.yml`: `capture_volume` and `schema_drift`, their columns, `DQR12` and `DQR11`.

Two descriptions of `capture_volume` are wrong today and follow its SQL: `captures_in_window` counts the captures of 7 days, not 24 h, and `status` is `drop` below 95% of the median, not 90%.

#### Reads

- [D6](#d6-every-description-states-what-a-row-is-what-it-is-for-and-where-it-ends-up): as in Step 9, and the example for `station_stock`.
- `docs/data-quality.md`, rows DQR1, DQR11, DQR12 and DQR13: what each rule checks and its severity.
- `docs/data-quality.md`, the paragraphs on severity before the rules: what happens when a rule of each severity fails.
- `capture_volume.sql`, lines 70–105: the window and the thresholds.

#### Do

1. Rewrite the descriptions of `silver.yml`. The two staging models share the columns of one YAML anchor, so a column's text is true for both systems.
2. Add a `description` next to the `name` of `DQR1` and `DQR13`: what it checks, and that a failure stops the batch, which is neither saved nor published.
3. Rewrite the descriptions of `quality.yml`, with the two corrections.
4. Add those of `DQR11` and `DQR12`: what it checks, and that a failure is logged as a warning and the data is published.

#### Check

- `bash pipeline/scripts/check-pipeline.sh` passes.
- `grep -nE "(TR|DQR|REC)[0-9]|ADR-[0-9]|[ds]0[0-9]{2}|shell|core" pipeline/dbt/models/silver/silver.yml pipeline/dbt/models/silver/quality/quality.yml` finds only comments, the `name` of the data tests and the unit tests.
- Each description of a model, read one by one, gives the answers of D6 in its order (R9), and none, columns included, says how a table is calculated or links to a document of the repository (R11).
- Each description of a data test says what it checks and what happens when it fails, as its `severity` sets (R10).

### Step 11 — Write the front page

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `docs: d015.s11 write the front page of the dbt docs site`
- **R:** R3, R4
- **Model:** opus · medium
- **Review:** no

#### Scope

- `pipeline/dbt/models/overview.md` (new): the six sections of D9, in a docs block named `__overview__`.

#### Reads

- [D3](#d3-the-front-page-is-a-guide-to-reading-the-site) and [D9](#d9-the-front-page-goes-from-the-general-to-the-detail-in-six-short-sections): the content, order and form of each section, and what it leaves out.
- [D4](#d4-colours-and-tags-tell-the-layers-and-the-quality-checks-apart) and [D7](#d7-schemas-and-source-names-state-the-layer): the colours of the legend and the schemas of the Database view.
- [Texts of the site](#texts-of-the-site): what the site renders.

#### Do

1. Write the page between `{% docs __overview__ %}` and `{% enddocs %}`, with no raw HTML. Its links are absolute, to `https://github.com/markciano/bikesharing` and its documents under `/blob/main/docs/`.

#### Check

- `bash pipeline/scripts/check-pipeline.sh` passes.
- `wc -w pipeline/dbt/models/overview.md` gives between 350 and 450 words.
- The six sections are in the order of D9, each with the content that D3 and D9 set for it, and the five links name documents that exist in `docs/`, or the repository (R3).
- The page gives no figures, does not list every table and does not mention the fields that D8 leaves empty (R4).

### Step 12 — Colour bronze and assemble the page

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d015.s12 colour bronze and assemble the dbt docs page`
- **R:** R8
- **Model:** sonnet · medium
- **Review:** no

#### Scope

The two pure functions of the script, with their tests, and the configuration that lets the checks reach them. It touches five files, since the tests cannot import the script without that configuration.

- `pipeline/scripts/generate_docs_site.py` (new): `colour_bronze` and `assemble_page`.
- `pipeline/tests/unit/scripts/__init__.py` (new), `pipeline/tests/unit/scripts/test_generate_docs_site.py` (new): the tests of R8.
- `pipeline/pyproject.toml`: pytest's `pythonpath` with `scripts`.
- `pipeline/scripts/check-pipeline.sh`: mypy also checks the script.

#### Reads

- [`generate_docs_site.py`](#generate_docs_sitepy): the signatures and the errors.
- [Generation of the site](#generation-of-the-site), steps 4 and 5: what each function does.
- `pipeline/.venv/lib/python3.14/site-packages/dbt/task/docs/generate.py`, lines 320–338: how dbt assembles its own static page. The markers are `"MANIFEST.JSON INLINE DATA"` and `"CATALOG.JSON INLINE DATA"`, replaced with their quotes.

#### Do

1. Set `pythonpath = ["scripts"]` in `[tool.pytest.ini_options]`, with a comment that states why.
2. Write the tests and run them: they fail on the import.
   - `colour_bronze` gives `#b08d57` to each source tagged `bronze`, leaves the other sources as they were, and raises `ValueError` with none tagged.
   - `assemble_page` puts each document in place of its marker, and raises `ValueError` with a marker missing and with one repeated.
3. Write the two functions. The colour goes in `docs.node_color` of the source, where the site reads it for every node.
4. Add `scripts/generate_docs_site.py` to mypy's command in `check-pipeline.sh`.

#### Check

- `bash pipeline/scripts/check-pipeline.sh` passes.

### Step 13 — Generate the whole site

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d015.s13 generate the dbt docs site with one script`
- **R:** R1, R5, R6, R12, R13, R17
- **Model:** opus · medium
- **Review:** no

#### Scope

The script that writes the site, and the tests of what the page shows.

- `pipeline/scripts/generate_docs_site.py`: the command, steps 1–3 and 6 of the generation.
- `pipeline/tests/integration/test_dbt_docs_site.py` (new): a module-scoped fixture that runs the script once and reads the manifest and the catalog inside the page, and one test for each of R1, R5, R6, R12 and R13.

#### Reads

- [Generation of the site](#generation-of-the-site) and [`generate_docs_site.py`](#generate_docs_sitepy): the steps and the contract.
- `pipeline/scripts/dbt_check_vars.py`, `check_vars`: the variables that the script reuses.
- `pipeline/scripts/check-pipeline.sh`, lines 10–19: the variables that dbt's profile reads.
- [D4](#d4-colours-and-tags-tell-the-layers-and-the-quality-checks-apart), [D7](#d7-schemas-and-source-names-state-the-layer) and [D8](#d8-a-field-is-filled-in-only-when-it-tells-the-reader-something-true-and-useful): the values that the tests expect.

#### Do

1. Write the fixture, with a comment that states why it is not function-scoped: it runs dbt, and the tests only read its result.
2. Write the five tests, each with its `Verifies d015 R<n>` comment, and run them: they fail because the script has no command.
3. Write the command. The empty table of each source takes its schema, name and reading expression from the parsed manifest, so that a new source needs no change here.
4. Run the script on a folder of the scratchpad and check that `index.html` is its only file.

#### Check

- `bash pipeline/scripts/check-pipeline.sh` passes.
- The script, run with an output folder that does not exist, ends with 0 and writes only `index.html`.

### Step 14 — Fail on an incomplete site

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `test: d015.s14 fail when the dbt docs site is incomplete`
- **R:** R11, R20, R24
- **Model:** opus · medium
- **Review:** code

#### Scope

The completeness test: the six checks of the table, each run on the page and on a copy of its data that breaks it.

- `pipeline/tests/integration/test_dbt_docs_site.py`: the checks and their tests.
- `docs/testing-strategy.md`: the completeness test in the SQL in dbt section, and the folder `unit/scripts/` in the Python one.

The review covers Steps 8–14.

#### Reads

- [Completeness test](#completeness-test): each check and how it is done.
- [D12](#d12-a-pr-that-leaves-the-site-incomplete-fails): what each one protects.
- `docs/testing-strategy.md`, lines 17–31: the two sections that change.

#### Do

1. Write, for each check, the test on a copy of the data that breaks it: it expects a message that names the field missing and the item. Run them: they fail.
2. Write each check as a function that takes the manifest and the catalog and returns its messages.
3. Write the test of each check on the page, which expects no message. If one fails, fix the YAML file, which then joins the commit.
4. Update the two sections of `docs/testing-strategy.md`.

#### Check

- `bash pipeline/scripts/check-pipeline.sh` passes.

### Step 15 — Read the site generated locally

- **Status:** ✅ done
- **Who:** Owner
- **Commit:** —
- **R:** R3, R5, R9, R10
- **Model:** sonnet · medium
- **Review:** no

#### Scope

The owner's approval of the site before it is public ([Done when](#14-done-when)). It changes no file; a text to correct goes back to the step that wrote it, as one more commit.

#### Reads

- [D9](#d9-the-front-page-goes-from-the-general-to-the-detail-in-six-short-sections): what the first two sections must make clear.
- [D4](#d4-colours-and-tags-tell-the-layers-and-the-quality-checks-apart): the colours and the tags.

#### Do

1. Run `uv run --directory pipeline python scripts/generate_docs_site.py /tmp/bikesharing-docs`.
2. Open `/tmp/bikesharing-docs/index.html` in Chrome.
3. Read the front page, then open the graph and filter it by each tag.
4. Open the page of one source, `station_stock`, one quality model, one data test and the published file.

#### Check

- The first two sections show what the project does and how its data flows, and the front page is enough to follow the graph and the menus.
- The graph shows the colours of D4, one path from bronze to the published file and no unit test, and each tag selects its nodes.
- Each description read is clear without knowing the project.

### Step 16 — Write the publishing workflow

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `ci: d015.s16 publish the dbt docs site on GitHub Pages`
- **R:** R17, R18, R19, R21, R22, R25
- **Model:** opus · medium
- **Review:** code and security

#### Scope

- `.github/workflows/dbt-docs.yml` (new): the jobs `generate` and `publish`.
- `docs/architecture.md`: in Deployment view, the site on GitHub Pages; in Cross-cutting concepts, the site in Lineage, and an item for its security.

#### Reads

- [Publishing workflow](#publishing-workflow): the jobs, permissions, concurrency and versions.
- `.github/workflows/ci.yml`, lines 1–12, 80–95 and 123 to the end: the permissions, how the `pipeline` job installs uv and the dependencies, and `ci-passed`; the same versions of the actions are used.
- `docs/architecture.md`, lines 176–207: the two sections.
- [D13](#d13-security-threats-of-the-site): the controls that the security item summarises.

#### Do

1. Write the workflow, with `timeout-minutes: 10` in both jobs, comments that state why the jobs are separate and why a publication is never cancelled, and the marker `TODO(T086)`.
2. Update the two sections of `docs/architecture.md`, with their links to ADR-0055 and to this design.

#### Check

- `generate` has only `contents: read` and installs with `uv sync --locked`; the only step of `publish` is `actions/deploy-pages@v5`, with `pages: write` and `id-token: write`; the file names no secret.
- `grep -rn "deploy-pages" .github/workflows` finds only `dbt-docs.yml`.
- In `ci.yml`, the `pipeline` job has only `contents: read`, installs with `uv sync --locked` and runs the suite, and `ci-passed` depends on it (R17, R21).

### Step 17 — Publish the site and check it online

- **Status:** ✅ done
- **Who:** Owner
- **Commit:** `docs: d015.s17 record the checks on the published site`
- **R:** R3, R7, R18, R19, R23, R24
- **Model:** sonnet · medium
- **Review:** no
- **Records:** the site's address; the links to the runs of the merge, of the run by hand and of the rejected one, each with its result; and what the network panel showed.

#### Scope

The second PR merged, the site online and its checks recorded. `docs/designs/d015-dbt-docs-site.md`: the record in 4.1 Implemented, in the last PR, with the rest of Close.

#### Reads

- [Publishing workflow](#publishing-workflow): the settings of the repository and how a publication is repaired.
- [Delivery in two PRs](#delivery-in-two-prs): what the last PR carries.

#### Do

1. In the repository, set Settings › Pages › Source to GitHub Actions.
2. In Settings › Environments › `github-pages`, creating it if it does not exist, set Deployment branches to selected branches, with only `main`.
3. Open the second PR, `feat: publish the pipeline's dbt docs on GitHub Pages (T088)`, with `Refs #N`, and wait for its checks. In the log of its `pipeline` job, check that dbt's unit tests report `PASS=16`, then merge it by rebase.
4. Open the run of `dbt-docs.yml` that the merge starts and, when it ends, the site's address.
5. Start the workflow by hand from `main`.
6. Create the branch `t088-dbt-docs` again from `main`, push it and start the workflow by hand from it.
7. Open the site again, with Chrome's network panel open, and visit the front page, the graph and one model. Open the five links of the front page.
8. Give Claude the links and results, to write the record.

#### Check

- The PR's run reports `PASS=16`, as many unit tests as the YAML files declare, with the variable that hides them from the site already in the project (R7).
- The runs of Do 4 and Do 5 end as successful and the site shows the front page (R18).
- The run of Do 6 ends as failed in `publish`, rejected by the environment's rule, and the site stays online as it was (R19, R23).
- The network panel shows no request to a third party's tracker (R24), and each link opens its document in `main` (R3).

## 4. Close

<!-- The record of what the task delivered, for whoever opens this design later. -->

### 4.1 Implemented

<!-- Component — what was delivered; tests passing. In a document-only task: Deliverable — what it holds. A parent also names the children's issues created at its close; this block is not updated as they progress, since their state lives in their issues and their own working documents. The results of steps with Records are written here by those steps, when they run. -->

- Pipeline (dbt and Python) — the extracts, sources, quality models and schemas carry the name of their layer, and gold declares its dependency on silver; the nodes have colours, tags, loaders and descriptions; the front page `overview.md` guides the reader. Production behaviour is unchanged (first scheduled run below).
- Site generation — `generate_docs_site.py` builds the whole site from the test fixtures and colours bronze; the completeness test fails a PR that leaves the site incomplete. The 16 dbt unit tests pass in the `pipeline` job (R7).
- Publishing — `.github/workflows/dbt-docs.yml` generates the site and publishes it on GitHub Pages at <https://markciano.github.io/bikesharing>, from `main` only (checks below).
- Documents — `docs/architecture.md`, `docs/lakehouse.md` and `docs/testing-strategy.md` describe the site, the new names and the new tests.

#### First production run with the new names (Step 7)

Source: Grafana logs of the `pipeline` service, 2026-12-14. The deployment's smoke test (`01a271e5-b15e-7089-8077-83cf887d6861`, 00:13:53Z) does not count as the scheduled run.

| | Last scheduled run before the deployment | First scheduled run after it |
| --- | --- | --- |
| Run ID | `01a271d9-b4dd-7241-978f-3ec8c3fdd99c` | `01a271e7-7021-74e6-b8c3-4a39894f63f7` |
| Code version | `f88bc3b31120b34551de2e9a4578453d870ac094` | `93fed09a0fffb361a925fb78af37f71f81aa6b31` |
| `run_finished` instant (UTC) | 2026-12-14 00:00:47Z | 2026-12-14 00:15:51Z |
| Outcome | `succeeded` | `succeeded` |
| `batch_failed` | none | none |
| Rules evaluated | DQR1 `error`, DQR2 `error`, DQR11 `warn`, DQR12 `warn`, DQR13 `error`, DQR14 `error`; all `pass` with 0 failures | the same six rules, with the same severities; all `pass` with 0 failures |
| `file_built` data instant | 2026-12-13 23:59:38Z | 2026-12-14 00:14:39Z |
| `page_deployed` | present | present, tag `93fed09a0fffb361a925fb78af37f71f81aa6b31` |

#### Checks on the published site (Step 17)

Site: <https://markciano.github.io/bikesharing>. Pages source set to GitHub Actions; environment `github-pages` with deployment branches limited to `main`.

| Check | Run or result | Outcome |
| --- | --- | --- |
| dbt unit tests in the `pipeline` job of the PR | `PASS=16` (R7) | passed |
| Run started by the merge | [49192960821](https://github.com/markciano/bikesharing/actions/runs/49192960821) | `generate` and `publish` succeeded; the site shows the front page (R18) |
| Run by hand from `main` | [49194130011](https://github.com/markciano/bikesharing/actions/runs/49194130011) | `generate` and `publish` succeeded; the site stays online (R18) |
| Run by hand from `t088-dbt-docs` | [49194708351](https://github.com/markciano/bikesharing/actions/runs/49194708351) | `generate` succeeded, `publish` failed with `Branch "t088-dbt-docs" is not allowed to deploy to github-pages due to environment protection rules.`; the site stayed online as it was (R19, R23) |
| Network panel on the front page, the graph and a model | Only GitHub's own domains (`github.com`, `github.githubassets.com`, `viewscreen.githubusercontent.com`), no third party's tracker; telemetry flag off | passed (R24) |
| Five links of the front page | Each opens its document in `main` | passed (R3) |

### 4.2 Known gaps at close

<!-- What the task leaves undone or imperfect, each with its `TODO(TNNN)` marker, which names the task that covers it (CLAUDE.md › Pending items): requirements not fully met, File layout items not delivered, TODOs citing this task. "None" is valid. -->

- The README does not yet link to the published site; it was set out of scope in [Out of scope](#15-out-of-scope). `TODO(T010)`

No requirement or item of the File layout is left undelivered.

### 4.3 Decisions taken during implementation

<!-- Decisions made after the Plan was approved, including deviations from Scope approved by the owner. Oldest first; "None" is valid.
- #: `DI1`, `DI2`… (decision during implementation).
- Applies to: anchor link(s) to the design section the decision changes, or the path of a file outside the design.
- Decision and Reason: one line each; the content goes where it applies.
- Decided at: the step where it was decided (`Step N`).
-->

| # | Applies to | Decision | Reason | Decided at |
|---|---|---|---|---|
| DI1 | [Publishing workflow](#publishing-workflow), `.github/workflows/dbt-docs.yml` | The concurrency group is one per branch, instead of the single `pages` of GitHub's starter workflow | With a single group, a run by hand from another branch cancels a waiting publication of `main` and is then rejected, which leaves the site out of date | Step 16 |
