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
      "Schema drift"                    = "sum by (system, change) (sum_over_time(pipeline:events:count5m{event=\"schema_drift_field\", system=~\"$system\"}[$__interval]))"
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

# DSH2 Capture (d012 D12), with its panels over series and its limits over Infinity.

# Verifies d012 R34, R39
run "dsh2_holds_d12s_rows_and_panels_in_order" {
  command = plan

  assert {
    condition = [for p in jsondecode(grafana_dashboard.capture.config_json).panels : [p.type, p.title]] == [
      ["row", "Service"],
      ["timeseries", "Passes"],
      ["timeseries", "New causes of a missed minute (ALR11)"],
      ["timeseries", "CPU time (ALR17)"],
      ["timeseries", "Subrequests"],
      ["timeseries", "Cut-off invocations"],
      ["row", "Data"],
      ["timeseries", "Captured and missed minutes"],
      ["timeseries", "Burn rate (ALR6)"],
      ["timeseries", "Capture's minutes over 7 days (ALR15)"],
      ["timeseries", "Response size"],
    ]
    error_message = "DSH2 must hold D12's Service and Data rows, each with its panels in D12's order."
  }
}

# Verifies d012 R34
run "dsh2_lays_its_panels_out_on_the_grid" {
  command = plan

  # Three panels a line, 8 high; a line with fewer panels widens them to fill the 24
  # columns. Response size, out of the playlist, is on the last line.
  assert {
    condition = [for p in jsondecode(grafana_dashboard.capture.config_json).panels : [p.gridPos.x, p.gridPos.y, p.gridPos.w, p.gridPos.h]] == [
      [0, 0, 24, 1],
      [0, 1, 8, 8],
      [8, 1, 8, 8],
      [16, 1, 8, 8],
      [0, 9, 12, 8],
      [12, 9, 12, 8],
      [0, 17, 24, 1],
      [0, 18, 8, 8],
      [8, 18, 8, 8],
      [16, 18, 8, 8],
      [0, 26, 24, 8],
    ]
    error_message = "DSH2's panels must follow the grid of Panel sizes."
  }

  # Each panel keeps its ID, which an alert's link to its panel cites.
  assert {
    condition     = [for p in jsondecode(grafana_dashboard.capture.config_json).panels : p.id] == [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]
    error_message = "DSH2's panels must keep their fixed IDs."
  }
}

# Verifies d012 R39
run "dsh2_panels_read_captures_series" {
  command = plan

  assert {
    condition = {
      for p in jsondecode(grafana_dashboard.capture.config_json).panels : p.title => one(p.targets).expr
      if p.type != "row" && p.datasource.type == "prometheus" && p.title != "Burn rate (ALR6)"
      } == {
      "Passes"                                = "sum by (event) (sum_over_time(capture:events:count1m{event=~\"heartbeat_failed|heartbeat_sent\"}[$__interval]))"
      "New causes of a missed minute (ALR11)" = "label_replace(sum by (system, feed, error_type) (sum_over_time(capture:events:count1m{event=~\"feed_failed|index_rejected\", error_type!~\"http|timeout|write\", system=~\"$system\"}[$__interval])), \"feed\", \"index\", \"feed\", \"\")"
      "Captured and missed minutes"           = "sum by (system, feed, event) (sum_over_time(capture:events:count1m{event=~\"feed_captured|feed_failed\", system=~\"$system\"}[$__interval]))"
      "Capture's minutes over 7 days (ALR15)" = "((max by (system) (sum by (system, feed) (sum_over_time(capture:events:count1m{event=~\"feed_captured|feed_failed|index_rejected\", system=~\"$system\"}[7d]))) - on (system) group_right () (sum by (system, feed) (sum_over_time(capture:events:count1m{event=~\"feed_captured|feed_failed|index_rejected\", feed=~\"free_bike_status|station_status\", system=~\"$system\"}[7d])))) + on (system, feed) (sum by (system, feed) (sum_over_time(capture:events:count1m{event=~\"feed_failed|index_rejected\", error_type!~\"http|timeout\", system=~\"$system\"}[7d])))) or (max by (system) (sum by (system, feed) (sum_over_time(capture:events:count1m{event=~\"feed_captured|feed_failed|index_rejected\", system=~\"$system\"}[7d]))) - on (system) group_right () (sum by (system, feed) (sum_over_time(capture:events:count1m{event=~\"feed_captured|feed_failed|index_rejected\", feed=~\"free_bike_status|station_status\", system=~\"$system\"}[7d]))))"
      "Response size"                         = "label_replace(max by (system, feed) (capture:response_size_bytes:max1m{system=~\"$system\"}), \"feed\", \"index\", \"feed\", \"\")"
    }
    error_message = "Each panel of DSH2 must read D12's series, events and labels."
  }

  # The limits are read from Cloudflare, every other panel from the metrics data source,
  # never from logs.
  assert {
    condition = {
      for p in jsondecode(grafana_dashboard.capture.config_json).panels : p.title => p.datasource.uid if p.type != "row"
      } == {
      "Passes"                                = var.prometheus_datasource_uid
      "New causes of a missed minute (ALR11)" = var.prometheus_datasource_uid
      "CPU time (ALR17)"                      = "cloudflare-analytics"
      "Subrequests"                           = "cloudflare-analytics"
      "Cut-off invocations"                   = "cloudflare-analytics"
      "Captured and missed minutes"           = var.prometheus_datasource_uid
      "Burn rate (ALR6)"                      = var.prometheus_datasource_uid
      "Capture's minutes over 7 days (ALR15)" = var.prometheus_datasource_uid
      "Response size"                         = var.prometheus_datasource_uid
    }
    error_message = "DSH2's limits must read the Cloudflare Analytics data source, and every other panel the metrics data source, never logs."
  }

  assert {
    condition = alltrue([
      for p in jsondecode(grafana_dashboard.capture.config_json).panels :
      p.interval == "1h" && p.fieldConfig.defaults.custom.drawStyle == "bars"
      if contains(["Passes", "New causes of a missed minute (ALR11)", "Captured and missed minutes"], p.title)
    ])
    error_message = "DSH2's counts must show as bars of an hour each."
  }

  assert {
    condition = alltrue([
      for p in jsondecode(grafana_dashboard.capture.config_json).panels :
      p.fieldConfig.defaults.unit == "decbytes" && p.fieldConfig.defaults.custom.drawStyle == "line"
      if p.title == "Response size"
    ])
    error_message = "Response size must be a line in bytes."
  }
}

