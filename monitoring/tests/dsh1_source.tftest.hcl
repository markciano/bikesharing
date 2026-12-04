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
