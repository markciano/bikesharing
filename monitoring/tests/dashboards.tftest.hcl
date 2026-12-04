# Tests of the dashboards' shared settings against a mocked provider: D10's defaults (the
# 24 h range, the system variable, the deployment annotations), D19's colours and the grid
# of Panel sizes, which every dashboard reads (d012 D10, D19; d012, Dashboards as code,
# Panel sizes). Nothing reaches Grafana Cloud and the values below are placeholders, never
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

# Verifies d012 R36
run "dashboards_open_on_the_last_24_h" {
  command = plan

  assert {
    condition     = local.dashboard_defaults.time.from == "now-24h" && local.dashboard_defaults.time.to == "now"
    error_message = "Every dashboard must open on the last 24 h."
  }
}

# Verifies d012 R48
run "each_meaning_takes_its_colour_of_d19" {
  command = plan

  assert {
    condition = (
      local.colours.ok == "green" &&
      local.colours.warning == "orange" &&
      local.colours.failure == "red" &&
      local.colours.unknown == "#808080" &&
      local.colours.neutral == "blue"
    )
    error_message = "Ok must be green, warning orange, failure red, unknown grey and a neutral measure blue."
  }

  assert {
    condition     = local.colour_by_label.mode == "palette-classic"
    error_message = "Several series by a label must take Grafana's classic palette."
  }

  assert {
    condition = (
      local.threshold_colours.ticket == local.colours.warning &&
      local.threshold_colours.page == local.colours.failure &&
      local.threshold_style.mode == "dashed"
    )
    error_message = "An alert's threshold must be a dashed line, orange for a ticket and red for a page."
  }
}

run "the_system_variable_shows_one_system_or_both" {
  command = plan

  assert {
    condition = (
      local.system_variable.name == "system" &&
      local.system_variable.type == "query" &&
      local.system_variable.query == "label_values(system)" &&
      local.system_variable.datasource.uid == var.prometheus_datasource_uid &&
      local.system_variable.multi &&
      local.system_variable.includeAll &&
      local.system_variable.current.value == "$__all"
    )
    error_message = "The system variable must list the metrics' systems, allow one or both, and open on all."
  }
}

run "a_deployment_annotation_marks_each_new_version_of_a_component" {
  command = plan

  # Only the rules that carry `version` give a component's deployments: REC1 for capture and
  # REC4 for the pipeline.
  assert {
    condition     = toset(keys(local.deployment_annotations)) == toset(["capture", "pipeline"])
    error_message = "Each component whose events rule carries version must have one deployment annotation."
  }

  # A version is new at the first sample with no sample of it in the day before the
  # previous step, whatever step Grafana chooses for the range.
  assert {
    condition = (
      local.deployment_annotations["capture"].expr ==
      "count by (version) (capture:events:count1m) unless count by (version) (last_over_time(capture:events:count1m[1d] offset $__interval))"
    )
    error_message = "Capture's annotation must mark the first sample of each version of REC1."
  }

  assert {
    condition = (
      local.deployment_annotations["pipeline"].expr ==
      "count by (version) (pipeline:events:count5m) unless count by (version) (last_over_time(pipeline:events:count5m[1d] offset $__interval))"
    )
    error_message = "The pipeline's annotation must mark the first sample of each version of REC4."
  }

  assert {
    condition = (
      local.deployment_annotations["capture"].step == "60s" &&
      local.deployment_annotations["capture"].datasource.uid == var.prometheus_datasource_uid &&
      local.deployment_annotations["capture"].textFormat == "{{version}}"
    )
    error_message = "Capture's annotation must read the metrics at its rule's interval and show the version."
  }

  # Grafana's own annotation shows the alerts' state changes on their panels (D10).
  assert {
    condition     = local.alert_annotation.builtIn == 1 && local.alert_annotation.datasource.type == "grafana"
    error_message = "Every dashboard must keep Grafana's built-in annotation of alert state changes."
  }
}

run "panels_follow_the_grid_of_panel_sizes" {
  command = plan

  assert {
    condition     = local.panel_grid.columns == 24 && local.panel_grid.height == 8 && local.panel_grid.stat_height == 4
    error_message = "Panels must sit on 24 columns, 8 high, and a stat 4 high."
  }

  assert {
    condition = local.panel_width == {
      DSH1 = 8
      DSH2 = 8
      DSH3 = 8
      DSH4 = 8
      DSH5 = 12
      DSH6 = 12
      DSH7 = 8
      DSH8 = 8
    }
    error_message = "Each dashboard's panel width must be that of Panel sizes."
  }
}

# Verifies d012 R34
run "no_line_holds_more_panels_than_its_dashboards_width_allows" {
  command = plan

  # Three panels a line at width 8 and two at width 12, so no panel falls off the grid's
  # 24 columns.
  assert {
    condition = alltrue(flatten([
      for id, rows in local.dashboard_rows : [
        for r in rows : [
          for l in r.lines : length(l) <= floor(local.panel_grid.columns / local.panel_width[id])
        ]
      ]
    ]))
    error_message = "A line of a dashboard holds more panels than its width allows on the grid's 24 columns."
  }
}
