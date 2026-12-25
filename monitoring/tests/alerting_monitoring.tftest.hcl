# Tests of the alerts in monitoring.tf against a mocked provider: nothing reaches
# Grafana Cloud and no credential is needed (d009, Test plan). terraform.tfvars and
# mocks/grafana/ hold the placeholder values and mock data every test shares.
mock_provider "grafana" {
  source = "./tests/mocks/grafana"
}

# The threshold rules are looked up by name; one() fails the run if a rule is missing
# or declared twice.

# Verifies d009 R15, d012 R15, R27
run "alr8_fires_when_rec4_has_no_series_within_the_pipelines_threshold" {
  command = plan

  # The absence is the alert's own series, so it fires on it and no series is the normal
  # state (d012 D21).
  assert {
    condition = (
      jsondecode(one(grafana_rule_group.alr8_pipeline.rule).data[0].model).expr ==
      "absent_over_time(pipeline:events:count5m[${local.alr8_pipeline_silent_s}s])" &&
      one(grafana_rule_group.alr8_pipeline.rule).data[0].datasource_uid == var.prometheus_datasource_uid &&
      one(grafana_rule_group.alr8_pipeline.rule).data[0].relative_time_range[0].from == local.alr8_pipeline_silent_s &&
      alltrue([for d in one(grafana_rule_group.alr8_pipeline.rule).data : d.datasource_uid != var.loki_datasource_uid]) &&
      jsondecode(one(grafana_rule_group.alr8_pipeline.rule).data[1].model).conditions[0].evaluator.type == "gt" &&
      jsondecode(one(grafana_rule_group.alr8_pipeline.rule).data[1].model).conditions[0].evaluator.params[0] == 0 &&
      one(grafana_rule_group.alr8_pipeline.rule).condition == "B" &&
      one(grafana_rule_group.alr8_pipeline.rule).for == "0s"
    )
    error_message = "ALR8 on the pipeline must fire at once when REC4 has no series in the metrics data source over the pipeline's threshold."
  }

  # A page's response time is 30 min, so the rule is evaluated no faster, and its silence
  # is never shorter than its interval (d012 DI32).
  assert {
    condition = (
      grafana_rule_group.alr8_pipeline.interval_seconds == 1800 &&
      local.alr8_pipeline_silent_s >= grafana_rule_group.alr8_pipeline.interval_seconds
    )
    error_message = "ALR8 on the pipeline must be evaluated every 1,800 s, with a silence no shorter than its interval."
  }

  # REC4 writes an event 660 s after it, so when ALR8 fires the last event is at least
  # 30 min and 660 s old.
  assert {
    condition     = one(grafana_rule_group.alr8_pipeline.rule).annotations.threshold == "no event in 41 min"
    error_message = "ALR8 on the pipeline must state the shortest silence it fires on, REC4's lag included."
  }
}

# Verifies d012 R16, R26, R28
run "alr8_on_the_pipeline_is_a_ticket_in_monitorings_folder_and_notifies_a_failed_query" {
  command = plan

  # A folder's uid exists only after apply; a known one lets the plan compare it.
  override_resource {
    target          = grafana_folder.monitoring
    values          = { uid = "monitoring-folder" }
    override_during = plan
  }

  assert {
    condition = (
      one(grafana_rule_group.alr8_pipeline.rule).labels == tomap({ alert_id = "ALR8", urgency = "ticket", component = "pipeline" }) &&
      one(grafana_rule_group.alr8_pipeline.rule).no_data_state == "OK" &&
      one(grafana_rule_group.alr8_pipeline.rule).exec_err_state == "Error" &&
      grafana_rule_group.alr8_pipeline.folder_uid == grafana_folder.monitoring.uid
    )
    error_message = "ALR8 on the pipeline must be a ticket that names the pipeline, in Monitoring's folder, and notify a failed query."
  }
}

# Verifies d012 R7, R32
run "alr8_on_the_pipeline_links_its_runbook_entry_and_the_pipelines_events" {
  command = plan

  assert {
    condition = (
      one(grafana_rule_group.alr8_pipeline.rule).annotations.runbook_url == lookup({
        for h in regexall("(?m)^### ((ALR[0-9]+)\\. .+)$", file("../docs/observability-runbooks.md")) :
        h[1] => "${var.github_base_url}/blob/main/docs/observability-runbooks.md#${replace(replace(lower(h[0]), "/[^a-z0-9 _-]/", ""), " ", "-")}"
      }, "ALR8", "no runbook") &&
      one(grafana_rule_group.alr8_pipeline.rule).annotations.events_query == local.recording_rules["REC4"].selector
    )
    error_message = "ALR8 on the pipeline must link its runbook entry and every event of the pipeline, from REC4's selector."
  }
}

