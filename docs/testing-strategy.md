# Testing strategy

Single source of truth for how this project tests. Evidence: spike [s008](spikes/s008-testing-conventions.md) (F-numbers cite its Findings). The imperative form of each section lives in `.claude/rules/`, which links back here; when they differ, this document leads.

## Testing model

Each component design applies the five answers below. "Paper" marks a statement with no proof of concept behind it.

1. When a test is written.
2. Which type.
3. Format.
4. Where it lives.
5. Where and when it runs.

### Components

#### Python (`pipeline/`)

1. **When:** unit tests are written before the code (red, green, refactor), one or more for every requirement verified by Test, at the lowest level that can verify it (F20, F22); requirements that no test can verify use Inspection, Analysis or Demonstration (IADT).
2. **Type:** unit for the functional core's decisions, with no I/O; integration when behaviour crosses a file, format or process boundary (file fixture → records, Delta tables on a local path, dbt run by the shell) (F11, F25); contract, consumer side when the code reads another component's output and producer side when it writes one (F35); e2e on paper (F25).
3. **Format:** files `test_<module>.py`, functions `test_<behaviour>_<condition>` (F26); Arrange–Act–Assert, one concept per test, no shared state (F23); assertions on outputs, not internals (F21); shared fixtures in `conftest.py`, function-scoped (F27); current time passed as a parameter, fixed UTC in tests (F29); no network, recorded fixtures (ADR-0037) and edge cases by hand (F28); pytest, coverage reported without threshold, source set in `[tool.coverage.run] source` (F24).
4. **Where:** `pipeline/tests/unit/` mirroring `pipeline/src/`, with the pure functions of `pipeline/scripts/` in `unit/scripts/`, `pipeline/tests/integration/`, `pipeline/tests/e2e/`, `pipeline/tests/fixtures/`; one `conftest.py` in `pipeline/tests/`, plus one per level when needed (F25, F27).
5. **Runs:** locally before each commit through `pipeline/scripts/check-pipeline.sh`, which runs ruff, mypy, import-linter, SQLFluff, `dbt parse`, dbt's unit tests and pytest, fastest first; pytest alone under 1 s at s008 (F37). pytest runs in parallel by default, set in `addopts` of `pipeline/pyproject.toml`: `pytest-xdist` starts one worker per CPU, up to 8, and an idle worker takes pending tests from a busy one; `-n 0` runs in serial, in one process (d017). A local run of `check-pipeline.sh` prints only each check's heading, warnings, errors and status lines; a run with `CI` set prints each tool's full output (d017). The Claude Code hook `.claude/hooks/python-lint.sh` formats and lints each edited Python file. Every level in the `pipeline` job of the PR run (F39) and again in the `main` run (F40).

#### SQL in dbt (`pipeline/dbt/`)

