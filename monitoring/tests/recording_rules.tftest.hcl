# Tests of the recording rules against a mocked provider: each rule's expression, window,
# labels, series and title, as the recording_rules local builds them (d012 D4, One event
# counter per component, and one rule per measure; d012, Recording rule windows). Nothing
# reaches Grafana Cloud; terraform.tfvars and mocks/grafana/ hold the placeholder values and
# mock data every test shares.
mock_provider "grafana" {
  source = "./tests/mocks/grafana"
}

# Verifies d012 R9, R13
run "rec1_sums_every_capture_event_by_d4s_labels" {
  command = plan

  assert {
    condition = (
      jsondecode(one(one(grafana_rule_group.capture_recording["REC1"].rule).data).model).expr ==
      "sum by (event, system, feed, error_type, write_attempts, unknown_feeds, version) (count_over_time({service_name=\"capture\"} | json [60s] offset 240s))"
    )
    error_message = "REC1 must sum every capture event of its window by D4's labels."
  }
}

# Verifies d012 R10, R13
run "rec2_and_rec3_take_the_largest_value_of_their_field_in_base_units" {
  command = plan

  # latency_ms is in milliseconds, so REC2 scales it to seconds; bytes is a base unit.
  assert {
    condition = (
      jsondecode(one(one(grafana_rule_group.capture_recording["REC2"].rule).data).model).expr ==
      "max by (system, feed) (max_over_time({service_name=\"capture\"} | event=~\"feed_captured|feed_failed|index_refreshed|index_rejected\" | json | unwrap latency_ms [60s] offset 240s)) * 0.001"
    )
    error_message = "REC2 must take the largest latency_ms of its events, in seconds."
  }

  assert {
    condition = (
      jsondecode(one(one(grafana_rule_group.capture_recording["REC3"].rule).data).model).expr ==
      "max by (system, feed) (max_over_time({service_name=\"capture\"} | event=~\"feed_captured|index_refreshed\" | json | unwrap bytes [60s] offset 240s))"
    )
    error_message = "REC3 must take the largest bytes of its events."
  }
}

# Verifies d012 R11
run "capture_rules_evaluate_every_minute_over_a_window_240_s_behind" {
  command = plan

  # A pass's fetches within 60 s, its heartbeat's and its push's 10 s each, 60 s for its
  # writes to R2 and Loki's margin of 60 s, rounded up to a whole minute.
  assert {
    condition     = local.capture_rule_interval_s == 60 && local.capture_rule_offset_s == 240
    error_message = "Capture's rules must evaluate every 60 s with an offset of 240 s."
  }

  assert {
    condition = alltrue([
      for id, g in grafana_rule_group.capture_recording :
      g.interval_seconds == 60 && strcontains(jsondecode(one(one(g.rule).data).model).expr, " [60s] offset 240s))")
    ])
    error_message = "Every capture rule must evaluate every 60 s and read 60 s, 240 s behind."
  }

  # The expression sets the window; the query's range only has to hold it and end at now.
  assert {
    condition = alltrue([
      for id, g in grafana_rule_group.capture_recording :
      one(one(g.rule).data).relative_time_range[0].from == 300 && one(one(g.rule).data).relative_time_range[0].to == 0
    ])
    error_message = "Every capture rule's query range must cover its window and end at now."
  }
}

# Verifies d012 R14
run "each_capture_rule_groups_by_d4s_labels_and_never_by_the_error_text" {
  command = plan

  assert {
    condition = (
      local.recording_rules["REC1"].labels == ["event", "system", "feed", "error_type", "write_attempts", "unknown_feeds", "version"] &&
      local.recording_rules["REC2"].labels == ["system", "feed"] &&
      local.recording_rules["REC3"].labels == ["system", "feed"]
    )
    error_message = "REC1 to REC3's labels must be D4's."
  }

  assert {
    condition = alltrue([
      for id, r in local.recording_rules :
      !contains(r.labels, "error") && strcontains(r.expr, "by (${join(", ", r.labels)}) (")
    ])
    error_message = "A rule must group by its labels, and never by an event's error text."
  }
}

