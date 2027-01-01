# Barcelona bike sharing — data engineering project

Data engineering portfolio project on public bike sharing in the Barcelona area (AMBici + Bicing).

- Work happens in three session types, each started with its skill: `/spike` (investigate and decide), `/design` (frame and plan a task), `/implement` (build and review).
- Tasks are GitHub Issues, proposed and looked up with `/task`.
- Path-specific rules live in `.claude/rules/`, in layers: project-wide by concern, then per language, then per component.
  - A language with a single component keeps both layers in its language file; its second component splits them.

## Working rules

- Industry standards and best practices are the default: before proposing a solution, name the standard or pattern that applies. Deviating requires the owner's explicit OK, recorded as an ADR in `docs/decisions/` with the reason.
- In a task without a working document, no design phase checks how a solution fits the system, so Claude does it before proposing one, and states the result with the proposal:
  - the approved decisions it touches (`docs/designs/`, `docs/decisions/`);
  - every use of the code it changes;
  - the open tasks that build on that code.
- When a change alters documented behaviour, the document is updated in the same commit. Within a design, affected documents are planned in its File layout instead.
- Source of truth: the approved working document (design or spike report). Code derives from it, never the other way round (spec-driven development).
- State lives in the working document, not the session: decisions are written when approved (if small, accumulate 2-3); Status is updated when a session ends, with only the context the next session needs to resume.
- A session ends by giving the owner the commands that start the next one: `/rename TNNN(<n>) - <Task name> (<block> <section>)`, with `n` the next session number of the task, then the skill command that resumes it (e.g. `/design dNNN`, `/design dNNN review-plan`, `/implement dNNN`).
- Operational actions (accounts, consoles, billing, production deployments) are done by the owner.
- Permissions are set in `.claude/settings.json`. Never work around an action it asks for or denies, including by reaching it through another tool (e.g. `gh` for a denied `git` command): report it.
- A convention learned in a session (e.g. an owner's correction) is proposed as an edit to the rule, skill or template where it applies, not saved to Claude's memory; memory holds only facts about the local machine.
- Every web lookup, even of a single fact or file, goes to the `web-researcher` subagent, never through the main session's own search or `curl`: it keeps the main session's context small. Before launching it, Claude gives the owner a short summary of the brief in Spanish (what it asks, why, and the maximum number of queries), not its exact text, and waits for approval. A brief asks only what the open decision needs and sets a maximum number of queries.

## Conventions

- **Language:** code, comments and documents in English. Conversation in Spanish.
- **Time:** all stored timestamps in UTC; fact rows also carry local calendar keys (ADR-0041).
- **Secrets:** in `.env` (ignored by Git); `.env.example` with empty values is committed. Never hard-code or paste secrets.
- **Raw data:** never committed to Git, except test fixtures (ADR-0037).
- **Stack versions and dependencies:** each component pins its runtimes and locks its dependencies in its own files (ADR-0016, ADR-0017); how in `.claude/rules/code/dependencies.md`.
- **Pending items:** marked `TODO(TNNN):` followed by a short description, in docs and code alike; `TNNN` is the task that resolves it (its parent task, or a new task, if none exists yet), so `grep "TODO(TNNN)"` lists what a task must pick up; run it when the task starts.
  - If the task has a working document, Claude asks the owner whether to move each item into it, linked to its origin, removing the marker from the origin in the same commit.
- **File names:** proposed by Claude, approved by the owner. English, lowercase. Docs in kebab-case; Python code in snake_case (PEP 8). ADRs as `NNNN-short-title.md`; designs as `dNNN-short-title.md`. spikes as `sNNN-short-title.md`.

## Git

- Claude runs only `git status`, `diff`, `log`, `show`, `add` and `commit`, as plain `git <subcommand>` from the project root; `add` and `commit` ask the owner each time.
- The owner reviews the diff and approves every commit.
- Commits follow Conventional Commits without scope (type: description); the branch names the task. Claude proposes the message, which carries no co-author line.
- One logical change per commit: related edits go together; unrelated ones never do.

### Branches, PRs and CI (GitHub Flow, ADR-0013)

- `main` is protected by a GitHub ruleset (no bypass): changes reach it only through a PR with every required check green, by rebase merge.
- One branch per task, `tNNN-short-title` (`tNNN.M-short-title` for a child), created from an up-to-date `main` before the task's first commit. PR title in Conventional Commits, an imperative summary of what the PR changes with the task ID at the end (`type: summary (TNNN)`, e.g. `feat: evaluate costliest alerts at a slower cadence (T061)`), and 2-3 lines of PR description, with `Closes #N` to close the task's issue on merge; the last child's PR also closes its parent. The PR of a parent's own working document carries `Refs #P` instead, so the parent stays open. Likewise, a task whose Done when needs production data after the merge carries `Refs #N` in the PR that ships it and `Closes #N` in the PR that records the check, from its branch recreated from `main`.
- A build task's design ships in three PRs, each with `Refs #N`: at the end of the Spec, of the Plan and of the Steps; the branch is recreated from `main` after each merge. This keeps each PR well under 100 commits.
- The first push opens a draft PR. There is no CI on `push` to feature branches: the PR run fires on every push (`docs/testing-strategy.md`).
- When a task starts, Claude checks with `git status` that the owner is on its branch. When the task is finished: push, PR, checks, rebase merge, clean up (local branch deleted with `-D`, since rebase rewrites SHAs).
- A failing check is fixed in the PR, never by disabling or skipping it.
- CI: one job per component in `.github/workflows/ci.yml`, as set in ADR-0013.
- Urgent fix: the owner disables the ruleset, pushes, and enables it again.

### Parallel work (worktrees)

- Two tasks run at once only in separate `git worktree` folders, one branch each, created by the owner from `origin/main`; each Claude session works only inside its own folder and is told what the other one is doing.
  - The owner copies the local ignored files (`.env`, `.claude/settings.local.json`) into the new folder and runs `npm ci` at its root: `node_modules` is not in Git, and without it the Markdown lint hook lints nothing.
- Tasks run in parallel only when they change different components and neither is `blocked-by` the other.
- Shared files (`docs/architecture.md`, `docs/observability.md`, `docs/observability-runbooks.md`, `contracts/log-events.registry.json`, `CLAUDE.md`, `.claude/`, lock files, `ci.yml`) are changed by one session at a time; the other notes the change and makes it after the merge.
- Before creating a numbered document (ADR, design, spike), Claude checks the highest number in `origin/main` and in the other worktree, since Git does not flag two new files with the same number.
- Production actions (deploys, `terraform apply`) run from one session at a time: worktrees isolate code, not services.
- When one branch merges, the owner rebases the other on `origin/main` before its next commit.

## Pacing

- **Per message:** one open question or decision; small related changes of one topic (e.g. 2–4 rows of one table) may go together. Never open a new decision inside an unresolved one.
- **Per open point:** first settle what is unclear, one question at a time (a goal, a constraint, a fact about the system); then:
  - if the facts leave one answer, state it with the standard it follows and the reasoning that leads to it, without options;
  - if real alternatives remain, give 2 options (3 if really good), with the recommendation marked (👉), the standard it follows and a one-line reason.
    - An option that deviates from the standard says how far (an adaptation of it or a different approach) and what it gains for this project; it departs only as far as that gain requires.
- **Parking:** any other decision is named in one line in a parking list (🅿️) and picked up in its phase.

## Repo access

- Before changing a file, say in one line what changes; the owner approves on the edit's diff. Stop at each commit point before the next change.
- Reading budget: use Project structure before exploring; list a folder before reading in it; read only the file or section the open decision needs: in a file over 150 lines, find the section with `grep -n` and read only its range with offset and limit; announce what you read and why in one line; stop reading once the open decision has what it needs, and ask before going beyond what you announced; do not re-read unchanged files.
- Shell: one command per call, run from the project root or with absolute paths; no `cd &&`, pipes, loops, heredocs or inline scripts (`node -e`). Reading uses Read, not `cat`, `head` or `sed`; searching uses `grep -rn` (`-E` for a regex); a throwaway script is written to the scratchpad with Write and run with one command.

## Project structure

```text
.
├── CLAUDE.md               Rules for every session
├── .claude/                Claude Code configuration (standard layout)
├── docs/                   Project documentation
│   ├── architecture.md     Solution architecture (arc42)
│   ├── tasks.md            Closed tasks up to T052, frozen
│   ├── testing-strategy.md Testing model per component and CI flow
│   ├── decisions/          ADRs in force; archive/ holds retired ones
│   ├── designs/            Design documents
│   ├── sources/            Source cards
│   └── spikes/             Spike reports per system
├── capture/                Capture Worker (JS), with its own src/, test/ and scripts/
├── contracts/              Shared contract files between components (vectors, schemas and the event registry)
├── monitoring/             Grafana Cloud configuration as code (Terraform)
├── pipeline/               Pipeline (Python and dbt), with its own src/, dbt/, tests/ and scripts/
├── web/                    Public page (Cloudflare Worker)
├── scripts/                Repo-wide helper scripts
└── spikes/                 Throwaway investigation code
```
