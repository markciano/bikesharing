# Tests of the Infinity data source over Cloudflare's GraphQL Analytics API against a
# mocked provider: nothing reaches Grafana Cloud or Cloudflare and no credential is needed
# (d012, Tests). The values below are placeholders, never real secrets.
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

# Verifies d012 R57
run "infinity_sends_the_token_as_a_bearer_header_from_its_secure_fields" {
  command = plan

  assert {
    condition     = jsondecode(grafana_data_source.cloudflare_analytics.json_data_encoded).auth_method == "bearerToken"
    error_message = "Infinity must authenticate with a Bearer token, sent in the Authorization header."
  }

  assert {
    condition     = jsondecode(grafana_data_source.cloudflare_analytics.secure_json_data_encoded).bearerToken == "placeholder-token"
    error_message = "The Bearer token must be the Cloudflare token, in Infinity's secure fields."
  }

  assert {
    condition     = !strcontains(grafana_data_source.cloudflare_analytics.json_data_encoded, "placeholder-token")
    error_message = "The token must not appear in the data source's plain settings."
  }
}

# Verifies d012 R57
run "infinity_allows_cloudflare_api_as_its_only_host" {
  command = plan

  assert {
    condition     = jsondecode(grafana_data_source.cloudflare_analytics.json_data_encoded).allowedHosts == ["https://api.cloudflare.com/"]
    error_message = "Infinity must allow https://api.cloudflare.com/ as its only host, so the token is sent nowhere else."
  }
}

# Verifies d012 R57
run "infinity_rejects_an_empty_or_blank_token" {
  command = plan

  variables {
    cloudflare_analytics_token = " "
  }

  expect_failures = [var.cloudflare_analytics_token]
}

# Infinity's backend parser returns empty values for a JSONata root selector that starts
# with "[" and evaluates the same expression in parentheses, so every query of a panel or
# an alert wraps its selector in them (docs/sources/grafana-cloud.md, Infinity).
run "every_infinity_query_wraps_its_jsonata_selector_in_parentheses" {
  command = plan

  assert {
    condition = toset([
      for s in flatten([
        [
          for d in [grafana_dashboard.capture, grafana_dashboard.storage] : [
            for p in jsondecode(d.config_json).panels : [
              for t in try(p.targets, []) : t.root_selector
              if try(t.datasource.type, "") == grafana_data_source.cloudflare_analytics.type
            ]
          ]
        ],
        [
          for g in [grafana_rule_group.alr17, grafana_rule_group.alr18] : [
            for r in g.rule : [
              for q in r.data : jsondecode(q.model).root_selector
              if q.datasource_uid == grafana_data_source.cloudflare_analytics.uid
            ]
          ]
        ],
      ]) : startswith(s, "(") && endswith(s, ")")
    ]) == toset([true])
    error_message = "Every Infinity query of DSH2, DSH3, ALR17 and ALR18 must wrap its JSONata selector in parentheses, or Infinity's backend parser returns empty values."
  }
}

run "infinity_rejects_an_account_id_that_is_not_32_hex_characters" {
  command = plan

  variables {
    cloudflare_account_id = "account-id"
  }

  expect_failures = [var.cloudflare_account_id]
}