run "each_capture_rule_writes_its_series_under_its_title_in_its_own_group" {
  command = plan

  # A folder's uid exists only after apply; a known one lets the plan compare it.
  override_resource {
    target          = grafana_folder.bikesharing
    values          = { uid = "bikesharing-folder" }
    override_during = plan
  }

  override_resource {
    target          = grafana_folder.capture
    values          = { uid = "capture-folder" }
    override_during = plan
  }

  assert {
    condition     = toset(keys(grafana_rule_group.capture_recording)) == toset(["REC1", "REC2", "REC3"]) && grafana_folder.capture.title == "Capture"
    error_message = "Capture's folder must hold one rule group per capture REC."
  }

  assert {
    condition     = grafana_folder.capture.parent_folder_uid == "bikesharing-folder" && grafana_folder.bikesharing.title == "bikesharing"
    error_message = "Capture's folder must be inside the project's root folder, bikesharing."
  }

  assert {
    condition = (
      one(one(grafana_rule_group.capture_recording["REC1"].rule).record).metric == "capture:events:count1m" &&
      one(one(grafana_rule_group.capture_recording["REC2"].rule).record).metric == "capture:provider_latency_seconds:max1m" &&
      one(one(grafana_rule_group.capture_recording["REC3"].rule).record).metric == "capture:response_size_bytes:max1m"
    )
    error_message = "Each rule must write the series of its REC."
  }

  assert {
    condition = alltrue([
      for id, g in grafana_rule_group.capture_recording :
      g.folder_uid == "capture-folder" &&
      g.name == one(g.rule).name &&
      startswith(one(g.rule).name, "${id} ") &&
      one(one(g.rule).record).from == "A" &&
      one(one(g.rule).record).target_datasource_uid == var.prometheus_datasource_uid &&
      one(one(g.rule).data).datasource_uid == var.loki_datasource_uid
    ])
    error_message = "Each rule must read Loki, write its query to the metrics data source, and be titled with its ID in its own group of Capture's folder."
  }
}

# REC17 reads REC1's series, not Loki, 1 min behind, so a sample REC1 has just written is
# queryable before its window is read. Its windows touch, so each of REC1's samples is
# read once.
# Verifies d012 R59
run "rec17_sums_rec1_over_5_min_every_5_min_by_its_four_labels" {
  command = plan

  override_resource {
    target          = grafana_folder.capture
    values          = { uid = "capture-folder" }
    override_during = plan
  }

  assert {
    condition = (
      jsondecode(one(one(grafana_rule_group.rec17.rule).data).model).expr ==
      "sum by (event, system, feed, error_type) (sum_over_time(capture:events:count1m[5m] offset 1m))"
    )
    error_message = "REC17 must sum REC1 over 5 min, 1 min behind, by event, system, feed and error type."
  }

  assert {
    condition = (
      grafana_rule_group.rec17.interval_seconds == 300 &&
      one(one(grafana_rule_group.rec17.rule).data).relative_time_range[0].from == 360 &&
      one(one(grafana_rule_group.rec17.rule).data).relative_time_range[0].to == 0
    )
    error_message = "REC17 must evaluate every 300 s over a range that holds its window and ends at now."
  }

  assert {
    condition = (
      one(one(grafana_rule_group.rec17.rule).record).metric == "capture:events:count5m" &&
      one(one(grafana_rule_group.rec17.rule).record).from == "A" &&
      one(one(grafana_rule_group.rec17.rule).record).target_datasource_uid == var.prometheus_datasource_uid &&
      one(one(grafana_rule_group.rec17.rule).data).datasource_uid == var.prometheus_datasource_uid
    )
    error_message = "REC17 must read the metrics data source and write capture:events:count5m to it."
  }

  assert {
    condition = (
      grafana_rule_group.rec17.folder_uid == "capture-folder" &&
      grafana_rule_group.rec17.name == one(grafana_rule_group.rec17.rule).name &&
      startswith(grafana_rule_group.rec17.name, "REC17 ")
    )
    error_message = "REC17 must be titled with its ID in its own group of Capture's folder."
  }
}

# The pipeline's rules below run with a cadence of 10 min and a timeout of 300 s, so each
# reads its 5 min, 360 s behind; the last runs check the values of run_settings.json.

# Verifies d012 R9, R13
run "rec4_sums_every_pipeline_event_by_d4s_labels" {
  command = plan

  variables {
    run_settings = { cadence_min = 10, timeout_s = 300 }
  }

  assert {
    condition = (
      jsondecode(one(one(grafana_rule_group.pipeline_recording["REC4"].rule).data).model).expr ==
      "sum by (event, outcome, rule, rule_severity, status, system, change, table, task, version) (count_over_time({service_name=\"pipeline\"} | json [300s] offset 360s))"
    )
    error_message = "REC4 must sum every pipeline event of its window by D4's labels."
  }
}

