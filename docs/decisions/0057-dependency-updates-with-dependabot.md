---
status: Accepted
date: 2026-12-27
---

# Dependency updates proposed by Dependabot

## Context and problem statement

Each component locks its dependencies ([ADR-0017](0017-dependencies-locked-per-component.md)) and pins its runtime ([ADR-0016](0016-runtime-versions-pinned-per-component.md)), so no version changes on its own, security fixes included. Someone has to find out that a new version exists and bring it in.

- **Security:** a known vulnerability stays in the project until its fix is installed.
- **Drift:** the longer a dependency goes without updates, the larger and riskier the change when one becomes urgent.
- **Trust in new releases:** a release may be faulty, or malicious if its author's account was stolen; both are usually found within days.
- **Control:** every change reaches `main` through a reviewed pull request with its checks green ([ADR-0013](0013-github-flow-with-rebase-merge.md)).
- **Effort:** one person maintains the project, so the updates must take little time and arrive in few pull requests.
- **Throwaway code:** the spikes keep their lockfiles as a record of what they ran. Their code is not deployed, so a vulnerability in it is not a risk to the platform.

## Considered Options

### 1. Updates by hand

The owner reviews the vulnerability alerts and the new releases, and updates each component.

- Pros:
  - No tool to configure, and no pull request nobody asked for.
- Cons:
  - Depends on someone remembering: alerts pile up and versions fall behind.

### 2. Dependabot

GitHub's own service opens a pull request for each vulnerability with a fix, and for new releases on a schedule.

- Pros:
  - Part of GitHub: no other provider gets access to the repository.
  - Uses the same alerts GitHub already shows; one file in the repository sets the schedule, the grouping and the waiting time.
- Cons:
  - Does not support every ecosystem of the project.
  - Fewer options to group and filter updates.

### 3. Renovate

A bot by another provider, installed as an app in the repository or run by the project itself.

- Pros:
  - Supports more ecosystems and has finer rules, useful across many repositories.
- Cons:
  - Gives a third party write access to the repository, or adds a job to maintain.
  - More configuration than a project with a few components needs.

## Decision Outcome

**Chosen option:** 2. Dependabot

Rationale: it removes the dependence on someone remembering, and leaves control where it was, since it only opens pull requests: the checks run and the owner decides. It does so with no new provider and with the least to maintain, which suits a project with one maintainer.

It follows four rules:

- **Security fixes at once:** a vulnerability with a fix gets its pull request without waiting for the schedule.
- **Routine updates monthly, grouped by component:** they keep each step small, in few pull requests. A major version comes in its own, so that one that breaks something does not hold back the rest.
- **Only releases that have aged a week:** faulty or malicious ones have time to be withdrawn. Security fixes do not wait.
- **Spikes stay as they ran:** they get no routine updates, and their alerts are dismissed.

Why not the others:

- 1: it is how the project worked until now, and the alerts piled up.
- 3: its advantages show with many repositories or complex rules, and it costs access for a third party or one more job to maintain.

**Scope:** the libraries, providers and CI actions of every component. Runtime versions and the ecosystems Dependabot does not support, such as dbt packages, are still updated by hand.

### Consequences

#### Positive

- **Known vulnerabilities do not wait to be noticed:** the fix arrives as a pull request ready to review.
- **Small steps:** a routine update covers about a month of releases, so what breaks is easier to find.

#### Negative

- **Recurring work:** each month brings pull requests to review.
- **Green checks are not a full review:** they prove only what the tests cover. The guarantees the code takes from a library are still checked by hand, and a component with no tests gets no proof at all.
- **Settings outside the repository:** the security updates and the rules that dismiss the spikes' alerts live in GitHub's settings, with no history in Git. A rule names one file, so a spike that starts to raise alerts needs its own.
- **A gap remains:** what is updated by hand still depends on someone remembering.

## More information

- Configuration of the routine updates: [`.github/dependabot.yml`](../../.github/dependabot.yml).
- How an upgrade is reviewed: [`.claude/rules/code/dependencies.md`](../../.claude/rules/code/dependencies.md), section Upgrades.
- Reopened if the updates left by hand grow to the point where a tool with more ecosystems pays for itself; the candidate is option 3.
