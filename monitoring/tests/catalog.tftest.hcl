# Tests that the observability catalog, docs/observability.md, stays in step with the
# configuration: every artefact has an entry, every entry an artefact, every alert in
# force a runbook and every runbook an alert in force, and its events table is the one
# rendered from the event registry (d012 D3 and D8). The artefacts' IDs are the artefact_ids local, taken from the titles in
# the plan. A test file holds no locals, so each assert repeats the catalog's IDs it
# compares. Nothing reaches Grafana Cloud; terraform.tfvars and mocks/grafana/ hold the
# placeholder values and mock data every test shares.
mock_provider "grafana" {
  source = "./tests/mocks/grafana"
}

# Verifies d012 R4
run "every_artefact_has_a_catalog_entry" {
  command = plan

  assert {
    condition = length(setsubtract(
      local.artefact_ids,
      toset(flatten(regexall("(?m)^\\| ((?:REC|DSH|ALR)[0-9]+) \\|", file("../docs/observability.md")))),
    )) == 0
    error_message = "Artefacts with no catalog entry: ${join(", ", sort(setsubtract(
      local.artefact_ids,
      toset(flatten(regexall("(?m)^\\| ((?:REC|DSH|ALR)[0-9]+) \\|", file("../docs/observability.md")))),
    )))}"
  }
}

# Verifies d012 R4
run "every_catalog_entry_has_an_artefact" {
  command = plan

  # A retired alert keeps its row, marked retired, and has no artefact.
  assert {
    condition = length(setsubtract(
      setsubtract(
        toset(flatten(regexall("(?m)^\\| ((?:REC|DSH|ALR)[0-9]+) \\|", file("../docs/observability.md")))),
        toset(flatten(regexall("(?m)^\\| ((?:REC|DSH|ALR)[0-9]+) \\| Retired:", file("../docs/observability.md")))),
      ),
      local.artefact_ids,
    )) == 0
    error_message = "Catalog entries with no artefact: ${join(", ", sort(setsubtract(
      setsubtract(
        toset(flatten(regexall("(?m)^\\| ((?:REC|DSH|ALR)[0-9]+) \\|", file("../docs/observability.md")))),
        toset(flatten(regexall("(?m)^\\| ((?:REC|DSH|ALR)[0-9]+) \\| Retired:", file("../docs/observability.md")))),
      ),
      local.artefact_ids,
    )))}"
  }
}

# Verifies d012 R8
run "every_alert_in_force_has_a_runbook" {
  command = plan

  # An alert in force is one with an artefact in the plan that is not paused: a retired
  # alert keeps its row and has no runbook (d012 D8), and a paused one sends no
  # notification, so it gets its runbook when it resumes.
  assert {
    condition = length(setsubtract(
      setsubtract(toset([for id in local.artefact_ids : id if startswith(id, "ALR")]), local.paused_alerts),
      toset(flatten(regexall("(?m)^#### (ALR[0-9]+)\\. ", file("../docs/observability.md")))),
    )) == 0
    error_message = "Alerts in force with no runbook: ${join(", ", sort(setsubtract(
      setsubtract(toset([for id in local.artefact_ids : id if startswith(id, "ALR")]), local.paused_alerts),
      toset(flatten(regexall("(?m)^#### (ALR[0-9]+)\\. ", file("../docs/observability.md")))),
    )))}"
  }

  assert {
    condition = length(setsubtract(
      toset(flatten(regexall("(?m)^#### (ALR[0-9]+)\\. ", file("../docs/observability.md")))),
      setsubtract(toset([for id in local.artefact_ids : id if startswith(id, "ALR")]), local.paused_alerts),
    )) == 0
    error_message = "Runbooks with no alert in force: ${join(", ", sort(setsubtract(
      toset(flatten(regexall("(?m)^#### (ALR[0-9]+)\\. ", file("../docs/observability.md")))),
      setsubtract(toset([for id in local.artefact_ids : id if startswith(id, "ALR")]), local.paused_alerts),
    )))}"
  }
}

# Verifies d012 R5
run "the_events_table_matches_the_registry" {
  command = plan

  # render-events.sh writes the table with one blank line on each side of it.
  assert {
    condition     = try(regex("(?s)<!-- events:start -->\\n\\n(.*)\\n\\n<!-- events:end -->", file("../docs/observability.md"))[0], null) == local.events_table
    error_message = "The events table differs from the registry: run monitoring/scripts/render-events.sh"
  }
}