# Verifies d012 R10, R13
# Verifies d014 R1, R2, R16, R20, R26
run "rec5_to_rec19_take_the_largest_value_of_their_field_in_base_units" {
  command = plan

  variables {
    run_settings = { cadence_min = 10, timeout_s = 300 }
  }

  assert {
    condition = (
      jsondecode(one(one(grafana_rule_group.pipeline_recording["REC5"].rule).data).model).expr ==
      "max by (event, node, table) (max_over_time({service_name=\"pipeline\"} | event=~\"run_finished|node_finished|table_compacted|table_vacuumed|retention_applied|log_cleaned\" | json | unwrap duration_s [300s] offset 360s))"
    )
    error_message = "REC5 must take the largest duration_s of its events, by event, node and table."
  }

  # The *_mb fields are decimal MB, so their rules scale them to bytes.
  assert {
    condition = (
      jsondecode(one(one(grafana_rule_group.pipeline_recording["REC6"].rule).data).model).expr ==
      "max by () (max_over_time({service_name=\"pipeline\"} | event=~\"run_finished\" | json | unwrap peak_memory_mb [300s] offset 360s)) * 1000000"
    )
    error_message = "REC6 must take the run's largest peak_memory_mb, in bytes."
  }

  assert {
    condition = (
      jsondecode(one(one(grafana_rule_group.pipeline_recording["REC16"].rule).data).model).expr ==
      "max by () (max_over_time({service_name=\"pipeline\"} | event=~\"page_deployed\" | json | unwrap deploy_peak_memory_mb [300s] offset 360s)) * 1000000"
    )
    error_message = "REC16 must take the page deployment's largest deploy_peak_memory_mb, in bytes."
  }

  # A rule in error could not be checked, so it has no failing rows: "error" is a value of
  # the status Literal of rule_checked in pipeline/src/bikesharing/core/events.py.
  assert {
    condition = (
      jsondecode(one(one(grafana_rule_group.pipeline_recording["REC9"].rule).data).model).expr ==
      "max by (rule) (max_over_time({service_name=\"pipeline\"} | event=~\"rule_checked\" | json | status!=\"error\" | unwrap failures [300s] offset 360s))"
    )
    error_message = "REC9 must take each rule's largest failures, leaving out the rules in error."
  }

  assert {
    condition = (
      jsondecode(one(one(grafana_rule_group.pipeline_recording["REC18"].rule).data).model).expr ==
      "max by (table) (max_over_time({service_name=\"pipeline\"} | event=~\"table_merged\" | json | unwrap rows [300s] offset 360s))" &&
      jsondecode(one(one(grafana_rule_group.pipeline_recording["REC19"].rule).data).model).expr ==
      "max by (table) (max_over_time({service_name=\"pipeline\"} | event=~\"file_built\" | json | unwrap rows [300s] offset 360s))"
    )
    error_message = "REC18 and REC19 must take each table's largest rows added and published."
  }

  assert {
    condition = (
      jsondecode(one(one(grafana_rule_group.pipeline_recording["REC11"].rule).data).model).expr ==
      "max by (table) (max_over_time({service_name=\"pipeline\"} | event=~\"table_compacted\" | json | unwrap files_removed [300s] offset 360s))" &&
      jsondecode(one(one(grafana_rule_group.pipeline_recording["REC12"].rule).data).model).expr ==
      "max by (table) (max_over_time({service_name=\"pipeline\"} | event=~\"table_compacted\" | json | unwrap files_added [300s] offset 360s))" &&
      jsondecode(one(one(grafana_rule_group.pipeline_recording["REC13"].rule).data).model).expr ==
      "max by (table) (max_over_time({service_name=\"pipeline\"} | event=~\"table_vacuumed\" | json | unwrap files_deleted [300s] offset 360s))"
    )
    error_message = "REC11 to REC13 must take each table's largest files removed, added and deleted."
  }

  assert {
    condition = (
      jsondecode(one(one(grafana_rule_group.pipeline_recording["REC14"].rule).data).model).expr ==
      "max by (table) (max_over_time({service_name=\"pipeline\"} | event=~\"retention_applied\" | json | unwrap partitions_deleted [300s] offset 360s))" &&
      jsondecode(one(one(grafana_rule_group.pipeline_recording["REC15"].rule).data).model).expr ==
      "max by (table) (max_over_time({service_name=\"pipeline\"} | event=~\"retention_applied\" | json | unwrap rows_deleted [300s] offset 360s))"
    )
    error_message = "REC14 and REC15 must take each table's largest partitions and rows deleted."
  }
}