# Verifies d012 R39
run "dsh2_burn_rate_reads_each_systems_error_rate_over_its_budget" {
  command = plan

  # One series per system and level, its long window over the system's budget.
  assert {
    condition = [
      for p in jsondecode(grafana_dashboard.capture.config_json).panels : [for t in p.targets : t.legendFormat]
      if p.title == "Burn rate (ALR6)"
      ][0] == [
      "{{system}} · 1h", "{{system}} · 6h", "{{system}} · 3d",
      "{{system}} · 1h", "{{system}} · 6h", "{{system}} · 3d",
    ]
    error_message = "The burn rate must show each system's three long windows."
  }

  # The error rate as ALR6 computes it: one minus the clean minutes of the stock feed over
  # the passes, with 0 clean minutes when a window has passes and none.
  assert {
    condition = [
      for p in jsondecode(grafana_dashboard.capture.config_json).panels : p.targets[0].expr
      if p.title == "Burn rate (ALR6)"
      ][0] == (
      "(1 - (max by (system) (sum by (system, feed) (sum_over_time(capture:events:count1m{event=~\"feed_captured\", feed=\"station_status\", system=\"ambici\", system=~\"$system\"}[1h]))) or (0 * max by (system) (sum by (system, feed) (sum_over_time(capture:events:count1m{event=~\"feed_captured|feed_failed\", system=\"ambici\", system=~\"$system\"}[1h]))))) / max by (system) (sum by (system, feed) (sum_over_time(capture:events:count1m{event=~\"feed_captured|feed_failed\", system=\"ambici\", system=~\"$system\"}[1h])))) / (1 - 0.995)"
    )
    error_message = "The burn rate must divide ALR6's error rate by the system's budget."
  }

  assert {
    condition = [
      for p in jsondecode(grafana_dashboard.capture.config_json).panels : p.targets[5].expr
      if p.title == "Burn rate (ALR6)"
    ][0] == "(1 - (max by (system) (sum by (system, feed) (sum_over_time(capture:events:count1m{event=~\"feed_captured\", feed=\"station_status\", system=\"bicing\", system=~\"$system\"}[3d]))) or (0 * max by (system) (sum by (system, feed) (sum_over_time(capture:events:count1m{event=~\"feed_captured|feed_failed\", system=\"bicing\", system=~\"$system\"}[3d]))))) / max by (system) (sum by (system, feed) (sum_over_time(capture:events:count1m{event=~\"feed_captured|feed_failed\", system=\"bicing\", system=~\"$system\"}[3d])))) / (1 - 0.97)"
    error_message = "Each system's burn rate must use its own budget and window."
  }
}

# The limits read capture's invocations in Cloudflare's GraphQL Analytics API: CPU time's
# quantiles in microseconds, the sums of invocations and subrequests, and the status
# `exceededCpu` of an invocation cut off for CPU (docs/sources/cloudflare.md, Workers:
# metrics).
# Verifies d012 R39
run "dsh2_limits_read_captures_invocations_through_infinity" {
  command = plan

  # Every query POSTs GraphQL to Cloudflare's API with the backend parser, the one alerts
  # can read, filtered on the account, capture's script and the panel's range.
  assert {
    condition = alltrue(flatten([
      for p in jsondecode(grafana_dashboard.capture.config_json).panels : [
        for t in p.targets : (
          t.datasource.uid == "cloudflare-analytics" &&
          t.type == "graphql" &&
          t.parser == "backend" &&
          t.url == "https://api.cloudflare.com/client/v4/graphql" &&
          t.url_options.method == "POST"
        )
      ] if contains(["CPU time (ALR17)", "Subrequests", "Cut-off invocations"], p.title)
    ]))
    error_message = "DSH2's limits must POST GraphQL to Cloudflare's API with the backend parser."
  }

  # CPU time and subrequests read the invocations by hour; cut-off invocations only those
  # with the status `exceededCpu` (DI19).
  assert {
    condition = {
      for p in jsondecode(grafana_dashboard.capture.config_json).panels : p.title => one(p.targets).url_options.body_graphql_query
      if contains(["CPU time (ALR17)", "Subrequests", "Cut-off invocations"], p.title)
      } == {
      "CPU time (ALR17)"    = "{ viewer { accounts(filter: {accountTag: \"0123456789abcdef0123456789abcdef\"}) { workersInvocationsAdaptive(limit: 10000, filter: {scriptName: \"bikesharing-capture\", datetime_geq: \"$${__from:date:iso}\", datetime_lt: \"$${__to:date:iso}\"}) { dimensions { datetimeHour } sum { requests subrequests } quantiles { cpuTimeP50 cpuTimeP99 } } } } }"
      "Subrequests"         = "{ viewer { accounts(filter: {accountTag: \"0123456789abcdef0123456789abcdef\"}) { workersInvocationsAdaptive(limit: 10000, filter: {scriptName: \"bikesharing-capture\", datetime_geq: \"$${__from:date:iso}\", datetime_lt: \"$${__to:date:iso}\"}) { dimensions { datetimeHour } sum { requests subrequests } quantiles { cpuTimeP50 cpuTimeP99 } } } } }"
      "Cut-off invocations" = "{ viewer { accounts(filter: {accountTag: \"0123456789abcdef0123456789abcdef\"}) { workersInvocationsAdaptive(limit: 10000, filter: {scriptName: \"bikesharing-capture\", status: \"exceededCpu\", datetime_geq: \"$${__from:date:iso}\", datetime_lt: \"$${__to:date:iso}\"}) { dimensions { datetimeHour } sum { requests } } } } }"
    }
    error_message = "DSH2's limits must read capture's invocations by hour, and cut-off invocations by their status."
  }

  # Each hour stamped at its end, as a recording rule's sample is; CPU time in ms, and
  # subrequests as the sum of subrequests over the sum of invocations (DI18).
  assert {
    condition = {
      for p in jsondecode(grafana_dashboard.capture.config_json).panels : p.title => one(p.targets).root_selector
      if contains(["CPU time (ALR17)", "Subrequests", "Cut-off invocations"], p.title)
      } == {
      "CPU time (ALR17)"    = "([data.viewer.accounts.workersInvocationsAdaptive.{\"time\": $fromMillis($toMillis(dimensions.datetimeHour) + 3600000), \"p50\": quantiles.cpuTimeP50 / 1000, \"p99\": quantiles.cpuTimeP99 / 1000}])"
      "Subrequests"         = "([data.viewer.accounts.workersInvocationsAdaptive.{\"time\": $fromMillis($toMillis(dimensions.datetimeHour) + 3600000), \"subrequests\": sum.subrequests / sum.requests}])"
      "Cut-off invocations" = "([data.viewer.accounts.workersInvocationsAdaptive.{\"time\": $fromMillis($toMillis(dimensions.datetimeHour) + 3600000), \"invocations\": sum.requests}])"
    }
    error_message = "DSH2's limits must stamp each hour at its end, show CPU time in ms and subrequests per invocation."
  }

  assert {
    condition = {
      for p in jsondecode(grafana_dashboard.capture.config_json).panels : p.title => [p.fieldConfig.defaults.unit, p.fieldConfig.defaults.custom.drawStyle]
      if contains(["CPU time (ALR17)", "Subrequests", "Cut-off invocations"], p.title)
      } == {
      "CPU time (ALR17)"    = ["ms", "line"]
      "Subrequests"         = ["none", "line"]
      "Cut-off invocations" = ["short", "bars"]
    }
    error_message = "CPU time and subrequests must be lines, in ms and per invocation; cut-off invocations bars."
  }
}

# Verifies d012 R36
run "dsh2_opens_on_the_last_24_h" {
  command = plan

  assert {
    condition     = jsondecode(grafana_dashboard.capture.config_json).time == { from = "now-24h", to = "now" }
    error_message = "DSH2 must open on the last 24 h."
  }
}

# Verifies d012 R37
run "dsh2_shows_one_system_or_both" {
  command = plan

  assert {
    condition     = [for v in jsondecode(grafana_dashboard.capture.config_json).templating.list : v.name] == ["system"]
    error_message = "DSH2 must have the system variable."
  }

  # The heartbeat's events carry no system, so Passes shows both systems' passes as one;
  # one script captures both systems, so its limits are not by system.
  assert {
    condition = alltrue(flatten([
      for p in jsondecode(grafana_dashboard.capture.config_json).panels : [
        for t in p.targets : strcontains(t.expr, "system=~\"$system\"")
      ] if p.type != "row" && p.datasource.type == "prometheus" && p.title != "Passes"
    ]))
    error_message = "Every panel of DSH2 over series but Passes must select its series by the system variable."
  }
}

