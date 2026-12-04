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
