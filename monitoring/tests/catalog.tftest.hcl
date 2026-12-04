# Tests that the observability catalog, docs/observability.md, stays in step with the
# configuration: every artefact has an entry, every entry an artefact, and its events
# table is the one rendered from the event registry (d012 D3, CI keeps the catalog in step
# with the code). The artefacts' IDs are the artefact_ids local, taken from the titles in
# the plan. A test file holds no locals, so each assert repeats the catalog's IDs it
# compares. Nothing reaches Grafana Cloud and the values below are placeholders, never
# real secrets.
mock_provider "grafana" {
  # The probes' IDs exist only in Grafana; the check looks them up by name.
  mock_data "grafana_synthetic_monitoring_probes" {
    defaults = {
      probes = {
        Frankfurt = 11
        Paris     = 12
        London    = 13
      }
    }
  }
}

variables {
  grafana_url                = "https://stack.example.invalid"
  grafana_auth               = "placeholder"
  grafana_sm_url             = "https://sm.example.invalid"
  grafana_sm_access_token    = "placeholder"
  watchdog_url               = "placeholder"
  loki_datasource_uid        = "loki-uid"
  prometheus_datasource_uid  = "prometheus-uid"
  usage_datasource_uid       = "usage-uid"
  page_base_url              = "https://page.example.invalid"
  irm_owner_username         = "owner"
  cloudflare_analytics_token = "placeholder-token"
  cloudflare_account_id      = "0123456789abcdef0123456789abcdef"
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

# Verifies d012 R5
run "the_events_table_matches_the_registry" {
  command = plan

  # render-events.sh writes the table with one blank line on each side of it.
  assert {
    condition     = try(regex("(?s)<!-- events:start -->\\n\\n(.*)\\n\\n<!-- events:end -->", file("../docs/observability.md"))[0], null) == local.events_table
    error_message = "The events table differs from the registry: run monitoring/scripts/render-events.sh"
  }
}
