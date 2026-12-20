<!--
Design doc template. A design doc is the working document of one task: Spec (what and why), Plan (how), Steps (implementation), Close (what was delivered).
It is detailed enough that Code can implement it without making design decisions.
Sections marked Optional are kept only when they apply.
Kind: a build task builds code or configuration and has every block. A document-only task delivers documents only, written during the Spec and the Plan, and has no Steps block. A parent is a document-only task with children (`TNNN.M`): it holds what its children share, and its Children section.
-->

# Design: Run the pipeline's tests in parallel

- **Task:** T089
- **Kind:** build
- **ADRs:** [ADR-0014](../decisions/0014-ci-test-layers.md), [ADR-0017](../decisions/0017-dependencies-locked-per-component.md)
- **New ADRs from this doc:** none

## Status

<!-- State: Draft 📝 · Ready for implementation 🎬 · In progress 🔄 · Complete ✅. A document-only task goes from Draft to Complete.
Phase: the blocks and reviews completed. A document-only task shows only Spec · Plan · Plan review.
Current: where work resumes (the step being implemented, or the block and section of the design; — when complete), plus only what the next session cannot derive from the document, such as an instruction from the owner. Nothing it can re-derive: options, recommendations, files to read, later sections. A document-only task names the section. -->

- State: In progress 🔄
- Phase: [x] Spec · [x] Plan · [x] Plan review · [x] Steps · [x] Steps review
- Current: Review (`/implement d017 review`). By the owner's decision, the Spec, the Plan and the Steps ship in the one draft PR already open (`Refs #169`), on this branch, not one PR per block.

## 1. Spec — what and why

<!-- What the result does seen from outside, not how it is built. The test: if whoever uses the result would notice a change, it belongs here; if not, it belongs to the Plan. External systems and their data (feeds, fields) may be named. -->

### 1.1 Context

<!-- 2–4 sentences for a reader with no prior context: the problem or need and why it matters now; who or what uses the result; where things stand today, including any design or spike this builds on. No solution here: it starts in Decided at framing. For a correction: current vs expected behaviour and how to reproduce it. -->

The pipeline's test suite grew from about 2 to about 4 min locally during T060.8 (d016 Steps 10-11): the run tests in `test_run.py`, about 60, each execute a full pipeline run with several dbt invocations, at 4.4 to 6.3 s each. In CI the workflow now takes 9 to 11.5 min, and one run hit the `pipeline` job's 10 min limit set in `.claude/rules/code/ci.md`; the limit was raised to 20 min as a stopgap until this task. Every step of a design runs the whole suite, locally and in CI, and each remaining child of T060 adds run tests, so the cost grows with every slice.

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

#### D1. CI time budget

The `pipeline` job completes in CI in at most 5 min, half the 10 min limit that `.claude/rules/code/ci.md` sets per job, so the run tests that the remaining children of T060 add fit without reopening this task. Locally there is no target of its own: the suite's time is measured before and after, locally and in CI.

- **What would change it:** a later slice pushing the job past 5 min. Action: propose a task for the next speed-up then; the 10 min limit stays the alarm.

#### D2. Scope: run the suite in parallel only

