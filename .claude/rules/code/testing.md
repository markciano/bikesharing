---
paths:
  - "pipeline/**"
  - "capture/**"
  - "contracts/**"
  - "monitoring/**"
  - "web/**"
---

# Testing rules (all languages)

Reasons and per-component detail: [testing strategy](../../../docs/testing-strategy.md); read only the section of the component you touch. Tool-specific rules are in `python.md`, `sql.md`, `cloudflare-worker.md`, `web-page.md` and `terraform.md`.

## Principles

- Follow the test pyramid.
- Every requirement has a verification method in its design's Test plan (IADT: Inspection, Analysis, Demonstration, Test); those verified by Test have at least one test, at the lowest level that can verify it.
  - A test that verifies a Test plan row says so in a comment above it (after `//` or `#`), a traceability tag:
    - `Verifies <rule ID>` when the test checks a rule of a catalog, such as a transformation rule of `docs/data-model.md` or a data quality rule of `docs/data-quality.md` (e.g. `Verifies TR9`, `Verifies DQR14`), since the catalog outlives the design;
    - `Verifies <design ID> <R>` otherwise (e.g. `Verifies d004 R7`), cited by requirement since that is what the Test plan lists.
- Tests verify observable behaviour, not implementation details.
- Tests are written first (TDD: red, green, refactor).
- Arrange–Act–Assert; one concept per test; no shared state or order dependency between tests.
- A test's name states the behaviour and the condition; its form is in each language rule.
- No test touches the network: use recorded fixtures (ADR-0037); edge cases are written by hand.
- Code that depends on the current time, a timeout or a size limit receives it as a parameter; tests pass a fixed UTC time and small values, never the production ones.
- Data quality checks on the data itself belong to the pipeline design, not to the test suite.

## Running tests

- Claude runs tests from the project root, as a single command, in exactly the form `.claude/settings.json` allows, so they run without a permission prompt; each language rule gives that command. A variant (a `cd`, a reordered flag) is not allowed and prompts.
- A component's checks may run in the background while the session goes on. Their result is valid only for the code as it was when they started, as a CI run is valid only for the commit it tested (d017 › D6):
  - while they run, the session may talk, read and edit documents, but changes no file under the component's folder;
  - if a file under that folder changes during the run, the result does not count as a step's check, and the checks run again;
  - no commit is proposed until the result is in.

## Contracts between components

- A contract is tested as soon as it is defined, before either side is written.
- Format and behaviour contracts (keys, naming, encoding) use shared test vectors in `contracts/` at the root, owned by no component: one JSON file per contract, with `valid` cases (input → expected output) and `invalid` cases, each breaking exactly one rule and stating its `reason`.
- Reference data that several components read, such as the event registry, is a document, not data one component sends another, so it has no vectors: a JSON Schema in `contracts/` fixes its shape, and each component that reads it validates it against the schema and checks its own use of it, such as every event it writes being registered.
- Producer and consumer tests read the same file by relative path. Binary payloads are built in memory by the tests.
- A contract change makes the valid data stop meeting it; the vectors never relax it.