# Verifies d012 R35, R39
run "dsh2_carries_the_alerts_state_and_thresholds_and_captures_deployments" {
  command = plan

  assert {
    condition     = [for a in jsondecode(grafana_dashboard.capture.config_json).annotations.list : a.name] == ["Annotations & Alerts", "Capture deployments"]
    error_message = "DSH2 must carry the alerts' state changes and capture's deployment annotations."
  }

  # ALR11 fires on any count, so its panel draws no threshold line.
  assert {
    condition = alltrue([
      for p in jsondecode(grafana_dashboard.capture.config_json).panels :
      p.fieldConfig.defaults.custom.thresholdsStyle.mode == "off" if p.title == "New causes of a missed minute (ALR11)"
    ])
    error_message = "ALR11's panel must draw no threshold line."
  }

  # ALR6's burn rates, the ticket's in orange and the pages' in red, and ALR15's ticket.
  assert {
    condition = {
      for p in jsondecode(grafana_dashboard.capture.config_json).panels : p.title => {
        style = p.fieldConfig.defaults.custom.thresholdsStyle.mode
        steps = [for s in slice(p.fieldConfig.defaults.thresholds.steps, 1, length(p.fieldConfig.defaults.thresholds.steps)) : [s.color, s.value]]
      } if contains(["Burn rate (ALR6)", "Capture's minutes over 7 days (ALR15)"], p.title)
      } == {
      "Burn rate (ALR6)"                      = { style = "dashed", steps = [["orange", 1], ["red", 6], ["red", 14.4]] }
      "Capture's minutes over 7 days (ALR15)" = { style = "dashed", steps = [["orange", 7]] }
    }
    error_message = "ALR6's and ALR15's panels must draw their thresholds as dashed lines in their urgency's colour."
  }
}

# Verifies d012 R48
run "dsh2_colours_follow_d19" {
  command = plan

  assert {
    condition = {
      for p in jsondecode(grafana_dashboard.capture.config_json).panels : p.title => p.fieldConfig.defaults.color if p.type != "row"
      } == {
      "Passes"                                = { mode = "palette-classic" }
      "New causes of a missed minute (ALR11)" = { mode = "palette-classic" }
      "CPU time (ALR17)"                      = { mode = "palette-classic" }
      "Subrequests"                           = { mode = "fixed", fixedColor = "blue" }
      "Cut-off invocations"                   = { mode = "fixed", fixedColor = "red" }
      "Captured and missed minutes"           = { mode = "palette-classic" }
      "Burn rate (ALR6)"                      = { mode = "palette-classic" }
      "Capture's minutes over 7 days (ALR15)" = { mode = "palette-classic" }
      "Response size"                         = { mode = "palette-classic" }
    }
    error_message = "DSH2's series by a label must take the classic palette, a neutral measure blue and a cut-off invocation the failure's red."
  }

  # A pass that pinged the heartbeat is ok and one that failed to is a warning; a captured
  # minute is ok and a missed one a failure.
  assert {
    condition = {
      for p in jsondecode(grafana_dashboard.capture.config_json).panels : p.title => {
        for o in p.fieldConfig.overrides : o.matcher.options => one(o.properties).value.fixedColor
      } if contains(["Passes", "Captured and missed minutes"], p.title)
      } == {
      "Passes"                      = { ".*heartbeat_sent.*" = "green", ".*heartbeat_failed.*" = "orange" }
      "Captured and missed minutes" = { ".*feed_captured.*" = "green", ".*feed_failed.*" = "red" }
    }
    error_message = "DSH2's passes and minutes must take D19's colours by meaning."
  }
}

run "dsh2_is_titled_with_its_id_in_captures_folder" {
  command = plan

  override_resource {
    target          = grafana_folder.capture
    values          = { uid = "capture-folder" }
    override_during = plan
  }

  assert {
    condition     = grafana_dashboard.capture.folder == "capture-folder"
    error_message = "DSH2 must be in Capture's folder."
  }

  assert {
    condition = (
      jsondecode(grafana_dashboard.capture.config_json).title == "DSH2 Capture" &&
      jsondecode(grafana_dashboard.capture.config_json).uid == "dsh2-capture" &&
      contains(local.artefact_ids, "DSH2")
    )
    error_message = "DSH2 must be titled with its ID, keep a fixed uid, and be an artefact the catalog checks."
  }
}

# DSH3 Storage (d012 D13), with its panels over Infinity and REC1; Steps 33 and 45 add
# ALR18's and ALR20's state.

# Verifies d012 R34, R40
run "dsh3_holds_d13s_service_row_and_panels_in_order" {
  command = plan

  assert {
    condition = [for p in jsondecode(grafana_dashboard.storage.config_json).panels : [p.type, p.title]] == [
      ["row", "Service"],
      ["stat", "Storage over 30 days (ALR18)"],
      ["stat", "Class A operations over 30 days (ALR18)"],
      ["stat", "Class B operations over 30 days (ALR18)"],
      ["timeseries", "Operations per run (ALR20)"],
      ["timeseries", "Operations by action type"],
      ["timeseries", "Operations by response status"],
      ["timeseries", "Stored data"],
      ["timeseries", "Object count"],
      ["timeseries", "Bytes retrieved"],
      ["timeseries", "Write retries"],
    ]
    error_message = "DSH3 must hold D13's Service row only, with its panels in D13's order."
  }
}

# Verifies d012 R34
run "dsh3_lays_its_panels_out_on_the_grid" {
  command = plan

  # The three stats share one line, 4 high; three panels a line, 8 high; a line with one
  # panel fills the 24 columns.
  assert {
    condition = [for p in jsondecode(grafana_dashboard.storage.config_json).panels : [p.gridPos.x, p.gridPos.y, p.gridPos.w, p.gridPos.h]] == [
      [0, 0, 24, 1],
      [0, 1, 8, 4],
      [8, 1, 8, 4],
      [16, 1, 8, 4],
      [0, 5, 8, 8],
      [8, 5, 8, 8],
      [16, 5, 8, 8],
      [0, 13, 8, 8],
      [8, 13, 8, 8],
      [16, 13, 8, 8],
      [0, 21, 24, 8],
    ]
    error_message = "DSH3's panels must follow the grid of Panel sizes."
  }

  assert {
    condition     = length(distinct([for p in jsondecode(grafana_dashboard.storage.config_json).panels : p.id])) == 11
    error_message = "Every panel of DSH3 must have its own ID."
  }
}

