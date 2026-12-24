# Tests of the dashboards' shared settings against a mocked provider: D10's defaults (the
# 24 h range, the system variable, the deployment annotations), D19's colours and the grid
# of Panel sizes, which every dashboard reads (d012 D10, D19; d012, Dashboards as code,
# Panel sizes). Nothing reaches Grafana Cloud; terraform.tfvars and mocks/grafana/ hold the
# placeholder values and mock data every test shares.
mock_provider "grafana" {
  source = "./tests/mocks/grafana"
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

# DSH3's Operations by action type and Object count are left out: they shorten thousands,
# and with no decimals 1.5 K would read 2 K.
# Verifies d014 R23, as T091 extends it
run "every_count_panel_shows_whole_numbers_on_its_axis" {
  command = plan

  assert {
    condition = [
      for title in [
        "Provider's minutes (DQM11)", "Blocked requests", "Feed index", "Unknown feeds (ALR10)", "Schema drift",
        "Passes", "New causes of a missed minute (ALR11)", "Cut-off invocations", "Captured and missed minutes",
        "Operations by response status", "Write retries",
        "Runs by outcome", "Discovery backlog", "Stage drained", "Compaction", "Vacuum (ALR16)", "Retention",
        "Maintenance failures", "Failing rules and batches (ALR1, ALR2)", "Failing rows per rule",
        "Rows added per run", "Rows published",
        "Deployments (ALR3)",
        "Events reaching Grafana (ALR8)",
      ] : title
      if !contains(flatten([
        for d in [
          grafana_dashboard.source, grafana_dashboard.capture, grafana_dashboard.storage,
          grafana_dashboard.pipeline, grafana_dashboard.web, grafana_dashboard.monitoring,
        ] : [for p in jsondecode(d.config_json).panels : p.title if try(p.fieldConfig.defaults.decimals, null) == 0]
      ]), title)
    ] == []
    error_message = "Every panel that counts must show only whole numbers on its axis."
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

  # DSH8's status dots, the six components on one line (d012 DI24).
  assert {
    condition     = local.panel_grid.dot_height == 2 && local.panel_grid.dot_width == 4
    error_message = "A status dot must be 2 high and 4 wide."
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

  # Three panels a line at width 8 and two at width 12, or six status dots at their own
  # width, so no panel falls off the grid's 24 columns.
  assert {
    condition = alltrue(flatten([
      for id, rows in local.dashboard_rows : [
        for r in rows : [
          for l in r.lines : sum([for p in l : lookup(p, "width", local.panel_width[id])]) <= local.panel_grid.columns
        ]
      ]
    ]))
    error_message = "A line of a dashboard holds more panels than its width allows on the grid's 24 columns."
  }
}

# The playlist shows each component's dashboard, DSH1 to DSH6 in D10's order, one every
# 20 s (d012 D20).
# Verifies d012 R49
run "the_playlist_shows_dsh1_to_dsh6_in_turn_every_20_s" {
  command = plan

  assert {
    condition = { for i in grafana_playlist.components.item : i.order => i.value } == {
      1 = jsondecode(grafana_dashboard.source.config_json).uid
      2 = jsondecode(grafana_dashboard.capture.config_json).uid
      3 = jsondecode(grafana_dashboard.storage.config_json).uid
      4 = jsondecode(grafana_dashboard.pipeline.config_json).uid
      5 = jsondecode(grafana_dashboard.web.config_json).uid
      6 = jsondecode(grafana_dashboard.monitoring.config_json).uid
    }
    error_message = "The playlist must show DSH1 to DSH6, in that order."
  }

  assert {
    condition     = alltrue([for i in grafana_playlist.components.item : i.type == "dashboard_by_uid"])
    error_message = "The playlist must name each dashboard by its uid."
  }

  assert {
    condition     = grafana_playlist.components.interval == "20s"
    error_message = "The playlist must show each dashboard for 20 s."
  }
}
