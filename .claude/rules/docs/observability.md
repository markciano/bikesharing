---
paths:
  - "contracts/log-events.registry.json"
  - "docs/observability.md"
  - "docs/observability-runbooks.md"
---

# Observability catalog rules

The observability catalog is three files: `contracts/log-events.registry.json`, the registry and single source of every component's log events; `docs/observability-runbooks.md`, with one runbook per alert in force; and `docs/observability.md`, which holds the rest (common fields, heartbeat checks, alerts, error budgets, notification layout) and links to the other two. The entry's shape is fixed by `contracts/log-events.schema.json`, and the registry tests check it with the rules below that a schema cannot express; this file holds only the conventions for writing.

- **Registry entries:**
  - A component adds its events in the design that designs its logs; a new component also adds itself to the schema's `component` enum.
  - Entries are ordered by `component`, then `event`, so that a diff shows one change per line.
  - **event:** what happened, as a noun and a past participle in snake_case (e.g. `feed_captured`, `log_upload_failed`); one pair of `component` and `event` per entry.
  - **fields:** only the event's own fields; the common fields of ADR-0036 and `run_id` are never listed.
  - **needs_action:** set by the criterion in `docs/observability.md` › Events that need action; an event is never left out to avoid classifying it.
  - **alerts:** the IDs of the alerts that read the event by name. An event that needs action lists at least one, which the schema checks.
  - **description:** what the event records, in one sentence; what the owner does about it belongs in the alert that reads it.
- **Changes:** logs are append-only, so renaming an event or a field, or changing a level, records in `docs/observability.md` the component's version and the date of the change, and the names before it, so that queries over older logs accept both.
- **Alerts:** one row per alert in `docs/observability.md`, with its ID, name, component, summary, the catalog IDs it checks, and its urgency (`page` or `ticket`); the events it reads are those that list it in the registry, never repeated in the row. The summary names the kind of failure, never the text of the rule it checks.
  - The name is short and the same as in Terraform, if the alert has a single one there. The two documents of the catalog cite an alert as ID and name, e.g. `ALR3 (Failed page deployments)`, and by its ID alone in tables and when it was just named.
- **Runbooks:** one entry per alert in force in `docs/observability-runbooks.md`, under its component and in the order of the alert catalog, headed `### ALRn. <Name>`. The alert's `runbook_url` targets the heading's anchor, so both change together.
  - It opens with what has happened and what it affects, in a table if the alert covers several cases.
  - Then **Find the cause** (one place to look per line), **What to do** (one action per cause) and, if it adds something, **How the alert works** (exact condition, delays, when it clears).
- **IDs:** an alert's ID is `ALR` followed by the next free number; an ID is never reused, and a retired alert keeps its row, marked retired.