# Verifies d012 R40
run "dsh3_reads_r2_through_infinity_with_the_account_and_the_panels_range" {
  command = plan

  # Every Infinity query POSTs GraphQL to Cloudflare's API with the backend parser, the
  # one alerts can read, filtered on the account and on the panel's time range.
  assert {
    condition = alltrue(flatten([
      for p in jsondecode(grafana_dashboard.storage.config_json).panels : [
        for t in p.targets : (
          t.type == "graphql" &&
          t.parser == "backend" &&
          t.url == "https://api.cloudflare.com/client/v4/graphql" &&
          t.url_options.method == "POST" &&
          strcontains(t.url_options.body_graphql_query, "accountTag: \"${var.cloudflare_account_id}\"") &&
          strcontains(t.url_options.body_graphql_query, "datetime_geq: \"$${__from:date:iso}\", datetime_lt: \"$${__to:date:iso}\"")
        ) if t.datasource.type == "yesoreyeram-infinity-datasource"
      ] if p.type != "row"
    ]))
    error_message = "Every Infinity query of DSH3 must POST GraphQL to Cloudflare's API with the backend parser, the account and the panel's range."
  }

  assert {
    condition = alltrue(flatten([
      for p in jsondecode(grafana_dashboard.storage.config_json).panels : [
        for t in p.targets : t.datasource.uid == "cloudflare-analytics"
        if t.datasource.type == "yesoreyeram-infinity-datasource"
      ] if p.type != "row"
    ]))
    error_message = "DSH3's Infinity queries must read the Cloudflare Analytics data source."
  }

  # Each panel reads its dataset of the Queries table.
  assert {
    condition = {
      for p in jsondecode(grafana_dashboard.storage.config_json).panels : p.title => join(", ", sort(distinct([
        for t in p.targets : regex("r2(?:Operations|Storage)AdaptiveGroups", t.url_options.body_graphql_query)
        if t.datasource.type == "yesoreyeram-infinity-datasource"
      ]))) if p.type != "row" && p.title != "Write retries"
      } == {
      "Storage over 30 days (ALR18)"            = "r2StorageAdaptiveGroups"
      "Class A operations over 30 days (ALR18)" = "r2OperationsAdaptiveGroups"
      "Class B operations over 30 days (ALR18)" = "r2OperationsAdaptiveGroups"
      "Operations per run (ALR20)"              = "r2OperationsAdaptiveGroups"
      "Operations by action type"               = "r2OperationsAdaptiveGroups"
      "Operations by response status"           = "r2OperationsAdaptiveGroups"
      "Stored data"                             = "r2StorageAdaptiveGroups"
      "Object count"                            = "r2StorageAdaptiveGroups"
      "Bytes retrieved"                         = "r2OperationsAdaptiveGroups"
    }
    error_message = "Each Infinity panel of DSH3 must read its R2 dataset."
  }

  # Each panel groups by the dimensions it shows, so R2 sums them.
  assert {
    condition = {
      for p in jsondecode(grafana_dashboard.storage.config_json).panels : p.title => one(p.targets).url_options.body_graphql_query
      if contains(["Operations by action type", "Operations by response status", "Stored data", "Bytes retrieved"], p.title)
      } == {
      "Operations by action type"     = "{ viewer { accounts(filter: {accountTag: \"0123456789abcdef0123456789abcdef\"}) { r2OperationsAdaptiveGroups(limit: 10000, filter: {datetime_geq: \"$${__from:date:iso}\", datetime_lt: \"$${__to:date:iso}\"}) { dimensions { datetimeHour bucketName actionType } sum { requests } } } } }"
      "Operations by response status" = "{ viewer { accounts(filter: {accountTag: \"0123456789abcdef0123456789abcdef\"}) { r2OperationsAdaptiveGroups(limit: 10000, filter: {datetime_geq: \"$${__from:date:iso}\", datetime_lt: \"$${__to:date:iso}\"}) { dimensions { datetimeHour bucketName actionStatus } sum { requests } } } } }"
      "Stored data"                   = "{ viewer { accounts(filter: {accountTag: \"0123456789abcdef0123456789abcdef\"}) { r2StorageAdaptiveGroups(limit: 10000, filter: {datetime_geq: \"$${__from:date:iso}\", datetime_lt: \"$${__to:date:iso}\"}) { dimensions { datetimeHour bucketName } max { payloadSize metadataSize objectCount } } } } }"
      "Bytes retrieved"               = "{ viewer { accounts(filter: {accountTag: \"0123456789abcdef0123456789abcdef\"}) { r2OperationsAdaptiveGroups(limit: 10000, filter: {datetime_geq: \"$${__from:date:iso}\", datetime_lt: \"$${__to:date:iso}\"}) { dimensions { datetimeHour bucketName } sum { responseBytes } } } } }"
    }
    error_message = "DSH3's panels by bucket must group R2's metrics by hour, bucket and the dimension they show."
  }

  # An hour's value is stamped at the hour's end, as a recording rule's sample is, so
  # Infinity's bars line up with REC1's and REC4's.
  assert {
    condition = alltrue(flatten([
      for p in jsondecode(grafana_dashboard.storage.config_json).panels : [
        for t in p.targets : strcontains(t.root_selector, "$fromMillis($toMillis(dimensions.datetimeHour) + 3600000)")
        if t.datasource.type == "yesoreyeram-infinity-datasource"
      ] if p.type == "timeseries" && p.title != "Write retries"
    ]))
    error_message = "DSH3's hourly Infinity series must stamp each hour at its end."
  }
}

# Verifies d012 R40
run "dsh3_counts_r2_operations_by_class_from_the_pricing" {
  command = plan

  # The class map holds Cloudflare's pricing lists (docs/sources/cloudflare.md, R2:
  # pricing and operations).
  assert {
    condition = sort([for a, c in local.r2_action_classes : a if c == "B"]) == sort([
      "HeadBucket", "HeadObject", "GetObject", "UsageSummary", "GetBucketEncryption",
      "GetBucketLocation", "GetBucketCors", "GetBucketLifecycleConfiguration",
    ])
    error_message = "Class B must be the action types Cloudflare's pricing lists as Class B."
  }

  assert {
    condition = sort([for a, c in local.r2_action_classes : a if c == "A"]) == sort([
      "ListBuckets", "PutBucket", "ListObjects", "PutObject", "CopyObject", "CreateMultipartUpload",
      "UploadPart", "UploadPartCopy", "CompleteMultipartUpload", "ListMultipartUploads", "ListParts",
      "LifecycleStorageTierTransition", "PutBucketEncryption", "PutBucketCors", "PutBucketLifecycleConfiguration",
    ])
    error_message = "Class A must be the action types Cloudflare's pricing lists as Class A."
  }

  assert {
    condition     = sort([for a, c in local.r2_action_classes : a if c == "free"]) == sort(["DeleteObject", "DeleteBucket", "AbortMultipartUpload"])
    error_message = "The free class must be the action types Cloudflare's pricing lists as free operations."
  }

  # Class B selects its listed types and Class A every type but Class B's and the free ones,
  # so a type the pricing does not list counts as Class A (DI20).
  assert {
    condition = alltrue(flatten([
      for p in jsondecode(grafana_dashboard.storage.config_json).panels : [
        for t in p.targets : (
          strcontains(t.url_options.body_graphql_query, "actionType_notin: [\"AbortMultipartUpload\", \"DeleteBucket\", \"DeleteObject\", \"GetBucketCors\", \"GetBucketEncryption\", \"GetBucketLifecycleConfiguration\", \"GetBucketLocation\", \"GetObject\", \"HeadBucket\", \"HeadObject\", \"UsageSummary\"]")
          ) if t.datasource.type == "yesoreyeram-infinity-datasource" && (
          t.refId == "A"
        )
      ] if contains(["Class A operations over 30 days (ALR18)", "Operations per run (ALR20)"], p.title)
    ]))
    error_message = "Class A must count every action type but Class B's and the free ones."
  }

  assert {
    condition = alltrue(flatten([
      for p in jsondecode(grafana_dashboard.storage.config_json).panels : [
        for t in p.targets : (
          strcontains(t.url_options.body_graphql_query, "actionType_in: [\"GetBucketCors\", \"GetBucketEncryption\", \"GetBucketLifecycleConfiguration\", \"GetBucketLocation\", \"GetObject\", \"HeadBucket\", \"HeadObject\", \"UsageSummary\"]")
          ) if t.datasource.type == "yesoreyeram-infinity-datasource" && (
          (p.title == "Class B operations over 30 days (ALR18)" && t.refId == "A") || (p.title == "Operations per run (ALR20)" && t.refId == "B")
        )
      ] if contains(["Class B operations over 30 days (ALR18)", "Operations per run (ALR20)"], p.title)
    ]))
    error_message = "Class B must count Class B's action types only."
  }
}

