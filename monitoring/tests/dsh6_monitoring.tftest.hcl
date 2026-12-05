# Tests of one dashboard against a mocked provider; the dashboards' shared settings are
# tested in dashboards.tftest.hcl. Nothing reaches Grafana Cloud; terraform.tfvars and
# mocks/grafana/ hold the placeholder values and mock data every test shares.
mock_provider "grafana" {
  source = "./tests/mocks/grafana"
}

# DSH6 Monitoring (d012 D16), with ALR8's, ALR13's and ALR22's state.

# Verifies d012 R34, R43
run "dsh6_holds_d16s_row_and_panels_in_order" {
  command = plan

  assert {
    condition = [for p in jsondecode(grafana_dashboard.monitoring.config_json).panels : [p.type, p.title]] == [
      ["row", "Service"],
      ["timeseries", "Events reaching Grafana (ALR8)"],
      ["stat", "The month's use of the Free tier (ALR13)"],
      ["timeseries", "The Free tier's use over time"],
      ["timeseries", "Rule evaluation failures (ALR22)"],
    ]
    error_message = "DSH6 must hold D16's Service row only, with its panels in D16's order."
  }
}

# Verifies d012 R34
run "dsh6_lays_its_panels_out_on_the_grid" {
  command = plan

  # Two panels a line, 8 high; the stat shows its five measures in one panel.
  assert {
    condition = [for p in jsondecode(grafana_dashboard.monitoring.config_json).panels : [p.gridPos.x, p.gridPos.y, p.gridPos.w, p.gridPos.h]] == [
      [0, 0, 24, 1],
      [0, 1, 12, 8],
      [12, 1, 12, 8],
      [0, 9, 12, 8],
      [12, 9, 12, 8],
    ]
    error_message = "DSH6's panels must follow the grid of Panel sizes."
  }

  # Each panel keeps its ID, which an alert's link to its panel cites.
  assert {
    condition     = [for p in jsondecode(grafana_dashboard.monitoring.config_json).panels : p.id] == [1, 2, 3, 4, 5]
    error_message = "DSH6's panels must keep their fixed IDs."
  }
}

# Events reaching Grafana sums every event of REC1 and REC4, one series per component. The
# Free tier's measures read grafanacloud-usage, each over its limit
# (docs/sources/grafana-cloud.md, Free tier; d012 DI22).
# Verifies d012 R43
run "dsh6_panels_read_the_events_series_and_the_free_tiers_use" {
  command = plan

  assert {
    condition = [
      for p in jsondecode(grafana_dashboard.monitoring.config_json).panels : [for t in p.targets : [t.expr, t.legendFormat]]
      if p.title == "Events reaching Grafana (ALR8)"
      ][0] == [
      ["sum(sum_over_time(capture:events:count1m[$__interval]))", "capture"],
      ["sum(sum_over_time(pipeline:events:count5m[$__interval]))", "pipeline"],
    ]
    error_message = "Events reaching Grafana must sum REC1's and REC4's events, one series per component."
  }

  assert {
    condition = alltrue([
      for p in jsondecode(grafana_dashboard.monitoring.config_json).panels :
      [for t in p.targets : [t.expr, t.legendFormat]] == [
        ["max(grafanacloud_org_logs_usage) / 50", "Logs ingested"],
        ["max(grafanacloud_logs_instance_query_usage) / (max(grafanacloud_org_logs_included_query_to_ingest_ratio) * max(grafanacloud_org_logs_usage) > 0)", "Logs queried"],
        ["max(grafanacloud_instance_metrics_query_unadjusted_usage) / (20 * max(grafanacloud_org_metrics_billable_series) / 1000 > 0)", "Metrics queried"],
        ["max(grafanacloud_instance_active_series) / max(grafanacloud_org_metrics_included_series)", "Active series"],
        ["max(grafanacloud_org_sm_billable_check_executions) / 100000", "Check executions"],
      ]
      if contains(["The month's use of the Free tier (ALR13)", "The Free tier's use over time"], p.title)
    ])
    error_message = "The Free tier's panels must read each measure's use over its limit, in D16's order."
  }

  assert {
    condition = [
      for p in jsondecode(grafana_dashboard.monitoring.config_json).panels : [for t in p.targets : t.expr]
      if p.title == "Rule evaluation failures (ALR22)"
    ][0] == ["sum(grafanacloud_grafana_instance_alerting_rule_evaluation_failures_total:rate5m)"]
    error_message = "Rule evaluation failures must read the stack's failed rule evaluations."
  }

  assert {
    condition = {
      for p in jsondecode(grafana_dashboard.monitoring.config_json).panels : p.title => p.datasource.uid if p.type != "row"
      } == {
      "Events reaching Grafana (ALR8)"           = var.prometheus_datasource_uid
      "The month's use of the Free tier (ALR13)" = var.usage_datasource_uid
      "The Free tier's use over time"            = var.usage_datasource_uid
      "Rule evaluation failures (ALR22)"         = var.usage_datasource_uid
    }
    error_message = "DSH6 must read the events from the metrics data source and the Free tier's use from the usage one, never logs."
  }

  assert {
    condition     = one([for p in jsondecode(grafana_dashboard.monitoring.config_json).panels : p.interval if p.title == "Events reaching Grafana (ALR8)"]) == "1h"
    error_message = "Events reaching Grafana must group by hour."
  }

  assert {
    condition = {
      for p in jsondecode(grafana_dashboard.monitoring.config_json).panels : p.title => p.fieldConfig.defaults.custom.drawStyle
      if p.type == "timeseries"
      } == {
      "Events reaching Grafana (ALR8)"   = "bars"
      "The Free tier's use over time"    = "line"
      "Rule evaluation failures (ALR22)" = "line"
    }
    error_message = "The events must show as bars and the Free tier's use and the failures as lines."
  }

  assert {
    condition = alltrue([
      for p in jsondecode(grafana_dashboard.monitoring.config_json).panels :
      p.fieldConfig.defaults.unit == "percentunit"
      if contains(["The month's use of the Free tier (ALR13)", "The Free tier's use over time"], p.title)
    ])
    error_message = "The Free tier's use must show as a percentage of its limit."
  }
}