# Verifies d012 R10, R13
run "rec10_takes_each_systems_pending_objects_labelled_with_its_system" {
  command = plan

  variables {
    run_settings = { cadence_min = 10, timeout_s = 300 }
  }

  # objects_discovered holds one object per system, which Loki's json parser flattens to
  # <system>_pending; the systems are the event's fields in the registry.
  assert {
    condition = (
      jsondecode(one(one(grafana_rule_group.pipeline_recording["REC10"].rule).data).model).expr ==
      "max by (system, feed) (label_replace(max_over_time({service_name=\"pipeline\"} | event=~\"objects_discovered\" | json | unwrap ambici_pending [300s] offset 360s), \"system\", \"ambici\", \"\", \"\") or label_replace(max_over_time({service_name=\"pipeline\"} | event=~\"objects_discovered\" | json | unwrap bicing_pending [300s] offset 360s), \"system\", \"bicing\", \"\", \"\"))"
    )
    error_message = "REC10 must take each system's pending objects of each feed, labelled with its system and feed."
  }

  # feed names the event's feed, not a system, so it adds no <feed>_pending field.
  assert {
    condition     = local.discovered_systems == ["ambici", "bicing"] && !strcontains(local.recording_rules["REC10"].expr, "feed_pending")
    error_message = "REC10 must read ambici_pending and bicing_pending and no feed_pending."
  }
}

# Verifies d012 R12
run "pipeline_rules_evaluate_every_5_min_over_a_window_one_timeout_and_a_minute_behind" {
  command = plan

  variables {
    run_settings = { cadence_min = 10, timeout_s = 300 }
  }

  # Every window of every expression, REC10's two included, is 5 min, 360 s behind,
  # whatever the cadence.
  assert {
    condition = alltrue([
      for id, g in grafana_rule_group.pipeline_recording :
      g.interval_seconds == 300 &&
      length(regexall("\\[[0-9]+s\\] offset [0-9]+s", jsondecode(one(one(g.rule).data).model).expr)) ==
      length(regexall("\\[300s\\] offset 360s\\)", jsondecode(one(one(g.rule).data).model).expr))
    ])
    error_message = "Every pipeline rule must evaluate every 5 min and read 5 min, the timeout plus 60 s behind."
  }

  # The expression sets the window; the query's range only has to hold it and end at now.
  assert {
    condition = alltrue([
      for id, g in grafana_rule_group.pipeline_recording :
      one(one(g.rule).data).relative_time_range[0].from == 660 && one(one(g.rule).data).relative_time_range[0].to == 0
    ])
    error_message = "Every pipeline rule's query range must cover its window and end at now."
  }
}

# Verifies d012 R12
run "pipeline_rules_read_cadence_and_timeout_from_run_settings_json_by_default" {
  command = plan

  assert {
    condition = (
      local.run_settings.cadence_min == jsondecode(file("../pipeline/src/bikesharing/core/run_settings.json")).cadence_min &&
      local.run_settings.timeout_s == jsondecode(file("../pipeline/src/bikesharing/core/run_settings.json")).timeout_s
    )
    error_message = "With no run_settings variable, the cadence and timeout must be run_settings.json's."
  }

  assert {
    condition = alltrue([
      for id, g in grafana_rule_group.pipeline_recording :
      g.interval_seconds == 300 &&
      strcontains(jsondecode(one(one(g.rule).data).model).expr, " [300s] offset ${local.run_settings.timeout_s + 60}s)")
    ])
    error_message = "Every pipeline rule must read 5 min, run_settings.json's timeout plus 60 s behind."
  }
}

# Verifies d012 R12
run "pipeline_rule_interval_is_at_most_half_the_cadence_of_run_settings_json" {
  command = plan

  # At half the cadence or less, a window holds the end of one run at most, in the normal
  # case where a run lasts far less than its timeout.
  assert {
    condition = alltrue([
      for id, g in grafana_rule_group.pipeline_recording :
      g.interval_seconds * 2 <= jsondecode(file("../pipeline/src/bikesharing/core/run_settings.json")).cadence_min * 60
    ])
    error_message = "The pipeline rules' interval must be at most half run_settings.json's cadence."
  }
}