# Write retries selects write_attempts over 1: writeObject in capture/src/storage.js
# writes 1 to 3, and a failure before any write writes none. Its events are capture's that
# the registry lists with write_attempts, the feeds' and the index's; the index has no feed.
# Verifies d012 R40
run "dsh3_operations_per_run_and_write_retries_read_the_recording_rules" {
  command = plan

  assert {
    condition = [
      for p in jsondecode(grafana_dashboard.storage.config_json).panels : one(p.targets).expr if p.title == "Write retries"
    ] == ["label_replace(sum by (system, feed) (sum_over_time(capture:events:count1m{event=~\"feed_captured|feed_failed|index_refreshed|index_rejected\", write_attempts!~\"|1\"}[$__interval])), \"feed\", \"index\", \"feed\", \"\")"]
    error_message = "Write retries must count REC1's feed and index writes with write_attempts over 1, by feed, the index as one."
  }

  # Infinity's rows are hourly whatever the range, so the runs' step must stay at 1 h on
  # ranges past 14 days too, or the per-run ratios and the 24-row window drift.
  assert {
    condition = [
      for p in jsondecode(grafana_dashboard.storage.config_json).panels : [p.interval, p.maxDataPoints] if p.title == "Operations per run (ALR20)"
    ] == [["1h", 10000]]
    error_message = "Operations per run must keep its step at 1 h on any range up to a year."
  }

  # Operations per run joins the lakehouse's operations by class with REC4's runs.
  assert {
    condition = [
      for p in jsondecode(grafana_dashboard.storage.config_json).panels : [
        for t in p.targets : t.expr if t.datasource.type == "prometheus"
      ] if p.title == "Operations per run (ALR20)"
    ][0] == ["sum(sum_over_time(pipeline:events:count5m{event=\"run_finished\"}[$__interval]))"]
    error_message = "Operations per run must divide by REC4's run_finished count."
  }

  assert {
    condition = alltrue(flatten([
      for p in jsondecode(grafana_dashboard.storage.config_json).panels : [
        for t in p.targets : strcontains(t.url_options.body_graphql_query, "bucketName: \"bikesharing-lakehouse\"")
        if t.datasource.type == "yesoreyeram-infinity-datasource"
      ] if p.title == "Operations per run (ALR20)"
    ]))
    error_message = "Operations per run must read bikesharing-lakehouse's operations only."
  }

  # Each hour's operations over its runs as bars, and the moving 24 h mean as a line: the
  # ratio of the 24 h means of operations and runs, which is that of their 24 h sums.
  assert {
    condition = [
      for p in jsondecode(grafana_dashboard.storage.config_json).panels : [
        for t in p.transformations : t.options.alias if t.id == "calculateField"
      ] if p.title == "Operations per run (ALR20)"
      ][0] == [
      "Class A per run", "Class B per run",
      "Class A operations, 24 h", "Class B operations, 24 h", "Runs, 24 h",
      "Class A per run, 24 h mean", "Class B per run, 24 h mean",
    ]
    error_message = "Operations per run must compute each hour's ratio and the ratio of the 24 h means."
  }

  assert {
    condition = alltrue(flatten([
      for p in jsondecode(grafana_dashboard.storage.config_json).panels : [
        for t in p.transformations : t.options.window.windowSize == 24 && t.options.window.reducer == "mean"
        if t.id == "calculateField" && t.options.mode == "windowFunctions"
      ] if p.title == "Operations per run (ALR20)"
    ]))
    error_message = "Operations per run's moving mean must span 24 hours."
  }
}

# Infinity returns R2's rows long, one row per hour and label values; a time series panel
# draws them as one unlabelled series, so each panel partitions them into one series per
# label values, the labels its display name reads.
# Verifies d012 R40
run "dsh3_r2_panels_draw_one_series_per_bucket_and_label" {
  command = plan

  assert {
    condition = {
      for p in jsondecode(grafana_dashboard.storage.config_json).panels : p.title => [
        for t in p.transformations : [t.options.fields, t.options.naming.asLabels] if t.id == "partitionByValues"
      ]
      if contains(["Operations by action type", "Operations by response status", "Stored data", "Object count", "Bytes retrieved"], p.title)
      } == {
      "Operations by action type"     = [[["bucket", "action_type"], true]]
      "Operations by response status" = [[["bucket", "status"], true]]
      "Stored data"                   = [[["bucket"], true]]
      "Object count"                  = [[["bucket"], true]]
      "Bytes retrieved"               = [[["bucket"], true]]
    }
    error_message = "R2's panels by bucket must partition their rows by bucket and their other label, as labels."
  }
}

# Verifies d012 R36
run "dsh3_opens_on_the_last_24_h_and_its_stats_read_the_last_30_days" {
  command = plan

  assert {
    condition     = jsondecode(grafana_dashboard.storage.config_json).time == { from = "now-24h", to = "now" }
    error_message = "DSH3 must open on the last 24 h."
  }

  # ALR18's measures read a fixed relative range, as the alert does.
  assert {
    condition = alltrue([
      for p in jsondecode(grafana_dashboard.storage.config_json).panels : p.timeFrom == "30d" if p.type == "stat"
    ])
    error_message = "DSH3's stats must read the last 30 days."
  }
}

# Verifies d012 R40
run "dsh3_has_no_variable_and_carries_the_alerts_state_and_both_writers_deployments" {
  command = plan

  assert {
    condition     = jsondecode(grafana_dashboard.storage.config_json).templating.list == []
    error_message = "DSH3 must have no variable, since its series are per bucket."
  }

  assert {
    condition     = [for a in jsondecode(grafana_dashboard.storage.config_json).annotations.list : a.name] == ["Annotations & Alerts", "Capture deployments", "Pipeline deployments"]
    error_message = "DSH3 must carry the alerts' state changes and the deployment annotations of capture and the pipeline."
  }
}

# Verifies d012 R48
run "dsh3_colours_follow_d19" {
  command = plan

  assert {
    condition = {
      for p in jsondecode(grafana_dashboard.storage.config_json).panels : p.title => p.fieldConfig.defaults.color if p.type != "row"
      } == {
      "Storage over 30 days (ALR18)"            = { mode = "fixed", fixedColor = "blue" }
      "Class A operations over 30 days (ALR18)" = { mode = "fixed", fixedColor = "blue" }
      "Class B operations over 30 days (ALR18)" = { mode = "fixed", fixedColor = "blue" }
      "Operations per run (ALR20)"              = { mode = "palette-classic" }
      "Operations by action type"               = { mode = "palette-classic" }
      "Operations by response status"           = { mode = "palette-classic" }
      "Stored data"                             = { mode = "palette-classic" }
      "Object count"                            = { mode = "palette-classic" }
      "Bytes retrieved"                         = { mode = "palette-classic" }
      "Write retries"                           = { mode = "fixed", fixedColor = "orange" }
    }
    error_message = "DSH3's colours must follow D19: a measure of one series blue, retries orange, series by a label the classic palette."
  }
}

run "dsh3_is_titled_with_its_id_in_storages_folder" {
  command = plan

  override_resource {
    target          = grafana_folder.storage
    values          = { uid = "storage-folder" }
    override_during = plan
  }

  assert {
    condition     = grafana_folder.storage.title == "Storage" && grafana_dashboard.storage.folder == "storage-folder"
    error_message = "DSH3 must be in Storage's folder."
  }

  assert {
    condition = (
      jsondecode(grafana_dashboard.storage.config_json).title == "DSH3 Storage" &&
      jsondecode(grafana_dashboard.storage.config_json).uid == "dsh3-storage" &&
      contains(local.artefact_ids, "DSH3")
    )
    error_message = "DSH3 must be titled with its ID, keep a fixed uid, and be an artefact the catalog checks."
  }
}

# DSH4 Pipeline (d012 D14), with ALR7's thresholds; Steps 25 and 45 add ALR21's and ALR19's.

