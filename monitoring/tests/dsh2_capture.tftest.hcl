# Tests of one dashboard against a mocked provider; the dashboards' shared settings are
# tested in dashboards.tftest.hcl. Nothing reaches Grafana Cloud and the values below are
# placeholders, never real secrets.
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