# Verifies d012 R15, R27
run "alr8_fires_when_rec1_has_no_series_within_captures_threshold" {
  command = plan

  # The absence is the alert's own series, so it fires on it and no series is the normal
  # state (d012 D21).
  assert {
    condition = (
      jsondecode(one(grafana_rule_group.alr8_capture.rule).data[0].model).expr ==
      "absent_over_time(capture:events:count1m[${local.alr8_capture_silent_s}s])" &&
      one(grafana_rule_group.alr8_capture.rule).data[0].datasource_uid == var.prometheus_datasource_uid &&
      alltrue([for d in one(grafana_rule_group.alr8_capture.rule).data : d.datasource_uid != var.loki_datasource_uid]) &&
      jsondecode(one(grafana_rule_group.alr8_capture.rule).data[1].model).conditions[0].evaluator.type == "gt" &&
      jsondecode(one(grafana_rule_group.alr8_capture.rule).data[1].model).conditions[0].evaluator.params[0] == 0 &&
      one(grafana_rule_group.alr8_capture.rule).condition == "B" &&
      one(grafana_rule_group.alr8_capture.rule).for == "0s"
    )
    error_message = "ALR8 on capture must fire at once when REC1 has no series in the metrics data source over capture's threshold."
  }

  # REC1 writes an event 240 s after it, so when ALR8 fires the last event is at least
  # 5 min and 240 s old.
  assert {
    condition     = one(grafana_rule_group.alr8_capture.rule).annotations.threshold == "no event in 9 min"
    error_message = "ALR8 on capture must state the shortest silence it fires on, REC1's lag included."
  }
}

# Verifies d012 R16, R26, R28
run "alr8_on_capture_is_a_ticket_in_monitorings_folder_and_notifies_a_failed_query" {
  command = plan

  # A folder's uid exists only after apply; a known one lets the plan compare it.
  override_resource {
    target          = grafana_folder.bikesharing
    values          = { uid = "bikesharing-folder" }
    override_during = plan
  }

  override_resource {
    target          = grafana_folder.monitoring
    values          = { uid = "monitoring-folder" }
    override_during = plan
  }

  assert {
    condition = (
      one(grafana_rule_group.alr8_capture.rule).labels == tomap({ alert_id = "ALR8", urgency = "ticket", component = "capture" }) &&
      one(grafana_rule_group.alr8_capture.rule).no_data_state == "OK" &&
      one(grafana_rule_group.alr8_capture.rule).exec_err_state == "Error" &&
      grafana_rule_group.alr8_capture.folder_uid == grafana_folder.monitoring.uid &&
      grafana_folder.monitoring.parent_folder_uid == grafana_folder.bikesharing.uid
    )
    error_message = "ALR8 on capture must be a ticket that names capture, in Monitoring's folder, and notify a failed query."
  }
}

# Verifies d012 R7, R32
run "alr8_on_capture_links_its_runbook_entry_and_captures_events" {
  command = plan

  assert {
    condition = (
      one(grafana_rule_group.alr8_capture.rule).annotations.runbook_url == lookup({
        for h in regexall("(?m)^### ((ALR[0-9]+)\\. .+)$", file("../docs/observability-runbooks.md")) :
        h[1] => "${var.github_base_url}/blob/main/docs/observability-runbooks.md#${replace(replace(lower(h[0]), "/[^a-z0-9 _-]/", ""), " ", "-")}"
      }, "ALR8", "no runbook") &&
      one(grafana_rule_group.alr8_capture.rule).annotations.events_query == local.recording_rules["REC1"].selector
    )
    error_message = "ALR8 on capture must link its runbook entry and every event of capture, from REC1's selector."
  }
}

# Verifies d009 R21
run "alr13_alerts_on_the_free_tiers_logs_and_check_executions_as_tickets" {
  command = plan

  assert {
    condition = (
      jsondecode(one([for r in grafana_rule_group.alr13.rule : r if r.name == "ALR13 logs"]).data[0].model).expr == "max(grafanacloud_org_logs_usage)" &&
      jsondecode(one([for r in grafana_rule_group.alr13.rule : r if r.name == "ALR13 logs"]).data[1].model).conditions[0].evaluator.params[0] == local.alr13_logs_gb &&
      one([for r in grafana_rule_group.alr13.rule : r if r.name == "ALR13 logs"]).data[0].datasource_uid == var.usage_datasource_uid
    )
    error_message = "ALR13 must read the logs' use of the month from the usage data source against its threshold."
  }

  assert {
    condition = (
      jsondecode(one([for r in grafana_rule_group.alr13.rule : r if r.name == "ALR13 checks"]).data[0].model).expr == "max(grafanacloud_org_sm_billable_check_executions)" &&
      jsondecode(one([for r in grafana_rule_group.alr13.rule : r if r.name == "ALR13 checks"]).data[1].model).conditions[0].evaluator.params[0] == local.alr13_synthetic_executions &&
      one([for r in grafana_rule_group.alr13.rule : r if r.name == "ALR13 checks"]).data[0].datasource_uid == var.usage_datasource_uid
    )
    error_message = "ALR13 must read the check executions of the month from the usage data source against its threshold."
  }

  assert {
    condition = alltrue([
      for r in grafana_rule_group.alr13.rule :
      r.labels.urgency == "ticket"
      if r.labels.alert_id == "ALR13"
    ])
    error_message = "ALR13 must be a ticket."
  }
}