1. **When:** a model's unit tests are written before the model, as in Python; its contract and data tests are written with it.
2. **Type:** unit, dbt unit tests on hand-written rows that replace the model's inputs, for each model's logic. Model contracts (enforced) and data tests are runtime checks of every production `dbt build`, not test levels; the shell's integration tests cover them by running dbt on fixtures (Python above). The completeness test of the dbt docs site, an integration test in pytest (`pipeline/tests/integration/test_dbt_docs_site.py`), generates the site and fails, naming the field and the item, when a description, a loader, the tag of a role or the dependency on an extract's model is missing, a description contains an internal code, or dbt's telemetry is on ([d015 › D12](designs/d015-dbt-docs-site.md#d12-a-pr-that-leaves-the-site-incomplete-fails)). Static check: SQLFluff.
3. **Format:** unit tests in the YAML beside the models (`given` rows → `expect` rows), one concept each; data tests named after the rule they check (e.g. a DQR ID); project generic tests in `tests/generic/`; SQLFluff configured in `pipeline/pyproject.toml`.
4. **Where:** each layer's YAML in `pipeline/dbt/models/` (e.g. `silver/silver.yml`; `silver/quality/quality.yml` for the quality models, split by folder), and `pipeline/dbt/tests/generic/`.
5. **Runs:** in `check-pipeline.sh`: `dbt parse`, then `dbt seed`, since `dbt run` loads no seed and a model may read one, then `dbt run --empty` to build the upstream relations with no rows, then the unit tests selected by `test_type:unit` ([s017 › P6](spikes/s017-dbt-in-the-pipeline.md#55-production-inputs)). The Claude Code hook `.claude/hooks/sql-lint.sh` fixes and lints each edited `.sql` file. In the `pipeline` job of the PR run and the `main` run.

#### Cloudflare Worker (JS, `capture/`)

1. **When:** tests before code, as in Python. TDD was shown only in Python (F22); the Worker follows the same rule on paper.
2. **Type:** unit for the functional core (pure functions such as `rawKey` or `extraFetch`), with a fake R2 binding where a test needs R2 to fail, since the in-memory one cannot; integration for the `scheduled` handler in `workerd`, with an in-memory R2 binding and the source simulated by Miniflare `outboundService` (F33), and timeouts and size limits passed as test values; contract, producer side, on the same vectors (F35); post-deploy smoke test, `scripts/smoke-test.js`, run by `scripts/deploy.sh` on the first pass of each new version, for what no local simulation verifies, such as `encodeResponseBody: 'manual'` (F34; [d013 › D1](designs/d013-capture-deploy-script.md#d1-deploy-script-verified-by-the-first-pass)). The two scripts have their own unit and integration tests, in Node with no network: the smoke test reads recorded R2 responses, and `deploy.sh` runs in a temporary Git repository with stand-ins for `npm`, `npx` and `node`.
3. **Format:** `@cloudflare/vitest-plugin` with `vitest` (F8); Arrange–Act–Assert, one concept per test, assertions on outputs (F21, F23); no network: `outboundService`, not MSW, when bytes must stay unchanged (F6–F8, F28); the oracle does not travel through the mocked path. Files `<module>.test.js`, matched by the default `include` pattern of [Vitest](https://vitest.dev/config/#include); test names are plain sentences stating behaviour and condition, the JS form of `test_<behaviour>_<condition>` (F26).
4. **Where:** `test/unit/`, `test/integration/` and `test/contract/` inside the component, run in `workerd` by the Vitest project `worker`; the scripts' tests in `test/scripts/unit/` and `test/scripts/integration/`, run in Node by the project `scripts`, both declared in `vitest.config.js`; fixtures in `test/fixtures/`, trimmed from live responses by `scripts/trim-fixtures.js` ([ADR-0037](decisions/0037-test-fixtures-per-component.md); [d004 › Fixtures](designs/d004-bronze-data-capture.md#fixtures)); Node pinned in `.nvmrc` within the range the test tools support (F9).
5. **Runs:** locally before each commit, about 1.3 s (F37); PR run 13–15 s (F39); `main` run (F40); smoke test after each deploy, run by `scripts/deploy.sh`, which rolls back to the previous version when it fails (F40; [d013 › D1](designs/d013-capture-deploy-script.md#d1-deploy-script-verified-by-the-first-pass)).

#### Web page (TypeScript, `web/`)

1. **When:** tests before code, as in Python, for the files that decide what to show. A browser test is written with the journey it covers.
2. **Type:** unit for the files that decide what to show, with no browser or network; contract, consumer side, for the check of each data file that the page reads; end to end for the main journeys of the visitor, on the built page in a real browser. Static check: the types, in strict mode. The look, the smoothness and Safari on the iPhone are a demonstration by the owner, and screenshots are not compared, since small differences in how the map is drawn would raise false alarms ([d018 › Tests](designs/d018-web-page-first-version.md#tests)).
3. **Format:** `vitest` for unit and contract tests, in Node; `@playwright/test` for the browser tests, in Chromium only. Arrange–Act–Assert, one concept per test; the current time passed as a parameter. In the browser tests, sample files answer every request to the data and the base map, or the request is made to fail; a request to any other server, or a violation of the security policy, fails the test; a test waits for something to appear, never for a fixed time. Test names are plain sentences.
4. **Where:** `web/test/unit/`, which repeats the paths of `web/src/`, with the calculations of `web/scripts/` in `unit/scripts/`; `web/test/contract/`; `web/test/e2e/`; `web/test/fixtures/`. Node is pinned in `web/.nvmrc`.
5. **Runs:** locally before each commit through `web/scripts/check-web.sh`, which checks the types, runs the unit and contract tests, builds the page with invented values and runs the browser tests on that build, served by `wrangler dev`. The same script runs in the `web` job of the PR run and the `main` run. Its path filter holds `web/**`, `contracts/latest-station-count.json` and `ci.yml`. When a browser test fails, its trace is kept with the run.

#### Contract (between components)

1. **When:** as soon as a contract between two components is defined, before either side is written.
2. **Type:** contract tests. Format/behaviour contracts (keys, naming, encoding): shared golden test vectors (F35). Data-shape contracts of a JSON document: its JSON Schema (draft 2020-12) with shared vectors, in the same format. Reasons: [ADR-0050](decisions/0050-contract-tests-by-contract-kind-with-native-schemas.md).
3. **Format:** one JSON file with `valid` cases (input → expected output) and `invalid` cases, each breaking exactly one rule with its `reason`; binary payloads are built in memory by the tests. A change to the contract makes the valid data stop meeting it; it never relaxes it.
4. **Where:** one shared file per contract in `contracts/` at the root, owned by no component, read by relative path by the producer tests and the consumer tests (F35); inside the path filters of every component job that reads it.
5. **Runs:** inside the test runs of both sides, so a contract change fails both (F18, F35).

The event registry (`contracts/log-events.registry.json`) is reference data, so it has a JSON Schema (`contracts/log-events.schema.json`) and no vectors. Each reader checks it against the schema and its own use of it: capture (`test/contract/log-events-registry.test.js`) and the pipeline (`tests/integration/test_log_events_registry_contract.py`) check that every event they write is registered, and `monitoring/` builds its alerts from it. The registry and its schema are in the path filters of the `capture`, `pipeline` and `monitoring` jobs.

#### Terraform (`monitoring/`)

1. **When:** tests before the configuration they verify, as in Python; a rule's test is written with its alert.
2. **Type:** unit, `terraform test` with a mocked provider, in plan mode: it verifies each rule's query, threshold, labels and routing as planned, not that Grafana evaluates them. The catalog tests compare the planned artefacts' IDs with the rows of [`observability.md`](observability.md), both ways, and its events table with the one rendered from the event registry. Static checks: `terraform fmt -check`, `terraform validate`; the Claude Code hook `.claude/hooks/terraform-fmt.sh` formats each edited Terraform file. What only the live service shows (that an alert fires and notifies) is a demonstration in the design's Done when ([d009 › Test plan](designs/d009-monitoring.md#26-test-plan)).
3. **Format:** files `<topic>.tftest.hcl`, one `run` block per behaviour, named after it; assertions on planned values, with the files the configuration reads through `file(...)` read the same way in the test.
4. **Where:** `monitoring/tests/`; the provider is pinned in `versions.tf` and locked in `.terraform.lock.hcl`, Terraform in `.terraform-version`.
5. **Runs:** locally before each commit through `monitoring/scripts/check-monitoring.sh`, which runs format, init with the locked provider, validate and test, with no network call to Grafana Cloud and no credential. The same script runs in the `monitoring` job of the PR run and the `main` run. Its path filter holds `monitoring/**` and the files Terraform and its tests read from outside it: the event registry, its schema, `pipeline/src/bikesharing/core/run_settings.json`, `docs/observability.md` and `docs/observability-runbooks.md`.

#### Docs (Markdown)

1. **When:** no test is written; every Markdown change in the lint scope is linted (F49, T023).
2. **Type:** static check (markdownlint), not a test level (F49).
3. **Format:** the default markdownlint rules except MD013 (line length) and MD060 (table column style), with MD024 on `siblings_only`, plus the "write them right the first time" list in `.claude/rules/docs/general.md`. Cosmetic rules (spacing, blank lines, list numbering) are fixed with `--fix`, not by hand (T023).
4. **Where:** scope (`globs`) and rules in `.markdownlint-cli2.yaml` at the root, the single source for CI, the hook and local runs: root `*.md`, `docs/`, `.claude/` and `spikes/`, skipping anything Git ignores (`gitignore: true`). `paths:` in `.claude/rules/docs/general.md` mirrors the scope. Replaces the `docs/`-only scope of s007 (T023).
5. **Runs:** PR run and `main` run (F49). Local layer: the Claude Code hook `.claude/hooks/markdown-lint.sh` (PostToolUse on Edit/Write) fixes and lints the scope after every Markdown edit and reports only the edited file's remaining errors. Hooks inherit the PATH of the process that launched `claude`, so the hook fails (exit 1) when `node` is not on it, instead of passing unlinted (T024). Its `--fix` may rewrite files that `.claude/settings.json` marks as `ask` (`.claude/**`, `CLAUDE.md`, `docs/decisions/**`) without confirmation: accepted because it changes formatting only (T024). The owner lints with `bash scripts/lint-docs.sh` (`--fix` to apply fixes), after `npm ci` once per clone (T023).

## CI flow

1. Branch `tNNN-short-title` from an up-to-date `main` (ADR-0013); before each commit, `/implement` runs the tests of the touched component (F37).
2. First push opens a draft PR. No CI on `push` to feature branches: the PR's `pull_request` run fires on every push (F38).
3. The `pull_request` run is the gate: every automated level of every affected component, contract tests and `docs` lint, light, at most 10 min wall-clock (F39, F47). Branches must be up to date before merging (ADR-0014, F42).
4. Rebase merge (ADR-0013).
5. The `push` run on `main` repeats the workflow on the merged result; it may hold heavier tests, and later post-deploy smoke tests (F40).
6. A scheduled run holds checks against live sources, outside the gate and not required (F41, paper).

### Moving tests

When the `pull_request` run passes 10 min wall-clock, the slowest group of tests moves from the PR run to the `main` run, starting with the heaviest job. It stays in the local layer, and a red `main` run is fixed at once in a new PR. On 2026-11-20 the run took 1 min 58 s to 2 min 17 s, so nothing moves ([d008 › Implemented](designs/d008-pipeline-platform-and-walking-skeleton.md#41-implemented)).