# Verifies d012 R14
# Verifies d014 R1, R16
run "each_pipeline_rule_groups_by_d4s_labels" {
  command = plan

  assert {
    condition = (
      local.recording_rules["REC4"].labels == ["event", "outcome", "rule", "rule_severity", "status", "system", "change", "table", "task", "version"] &&
      local.recording_rules["REC5"].labels == ["event", "node", "table"] &&
      local.recording_rules["REC6"].labels == [] &&
      local.recording_rules["REC9"].labels == ["rule"] &&
      local.recording_rules["REC10"].labels == ["system", "feed"] &&
      local.recording_rules["REC11"].labels == ["table"] &&
      local.recording_rules["REC12"].labels == ["table"] &&
      local.recording_rules["REC13"].labels == ["table"] &&
      local.recording_rules["REC14"].labels == ["table"] &&
      local.recording_rules["REC15"].labels == ["table"] &&
      local.recording_rules["REC16"].labels == [] &&
      local.recording_rules["REC18"].labels == ["table"] &&
      local.recording_rules["REC19"].labels == ["table"]
    )
    error_message = "The pipeline's rules' labels must be D4's."
  }
}

# Verifies d014 R3, R16
run "each_pipeline_rule_writes_its_series_under_its_title_in_its_own_group" {
  command = plan

  # A folder's uid exists only after apply; a known one lets the plan compare it.
  override_resource {
    target          = grafana_folder.bikesharing
    values          = { uid = "bikesharing-folder" }
    override_during = plan
  }

  override_resource {
    target          = grafana_folder.pipeline
    values          = { uid = "pipeline-folder" }
    override_during = plan
  }

  # REC7, the rows the run inserted, is retired: REC18 gives them by table (d014 D2, REC7 is
  # retired, replaced by rows added per run). REC8, rows per dbt model, is retired:
  # node_finished carries no rows (d012 D4, One event counter per component, and one rule
  # per measure). REC17 is a rule group of capture's.
  assert {
    condition = (
      toset(keys(grafana_rule_group.pipeline_recording)) == toset([for n in range(4, 20) : "REC${n}" if !contains([7, 8, 17], n)]) &&
      grafana_folder.pipeline.title == "Pipeline" &&
      grafana_folder.pipeline.parent_folder_uid == "bikesharing-folder"
    )
    error_message = "Pipeline's folder, inside bikesharing, must hold one rule group per pipeline REC."
  }

  assert {
    condition = (
      { for id, g in grafana_rule_group.pipeline_recording : id => one(one(g.rule).record).metric } == {
        REC4  = "pipeline:events:count5m"
        REC5  = "pipeline:duration_seconds:max5m"
        REC6  = "pipeline:run_peak_memory_bytes:max5m"
        REC9  = "pipeline:test_failing_rows:max5m"
        REC10 = "pipeline:objects_pending:max5m"
        REC11 = "pipeline:compaction_files_removed:max5m"
        REC12 = "pipeline:compaction_files_added:max5m"
        REC13 = "pipeline:vacuum_files_deleted:max5m"
        REC14 = "pipeline:retention_partitions_deleted:max5m"
        REC15 = "pipeline:retention_rows_deleted:max5m"
        REC16 = "pipeline:deploy_peak_memory_bytes:max5m"
        REC18 = "pipeline:table_rows_added:max5m"
        REC19 = "pipeline:table_rows_published:max5m"
      }
    )
    error_message = "Each rule must write the series of its REC."
  }

  assert {
    condition = alltrue([
      for id, g in grafana_rule_group.pipeline_recording :
      g.folder_uid == "pipeline-folder" &&
      g.name == one(g.rule).name &&
      startswith(one(g.rule).name, "${id} ") &&
      one(one(g.rule).record).from == "A" &&
      one(one(g.rule).record).target_datasource_uid == var.prometheus_datasource_uid &&
      one(one(g.rule).data).datasource_uid == var.loki_datasource_uid
    ])
    error_message = "Each rule must read Loki, write its query to the metrics data source, and be titled with its ID in its own group of Pipeline's folder."
  }
}
