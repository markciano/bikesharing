# Tests of the recording rules against a mocked provider: each rule's expression, window,
# labels, series and title, as the recording_rules local builds them (d012 D4, One event
# counter per component, and one rule per measure; d012, Recording rule windows). Nothing
# reaches Grafana Cloud and the values below are placeholders, never real secrets.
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