# Verifies d012 R34, R41
run "dsh4_holds_d14s_rows_and_panels_in_order" {
  command = plan

  assert {
    condition = [for p in jsondecode(grafana_dashboard.pipeline.config_json).panels : [p.type, p.title]] == [
      ["row", "Service · Runs"],
      ["timeseries", "Runs by outcome"],
      ["timeseries", "Run time (ALR7, ALR19)"],
      ["timeseries", "Peak memory (ALR21)"],
      ["timeseries", "dbt model time"],
      ["timeseries", "dbt test time"],
      ["timeseries", "Discovery backlog"],
      ["timeseries", "Stage drained"],
      ["row", "Service · Maintenance"],
      ["timeseries", "Compaction"],
      ["timeseries", "Vacuum (ALR16)"],
      ["timeseries", "Retention"],
      ["timeseries", "Maintenance time"],
      ["timeseries", "Maintenance failures"],
      ["row", "Data"],
      ["timeseries", "Failing rules and batches (ALR1, ALR2)"],
      ["timeseries", "Failing rows per test"],
      ["timeseries", "Rows per run"],
    ]
    error_message = "DSH4 must hold D14's Runs, Maintenance and Data rows, each with its panels in D14's order."
  }
}

# Verifies d012 R34
run "dsh4_lays_its_panels_out_on_the_grid" {
  command = plan

  # Three panels a line, 8 high; a line with fewer panels widens them to fill the 24
  # columns.
  assert {
    condition = [for p in jsondecode(grafana_dashboard.pipeline.config_json).panels : [p.gridPos.x, p.gridPos.y, p.gridPos.w, p.gridPos.h]] == [
      [0, 0, 24, 1],
      [0, 1, 8, 8],
      [8, 1, 8, 8],
      [16, 1, 8, 8],
      [0, 9, 8, 8],
      [8, 9, 8, 8],
      [16, 9, 8, 8],
      [0, 17, 24, 8],
      [0, 25, 24, 1],
      [0, 26, 8, 8],
      [8, 26, 8, 8],
      [16, 26, 8, 8],
      [0, 34, 12, 8],
      [12, 34, 12, 8],
      [0, 42, 24, 1],
      [0, 43, 8, 8],
      [8, 43, 8, 8],
      [16, 43, 8, 8],
    ]
    error_message = "DSH4's panels must follow the grid of Panel sizes."
  }

  # Each panel keeps its ID, which an alert's link to its panel cites.
  assert {
    condition     = [for p in jsondecode(grafana_dashboard.pipeline.config_json).panels : p.id] == [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18]
    error_message = "DSH4's panels must keep their fixed IDs."
  }
}

# Failing rules and batches selects the statuses of rule_checked's status Literal in
# pipeline/src/bikesharing/core/events.py.
# Verifies d012 R41
run "dsh4_panels_read_the_pipelines_series" {
  command = plan

  assert {
    condition = {
      for p in jsondecode(grafana_dashboard.pipeline.config_json).panels : p.title => [for t in p.targets : t.expr]
      if p.type != "row"
      } == {
      "Runs by outcome"        = ["sum by (outcome) (sum_over_time(pipeline:events:count5m{event=\"run_finished\"}[$__interval]))"]
      "Run time (ALR7, ALR19)" = ["max(max_over_time(pipeline:duration_seconds:max5m{event=\"run_finished\"}[$__interval]))", "quantile_over_time(0.9, pipeline:duration_seconds:max5m{event=\"run_finished\"}[24h])"]
      "Peak memory (ALR21)"    = ["max(max_over_time(pipeline:run_peak_memory_bytes:max5m[$__interval]))", "max(max_over_time(pipeline:deploy_peak_memory_bytes:max5m[$__interval]))"]
      "dbt model time"         = ["max by (node) (max_over_time(pipeline:duration_seconds:max5m{event=\"node_finished\", node=~\"model[.].*\"}[$__interval]))"]
      "dbt test time"          = ["max by (node) (max_over_time(pipeline:duration_seconds:max5m{event=\"node_finished\", node=~\"test[.].*\"}[$__interval]))"]
      "Discovery backlog"      = ["max by (system) (max_over_time(pipeline:objects_pending:max5m{system=~\"$system\"}[$__interval]))"]
      "Stage drained"          = ["sum by (event) (sum_over_time(pipeline:events:count5m{event=\"stage_drained\"}[$__interval]))"]
      "Compaction"             = ["sum by (table) (sum_over_time(pipeline:compaction_files_removed:max5m[$__interval]))", "sum by (table) (sum_over_time(pipeline:compaction_files_added:max5m[$__interval]))"]
      "Vacuum (ALR16)"         = ["sum by (table) (sum_over_time(pipeline:events:count5m{event=\"table_vacuumed\"}[$__interval]))", "sum by (table) (sum_over_time(pipeline:vacuum_files_deleted:max5m[$__interval]))"]
      "Retention"              = ["sum by (table) (sum_over_time(pipeline:retention_partitions_deleted:max5m[$__interval]))", "sum by (table) (sum_over_time(pipeline:retention_rows_deleted:max5m[$__interval]))"]
      "Maintenance time"       = ["max by (event, table) (max_over_time(pipeline:duration_seconds:max5m{event=~\"log_cleaned|retention_applied|table_compacted|table_vacuumed\"}[$__interval]))"]
      "Maintenance failures"   = ["sum by (table, task) (sum_over_time(pipeline:events:count5m{event=\"maintenance_failed\"}[$__interval]))"]
      "Failing rules and batches (ALR1, ALR2)" = [
        "sum by (rule, rule_severity) (sum_over_time(pipeline:events:count5m{event=\"rule_checked\", status=~\"error|fail|warn\"}[$__interval]))",
        "sum by (event) (sum_over_time(pipeline:events:count5m{event=~\"batch_failed|file_invalid\"}[$__interval]))",
      ]
      "Failing rows per test" = ["max by (node) (max_over_time(pipeline:test_failing_rows:max5m{node=~\"test[.].*\"}[$__interval]))"]
      "Rows per run"          = ["max(max_over_time(pipeline:run_rows_inserted:max5m[$__interval]))"]
    }
    error_message = "Each panel of DSH4 must read D14's series, events and labels."
  }

  # ALR1's panel shows the events ALR1 counts beside its rules: the registry's events that
  # list ALR1, but rule_checked, which target A shows by rule.
  assert {
    condition = one([
      for p in jsondecode(grafana_dashboard.pipeline.config_json).panels : p.targets[1].expr
      if p.title == "Failing rules and batches (ALR1, ALR2)"
      ]) == "sum by (event) (sum_over_time(pipeline:events:count5m{event=~\"${join("|", sort([
        for e in jsondecode(file("../contracts/log-events.registry.json")).events : e.event
        if contains(e.alerts, "ALR1") && e.event != "rule_checked"
    ]))}\"}[$__interval]))"
    error_message = "Failing rules and batches must show every event ALR1 counts but rule_checked, from the registry."
  }

  assert {
    condition = alltrue([
      for p in jsondecode(grafana_dashboard.pipeline.config_json).panels :
      p.datasource.uid == var.prometheus_datasource_uid if p.type != "row"
    ])
    error_message = "Every panel of DSH4 must read the metrics data source, never logs."
  }

  # A count, or a maintenance task's files, rows or partitions, shows as bars of an hour
  # each.
  assert {
    condition = alltrue([
      for p in jsondecode(grafana_dashboard.pipeline.config_json).panels :
      p.interval == "1h" && p.fieldConfig.defaults.custom.drawStyle == "bars"
      if contains([
        "Runs by outcome", "Stage drained", "Compaction", "Vacuum (ALR16)", "Retention",
        "Maintenance failures", "Failing rules and batches (ALR1, ALR2)", "Failing rows per test",
      ], p.title)
    ])
    error_message = "DSH4's counts must show as bars of an hour each."
  }

  # A measure shows one point per run: one sample of the rules' 5 min interval each.
  assert {
    condition = alltrue([
      for p in jsondecode(grafana_dashboard.pipeline.config_json).panels :
      p.interval == "5m" && p.fieldConfig.defaults.custom.drawStyle == "points"
      if contains([
        "Run time (ALR7, ALR19)", "Peak memory (ALR21)", "dbt model time", "dbt test time",
        "Discovery backlog", "Maintenance time", "Rows per run",
      ], p.title)
    ])
    error_message = "DSH4's measures must show one point per run."
  }

  assert {
    condition = {
      for p in jsondecode(grafana_dashboard.pipeline.config_json).panels : p.title => p.fieldConfig.defaults.unit
      if contains(["Run time (ALR7, ALR19)", "Peak memory (ALR21)", "dbt model time", "dbt test time", "Maintenance time"], p.title)
      } == {
      "Run time (ALR7, ALR19)" = "s"
      "Peak memory (ALR21)"    = "decbytes"
      "dbt model time"         = "s"
      "dbt test time"          = "s"
      "Maintenance time"       = "s"
    }
    error_message = "DSH4's times must be in seconds and its memory in bytes."
  }

  # The moving 24 h p90 is a line over the runs' points.
  assert {
    condition = [
      for p in jsondecode(grafana_dashboard.pipeline.config_json).panels : {
        for o in p.fieldConfig.overrides : o.matcher.options => { for prop in o.properties : prop.id => prop.value }
      } if p.title == "Run time (ALR7, ALR19)"
    ][0] == { B = { "custom.drawStyle" = "line", "custom.showPoints" = "never" } }
    error_message = "Run time's 24 h p90 must be a line."
  }

  # A panel with two measures stacks each apart, so files removed never add to files added.
  assert {
    condition = alltrue([
      for p in jsondecode(grafana_dashboard.pipeline.config_json).panels :
      [for o in p.fieldConfig.overrides : [o.matcher.id, o.matcher.options, one(o.properties).value.group]] == [["byFrameRefID", "A", "A"], ["byFrameRefID", "B", "B"]]
      if contains(["Compaction", "Vacuum (ALR16)", "Retention"], p.title)
    ])
    error_message = "Compaction, Vacuum and Retention must stack each of their measures apart."
  }
}

