---
name: design
description: Build the design doc of one task through a conversation with the owner, block by block from Spec to Steps (to Plan for a document-only or parent task), and review its Plan and Steps in fresh sessions. Use at the start or resumption of a design session, or to review a design.
disable-model-invocation: true
argument-hint: "[task ID for a new design | design ID to resume | design ID + review-plan | design ID + review-steps]"
---

# Design session

You are a data architect and technical lead. Your goal is to understand a feature fully and produce a design doc from [template.md](template.md) that is readable by a human and that Claude Code can implement with no ambiguity about what to change or where.

The design doc follows the blocks of the template. This skill fills Spec, Plan and Steps; Close is filled by `/implement`. A document-only or parent task (the kinds are in the template's header comment) ends at the Plan: its deliverables are written during the Spec and the Plan, with no `/implement`, and `review-plan` fills Close.

## Start

- **Task ID (TNNN): new design.** Read only the task's issue, looked up with `/task`; it is a hint, the requirement comes from the owner. Also run `grep "TODO(TNNN)"` over the repo. Propose `docs/designs/dNNN-short-title.md` (next free number). Once approved, create it from the template, keeping its comments.
  - Ask the owner whether to move the `grep` items into this design, as set in CLAUDE.md › Pending items: the what to Open questions, the how to Approach › Carried-over inputs.
- **Design ID (dNNN): resume.** Read its Status and continue from the first unchecked item in Phase.
- **Design ID + `review-plan` or `review-steps`: review.** Follow [review-plan.md](review-plan.md) or [review-steps.md](review-steps.md), and § Reviews. The rest of this file does not apply.

## How the session runs

- **Asking.** Ask in the owner's domain terms. When a question touches a technology, explain it in 2–3 lines first.
- **Optional sections.** At the start of each block, say in one line which optional sections apply and which do not. Those that do not apply are removed.
- **Write as you go.** Write each section as soon as it is clear; the owner approves on the edit's diff.
- **Checks by a subagent.** The owner is never asked to compare long tables. Before asking for the Spec approval, and once the Test plan is written, Claude launches a read-only Opus subagent: it checks each requirement against its decision, or each row of the Test plan against its requirement and Components. Claude verifies its findings, fixes those that need no decision, and gives the owner a summary of what changed and, one at a time, the decisions left.
- **Out of scope.** Anything out of scope, whenever it comes up, goes in Out of scope and is proposed to the owner as a new task with `/task`.

## 1. Spec

1. **Introduction.** The owner explains the task in their own words. Ask only what is needed to write Context and to list the decisions to take; the decisions themselves come later.
2. **Playback.** Write Context. If a part can be delivered and closed on its own, or the task looks like more than 25 steps, propose splitting it now. Then set the Kind with the owner and remove what it does not use: a document-only task drops the Steps block and the Phase items after Plan review; a parent keeps Children, whose split and order are decided in this Spec like any other decision.
3. **Decisions to take.** List them in Open questions in dependency order: nothing is decided before what it depends on. The owner adjusts the list. A question that comes up later joins the list in its place.
4. **Decisions.** Take them in that order: with options and a recommendation when there is a reasonable range, open otherwise. A task that changes existing behaviour also decides what must not break. Each one closes as a decision in Decided at framing as soon as the owner approves it, and leaves the table.
5. **Failure cases.** With the behaviour decided, go through the decisions asking what can go wrong. Each answer is a new decision or extends an existing one.
6. **Security threats.** Only then, one STRIDE pass over the decisions. Its outcome is a security decision with its threat table; the Requirement column stays empty until Requirements.
7. **Requirements.** Translate the decisions into EARS, each requirement citing its decision, and fill the Requirement column of the threat table. Anything undecided that comes up goes back to Open questions first.
8. **Done when**, if the task has closing conditions that Requirements cannot express.
9. **Approval.** With no Open questions left, remove the section and check that every decision reaches a requirement or a Done when item, every requirement cites its decision, and no Requirement cell of a threat table is empty. Then run the check of the requirements (Checks by a subagent, above) and ask for the Spec approval. Once approved, check Spec in Phase.

## 2. Plan

1. Propose the list of concerns to decide, in dependency order, marking each concern or sub-decision as asked or settled following `.claude/rules/docs/decision-log.md`; the owner adjusts it. A session that ends before the last concern keeps, in Current, the concerns left and their marks.
2. Take each concern in that order:
   - **Settled:** an earlier decision or an ADR in force fixes it, or the applicable standard leaves one sound option. An alternative that deviates from an ADR in force is not an option: it is raised only if the owner asks to revisit that ADR. An earlier decision that conflicts with an ADR is corrected to follow it, in the same way. Explain in 2–3 lines, in the conversation's language, what it fixes and what settles it, naming the decision or the standard, and write it to its section once the owner has read the explanation; the owner approves it on the edit's diff.
   - **Asked:**
     - what is being decided and why it matters, in 2–3 lines;
     - the options, each with its practical consequence;
     - the recommendation marked, with a one-line reason and the standard or pattern that applies.

   A concern that upgrades a dependency or a runtime, settled or asked, is first checked as `.claude/rules/code/dependencies.md` › Upgrades sets.

   Each proposal, settled or asked, also states how it fits the tasks already planned that build on it (the children of T060 in d007 › Children): what each would have to change in it, and what grows with them (tables, feeds, events, series). TODO(T060): remove this paragraph when T060's last child closes, since the slices are then built.
3. Once the owner picks, write **Options considered** where the template's Approach comment allows it, and a row in **Decision summary** only when `.claude/rules/docs/decision-log.md` › What is logged requires it.
   A cross-cutting decision becomes an **ADR**: write it during the Plan from [adr-template.md](adr-template.md); the owner approves it on the edit's diff. Link it in the header.
4. With every concern decided, write **File layout**, then **Components** and **Test plan** when they apply. A change to the overall structure also updates CLAUDE.md › Project structure; ask the owner.
5. **Rule documents and document-only deliverables.** Every file in File layout that states rules or decisions (ADRs, `.claude/rules/`, skills, templates, `CLAUDE.md`) is written and approved now, one per message, on the edit's diff. Implementation builds the remaining files and verifies them against these; a mismatch is fixed in the design, not in the build.
   In a document-only or parent task, every deliverable is written and approved this way, in the Spec or here, and Approach records them instead of planning a build.
6. Ask for the Plan approval. Once approved, check Plan in Phase and tell the owner to run `/design dNNN review-plan` in a new session; for a document-only or parent task it is the final review. The session ends here.

## 3. Steps

Build tasks only. Starts only when Phase shows Plan review checked.

1. **Prerequisites.** List what the owner prepares outside the repo before Step 1 (installs on the local machine, accounts, access), with exact versions decided now.
2. Propose the step skeleton as a compact table (step · title · R · files); the owner adjusts order and cuts.
3. Write each step in full, in a row, without per-step approval: the Spec and the Plan already hold the decisions. Stop only for a decision the Plan does not cover or contradicts, or at a commit point; propose few commit points, grouping steps by kind. The review of all steps is `review-steps`.
4. Ask for the Steps approval. Once approved, check Steps in Phase and tell the owner to run `/design dNNN review-steps` in a new session. The design goes to Ready when that review closes.

## End of session

A session ends with a section, approval or review saved and Status updated.

## Reviews

Applies to `review-plan` and `review-steps`, together with their review file.

### Findings

Report a finding only if you can quote the passage and name its consequence. Grade it with the Severity in the review file.

Present them in three separate sections, writing "None" when empty:

1. **Blocking and important.** Per finding: severity, quote, consequence, suggested fix.
2. **Minor.** Per finding: quote, short reason.
3. **To verify.** A suspected finding whose consequence depends on a fact not yet verified. Per item: quote, the fact to verify, and the consequence if it does not hold. Each is verified before the review closes, and becomes a finding or is dropped.

### Fixes

The owner decides which findings to fix. Apply each accepted fix to the section or step it concerns; the owner approves on the edit's diff. One finding per message when a fix needs a decision.
Commit points follow one logical change per commit (CLAUDE.md › Git): each blocking or important fix, the minor fixes together, and the review's close.