# Verifies d012 R36
run "dsh6_opens_on_the_last_24_h" {
  command = plan

  assert {
    condition     = jsondecode(grafana_dashboard.monitoring.config_json).time == { from = "now-24h", to = "now" }
    error_message = "DSH6 must open on the last 24 h."
  }
}

# Verifies d012 R35, R43
run "dsh6_has_no_variable_and_carries_the_alerts_state_with_alr13s_line" {
  command = plan

  assert {
    condition     = jsondecode(grafana_dashboard.monitoring.config_json).templating.list == []
    error_message = "DSH6 must have no system variable."
  }

  assert {
    condition     = [for a in jsondecode(grafana_dashboard.monitoring.config_json).annotations.list : a.name] == ["Annotations & Alerts"]
    error_message = "DSH6 must carry the alerts' state changes and no deployment annotation."
  }

  # ALR8 fires on silence, so its panel draws no line.
  assert {
    condition = {
      for p in jsondecode(grafana_dashboard.monitoring.config_json).panels : p.title => p.fieldConfig.defaults.custom.thresholdsStyle.mode
      if p.type == "timeseries"
      } == {
      "Events reaching Grafana (ALR8)"   = "off"
      "The Free tier's use over time"    = "dashed"
      "Rule evaluation failures (ALR22)" = "off"
    }
    error_message = "Only the Free tier's use over time must draw ALR13's threshold as a line."
  }

  # The stat and the line take ALR13's threshold, in a ticket's colour.
  assert {
    condition = alltrue([
      for p in jsondecode(grafana_dashboard.monitoring.config_json).panels :
      [for s in slice(p.fieldConfig.defaults.thresholds.steps, 1, length(p.fieldConfig.defaults.thresholds.steps)) : [s.color, s.value]] == [["orange", local.alr13_percent / 100]]
      if contains(["The month's use of the Free tier (ALR13)", "The Free tier's use over time"], p.title)
    ])
    error_message = "The Free tier's panels must mark ALR13's threshold at 80% in a ticket's colour."
  }
}

# Verifies d012 R48
run "dsh6_colours_follow_d19" {
  command = plan

  assert {
    condition = {
      for p in jsondecode(grafana_dashboard.monitoring.config_json).panels : p.title => p.fieldConfig.defaults.color
      if p.type != "row"
      } == {
      "Events reaching Grafana (ALR8)"           = { mode = "palette-classic" }
      "The month's use of the Free tier (ALR13)" = { mode = "thresholds" }
      "The Free tier's use over time"            = { mode = "palette-classic" }
      "Rule evaluation failures (ALR22)"         = { mode = "fixed", fixedColor = "red" }
    }
    error_message = "DSH6's series by a label must take the classic palette, the stat its threshold's colour and the failures the failure colour."
  }
}

run "dsh6_is_titled_with_its_id_in_monitorings_folder" {
  command = plan

  override_resource {
    target          = grafana_folder.monitoring
    values          = { uid = "monitoring-folder" }
    override_during = plan
  }

  assert {
    condition     = grafana_dashboard.monitoring.folder == "monitoring-folder"
    error_message = "DSH6 must be in Monitoring's folder."
  }

  assert {
    condition = (
      jsondecode(grafana_dashboard.monitoring.config_json).title == "DSH6 Monitoring" &&
      jsondecode(grafana_dashboard.monitoring.config_json).uid == "dsh6-monitoring" &&
      contains(local.artefact_ids, "DSH6")
    )
    error_message = "DSH6 must be titled with its ID, keep a fixed uid, and be an artefact the catalog checks."
  }
}