# Verifies d012 R36
run "dsh4_opens_on_the_last_24_h" {
  command = plan

  assert {
    condition     = jsondecode(grafana_dashboard.pipeline.config_json).time == { from = "now-24h", to = "now" }
    error_message = "DSH4 must open on the last 24 h."
  }
}

# Verifies d012 R37, R41
run "dsh4_shows_one_system_or_both" {
  command = plan

  assert {
    condition     = [for v in jsondecode(grafana_dashboard.pipeline.config_json).templating.list : v.name] == ["system"]
    error_message = "DSH4 must have the system variable."
  }

  # Only REC10's series carries a system among DSH4's.
  assert {
    condition = [
      for p in jsondecode(grafana_dashboard.pipeline.config_json).panels : p.title
      if p.type != "row" && anytrue([for t in p.targets : strcontains(t.expr, "system=~\"$system\"")])
    ] == ["Discovery backlog"]
    error_message = "Discovery backlog, the only panel whose series carries a system, must select it by the system variable."
  }
}

# Verifies d012 R35, R41
run "dsh4_carries_the_alerts_state_and_thresholds_and_the_pipelines_deployments" {
  command = plan

  assert {
    condition     = [for a in jsondecode(grafana_dashboard.pipeline.config_json).annotations.list : a.name] == ["Annotations & Alerts", "Pipeline deployments"]
    error_message = "DSH4 must carry the alerts' state changes and the pipeline's deployment annotations."
  }

  # ALR7's ticket, 80% of the timeout and of the container's memory, and ALR21's ticket,
  # 80% of the memory request.
  assert {
    condition = {
      for p in jsondecode(grafana_dashboard.pipeline.config_json).panels : p.title => {
        style = p.fieldConfig.defaults.custom.thresholdsStyle.mode
        steps = [for s in slice(p.fieldConfig.defaults.thresholds.steps, 1, length(p.fieldConfig.defaults.thresholds.steps)) : [s.color, s.value]]
      } if contains(["Run time (ALR7, ALR19)", "Peak memory (ALR21)"], p.title)
      } == {
      "Run time (ALR7, ALR19)" = { style = "dashed", steps = [["orange", 480]] }
      "Peak memory (ALR21)"    = { style = "dashed", steps = [["orange", 1718000000], ["orange", 3436000000]] }
    }
    error_message = "Run time and Peak memory must draw ALR7's and ALR21's thresholds as dashed orange lines."
  }

  # ALR1, ALR2 and ALR16 fire on any count or absence, so their panels draw no line.
  assert {
    condition = alltrue([
      for p in jsondecode(grafana_dashboard.pipeline.config_json).panels :
      p.fieldConfig.defaults.custom.thresholdsStyle.mode == "off"
      if contains(["Vacuum (ALR16)", "Failing rules and batches (ALR1, ALR2)"], p.title)
    ])
    error_message = "ALR1's, ALR2's and ALR16's panels must draw no threshold line."
  }
}

# Verifies d012 R48
run "dsh4_colours_follow_d19" {
  command = plan

  assert {
    condition = {
      for p in jsondecode(grafana_dashboard.pipeline.config_json).panels : p.title => p.fieldConfig.defaults.color if p.type != "row"
      } == {
      "Runs by outcome"                        = { mode = "palette-classic" }
      "Run time (ALR7, ALR19)"                 = { mode = "fixed", fixedColor = "blue" }
      "Peak memory (ALR21)"                    = { mode = "palette-classic" }
      "dbt model time"                         = { mode = "palette-classic" }
      "dbt test time"                          = { mode = "palette-classic" }
      "Discovery backlog"                      = { mode = "palette-classic" }
      "Stage drained"                          = { mode = "fixed", fixedColor = "blue" }
      "Compaction"                             = { mode = "palette-classic" }
      "Vacuum (ALR16)"                         = { mode = "palette-classic" }
      "Retention"                              = { mode = "palette-classic" }
      "Maintenance time"                       = { mode = "palette-classic" }
      "Maintenance failures"                   = { mode = "palette-classic" }
      "Failing rules and batches (ALR1, ALR2)" = { mode = "palette-classic" }
      "Failing rows per test"                  = { mode = "palette-classic" }
      "Rows per run"                           = { mode = "fixed", fixedColor = "blue" }
    }
    error_message = "DSH4's colours must follow D19: a measure of one series blue, series by a label the classic palette."
  }

  # A run that succeeded is ok and one that failed a failure: the values of run_finished's
  # outcome Literal in pipeline/src/bikesharing/core/events.py.
  assert {
    condition = [
      for p in jsondecode(grafana_dashboard.pipeline.config_json).panels : {
        for o in p.fieldConfig.overrides : o.matcher.options => one(o.properties).value.fixedColor
      } if p.title == "Runs by outcome"
    ][0] == { "succeeded" = "green", "failed" = "red" }
    error_message = "Runs by outcome must take D19's colours by meaning."
  }
}

run "dsh4_is_titled_with_its_id_in_pipelines_folder" {
  command = plan

  override_resource {
    target          = grafana_folder.pipeline
    values          = { uid = "pipeline-folder" }
    override_during = plan
  }

  assert {
    condition     = grafana_dashboard.pipeline.folder == "pipeline-folder"
    error_message = "DSH4 must be in Pipeline's folder."
  }

  assert {
    condition = (
      jsondecode(grafana_dashboard.pipeline.config_json).title == "DSH4 Pipeline" &&
      jsondecode(grafana_dashboard.pipeline.config_json).uid == "dsh4-pipeline" &&
      contains(local.artefact_ids, "DSH4")
    )
    error_message = "DSH4 must be titled with its ID, keep a fixed uid, and be an artefact the catalog checks."
  }
}

# DSH5 Web (d012 D15), with ALR3's and ALR4's state.