The suite runs in parallel across the machine's cores, with no change to what each test does or verifies. The run tests in `test_run.py` dominate the suite's time, and running them on 4 workers (the 4 vCPU of GitHub's runner for public repositories) is expected to cut their part of the job by about 2.5 to 3.5×, which meets D1 with the job's fixed setup added. The remaining children of T060 add few run tests, so the margin holds.

- **What would change it:** the measured job still over 5 min after the change, or a slice that adds many run tests sharing one scenario. Action: propose a task for one of the two further levers below, avoiding dbt's full re-parse or restructuring the run tests (with the table below as its starting point; it needs an ADR, since it changes the testing rules).
- **Options rejected:**
  - *Restructure the run tests*, running each shared scenario once in a module-scoped fixture that several tests read. It saves about 20% of the runs (table below), because most run tests are distinct failure cases that each need their own run, and it breaks two testing rules: no shared state between tests (`.claude/rules/code/testing.md`) and function-scoped fixtures (`.claude/rules/code/python.md`). It combines with parallelism without rework: `pytest-xdist`'s `--dist loadscope` sends a module's tests to one worker, so a shared run is not repeated per worker.
  - *Avoid dbt's full re-parse on each invocation.* Before each command, dbt reads every SQL and YAML file of the project to build its manifest; it can reuse the last one (partial parse) when nothing changed, but the run passes different `--vars` on every call, so dbt parses the whole project again each time. Keeping the partial parse would make every dbt call cheaper, in the run tests and in the production run alike, and it combines with parallelism and with restructuring. It lost because its gain is not measured and keeping the parse across changing variables needs its own investigation, which touches the production run's code.
  - *Split fast and slow tests* with a marker, running only the fast ones at each design step. It speeds up the local loop but changes what each step verifies, and parallelism alone meets D1.
- **Artefact:** the run executions in `test_run.py` at framing (about 58, counting parametrized cases), grouped by whether they could share a run:

| Group | Tests | Runs today | Runs if restructured |
|---|---|---|---|
| Default `config`, one run, only the assertions differ (lines 249, 280, 306, 361, 493, 1067, 1328, 1353) | 8 | 8 | 1 |
| Default `config`, two runs in a row (lines 504, 1313) | 2 | 4 | 2 |
| Publishing with no failure (about lines 620, 651) and the Grafana copy with no failure (about lines 776, 894) | about 4 | about 4 | about 2 |
| Distinct scenarios: each breaks the bronze (`_rewrite`, an unreadable or stray object), patches a module with `monkeypatch`, or changes the `config` (`replace`, maintenance window, `max_objects`) | about 40 | about 40 | about 40 |
| **Total** | about 54 | about 56 | about 45 (about −20%) |

#### D3. Parallel by default, locally and in CI

The full suite runs in parallel by default wherever it is run, locally and in CI, with one worker per core of the machine up to a fixed cap, so that each design step's local run and the PR's run gain alike and behave the same. The cap keeps the workers' concurrent dbt and DuckDB runs within the memory of a development machine and of CI's runner, since each run holds its own DuckDB memory limit plus dbt's process; a worker that dies anyway fails its test, never passes silently. A serial run stays available on demand for a single run, for three uses: debugging with `breakpoint()`, which needs one process attached to the terminal; reading a failure's output in execution order; and running one or a few tests, where starting the workers costs more than it saves.

#### D4. What must not break

Running in parallel changes how long the suite takes, not what it verifies or what the pipeline does:

1. **Same results as a serial run:** every test that passes in serial passes in parallel, and the serial run of D3 keeps passing in full.
2. **No resource shared between workers:** the shared resources found are the dbt project's `target/` and `logs/` folders, which every dbt call writes, and its installed packages (`dbt_packages/`), which the docs site's build reinstalls; every dbt folder a test writes is separate per worker. DuckDB's sandbox, the scratch database, the bronze copy, the lakehouse and the stand-ins' ports are already per test (`tmp_path`, port 0), and `pytest-xdist`'s workers are separate processes, so dbt's and DuckDB's process-wide state and `os.environ` are not shared either.
3. **A failure seen only in parallel is a test defect:** the test is fixed so that it depends on no other; it is never excluded from the parallel run or marked serial-only, which would hide the dependency.
4. **Coverage stays complete:** the line coverage report covers every worker's tests, as it does today.
5. **The production run is unchanged:** the run on Modal writes dbt's `target/` and logs, and reads its packages, where it does today; any new way to set those paths leaves today's as the default.
6. **Future tests inherit the isolation:** a new test that uses the shared fixtures runs in parallel with no extra step; the existing rule of no shared state or order dependency between tests (`.claude/rules/code/testing.md`) keeps it so, with no new rule.

#### D5. Minimal output locally, full output in CI

A local run of the pipeline's checks (`check-pipeline.sh`, the check of every code step) prints, for each check, its `== <check>` heading, its warnings and errors in full, with the failing tests' tracebacks, and otherwise only the status lines its tool keeps at its quietest setting that still shows warnings, such as a count of contracts kept or pytest's one character per test; per-node lines are left out, and the coverage table lists only the modules not fully covered. Warnings are shown even when every check passes, so they are seen at each step rather than only in CI's log. A session that runs the checks several times then keeps its context for the work. The output follows the Unix rule of silence as far as each tool's own setting reaches: the script filters no line, so no warning is hidden by a pattern that misses it. **#1**

In CI the same script prints its full output, as today, since the job's log is the only record of a PR's run and the per-node detail helps diagnose a failure there. The script tells the two apart by the `CI` variable that GitHub Actions sets.

- **Options rejected:** *minimal output everywhere*, one behaviour for both places; it lost on keeping CI's log complete, at the cost of about 10 lines in one script.

#### D6. Checks run in the background

A session may start a component's checks in the background, such as the pipeline's `check-pipeline.sh`, and keep working while they run, so that waiting for them does not block the conversation. A result is valid only for the code as it was when the run started, as a CI result is valid only for the commit it tested (**#2**):

1. While the checks run, the session may talk, read and edit documents, but changes no file under the folder of the component being checked.
2. If a file under that folder changes during the run, its result does not count as a step's check, and the checks run again.
3. No commit is proposed until the result is in.

#### D7. Security

The change is test tooling: it touches no data, secret, network access or production run. Its one new exposure is the parallel-run plugin and its dependencies, which execute on the owner's machine and in CI. The full CI log of D5 prints what it prints today, and the tests use a stand-in secret; the `CI` variable only sets how much is printed, not what is verified; and D3's cap bounds the workers' memory.

| # | Threat (STRIDE) | Impact | Control | Requirement |
|---|---|---|---|---|
| `TH1` | Tampering: a compromised release of `pytest-xdist` or of its dependency `execnet` | Foreign code runs on the owner's machine and in CI with access to the repository | Locked with its hashes in `uv.lock` (ADR-0017), in the `dev` group only, so it never reaches the production image on Modal | R19 |

### 1.3 Requirements

<!-- Optional. The acceptance criteria, cited by number in the Test plan and the steps. They translate Decided at framing and cite the decision they come from; nothing is decided here.
Group them by theme under `####` headings, normally 3 to 6, numbered in one sequence across groups.
One behaviour per requirement, verifiable, with a measurable threshold where one applies. Written in EARS:
- Ubiquitous: The <system> shall <response>.
- Event: When <trigger>, the <system> shall <response>.
- State: While <state>, the <system> shall <response>.
- Unwanted: If <condition>, then the <system> shall <response>.
- Optional: Where <feature is included>, the <system> shall <response>.
Only requirements specific to this task; project-wide rules (CLAUDE.md, ADRs) are not repeated. -->

#### Speed

- **R1** The `pipeline` CI job shall complete in at most 5 min. (D1)
- **R2** The pipeline's test suite shall run in parallel by default, locally and in CI, with one worker per core of the machine. (D3)
- **R3** The suite shall start no more workers than a fixed cap. (D3)
- **R4** Where a serial run is requested for one invocation, the suite shall run its tests in a single process. (D3)
- **R5** The change shall leave every test's arrangement and assertions unchanged, other than a fix that removes a test's dependency on another. (D2, D4)

#### Isolation and results

- **R6** The suite shall pass in full both in parallel and in serial. (D4)
- **R7** While the suite runs in parallel, every dbt folder a test writes (`target/`, `logs/` and installed packages) shall be separate per worker. (D4)
- **R8** The suite shall exclude no test from the parallel run. (D4)
- **R9** If a worker dies during a run, then the suite shall fail the test the worker was running and exit with a non-zero code. (D3)
- **R10** The line coverage report shall include the tests run by every worker. (D4)
- **R11** The production run shall use the same paths for dbt's `target/`, logs and packages as before this task, by default. (D4)

#### Output

- **R12** While the `CI` variable is not set, `check-pipeline.sh` shall print for each check its `== <check>` heading, its warnings and errors in full, including the failing tests' tracebacks, and otherwise only the lines its tool prints at its quietest setting that still shows warnings, even when every check passes. (D5, #1)
- **R13** While the `CI` variable is not set, the coverage table shall list only the modules not fully covered. (D5)
- **R14** While the `CI` variable is set, `check-pipeline.sh` shall print each check's full output. (D5)

#### Background runs

- **R15** While a component's checks run in the background, the session shall change no file under that component's folder. (D6, #2)
- **R16** If a file under the component's folder changes while its checks run in the background, then the session shall not count that result as a step's check. (D6, #2)
- **R17** When a background run's result does not count as a step's check, the session shall run the checks again. (D6)
- **R18** While the checks run in the background, the session shall propose no commit. (D6)

#### Security

- **R19** `pytest-xdist` and its dependencies shall be in the `dev` dependency group only, and absent from the production image. (D7)

### 1.4 Done when

<!-- Optional. Only what closes this task and Requirements cannot express: operational actions, checks on real data, understanding. The general closing rule is checked in `.claude/skills/implement/review.md`. -->

- The suite's time is measured before and after the change, locally and in the PR's CI run, and recorded in 4.1 Implemented. (D1)

## 2. Plan — how

`pytest-xdist` runs the pipeline's suite on up to 8 workers by default, with work stealing, each test gets its own dbt `target/` and `logs/` folders from an autouse fixture, and the docs site's build installs dbt's packages in its own temporary folder, through a variable whose default keeps the production run's paths. `check-pipeline.sh` quiets each check through its tool's own flags outside CI, and a rule in `testing.md` keeps a background run's result tied to the code it tested.

### 2.1 Approach

<!-- Detailed plan organized by #### blocks.
Block `3. Steps` is written using this plan. In a document-only task, Approach lists the main and supporting deliverables instead, each already written.
A block may end with `Options considered`, with pros and cons, only for a decision asked of the owner, and listing only the alternatives that Decided at framing's item 3 keeps; a decision with none such has no Options considered.
-->

#### Parallel run

- **Plugin:** `pytest-xdist`, added with `uv add --dev pytest-xdist`, so it sits in the `dev` group and in `uv.lock` with its hashes (D7, R19). Its extra `psutil` is not added: it only tells physical from logical cores, which coincide on the owner's machine (Apple M4 Pro, 14 cores) and on CI's runner, and the worker cap bounds the count anyway.
  - Support for pytest 9 is not declared by `pytest-xdist` (no upper bound, no mention in its changelog): the suite passing in full, in parallel and in serial (R6), is its check.
  - Guarantees taken from it and from `pytest-cov`: coverage combined across workers (R10), checked by comparing the parallel and serial reports; a crashed worker's test reported as failed (R9).
- **Default:** `addopts` in `[tool.pytest.ini_options]` of `pipeline/pyproject.toml` holds `-n auto` and `--maxprocesses=8`, so every `pytest` invocation runs in parallel with no flag: locally, in CI and from `check-pipeline.sh` (R2, R3).
- **Worker cap (D3):** 8, sized by memory, the scarcest resource, as a process pool is. Each worker's peak is one run test, dbt's process plus its DuckDB, estimated at up to 1 GB; 8 workers keep it near a third of the owner's 24 GB and leave 2 of its 10 performance cores free, and its 4 efficiency cores add little speed. CI's runner (4 vCPU, 16 GB) stays below the cap, with 4 workers. A step measures the peak per worker and checks that 8 of them fit; if they do not, the cap returns to the Plan.
- **Distribution:** `--dist worksteal`, also in `addopts`: it splits the tests evenly and lets an idle worker take pending tests from a busy one, which `pytest-xdist` documents as better for tests of very different durations. The suite's tests last milliseconds, except about 58 run tests of 4 to 6 s each, all in `test_run.py`; `--dist loadscope`, which sends a module to one worker, would put them all on one.
  - The module-scoped fixture `page` of `test_dbt_docs_site.py` runs dbt once in each worker that receives a test of its module, since workers are separate processes: up to one build per worker, concurrent, so it costs CPU rather than wall time. Grouping the module with `--dist loadgroup` would give up work stealing for the whole suite to save these builds; D1's measurement is where it would show.
- **Crashed worker (D3, R9):** `pytest-xdist`'s default, with no setting: the test the worker was running is reported as failed (`worker 'gwN' crashed while running …`), so pytest exits with 1; a new worker takes the remaining tests, up to 4 × the workers restarts in the whole run (`--max-worker-restart`'s default), after which the run stops and the remaining tests do not run. Linux in CI kills a worker out of memory; macOS compresses and swaps first, so on the owner's machine an excess of workers shows as slowness, which the cap's measurement covers.
  - **Learning test**, as `.claude/rules/code/dependencies.md` › Upgrades sets for a guarantee the code relies on: `pipeline/tests/integration/test_parallel_run.py` runs, with `pytester` in a subprocess and `-n 1`, a suite whose one test ends its own process with `os._exit`, and asserts that test's outcome is failed and the exit code non-zero. `pytester` ships with pytest but is off by default: `pipeline/tests/conftest.py` enables it with `pytest_plugins = ["pytester"]`.
- **Coverage (D4, R10):** `pytest-cov`'s support for `pytest-xdist`, with no setting: each worker measures its tests and writes its own data file, and the main process combines them into one report, with the same `--cov` and `[tool.coverage.run] source`. A step checks that the total percentage matches between the parallel and the serial run. A crashed worker's measurements are lost, in a run that already fails. Subprocesses, such as `generate_docs_site.py`'s, stay unmeasured, as `pytest-cov` 7 already leaves them; data files left by an interrupted run match `.coverage.*` in `.gitignore`.
- **Serial run:** `-n 0`, which runs every test in the main process (R4): the form for `breakpoint()`, `-s` and one or a few tests. `-p no:xdist` is not a serial form, since `-n` in `addopts` would then be an unknown option.
- **What changes for whoever runs the suite:** a worker's standard output is discarded; `-x` stops after the tests already running on other workers finish; test order is not fixed, so a hidden dependency between tests shows as an intermittent failure, fixed in the test (D4); a session- or module-scoped fixture runs once per worker that receives its tests. `PYTEST_XDIST_AUTO_NUM_WORKERS` changes the worker count for one local session without editing the configuration.

#### dbt folders per test

dbt writes its `target/` and `logs/` folders to `pipeline/dbt/` by default, since `dbt_project.yml` sets neither path, so every test that runs dbt shares them (D4, R7). An autouse, function-scoped fixture in `pipeline/tests/conftest.py` sets dbt's environment variables `DBT_TARGET_PATH` and `DBT_LOG_PATH` with `monkeypatch.setenv`, to two folders under its own `tmp_path_factory.mktemp("dbt")`:

- **Per test, not per worker:** no test shares dbt's folders with another, as the testing rule of no shared state sets, and the fixture needs no worker ID. Nothing is lost, since dbt parses the whole project on every call (D2).
- **Its own folder, not `tmp_path`:** `test_run.py` already uses `tmp_path / "logs"` for the pass logs.
- **Autouse:** a new test inherits it with no extra step (D4).
- **Learning test**, as for the crashed worker: `test_parallel_run.py` checks that a dbt invocation writes its manifest and its log under the two variables' folders (R7).
- **Unchanged:** `dbt_runner.py` and the production run, where neither variable is set, so dbt keeps its default paths (R11); `generate_docs_site.py`'s own setting of both variables for its dbt calls; the dbt commands of `check-pipeline.sh`, which run outside pytest, one at a time.
- **If dbt's full re-parse is later avoided** (D2, options rejected), the tests reuse dbt's partial parse only with a `target/` kept across calls: that task moves this fixture to one folder per worker.

#### dbt packages of the docs site's build

`generate_docs_site.py` runs `dbt deps`, which reinstalls `dbt_utils` in the project's `dbt_packages/` and deletes the package's folder before moving the new one into place. The module-scoped fixture `page` runs the script in each worker that receives a test of its module, so a run test parsing the project in another worker could find the package missing (D4, R7).

- **Variable:** `pipeline/dbt/dbt_project.yml` sets `packages-install-path: "{{ env_var('DBT_PACKAGES_INSTALL_PATH', 'dbt_packages') }}"`. dbt has no flag or variable of its own for this folder, and renders `env_var()` in this key; `DBT_PACKAGES_INSTALL_PATH` is the project's name, not dbt's. A learning test in `test_parallel_run.py` points it to an empty folder and checks that dbt reports the packages missing there, with no network (R7).
- **Docs site:** `generate_docs_site.py` sets it to its temporary folder, with `DBT_TARGET_PATH` and `DBT_LOG_PATH`, so everything the script writes is temporary and deleted at its end.
- **Unset elsewhere:** the production run, the `dbt deps` of `check-pipeline.sh` and of the image, and the run tests keep `dbt_packages/` (R11); the run tests only read it. The autouse fixture does not set it, since the run tests need the installed packages.
- **Lock file:** `dbt deps` writes `package-lock.yml` only when it is missing, with `--upgrade`, or when `packages.yml` changed; it is committed and current, so concurrent builds only read it.

#### Checks' output

`check-pipeline.sh` adds each tool's quiet flags while the `CI` variable is unset or empty, and runs every command as today while it is set (D5, R12–R14). The `== <check>` heading before each check stays in both, so every line below it belongs to that check's tool; the checks run one after another, so no line needs a per-tool prefix. The script filters no line (#1).

| Check | Local flags | What a pass still prints |
|---|---|---|
| `uv sync` | none: `-q` also hides uv's warnings | its resolve and audit lines |
| `dbt deps`, `parse`, `seed`, `run --empty`, unit tests | `--log-level warn`; not `--quiet`, which hides warnings | nothing |
| `ruff format --check`, `ruff check` | `--quiet` | nothing |
| `mypy` | `--no-error-summary` | nothing |
| `lint-imports` | `--no-logo`: it has no quiet mode | its contracts and their count kept and broken |
| `sqlfluff lint` | `--quiet` | nothing but its warnings: `--quiet` also hides its closing line |
| `pytest` | `-q --no-header --cov-report=term-missing:skip-covered` | one character per test, the coverage table of the modules not fully covered with its total, and the count of tests passed |

The flags and what remains are read from each tool's reference at its locked version; the step that changes the script checks them against a real run, and a flag that does not behave as listed returns here.

#### Background checks

D6's rule is written in `.claude/rules/code/testing.md` › Running tests, worded for any component's checks (#2). That rule loads with any file under `pipeline/**`, dbt's SQL and YAML included, whereas `python.md` loads only with the pipeline's `.py` files and `pyproject.toml`, so a step that edits only dbt models would run the checks without it.

#### Carried-over inputs

- Restore `timeout-minutes` of the `pipeline` job to 10 in `.github/workflows/ci.yml`, once the run tests are parallel and the suite fits the limit. Origin: the `TODO(T089)` comment at `ci.yml:84` (marker removed from there when this item moved here). `.claude/rules/code/ci.md` sets 10 min as the limit for every job.

### 2.2 Decision summary

<!-- It logs decisions about the plan, including changes. Oldest first.
Entries follow .claude/rules/docs/decision-log.md (log only, change links).
- Applies to: anchor link(s) to the section where the decision is applied, named in one or two words.
- Decided at: the Status phase where it was decided (Plan, Steps), or `<phase> review` when decided while reviewing that phase.
- R: Requirement affected.
-->

| # | Applies to | Decision | Reason | R | Decided at |
|---|---|---|---|---|---|
| 1 | [Checks' output](#checks-output) | Each check quiet through its own tool's flags only, keeping the status lines a tool cannot drop without hiding warnings; no line filtered by the script. Unix rule of silence. **refines D5** | `uv` and `import-linter` have no quiet mode that keeps warnings, and a filter by pattern can hide a warning it does not recognise | R12 | Plan |
| 2 | [Background checks](#background-checks) | D6's rule applies to any component's checks, written in `.claude/rules/code/testing.md` › Running tests; concern layer of the rules (CLAUDE.md). **refines D6** | `python.md` does not load for a step that edits only dbt models, which would then run the pipeline's checks without the rule | R15, R16 | Plan |

### 2.3 File layout

<!-- Every file and folder the task creates or modifies, documents included, as a tree: (new) or (modified), and its purpose or change in one line. A task that adds a component also lists its CI job in `.github/workflows/ci.yml` (recipe in `.claude/rules/code/ci.md`), and its version files, manifest and lockfile (`.claude/rules/code/dependencies.md`). -->

```text
.github/workflows/
└── ci.yml                        (modified)  `timeout-minutes` of the `pipeline` job back to 10, its comment removed
.claude/rules/code/
├── python.md                     (modified)  Testing: the suite runs in parallel; the serial form `-n 0` and when to use it
└── testing.md                    (modified)  Running tests: a component's checks run in the background (D6)
docs/
└── testing-strategy.md           (modified)  Python › Runs: the parallel run, its serial form, and the checks' local and CI output
pipeline/
├── pyproject.toml                (modified)  `pytest-xdist` in the `dev` group; `addopts` with `-n auto`, `--maxprocesses=8`, `--dist worksteal`
├── uv.lock                       (modified)  `pytest-xdist` and `execnet`, with their hashes
├── dbt/
│   └── dbt_project.yml           (modified)  `packages-install-path` from `DBT_PACKAGES_INSTALL_PATH`, default `dbt_packages`
├── scripts/
│   ├── check-pipeline.sh         (modified)  each check's quiet flags while `CI` is unset or empty
│   └── generate_docs_site.py     (modified)  dbt's packages installed in its temporary folder
└── tests/
    ├── conftest.py               (modified)  `pytester` enabled; autouse fixture setting dbt's `target/` and `logs/` per test
    └── integration/
        └── test_parallel_run.py  (new)       learning tests: a crashed worker's test fails the run; dbt uses its folder variables
```

### 2.4 Components

<!-- Optional. One subsection per component. The contract is exact, in the component's own language, never pseudocode. -->

#### `dbt_folders`

- **Responsibility:** gives each test its own dbt `target/` and `logs/` folders, so that no two tests, in one worker or in several, share them ([dbt folders per test](#dbt-folders-per-test)).
- **Location:** `pipeline/tests/conftest.py`, which also declares `pytest_plugins = ["pytester"]` at module level.
- **Contract:**

```python
@pytest.fixture(autouse=True)
def dbt_folders(
    monkeypatch: pytest.MonkeyPatch, tmp_path_factory: pytest.TempPathFactory
) -> None:
    folder = tmp_path_factory.mktemp("dbt")
    monkeypatch.setenv("DBT_TARGET_PATH", str(folder / "target"))
    monkeypatch.setenv("DBT_LOG_PATH", str(folder / "logs"))
```

### 2.5 Test plan

<!-- Optional. Every requirement has at least one verification method (IADT: Inspection, Analysis, Demonstration, Test). Test is the default, at the lowest level that can verify the requirement. Another method only when no test can: Inspection for configuration or documents, Analysis for production data or measurements, Demonstration for behaviour observed end to end, such as a third-party service. -->

| R | Method | What is verified | Level |
|---|---|---|---|
| R1 | Analysis | The `pipeline` job's duration in the PR's CI run, recorded in 4.1 Implemented with the time before the change | — |
| R2 | Inspection | `addopts` holds `-n auto`; the CI log shows one worker per vCPU of the runner | — |
| R3 | Inspection, Analysis | `addopts` holds `--maxprocesses=8`, and a local run on the owner's 14 cores starts 8 workers; the peak memory of one worker, measured locally, times 8 fits the owner's machine with margin | — |
| R4 | Demonstration | `uv run --directory pipeline pytest -n 0` runs with no worker and passes in full | — |
| R5 | Inspection | The diff under `pipeline/tests/` touches only `conftest.py`, adds `test_parallel_run.py`, and holds the fixes of D4.3, each recorded in 4.3 Decisions taken during implementation | — |
| R6 | Demonstration | `check-pipeline.sh` (parallel) and the serial run of R4 both pass in full | — |
| R7 | Test | A dbt invocation from a test writes its manifest under the test's `DBT_TARGET_PATH` and its log under its `DBT_LOG_PATH`, not under `pipeline/dbt/`; with `DBT_PACKAGES_INSTALL_PATH` set to an empty folder, dbt looks for the packages there and reports them missing (also the learning tests of dbt's variables) | integration |
| R8 | Inspection | No `xdist_group` or serial-only marker, no `-p no:xdist`, and no `-n 0` in `check-pipeline.sh` or `ci.yml` | — |
| R9 | Test | Learning test: a test that ends its worker's process is reported as failed, and the run exits non-zero | integration |
| R10 | Demonstration | The total coverage percentage matches between the parallel run and the serial run of R4 | — |
| R11 | Inspection | `pipeline/src/` and the Modal files are unchanged, and none sets `DBT_TARGET_PATH`, `DBT_LOG_PATH` or `DBT_PACKAGES_INSTALL_PATH`; `dbt_project.yml`'s default is `dbt_packages` | — |
| R12 | Demonstration | A local run of `check-pipeline.sh` with every check passing prints only the headings and the lines listed in [Checks' output](#checks-output); a run with one test made to fail prints its traceback in full | — |
| R13 | Demonstration | In the same passing run, the coverage table lists only modules not fully covered, with its total | — |
| R14 | Demonstration | The PR's CI log shows each check's full output, with dbt's per-node lines | — |
| R15–R18 | Inspection | `.claude/rules/code/testing.md` › Running tests states the four rules of D6 | — |
| R19 | Inspection | `pytest-xdist` sits in the `dev` group of `pyproject.toml`, and the Modal image installs no `dev` group | — |

### 2.6 What does not change

<!-- Optional. Code or documents that must not be modified. Out of scope limits the what; this section limits the how. -->

- `pipeline/src/`, including `bikesharing/shell/dbt_runner.py`, and the Modal files (`modal_image.py`, `modal_app.py`, `modal_one_off.py`): the production run keeps dbt's default paths (D4).
- The arrangement and assertions of every existing test (D2), other than the fixes D4.3 sets, each recorded in 4.3 Decisions taken during implementation; `pipeline/tests/` changes only in `conftest.py`, the new `test_parallel_run.py` and those fixes.
- `.claude/settings.json`: its `uv run --directory pipeline pytest *` already allows the serial form.
- `.claude/rules/code/ci.md`: its 10 min limit per job holds again.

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

None. `pytest-xdist` is added to the pipeline's `dev` group from the repository, and nothing is installed on the local machine.

### Step 1 — The suite's time before the change

- **Status:** ✅ done
- **Who:** Claude, with the CI time from the owner
- **Commit:** `docs: d017.s1 record the suite's time before the change`
- **R:** R1
- **Model:** sonnet · low
- **Review:** no
- **Records:** the suite's local time, from pytest's closing line, with the commit it ran on; the `pipeline` job's duration in the last CI run before the change, with the run's date and source.

#### Scope

<!-- The result of the step. List the components, the files created or changed (code, tests, docs), and the tests from the Test plan that cover it. A reviewer should know what the diff will contain from this section alone. -->

The baseline that [D1](#d1-ci-time-budget) and Done when compare against, taken before any file under `pipeline/` changes, since it cannot be measured again once the suite runs in parallel.

- `docs/designs/d017-parallel-pipeline-tests.md` (modified): 4.1 Implemented gains the two times before the change.

#### Reads

<!-- List of reads containing what to read (be specific with paragraph or line), what contains the read, and why it is interesting here.  -->

- [D1](#d1-ci-time-budget): what is measured, locally and in CI.

#### Do

<!-- Numbered actions in execution order, one verb each (write, implement, update, run). Every file named here must appear in Scope; add nothing Scope does not list. -->

1. Run `uv run --directory pipeline pytest` on this branch's last commit, and take its time from pytest's closing line.
2. Ask the owner for the `pipeline` job's duration in the last successful CI run, from the repository's Actions page.
3. Write both in 4.1 Implemented.

#### Check

<!-- command/s or verification with a yes/no result. -->

- 4.1 Implemented holds both times, each with its source and date, and `git status` shows no file under `pipeline/` changed.

### Step 2 — Each test's own dbt folders

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `test: d017.s2 give each test its own dbt target and logs folders`
- **R:** R7
- **Model:** sonnet · medium
- **Review:** no

#### Scope

No two tests share dbt's `target/` and `logs/` folders ([dbt folders per test](#dbt-folders-per-test)), still in a serial run.

- `pipeline/tests/conftest.py` (modified): the autouse fixture [`dbt_folders`](#dbt_folders), and `pytest_plugins = ["pytester"]` at module level, for Step 4's learning test.
- `pipeline/tests/integration/test_parallel_run.py` (new): the learning test of `DBT_TARGET_PATH` and `DBT_LOG_PATH` (R7 in the Test plan).

#### Reads

- [dbt folders per test](#dbt-folders-per-test) and [`dbt_folders`](#dbt_folders): what the fixture sets and its contract.
- `pipeline/src/bikesharing/shell/dbt_runner.py`: how the pipeline invokes dbt, so the learning test calls it the same way.
- `pipeline/tests/conftest.py`: the fixtures already there.

#### Do

1. Write the learning test: a dbt invocation from a test writes `manifest.json` under its `DBT_TARGET_PATH` and `dbt.log` under its `DBT_LOG_PATH`, and leaves `pipeline/dbt/target/manifest.json` as it was: absent, or with the same modification time, before and after.
2. Implement `dbt_folders` and `pytest_plugins` in `conftest.py`.

#### Check

- `uv run --directory pipeline pytest` passes, `test_parallel_run.py` and `test_run.py` included.

### Step 3 — The docs site's dbt packages in its temporary folder

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `build: d017.s3 install the docs site's dbt packages in its temporary folder`
- **R:** R7, R11
- **Model:** sonnet · medium
- **Review:** no

#### Scope

The docs site's build no longer reinstalls the project's `dbt_packages/`, which the run tests read ([dbt packages of the docs site's build](#dbt-packages-of-the-docs-sites-build)).

- `pipeline/dbt/dbt_project.yml` (modified): `packages-install-path` from `DBT_PACKAGES_INSTALL_PATH`, with `dbt_packages` as default.
- `pipeline/scripts/generate_docs_site.py` (modified): sets `DBT_PACKAGES_INSTALL_PATH` to its temporary folder, next to the `DBT_TARGET_PATH` and `DBT_LOG_PATH` it already sets.
- `pipeline/tests/integration/test_parallel_run.py` (modified): the learning test of `DBT_PACKAGES_INSTALL_PATH` (R7 in the Test plan).

#### Reads

- [dbt packages of the docs site's build](#dbt-packages-of-the-docs-sites-build): the variable, its default and who sets it.
- `pipeline/scripts/generate_docs_site.py`: where it sets dbt's variables and runs `dbt deps`.

#### Do

1. Write the learning test: with `DBT_PACKAGES_INSTALL_PATH` set to an empty folder, a `dbt parse` reports the packages missing in that folder, with no network.
2. Implement the variable in `dbt_project.yml` and its setting in `generate_docs_site.py`.

#### Check

- `uv run --directory pipeline pytest` passes, `test_dbt_docs_site.py` included, and the modification time of `pipeline/dbt/dbt_packages/dbt_utils/` is the same before and after it.
- `bash pipeline/scripts/check-pipeline.sh` passes, its `dbt deps` installing in `pipeline/dbt/dbt_packages/`.
- `grep -rn -E "DBT_(TARGET|LOG|PACKAGES_INSTALL)_PATH" pipeline/src pipeline/modal_image.py pipeline/modal_app.py pipeline/modal_one_off.py` finds nothing (R11).

### Step 4 — The suite in parallel

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `build: d017.s4 run the pipeline's tests in parallel`
- **R:** R2, R3, R4, R5, R6, R8, R9, R10, R19
- **Model:** opus · high
- **Review:** code and security
- **Records:** one worker's peak memory, measured on the owner's machine, and whether 8 workers fit its 24 GB with margin (R3).

#### Scope

Every `pytest` invocation runs on up to 8 workers with work stealing, and `-n 0` runs in serial ([Parallel run](#parallel-run)).

- `pipeline/pyproject.toml` (modified): `pytest-xdist` in the `dev` group; `addopts` with `-n auto`, `--maxprocesses=8` and `--dist worksteal`.
- `pipeline/uv.lock` (modified, written by `uv`): `pytest-xdist` and `execnet`, with their hashes.
- `pipeline/tests/integration/test_parallel_run.py` (modified): the learning test of a crashed worker (R9 in the Test plan).
- `docs/testing-strategy.md` (modified): Components › Python › Runs states that pytest runs in parallel by default, with up to 8 workers, and that `-n 0` runs in serial.
- Tests under `pipeline/tests/` that fail only in parallel, if any (D4.3): each fixed so that it depends on no other, and recorded in 4.3 Decisions taken during implementation.

#### Reads

- [Parallel run](#parallel-run): the plugin, its options, the worker cap and what changes for whoever runs the suite.
- [D4](#d4-what-must-not-break): what a fix may change.
- `pipeline/pyproject.toml`, `[tool.pytest.ini_options]`: the current `addopts`.
- `.claude/rules/code/dependencies.md`: how a dependency is added and locked.

#### Do

1. Write the learning test: `pytester` runs, in a subprocess with `-n 1`, a suite whose one test calls `os._exit`, and asserts that test's outcome is failed and the exit code non-zero.
2. Run `uv add --dev pytest-xdist` (owner, if it is not allowed to Claude).
3. Update `addopts` with `-n auto --maxprocesses=8 --dist worksteal`.
4. Run the suite in parallel, and fix each test that fails only in parallel, recording each fix in 4.3; a fix that would change a test's arrangement or assertions beyond removing its dependency on another returns to the Plan.
5. Run `/usr/bin/time -l uv run --directory pipeline pytest -n 0 tests/integration/test_run.py` (owner, if it is not allowed to Claude): its maximum resident set size is one worker's peak; with 8 times that over a third of 24 GB, the cap returns to the Plan.
6. Update `testing-strategy.md`.

#### Check

- `bash pipeline/scripts/check-pipeline.sh` passes, and pytest's header shows 8 workers created (R2, R3, R6).
- `uv run --directory pipeline pytest -n 0` passes in full, with no worker, and its coverage total equals the parallel run's (R4, R6, R10).
- `grep -rn -E "xdist_group|no:xdist|-n 0" pipeline/tests pipeline/scripts/check-pipeline.sh .github/workflows/ci.yml` finds nothing (R8).
- `pytest-xdist` sits only in the `dev` group of `pyproject.toml`, and `pipeline/modal_image.py` installs no `dev` group (R19).
- `git diff main --stat -- pipeline/tests` lists only `conftest.py`, `test_parallel_run.py` and the fixes recorded in 4.3 (R5).

### Step 5 — The `pipeline` job's limit back to 10 min

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `ci: d017.s5 restore the pipeline job's 10 min limit`
- **R:** —
- **Model:** sonnet · low
- **Review:** no

#### Scope

The stopgap of 20 min ends, since the suite runs in parallel ([Carried-over inputs](#carried-over-inputs)).

- `.github/workflows/ci.yml` (modified): `timeout-minutes: 10` in the `pipeline` job, and the comment that explained the 20 min removed.

#### Reads

- `.github/workflows/ci.yml`: the `pipeline` job, at the line `grep -n "timeout-minutes"` finds.

#### Do

1. Update `timeout-minutes` and remove its comment.

#### Check

- The `pipeline` job's `timeout-minutes` is 10, as `.claude/rules/code/ci.md` sets for every job.
- `grep -rn "TODO(T089)"` finds no marker outside this design.

### Step 6 — The checks quiet outside CI

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `build: d017.s6 quiet the pipeline's checks outside CI`
- **R:** R12, R13, R14, R15–R18
- **Model:** sonnet · medium
- **Review:** code

#### Scope

A local run of the checks prints only their headings, warnings, errors and the status lines of [Checks' output](#checks-output); a run in CI prints as today.

- `pipeline/scripts/check-pipeline.sh` (modified): each check's local flags from the table in [Checks' output](#checks-output), added while `CI` is unset or empty.
- `docs/testing-strategy.md` (modified): Components › Python › Runs states that a local run prints only the headings, warnings, errors and status lines, and a CI run its full output.

#### Reads

- [Checks' output](#checks-output): the flags per check and what a pass still prints.
- `pipeline/scripts/check-pipeline.sh`, whole: every check's command.

#### Do

1. Implement the local flags in `check-pipeline.sh`, behind one test of `CI`.
2. Run the script locally with every check passing, and compare its output with the table's last column; a flag that does not behave as listed returns to the Plan.
3. Run it with one test made to fail, and revert that test.
4. Run it with `CI=true`.
5. Update `testing-strategy.md`.

#### Check

- The passing local run prints only the headings and the lines the table lists, with the coverage table limited to modules not fully covered and its total (R12, R13).
- The run with a failing test prints its traceback in full and exits non-zero (R12).
- The run with `CI=true` prints dbt's per-node lines and the full coverage table (R14).
- `.claude/rules/code/testing.md` › Running tests states D6's rules (R15–R18).

### Step 7 — The suite's time after the change, in the PR's CI

- **Status:** ✅ done
- **Who:** Owner, with Claude recording
- **Commit:** `docs: d017.s7 record the suite's time after the change`
- **R:** R1, R2, R14
- **Model:** sonnet · low
- **Review:** no
- **Records:** the suite's local time, from pytest's closing line, with its commit; the `pipeline` job's duration in the PR's CI run, against the 5 min of R1, with the run's date and source.

#### Scope

The measure after the change that D1 and Done when ask for, taken on the PR's run, whose log expires.

- `docs/designs/d017-parallel-pipeline-tests.md` (modified): 4.1 Implemented gains the two times after the change, next to Step 1's.

#### Reads

- 4.1 Implemented: Step 1's times, to compare.

#### Do

1. Push the branch (owner), and wait for the PR's CI run.
2. Run `uv run --directory pipeline pytest` on the same commit, and take its time from pytest's closing line.
3. Ask the owner for the `pipeline` job's duration and its log's pytest header and dbt lines.
4. Write both times in 4.1 Implemented.

#### Check

- The PR's CI run passes, and its `pipeline` job completes in at most 5 min (R1); if it does not, a task for one of the further levers is proposed, as [D2](#d2-scope-run-the-suite-in-parallel-only) sets.
- The job's log shows 4 workers created (R2), and dbt's per-node lines and the full coverage table (R14).

## 4. Close

<!-- The record of what the task delivered, for whoever opens this design later. -->

### 4.1 Implemented

<!-- Component — what was delivered; tests passing. In a document-only task: Deliverable — what it holds. A parent also names the children's issues created at its close; this block is not updated as they progress, since their state lives in their issues and their own working documents. The results of steps with Records are written here by those steps, when they run. -->

#### Suite time before the change (Step 1)

Baseline for [D1](#d1-ci-time-budget), taken before any file under `pipeline/` changed.

| Where | Time | Source | Date |
| --- | --- | --- | --- |
| Local, `uv run --directory pipeline pytest` | 252.63 s (4 min 12 s), 510 passed | pytest's closing line, on commit `155cfde` | 2026-12-20 |
| CI, `pipeline` job | 9 min | Run #301, <https://github.com/markciano/bikesharing/actions/runs/50509411468>, last run before the change | 2026-12-19 |

#### Suite time after the change (Step 7)

Check of [D1](#d1-ci-time-budget) (R1, R2, R14), against the table above.

| Where | Time | Source | Date |
| --- | --- | --- | --- |
| Local, `uv run --directory pipeline pytest` | 46.27 s, 513 passed, 8 workers | pytest's closing line, on commit `5afcade` | 2026-12-20 |
| CI, `pipeline` job | 3 min 50 s, under the 5 min of R1; pytest's own line: 190.87 s, 513 passed, 4 workers | Run <https://github.com/markciano/bikesharing/actions/runs/50643677138>, the PR's run on the branch | 2026-12-20 |

The job's log shows `created: 4/4 workers` (R2), dbt's per-node lines and the full coverage table (R14).

#### One worker's peak memory (Step 4)

Check of the [worker cap](#parallel-run) (R3): 8 workers fit the owner's 24 GB with margin, so the cap stays at 8.

| Measure | Result | Threshold | Source | Date |
| --- | --- | --- | --- | --- |
| One worker's peak | 496 MB (495,599,616 bytes) | — | Maximum resident set size of `/usr/bin/time -l uv run --directory pipeline pytest -n 0 tests/integration/test_run.py`, 60 passed in 224.02 s, on the owner's machine | 2026-12-20 |
| 8 workers' peak | 4.0 GB | 8 GB, a third of 24 GB | 8 × one worker's peak | 2026-12-20 |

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