# Each new measure is its use over its allowance, as grafanacloud-usage holds them
# (docs/sources/grafana-cloud.md, Free tier; d012 DI22).
# Verifies d012 R15, R17
run "alr13_alerts_at_80_percent_of_the_query_allowances_and_the_active_series" {
  command = plan

  assert {
    condition = {
      for r in grafana_rule_group.alr13.rule : r.name => [
        jsondecode(r.data[0].model).expr,
        jsondecode(r.data[1].model).conditions[0].evaluator.type,
        jsondecode(r.data[1].model).conditions[0].evaluator.params[0],
      ] if contains(["ALR13 logs queried", "ALR13 metrics queried", "ALR13 active series"], r.name)
      } == {
      "ALR13 logs queried"    = ["max(grafanacloud_logs_instance_query_usage) / (max(grafanacloud_org_logs_included_query_to_ingest_ratio) * max(grafanacloud_org_logs_usage) > 0)", "gt", local.alr13_percent / 100]
      "ALR13 metrics queried" = ["max(grafanacloud_instance_metrics_query_unadjusted_usage) / (20 * max(grafanacloud_org_metrics_billable_series) / 1000 > 0)", "gt", local.alr13_percent / 100]
      "ALR13 active series"   = ["max(grafanacloud_instance_active_series) / max(grafanacloud_org_metrics_included_series)", "gt", local.alr13_percent / 100]
    }
    error_message = "ALR13 must fire above 80% of the logs and metrics query allowances and of the active series limit."
  }

  assert {
    condition = alltrue([
      for r in grafana_rule_group.alr13.rule :
      r.data[0].datasource_uid == var.usage_datasource_uid &&
      r.labels == tomap({ alert_id = "ALR13", urgency = "ticket", component = "grafana" })
    ])
    error_message = "Every ALR13 rule must be a ticket of Grafana that reads the usage data source."
  }
}

# Verifies d012 R26, R28
run "alr13_stays_normal_with_no_series_and_notifies_a_failed_query" {
  command = plan

  assert {
    condition = alltrue([
      for r in grafana_rule_group.alr13.rule :
      r.no_data_state == "OK" && r.exec_err_state == "Error" && r.for == "0s"
    ])
    error_message = "ALR13 must stay Normal with no series, notify a failed query and fire at once."
  }
}

# Verifies d012 R6, R7, R35
run "alr13_links_its_runbook_entry_and_its_stat_of_dsh6" {
  command = plan

  # The anchor follows the runbook heading's text, as the_alerts_over_rec1_link_their_runbook_entry reads it.
  assert {
    condition = alltrue([
      for r in grafana_rule_group.alr13.rule :
      r.annotations.runbook_url == lookup({
        for h in regexall("(?m)^### ((ALR[0-9]+)\\. .+)$", file("../docs/observability-runbooks.md")) :
        h[1] => "${var.github_base_url}/blob/main/docs/observability-runbooks.md#${replace(replace(lower(h[0]), "/[^a-z0-9 _-]/", ""), " ", "-")}"
      }, "ALR13", "no runbook") &&
      r.annotations.__dashboardUid__ == "dsh6-monitoring" &&
      r.annotations.__panelId__ == tostring(one([for p in jsondecode(grafana_dashboard.monitoring.config_json).panels : p.id if p.title == "The month's use of the Free tier (ALR13)"]))
    ])
    error_message = "Every ALR13 rule must link the anchor of its runbook entry in the catalog, and DSH6's stat of the Free tier's use."
  }
}

# Verifies d012 R35
run "alr8_links_its_panel_of_dsh6" {
  command = plan

  assert {
    condition = alltrue([
      for r in concat(tolist(grafana_rule_group.alr8_capture.rule), tolist(grafana_rule_group.alr8_pipeline.rule)) :
      r.annotations.__dashboardUid__ == "dsh6-monitoring" &&
      r.annotations.__panelId__ == tostring(one([for p in jsondecode(grafana_dashboard.monitoring.config_json).panels : p.id if p.title == "Events reaching Grafana (ALR8)"]))
    ])
    error_message = "ALR8's two parts must link DSH6's Events reaching Grafana."
  }
}

