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
  grafana_url               = "https://stack.example.invalid"
  grafana_auth              = "placeholder"
  grafana_sm_url            = "https://sm.example.invalid"
  grafana_sm_access_token   = "placeholder"
  watchdog_url              = "placeholder"
  loki_datasource_uid       = "loki-uid"
  prometheus_datasource_uid = "prometheus-uid"
  usage_datasource_uid      = "usage-uid"
  page_base_url             = "https://page.example.invalid"
  irm_owner_username        = "owner"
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

  # Only the rules that carry `version` give a component's deployments: REC1 for capture.
  assert {
    condition     = toset(keys(local.deployment_annotations)) == toset(["capture"])
    error_message = "Each component whose events rule carries version must have one deployment annotation."
  }

  # A version is new at the first sample with no sample of it in the day before.
  assert {
    condition = (
      local.deployment_annotations["capture"].expr ==
      "count by (version) (capture:events:count1m) unless count by (version) (last_over_time(capture:events:count1m[1d] offset 60s))"
    )
    error_message = "Capture's annotation must mark the first sample of each version of REC1."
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

# DSH1 Source (d012 D11).

# Verifies d012 R34, R38
run "dsh1_holds_d11s_rows_and_panels_in_order" {
  command = plan

  assert {
    condition = [for p in jsondecode(grafana_dashboard.source.config_json).panels : [p.type, p.title]] == [
      ["row", "Service"],
      ["timeseries", "Provider's minutes (DQM11)"],
      ["stat", "Provider's minutes in the range"],
      ["timeseries", "Blocked requests"],
      ["timeseries", "Response time"],
      ["timeseries", "Feed index"],
      ["timeseries", "Unknown feeds (ALR10)"],
      ["row", "Data"],
      ["timeseries", "Schema drift"],
    ]
    error_message = "DSH1 must hold D11's Service and Data rows, each with its panels in D11's order."
  }
}

# Verifies d012 R34
run "dsh1_lays_its_panels_out_on_the_grid" {
  command = plan

  # Three panels a line, 8 high, the stat 4 high in its panel's line; a line with one
  # panel fills the 24 columns.
  assert {
    condition = [for p in jsondecode(grafana_dashboard.source.config_json).panels : [p.gridPos.x, p.gridPos.y, p.gridPos.w, p.gridPos.h]] == [
      [0, 0, 24, 1],
      [0, 1, 8, 8],
      [8, 1, 8, 4],
      [16, 1, 8, 8],
      [0, 9, 8, 8],
      [8, 9, 8, 8],
      [16, 9, 8, 8],
      [0, 17, 24, 1],
      [0, 18, 24, 8],
    ]
    error_message = "DSH1's panels must follow the grid of Panel sizes."
  }

  # Each panel keeps its ID, which an alert's link to its panel cites.
  assert {
    condition     = length(distinct([for p in jsondecode(grafana_dashboard.source.config_json).panels : p.id])) == 9
    error_message = "Every panel of DSH1 must have its own ID."
  }
}

# Verifies d012 R38
run "dsh1_panels_read_capture_and_pipeline_series" {
  command = plan

  assert {
    condition = {
      for p in jsondecode(grafana_dashboard.source.config_json).panels : p.title => one(p.targets).expr if p.type != "row"
      } == {
      "Provider's minutes (DQM11)"      = "sum by (system, feed, error_type) (sum_over_time(capture:events:count1m{event=\"feed_failed\", error_type=~\"http|timeout\", system=~\"$system\"}[$__interval]))"
      "Provider's minutes in the range" = "sum(sum_over_time(capture:events:count1m{event=\"feed_failed\", error_type=~\"http|timeout\", system=~\"$system\"}[$__range]))"
      "Blocked requests"                = "sum by (system, feed) (sum_over_time(capture:events:count1m{event=\"fetch_retried\", system=~\"$system\"}[$__interval]))"
      "Response time"                   = "label_replace(max by (system, feed) (capture:provider_latency_seconds:max1m{system=~\"$system\"}), \"feed\", \"index\", \"feed\", \"\")"
      "Feed index"                      = "sum by (system) (sum_over_time(capture:events:count1m{event=\"index_rejected\", system=~\"$system\"}[$__interval]))"
      "Unknown feeds (ALR10)"           = "sum by (system, unknown_feeds) (sum_over_time(capture:events:count1m{event=\"index_refreshed\", unknown_feeds!=\"\", system=~\"$system\"}[$__interval]))"
      "Schema drift"                    = "sum by (system, change) (sum_over_time(pipeline:events:count_run{event=\"schema_drift_field\", system=~\"$system\"}[$__interval]))"
    }
    error_message = "Each panel of DSH1 must read D11's series, events and labels."
  }

  assert {
    condition = alltrue([
      for p in jsondecode(grafana_dashboard.source.config_json).panels :
      p.datasource.uid == var.prometheus_datasource_uid if p.type != "row"
    ])
    error_message = "Every panel of DSH1 must read the metrics data source, never logs."
  }

  # A count shows as bars of an hour each, and the stat sums the range the reader chooses.
  assert {
    condition = alltrue([
      for p in jsondecode(grafana_dashboard.source.config_json).panels :
      p.interval == "1h" && p.fieldConfig.defaults.custom.drawStyle == "bars"
      if contains(["Provider's minutes (DQM11)", "Blocked requests", "Feed index", "Unknown feeds (ALR10)", "Schema drift"], p.title)
    ])
    error_message = "DSH1's counts must show as bars of an hour each."
  }

  assert {
    condition = alltrue([
      for p in jsondecode(grafana_dashboard.source.config_json).panels :
      one(p.targets).instant && p.options.reduceOptions.calcs == ["lastNotNull"]
      if p.type == "stat"
    ])
    error_message = "The provider's minutes stat must show one total over the time range."
  }

  assert {
    condition = alltrue([
      for p in jsondecode(grafana_dashboard.source.config_json).panels :
      p.fieldConfig.defaults.unit == "s" && p.fieldConfig.defaults.custom.drawStyle == "line"
      if p.title == "Response time"
    ])
    error_message = "Response time must be a line in seconds, which Grafana shows in ms."
  }
}

# Verifies d012 R36
run "dsh1_opens_on_the_last_24_h" {
  command = plan

  assert {
    condition     = jsondecode(grafana_dashboard.source.config_json).time == { from = "now-24h", to = "now" }
    error_message = "DSH1 must open on the last 24 h."
  }
}

# Verifies d012 R37
run "dsh1_shows_one_system_or_both" {
  command = plan

  assert {
    condition     = [for v in jsondecode(grafana_dashboard.source.config_json).templating.list : v.name] == ["system"]
    error_message = "DSH1 must have the system variable."
  }

  assert {
    condition = alltrue([
      for p in jsondecode(grafana_dashboard.source.config_json).panels :
      strcontains(one(p.targets).expr, "system=~\"$system\"") if p.type != "row"
    ])
    error_message = "Every panel of DSH1 must select its series by the system variable."
  }
}

# Verifies d012 R35, R38
run "dsh1_carries_the_alerts_state_and_captures_deployments" {
  command = plan

  assert {
    condition     = [for a in jsondecode(grafana_dashboard.source.config_json).annotations.list : a.name] == ["Annotations & Alerts", "Capture deployments"]
    error_message = "DSH1 must carry the alerts' state changes and capture's deployment annotations."
  }

  # ALR10 fires on any count, so its panel draws no threshold line.
  assert {
    condition = alltrue([
      for p in jsondecode(grafana_dashboard.source.config_json).panels :
      p.fieldConfig.defaults.custom.thresholdsStyle.mode == "off" if p.title == "Unknown feeds (ALR10)"
    ])
    error_message = "ALR10's panel must draw no threshold line."
  }
}

# Verifies d012 R48
run "dsh1_colours_follow_d19" {
  command = plan

  assert {
    condition = {
      for p in jsondecode(grafana_dashboard.source.config_json).panels : p.title => p.fieldConfig.defaults.color if p.type != "row"
      } == {
      "Provider's minutes (DQM11)"      = { mode = "palette-classic" }
      "Provider's minutes in the range" = { mode = "fixed", fixedColor = "red" }
      "Blocked requests"                = { mode = "fixed", fixedColor = "orange" }
      "Response time"                   = { mode = "palette-classic" }
      "Feed index"                      = { mode = "palette-classic" }
      "Unknown feeds (ALR10)"           = { mode = "palette-classic" }
      "Schema drift"                    = { mode = "palette-classic" }
    }
    error_message = "DSH1's colours must follow D19: missed minutes red, retries orange, series by a label the classic palette."
  }
}

run "dsh1_is_titled_with_its_id_in_sources_folder" {
  command = plan

  # A folder's uid exists only after apply; a known one lets the plan compare it.
  override_resource {
    target          = grafana_folder.bikesharing
    values          = { uid = "bikesharing-folder" }
    override_during = plan
  }

  override_resource {
    target          = grafana_folder.source
    values          = { uid = "source-folder" }
    override_during = plan
  }

  assert {
    condition = (
      grafana_folder.source.title == "Source" &&
      grafana_folder.source.parent_folder_uid == "bikesharing-folder" &&
      grafana_dashboard.source.folder == "source-folder"
    )
    error_message = "DSH1 must be in Source's folder, inside bikesharing."
  }

  assert {
    condition = (
      jsondecode(grafana_dashboard.source.config_json).title == "DSH1 Source" &&
      jsondecode(grafana_dashboard.source.config_json).uid == "dsh1-source" &&
      contains(local.artefact_ids, "DSH1")
    )
    error_message = "DSH1 must be titled with its ID, keep a fixed uid, and be an artefact the catalog checks."
  }
}