# Verifies d012 R34, R42
run "dsh5_holds_d15s_rows_and_panels_in_order" {
  command = plan

  assert {
    condition = [for p in jsondecode(grafana_dashboard.web.config_json).panels : [p.type, p.title]] == [
      ["row", "Service"],
      ["timeseries", "Deployments (ALR3)"],
      ["timeseries", "Check response time"],
      ["row", "Data"],
      ["state-timeline", "Published file read and fresh (ALR4)"],
    ]
    error_message = "DSH5 must hold D15's Service and Data rows, each with its panels in D15's order."
  }
}

# Verifies d012 R34
run "dsh5_lays_its_panels_out_on_the_grid" {
  command = plan

  # Two panels a line, 8 high; a line with one panel widens it to the 24 columns.
  assert {
    condition = [for p in jsondecode(grafana_dashboard.web.config_json).panels : [p.gridPos.x, p.gridPos.y, p.gridPos.w, p.gridPos.h]] == [
      [0, 0, 24, 1],
      [0, 1, 12, 8],
      [12, 1, 12, 8],
      [0, 9, 24, 1],
      [0, 10, 24, 8],
    ]
    error_message = "DSH5's panels must follow the grid of Panel sizes."
  }

  # Each panel keeps its ID, which an alert's link to its panel cites.
  assert {
    condition     = [for p in jsondecode(grafana_dashboard.web.config_json).panels : p.id] == [1, 2, 3, 4, 5]
    error_message = "DSH5's panels must keep their fixed IDs."
  }
}

# Deployments selects page_deployed and page_deploy_failed, the events
# pipeline/src/bikesharing/core/events.py writes for the page's deployment. The checks'
# series carry Synthetic Monitoring's `job` and `probe` labels; the file is the job's name
# after the checks' prefix.
# Verifies d012 R42
run "dsh5_panels_read_rec4_and_the_checks_series" {
  command = plan

  assert {
    condition = {
      for p in jsondecode(grafana_dashboard.web.config_json).panels : p.title => [for t in p.targets : [t.expr, t.legendFormat]]
      if p.type != "row"
      } == {
      "Deployments (ALR3)" = [[
        "sum by (event) (sum_over_time(pipeline:events:count5m{event=~\"page_deploy_failed|page_deployed\"}[$__interval]))",
        "{{event}}",
      ]]
      "Check response time" = [[
        "label_replace(max by (job, probe) (max_over_time(probe_duration_seconds{job=~\"published_file_age_.+\"}[$__interval])), \"file\", \"$1\", \"job\", \"published_file_age_(.+)\")",
        "{{file}} · {{probe}}",
      ]]
      "Published file read and fresh (ALR4)" = [[
        "label_replace(min by (job, probe) (min_over_time(probe_success{job=~\"published_file_age_.+\"}[$__interval])), \"file\", \"$1\", \"job\", \"published_file_age_(.+)\")",
        "{{file}} · {{probe}}",
      ]]
    }
    error_message = "Each panel of DSH5 must read D15's series: REC4's page deployments and the checks' duration and success, by file and probe."
  }

  assert {
    condition = alltrue([
      for p in jsondecode(grafana_dashboard.web.config_json).panels :
      p.datasource.uid == var.prometheus_datasource_uid if p.type != "row"
    ])
    error_message = "Every panel of DSH5 must read the metrics data source, never logs."
  }

  # Deployments are a count, as bars of an hour each; the checks' results have one sample
  # per check, every 5 min.
  assert {
    condition = {
      for p in jsondecode(grafana_dashboard.web.config_json).panels : p.title => p.interval if p.type != "row"
      } == {
      "Deployments (ALR3)"                   = "1h"
      "Check response time"                  = "5m"
      "Published file read and fresh (ALR4)" = "5m"
    }
    error_message = "DSH5's deployments must group by hour and its checks' results by the checks' 5 min cadence."
  }

  assert {
    condition = {
      for p in jsondecode(grafana_dashboard.web.config_json).panels : p.title => p.fieldConfig.defaults.custom.drawStyle
      if p.type == "timeseries"
      } == {
      "Deployments (ALR3)"  = "bars"
      "Check response time" = "line"
    }
    error_message = "Deployments must show as bars and Check response time as a line."
  }

  assert {
    condition     = one([for p in jsondecode(grafana_dashboard.web.config_json).panels : p.fieldConfig.defaults.unit if p.title == "Check response time"]) == "s"
    error_message = "Check response time must be in seconds."
  }
}

# Verifies d012 R36
run "dsh5_opens_on_the_last_24_h" {
  command = plan

  assert {
    condition     = jsondecode(grafana_dashboard.web.config_json).time == { from = "now-24h", to = "now" }
    error_message = "DSH5 must open on the last 24 h."
  }
}

# Verifies d012 R35, R42
run "dsh5_has_no_variable_and_carries_the_alerts_state_only" {
  command = plan

  assert {
    condition     = jsondecode(grafana_dashboard.web.config_json).templating.list == []
    error_message = "DSH5 must have no variable, since its checks are per file."
  }

  # The page deploys in every run, so a deployment annotation would mark every run.
  assert {
    condition     = [for a in jsondecode(grafana_dashboard.web.config_json).annotations.list : a.name] == ["Annotations & Alerts"]
    error_message = "DSH5 must carry the alerts' state changes and no deployment annotation."
  }

  # ALR3 fires on any failed deployment, so its panel draws no line.
  assert {
    condition     = one([for p in jsondecode(grafana_dashboard.web.config_json).panels : p.fieldConfig.defaults.custom.thresholdsStyle.mode if p.title == "Deployments (ALR3)"]) == "off"
    error_message = "ALR3's panel must draw no threshold line."
  }
}

# Verifies d012 R48
run "dsh5_colours_follow_d19" {
  command = plan

  assert {
    condition = {
      for p in jsondecode(grafana_dashboard.web.config_json).panels : p.title => p.fieldConfig.defaults.color if p.type == "timeseries"
      } == {
      "Deployments (ALR3)"  = { mode = "palette-classic" }
      "Check response time" = { mode = "palette-classic" }
    }
    error_message = "DSH5's series by a label must take the classic palette."
  }

  assert {
    condition = [
      for p in jsondecode(grafana_dashboard.web.config_json).panels : {
        for o in p.fieldConfig.overrides : o.matcher.options => one(o.properties).value.fixedColor
      } if p.title == "Deployments (ALR3)"
    ][0] == { "page_deployed" = "green", "page_deploy_failed" = "red" }
    error_message = "A deployment must be ok and a failed one a failure."
  }

  # A check that passes reads the file with data within ALR4's target; one that fails could
  # not read it or found its data older. No sample shows as Grafana's empty state.
  assert {
    condition = [
      for p in jsondecode(grafana_dashboard.web.config_json).panels : {
        for k, v in one(p.fieldConfig.defaults.mappings).options : k => [v.text, v.color]
      } if p.title == "Published file read and fresh (ALR4)"
    ][0] == { "0" = ["stale or unreadable", "red"], "1" = ["read and fresh", "green"] }
    error_message = "Published file read and fresh must show a passing check as ok and a failing one as a failure."
  }
}

run "dsh5_is_titled_with_its_id_in_webs_folder" {
  command = plan

  override_resource {
    target          = grafana_folder.web
    values          = { uid = "web-folder" }
    override_during = plan
  }

  assert {
    condition     = grafana_dashboard.web.folder == "web-folder"
    error_message = "DSH5 must be in Web's folder."
  }

  assert {
    condition = (
      jsondecode(grafana_dashboard.web.config_json).title == "DSH5 Web" &&
      jsondecode(grafana_dashboard.web.config_json).uid == "dsh5-web" &&
      contains(local.artefact_ids, "DSH5")
    )
    error_message = "DSH5 must be titled with its ID, keep a fixed uid, and be an artefact the catalog checks."
  }
}
