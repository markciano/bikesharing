---
status: Accepted
date: 2026-12-07
---

# Monitoring rules bounded by window and cadence

## Context and problem statement

Alerts, panels and annotations read series that recording rules write from the log events ([ADR-0053](0053-monitoring-reads-metrics-from-recording-rules.md)). That bounds the cost of reading logs, but reading series has a cost of its own: Grafana Cloud counts every sample a metrics query reads, from alert and recording rules as much as from dashboards, and a rule reads its whole window again on each evaluation. A rule therefore costs the series it reads × its window over the step of those series × its evaluations, and the cost of a long window evaluated every minute grows with both.

The monthly metrics query allowance is proportional to the stack's billable series. The recording rules write few series, aggregated by design, so the allowance is small, and cutting series reduces it further. The Free tier's handling of usage above the allowance is not documented. Error budget alerts need windows of days, and evaluated every minute over per-minute series they read several times the allowance.

An alert on a monthly budget, or on any target measured over days, keeps its use when it fires tens of minutes later. No alert is acted on within minutes: a page reaches the owner, who responds within 30 min to 1 h, so an evaluation more often than that detects nothing sooner that can be acted on.

## Considered Options

### 1. Keep each rule's window and cadence free

Each rule reads the per-minute series and is evaluated as often as its author chooses.

- Pros:
  - No artefact between the series and the alerts.
  - The fastest response for every alert.
- Cons:
  - The cost of one long-window rule can exceed the allowance, and nothing shows it before the bill.

### 2. A numeric budget per rule

Each rule's cost is estimated from its series, window and cadence, and the sum stays under a share of the allowance.

- Pros:
  - The most precise bound.
- Cons:
  - Every change recomputes the sum, which depends on how many series each query reads at the time.

### 3. Structural limits on window and cadence

A rule's window sets the resolution it reads and how often it runs; long windows read a coarse aggregate that a recording rule computes once.

- Pros:
  - Checked by reading the rule's configuration, with no cost estimate.
  - Grafana's own guidance: long-range calculations in recording rules, query ranges close to the evaluation interval.
- Cons:
  - One more recording rule, and alerts over long windows fire later.

## Decision Outcome

**Chosen option:** 3. Structural limits on window and cadence

Rationale: the cost grows with window × cadence, so bounding both bounds every rule whatever its author, and the slower response only touches alerts on targets measured over days, which keep their use, or detection faster than the owner can respond. A numeric budget bounds the same thing, but each change must be recomputed; free rules leave the cost unbounded.
Why not the others: free rules already read several times the allowance; a numeric budget gives no bound a reviewer can check without recomputing it.

- **Resolution by window:** a rule whose window is 1 h or shorter may read the per-minute series; a longer window is read from a coarse aggregate of them, never from the per-minute series.
- **Cadence by step:** a rule is evaluated no more often than the step of the series it reads.
- **Cadence by response:** a rule need not be evaluated more often than its alert can be acted on. 30 min is the shortest cadence worth giving a page, not the one every page gets: a rule whose target is lost in days is evaluated as rarely as still leaves time to act before it is lost, e.g. once a day for a ticket on a 7-day target. A rule whose shortest window exceeds 1 h is evaluated at most every hour. No window is shorter than its evaluation interval, since a burst that starts and ends between two evaluations would never be read.
- **Watch:** an alert warns when the month's metrics query use reaches 80% of the allowance.

**Scope:** every alert and recording rule in Grafana Cloud that reads series. It does not cover dashboards, whose views read each sample once and are bounded by their time range, nor Explore.

### Consequences

#### Positive

- **Bounded cost:** a rule's samples read per month no longer grow with its window, so monitoring uses a small share of the allowance and a new rule is checked against three limits.
- **One aggregate per signal:** every long-window reader reads the same precomputed series, as ADR-0053 does for logs.

#### Negative

- **Slower response on long windows:** an alert that reads the aggregate fires up to its step plus its evaluation interval later; one that needs a response within minutes keeps windows of 1 h or less.
- **Shortest window:** an alert over the aggregate cannot read a window shorter than its step.
- **Allowance tied to series:** the allowance shrinks with the series, so cutting series does not lower the share monitoring uses.

## More information

- Today's aggregate step is 5 min. The figures, before and after: [d012 › Decisions taken during implementation](../designs/d012-metrics-based-monitoring.md#43-decisions-taken-during-implementation).
- How Grafana Cloud counts metrics queries and sets the allowance: [Grafana Cloud › Free tier](../sources/grafana-cloud.md#free-tier).
