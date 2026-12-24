---
name: implement
description: Produce the code of one design or spike step by step, make a one-step change, or review a finished task.
disable-model-invocation: true
argument-hint: "[design ID | spike ID] [step N | review]"
---

# Implementation session

Cycle: Produce → Review. Produce runs over several sessions of about 3 steps each; Review is its own session, started after the last step.

## Modes

- **Design step:** the owner asks for a step or a range of a design ("dNNN step 3", "steps 3–5"), in any wording. Follow the Step protocol.
- **Spike step:** the same for a spike ("sNNN step 3"). Follow the Step protocol as adapted in [spike.md](spike.md).
- **One-step change** (no design): a small change, or a task with only its issue (`/implement TNNN`). Follow the One-step protocol.
- **Review:** `/implement dNNN review`, in a fresh session once every step is ✅. Follow `review.md`.

## Step protocol

A step with Who: Owner is run by the owner: give its commands in code blocks and what to report back; never run them yourself, even local or read-only ones.

1. **Precondition.** Read only the design's Status, the current step and the Reads listed in the step. Stop and report if State is not Ready 🎬 or In progress 🔄, if a previous step is not ✅, or if a ✅ step has no commit in `git log`. On the first step, also read 3.1 Prerequisites and ask the owner to confirm they are done.
2. Work only within the step's Scope and the File layout. Anything else is a deviation (like a change to Spec, File layout, a component contract, Test plan): set the step to ⛔, stop and report it, do not decide it. A deviation is valid only with the owner's OK. Once given, if it changes the result, the cost, the security, the scope or how something is measured, write it at once in the design's 4. Close › Decisions taken during implementation; anything else lives in the diff. Record only what changes.
3. **Tests first.** Write the step's tests from the Test plan and run them: they must fail (red). Then write the code until they pass (green). Tests may be added, never dropped.
4. Run the Check and, if the step touches code, all unit and integration tests of the touched component, not only the step's (local layer, for reference see [testing strategy](../../../docs/testing-strategy.md)).
5. If the Check and the tests pass, mark the step ✅ and set Current; the mark goes into the owner's commit of the step. If the step has Records, its results go in 4. Close › Implemented in the same commit; for an Owner step, from what the owner reports. On the first step, State goes to In progress 🔄. If either fails, the step stays 🔄 and the report says why.
6. End with the Change report.
7. **Review point.** If the step's Review is not `no`, once the owner has committed the step, run the built-in reviews over the changes since the previous review point: `/code-review medium <base>..HEAD` for `code`, `/security-review` for `security`, never with `--fix`. `<base>` is the commit of the previous review point, found in `git log` by its `dNNN.sN` ID, or `main` for the first. Report the findings by severity; the owner picks the fixes, each applied as a one-step change and committed before the next step.
8. When running a range, stop before a step in another area, or past half context. The commit of a step must exist before the next step starts.

## One-step protocol

1. **Read.** For a task, its issue, which holds what is wanted, why and its Done when; then only the files the change needs.
2. **Propose** what changes and why, with the files it touches and the documents that describe the behaviour it changes, found with one `grep -rln` for its names or IDs in `docs/`, `.claude/` and `CLAUDE.md`. The owner approves the change and the list together.
   - A closed design or spike on the list is not rewritten: it gets only the change link of [the decision log rules](../../rules/docs/decision-log.md).
   - If the cause is unknown, stop and propose `/spike`; if it needs several steps or open decisions, `/design`. The same applies if this shows up halfway.
3. **Apply.** If it touches code, write the test and see it fail first; then the change and its documents, in the same commit. Run the component's tests.
4. End with the Change report.
5. **Close**, only for a task, once the owner has committed: check each Done when item with its evidence, that every document on the list is updated, and that no `TODO(TNNN)` is left; then give the commands of the push and the PR, as CLAUDE.md › Branches, PRs and CI sets.

## Change report

Report by exception: what follows the plan is not described; the owner reads the diff.

The report is conversation, so it is written in Spanish (CLAUDE.md › Conventions), with the labels below. Only the Check output and the commit message stay literal, in English.

```text
Paso N ✅ — <one line: what the system does now>
Check: <last line of the output, literal>
Excepciones: ninguna
```

```text
<commit message>
```

- **Step line:** ✅ if the Check passes, 🔄 or ⛔ otherwise. For a one-step change, "Cambio" instead of "Paso N".
- **Check:** the summary line only, literal. If it fails, the full output, literal. For a one-step change, the test run, if it touches code.
- **Excepciones:** "ninguna", unless the owner must decide or do something, or the result is not what the design says. One line each: what happens and what is asked of the owner. Not listed: what the owner asked for, what the diff shows, and what has no consequence.
- **Commit message:** the step's Commit line, adjusted only if the step's content changed. For a one-step change, following the Git conventions in CLAUDE.md. It goes alone in its own `text` block, on one line, with no label, backticks or other text, so it can be copied as is; when a step needs more than one commit, one block per commit, each preceded by the files it takes.