run "alr12_lives_in_monitorings_folder" {
  command = plan

  override_resource {
    target          = grafana_folder.monitoring
    values          = { uid = "monitoring-folder" }
    override_during = plan
  }

  assert {
    condition     = grafana_rule_group.watchdog.folder_uid == "monitoring-folder"
    error_message = "The watchdog's rule group must be in Monitoring's folder."
  }
}

# Verifies d009 R19
run "alr12_always_holds_and_a_missing_condition_still_fires" {
  command = plan

  assert {
    condition = (
      jsondecode(one(grafana_rule_group.watchdog.rule).data[0].model).type == "math" &&
      jsondecode(one(grafana_rule_group.watchdog.rule).data[0].model).expression == "1" &&
      jsondecode(one(grafana_rule_group.watchdog.rule).data[1].model).conditions[0].evaluator.type == "gt" &&
      jsondecode(one(grafana_rule_group.watchdog.rule).data[1].model).conditions[0].evaluator.params[0] == 0 &&
      one(grafana_rule_group.watchdog.rule).condition == "B"
    )
    error_message = "ALR12's condition must always hold."
  }

  assert {
    condition = (
      one(grafana_rule_group.watchdog.rule).labels.alert_id == "ALR12" &&
      one(grafana_rule_group.watchdog.rule).labels.urgency == "page" &&
      one(grafana_rule_group.watchdog.rule).no_data_state == "Alerting" &&
      one(grafana_rule_group.watchdog.rule).for == "0s"
    )
    error_message = "ALR12 must be a page that fires at once, even with no data."
  }
}

# The metric counts the failures of recording rules too, as a rule broken on purpose
# showed (docs/sources/grafana-cloud.md, Alerting; d012 D22).
# Verifies d012 R29
run "alr22_raises_a_ticket_when_rule_evaluations_keep_failing_for_30_min" {
  command = plan

  assert {
    condition = (
      jsondecode(one(grafana_rule_group.alr22.rule).data[0].model).expr ==
      "sum(grafanacloud_grafana_instance_alerting_rule_evaluation_failures_total:rate5m)" &&
      one(grafana_rule_group.alr22.rule).data[0].datasource_uid == var.usage_datasource_uid &&
      jsondecode(one(grafana_rule_group.alr22.rule).data[1].model).conditions[0].evaluator.type == "gt" &&
      jsondecode(one(grafana_rule_group.alr22.rule).data[1].model).conditions[0].evaluator.params[0] == 0 &&
      one(grafana_rule_group.alr22.rule).condition == "B" &&
      one(grafana_rule_group.alr22.rule).for == "1800s"
    )
    error_message = "ALR22 must fire when the usage data source counts failed rule evaluations for 30 min."
  }

  assert {
    condition     = one(grafana_rule_group.alr22.rule).labels == tomap({ alert_id = "ALR22", urgency = "ticket", component = "grafana" })
    error_message = "ALR22 must be a ticket of Grafana."
  }
}

# Verifies d012 R26, R28
run "alr22_stays_normal_with_no_series_and_notifies_a_failed_query" {
  command = plan

  override_resource {
    target          = grafana_folder.monitoring
    values          = { uid = "monitoring-folder" }
    override_during = plan
  }

  assert {
    condition = (
      one(grafana_rule_group.alr22.rule).no_data_state == "OK" &&
      one(grafana_rule_group.alr22.rule).exec_err_state == "Error" &&
      grafana_rule_group.alr22.folder_uid == "monitoring-folder"
    )
    error_message = "ALR22 must stay Normal with no series, notify a failed query and live in Monitoring's folder."
  }
}

# Verifies d012 R7, R35
run "alr22_links_its_runbook_entry_and_its_panel_of_dsh6" {
  command = plan

  assert {
    condition = (
      one(grafana_rule_group.alr22.rule).annotations.runbook_url == lookup({
        for h in regexall("(?m)^### ((ALR[0-9]+)\\. .+)$", file("../docs/observability-runbooks.md")) :
        h[1] => "${var.github_base_url}/blob/main/docs/observability-runbooks.md#${replace(replace(lower(h[0]), "/[^a-z0-9 _-]/", ""), " ", "-")}"
      }, "ALR22", "no runbook") &&
      one(grafana_rule_group.alr22.rule).annotations.__dashboardUid__ == "dsh6-monitoring" &&
      one(grafana_rule_group.alr22.rule).annotations.__panelId__ == tostring(one([for p in jsondecode(grafana_dashboard.monitoring.config_json).panels : p.id if p.title == "Rule evaluation failures (ALR22)"]))
    )
    error_message = "ALR22 must link the anchor of its runbook entry in the catalog, and DSH6's Rule evaluation failures."
  }
}
