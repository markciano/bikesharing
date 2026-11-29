---
status: Accepted
date: 2026-11-29
---

# Monitoring reads metrics from recording rules

## Context and problem statement

Capture and the pipeline copy their log events to Grafana Cloud's Loki ([ADR-0049](0049-log-events-copied-to-monitoring-over-otlp.md)), and the project's alerts, dashboards and annotations must turn those events into signals: counts, rates and durations per component. On the Free tier, Loki queries count against a monthly allowance of 100 times the logs the stack writes, and alert evaluations count against it like any other query. A query over logs reads its whole window each time it runs, so an alert costs its window times its evaluation frequency, and a dashboard panel runs again each time the dashboard is opened. The cost of monitoring would then grow with every alert, panel and window added, and the long windows that error budget alerts need cannot be evaluated every minute within the allowance.

Metrics are kept 14 days on the Free tier. Cloudflare's built-in OpenTelemetry export of Workers carries traces and logs, not metrics, and each pass of capture starts from zero, so capture cannot keep a cumulative counter.

## Considered Options

### 1. Alerts and dashboards query logs

Each alert, panel and annotation runs a LogQL query over its own window of events.

- Pros:
  - No artefact between the events and their readers.
  - Any window the log retention holds can be queried.
- Cons:
  - The cost grows with window × frequency for every reader, and the same lines are read again by each one.
  - Long windows evaluated every minute exceed the query allowance.

### 2. Components emit metrics over OTLP

Capture and the pipeline send metrics directly, besides their log events.

- Pros:
  - Grafana reads metrics without querying logs.
- Cons:
  - Capture needs its own metrics sender, and since each pass starts from zero it can only send per-pass values: the events again, as metrics.
  - Changes code and deployments in two components.
  - Keeps the same 14-day metric retention, so it gains nothing on long windows.

### 3. Recording rules turn the events into metrics

Grafana-managed recording rules run a LogQL metric query over their last interval only and write the result as a Prometheus series; alerts, panels and annotations read those series.

- Pros:
  - Each log line is read about once per rule, whatever the number of readers.
  - No change to the components.
  - The standard use of recording rules: an expensive expression is computed once and every reader queries its result.
- Cons:
  - Another artefact per signal, which must follow the event contract.
  - Series start when their rule is created and carry no history before it.

## Decision Outcome

**Chosen option:** 3. Recording rules turn the events into metrics

Rationale: the query allowance grows with the logs written, not with the number of readers, so the only reader of logs that keeps the cost bounded is one that reads each line once: a recording rule over its last interval. Every alert, panel and annotation then reads a series, so adding one costs nothing against the allowance. The components stay as they are, which keeps their logs as the single source of their events (ADR-0049).
Why not the others: querying logs ties the cost to every reader and window; metrics sent by the components give capture no counter to keep and change two components for the same retention.

An alert, a dashboard panel or an annotation reads the series of a recording rule or a metric that a tool already writes, such as Synthetic Monitoring's results or the stack's usage, never logs. Only a recording rule reads logs, over its last interval, and Explore reads them for investigation. A rule names only events and fields of the event registry, so a renamed event follows the registry's change process instead of leaving a rule counting nothing.

**Scope:** every alert rule, dashboard panel and annotation in Grafana Cloud. It does not cover Explore, data sources that read no logs, such as Cloudflare's analytics, nor the monthly error budgets, which are computed over object storage.

### Consequences

#### Positive

- **Bounded cost:** the query cost depends on the logs written and the number of recording rules, not on the alerts, panels or how often dashboards are opened.
- **One definition per signal:** each signal is computed in one place, and its alerts and panels read the same series.

#### Negative

- **Windows of at most 14 days:** an alert or panel window cannot exceed the metric retention.
- **No backfill:** a series starts when its rule is created, and a missed evaluation leaves a gap; figures of record stay those computed over object storage.
- **Late events:** a rule counts what has arrived by its evaluation, so a rule over events sent when a run ends reads with an offset that covers that delay.
- **No data is not zero:** a count over no matching line returns no series, so a rule counts over a selector that always matches.

## More information

- The decision, its figures and the needs it serves: [s020 › D2, D6](../spikes/s020-grafana-monitoring-approach.md#12-decided-at-framing).
- The rule for the code: `.claude/rules/code/terraform.md` › Structure.
