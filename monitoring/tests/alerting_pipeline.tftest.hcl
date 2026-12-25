# Tests of the alerts in pipeline.tf against a mocked provider: nothing reaches
# Grafana Cloud and no credential is needed (d009, Test plan). terraform.tfvars and
# mocks/grafana/ hold the placeholder values and mock data every test shares.
mock_provider "grafana" {
  source = "./tests/mocks/grafana"
}

# The event rules are looked up by their alert_id label; one() fails the run if a rule
# is missing or declared twice.

# ALR1 and ALR2 are each the one rule of their own group (s020 P3). REC4 has no level label,
# so each selects rule_checked by the statuses the pipeline writes at its level: fail and
# error at error, warn at warn. An event with no status has no such label, which the
# matcher reads as "", so the alert's other events pass it. The window is one interval of
# the pipeline's rules, so every sample of REC4 is seen. The statuses are those of
# rule_checked's status Literal in pipeline/src/bikesharing/core/events.py.

# Verifies d009 R7, R8, d012 R15, R16
run "alr1_counts_rec4s_failed_batches_files_and_rules_at_level_error_as_a_ticket" {
  command = plan

  assert {
    condition = (
      jsondecode(one(grafana_rule_group.alr1.rule).data[0].model).expr ==
      "sum by (system, version, rule, event) (sum_over_time(pipeline:events:count5m{event=~\"batch_failed|file_invalid|fixed_table_failed|gold_day_failed|rule_checked\", status=~\"|error|fail|given_up\"}[5m]))"
    )
    error_message = "ALR1 must count REC4's failed batches, files, fixed tables and daily updates given up, and its rules checked with status fail or error, by system, rule and event."
  }

  # One notification per event: the summary names the event the series carries.
  assert {
    condition     = one(grafana_rule_group.alr1.rule).annotations.summary == "A runtime rule failed at level error, or a batch, fixed table or daily update failed: {{ $labels.event }}"
    error_message = "ALR1's summary must name the event of the series."
  }

  assert {
    condition = (
      jsondecode(one(grafana_rule_group.alr1.rule).data[1].model).conditions[0].evaluator.type == "gt" &&
      jsondecode(one(grafana_rule_group.alr1.rule).data[1].model).conditions[0].evaluator.params[0] == 0 &&
      one(grafana_rule_group.alr1.rule).labels == tomap({ alert_id = "ALR1", urgency = "ticket", component = "pipeline" }) &&
      one(grafana_rule_group.alr1.rule).annotations.checks == "{{ $labels.rule }}" &&
      one(grafana_rule_group.alr1.rule).annotations.catalog_section == "runtime-rules"
    )
    error_message = "ALR1 must be a ticket of the pipeline that fires on any count and checks the rule taken from the series, in the runtime rules' section."
  }
}

# Verifies d009 R7, R8, d012 R15, R16
run "alr2_counts_rec4s_rules_at_level_warn_and_schema_drift_as_a_ticket" {
  command = plan

  assert {
    condition = (
      jsondecode(one(grafana_rule_group.alr2.rule).data[0].model).expr ==
      "sum by (system, version, rule) (sum_over_time(pipeline:events:count5m{event=~\"rule_checked|schema_drift_field\", status=~\"|warn\"}[5m]))"
    )
    error_message = "ALR2 must count REC4's rules checked with status warn and its schema drift, by system and rule."
  }

  assert {
    condition = (
      jsondecode(one(grafana_rule_group.alr2.rule).data[1].model).conditions[0].evaluator.type == "gt" &&
      jsondecode(one(grafana_rule_group.alr2.rule).data[1].model).conditions[0].evaluator.params[0] == 0 &&
      one(grafana_rule_group.alr2.rule).labels == tomap({ alert_id = "ALR2", urgency = "ticket", component = "pipeline" }) &&
      one(grafana_rule_group.alr2.rule).annotations.checks == "{{ $labels.rule }}" &&
      one(grafana_rule_group.alr2.rule).annotations.catalog_section == "runtime-rules"
    )
    error_message = "ALR2 must be a ticket of the pipeline that fires on any count and checks the rule taken from the series, in the runtime rules' section."
  }
}

# The statuses ALR1 and ALR2 select are those that rule_checked writes at error and at warn,
# and none is left out or in both: its status Literal in
# pipeline/src/bikesharing/core/events.py holds pass, warn, fail and error.
# Verifies d012 R16
run "alr1_and_alr2_split_the_failing_statuses_by_level" {
  command = plan

  assert {
    condition     = toset(local.alr1_rule_statuses) == toset(["fail", "error"]) && toset(local.alr2_rule_statuses) == toset(["warn"])
    error_message = "ALR1 must select the statuses fail and error, and ALR2 the status warn."
  }
}

# The daily update logs each failed attempt: ALR1 counts only the last one of the day,
# when nothing is left to fix it on its own. The statuses are those of gold_day_failed's
# status Literal in pipeline/src/bikesharing/core/events.py.
run "alr1_counts_a_failed_daily_update_once_given_up_and_not_while_retrying" {
  command = plan

  assert {
    condition = (
      can(regex("^(${regex("status=~\"([^\"]*)\"", jsondecode(one(grafana_rule_group.alr1.rule).data[0].model).expr)[0]})$", "given_up")) &&
      !can(regex("^(${regex("status=~\"([^\"]*)\"", jsondecode(one(grafana_rule_group.alr1.rule).data[0].model).expr)[0]})$", "retrying"))
    )
    error_message = "ALR1's status matcher must select given_up and not retrying."
  }
}

# The threshold rules are looked up by name; one() fails the run if a rule is missing
# or declared twice.

# ALR7's two rules share its group; one() fails the run if a rule is missing or declared
# twice. REC6 writes bytes, so the memory rule reads it in decimal MB, the unit of its
# threshold.
# Verifies d009 R14, d012 R15, R16
run "alr7_alerts_on_rec5s_run_duration_and_rec6s_peak_memory_as_tickets" {
  command = plan

  assert {
    condition = (
      jsondecode(one([for r in grafana_rule_group.alr7.rule : r if r.name == "ALR7 duration"]).data[0].model).expr ==
      "max(max_over_time(pipeline:duration_seconds:max5m{event=~\"run_finished\"}[5m]))" &&
      jsondecode(one([for r in grafana_rule_group.alr7.rule : r if r.name == "ALR7 duration"]).data[1].model).conditions[0].evaluator.params[0] == local.alr7_duration_s
    )
    error_message = "ALR7 must alert when REC5's run duration passes its threshold."
  }

  assert {
    condition = (
      jsondecode(one([for r in grafana_rule_group.alr7.rule : r if r.name == "ALR7 memory"]).data[0].model).expr ==
      "max(max_over_time(pipeline:run_peak_memory_bytes:max5m[5m])) / 1000000" &&
      jsondecode(one([for r in grafana_rule_group.alr7.rule : r if r.name == "ALR7 memory"]).data[1].model).conditions[0].evaluator.params[0] == local.alr7_memory_mb
    )
    error_message = "ALR7 must alert when REC6's run peak memory, in MB, passes its threshold."
  }

  assert {
    condition = alltrue([
      for r in grafana_rule_group.alr7.rule :
      r.labels == tomap({ alert_id = "ALR7", urgency = "ticket", component = "pipeline" }) &&
      jsondecode(r.data[1].model).conditions[0].evaluator.type == "gt"
    ])
    error_message = "ALR7 must be a ticket of the pipeline that fires above its thresholds."
  }
}

# ALR21's two peaks, the run's and the page deployment's, each its own rule in one group,
# since their sum is not the container's memory (d012 D7). Both rules write bytes and are
# read in decimal MB, the unit of the threshold.
# Verifies d012 R15, R22, R25
# Verifies d016 R31
run "alr21_alerts_on_rec6s_and_rec16s_peak_memory_near_the_request_as_tickets" {
  command = plan

  assert {
    condition     = local.alr21_memory_mb == 2792
    error_message = "ALR21's threshold must be 2,792 MB, 80% of the 3,490 MB request."
  }

  assert {
    condition = {
      for r in grafana_rule_group.alr21.rule : r.name => [
        jsondecode(r.data[0].model).expr,
        jsondecode(r.data[1].model).conditions[0].evaluator.params[0],
      ]
      } == {
      "ALR21 run"             = ["max(max_over_time(pipeline:run_peak_memory_bytes:max5m[5m])) / 1000000", local.alr21_memory_mb]
      "ALR21 page deployment" = ["max(max_over_time(pipeline:deploy_peak_memory_bytes:max5m[5m])) / 1000000", local.alr21_memory_mb]
    }
    error_message = "ALR21 must alert when REC6's run or REC16's page deployment peak memory, in MB, passes its threshold."
  }

  assert {
    condition = alltrue([
      for r in grafana_rule_group.alr21.rule :
      r.labels == tomap({ alert_id = "ALR21", urgency = "ticket", component = "pipeline" }) &&
      jsondecode(r.data[1].model).conditions[0].evaluator.type == "gt"
    ])
    error_message = "ALR21 must be a ticket of the pipeline that fires above its threshold."
  }
}

# ALR16 reads the absence of a vacuum: the tables with the vacuum task's outcome over 7 d,
# unless one was vacuumed over 50 h, so a new table is watched with no list to keep. Its
# windows exceed 1 h and a day leaves time to act, so it is evaluated every 6 h (ADR-0054,
# d012 DI32). table_vacuumed carries no task, which the matcher reads as "". The task is
# maintenance_failed's MaintenanceTask Literal in pipeline/src/bikesharing/core/events.py,
# which holds vacuum.
# Verifies d012 R15, R24, R60
run "alr16_pages_a_table_with_a_vacuum_outcome_over_7d_and_no_vacuum_over_50h" {
  command = plan

  assert {
    condition = (
      jsondecode(one(grafana_rule_group.alr16.rule).data[0].model).expr ==
      "sum by (table) (sum_over_time(pipeline:events:count5m{event=~\"maintenance_failed|table_vacuumed\", task=~\"|vacuum\"}[7d])) unless sum by (table) (sum_over_time(pipeline:events:count5m{event=\"table_vacuumed\"}[50h]))"
    )
    error_message = "ALR16 must read the tables with REC4's vacuum outcome over 7 d, unless one has a table_vacuumed over 50 h."
  }

  assert {
    condition = (
      grafana_rule_group.alr16.interval_seconds == 21600 &&
      jsondecode(one(grafana_rule_group.alr16.rule).data[1].model).conditions[0].evaluator.type == "gt" &&
      jsondecode(one(grafana_rule_group.alr16.rule).data[1].model).conditions[0].evaluator.params[0] == 0 &&
      one(grafana_rule_group.alr16.rule).labels == tomap({ alert_id = "ALR16", urgency = "page", component = "pipeline" })
    )
    error_message = "ALR16 must be a page of the pipeline, evaluated every 6 h, that fires for any table it returns."
  }
}

# Verifies d012 R26, R28
run "alr16_stays_normal_with_every_table_vacuumed_and_notifies_a_failed_query" {
  command = plan

  assert {
    condition = (
      one(grafana_rule_group.alr16.rule).no_data_state == "OK" &&
      one(grafana_rule_group.alr16.rule).exec_err_state == "Error" &&
      one(grafana_rule_group.alr16.rule).for == "0s"
    )
    error_message = "ALR16 must stay Normal with no series, notify a failed query and fire at once."
  }
}

# Verifies d012 R6, R7, R35
run "alr16_links_its_runbook_entry_and_dsh4s_vacuum_panel" {
  command = plan

  # The anchor follows the runbook heading's text, as the_alerts_over_rec1_link_their_runbook_entry reads it.
  assert {
    condition = (
      one(grafana_rule_group.alr16.rule).annotations.runbook_url == lookup({
        for h in regexall("(?m)^### ((ALR[0-9]+)\\. .+)$", file("../docs/observability-runbooks.md")) :
        h[1] => "${var.github_base_url}/blob/main/docs/observability-runbooks.md#${replace(replace(lower(h[0]), "/[^a-z0-9 _-]/", ""), " ", "-")}"
      }, "ALR16", "no runbook") &&
      one(grafana_rule_group.alr16.rule).annotations.__dashboardUid__ == jsondecode(grafana_dashboard.pipeline.config_json).uid &&
      one(grafana_rule_group.alr16.rule).annotations.__panelId__ == tostring(one([for p in jsondecode(grafana_dashboard.pipeline.config_json).panels : p.id if p.title == "Vacuum (ALR16)"]))
    )
    error_message = "ALR16 must link the anchor of its runbook entry in the catalog, and DSH4's vacuum panel."
  }
}

# ALR19 reads the runs' p90 over 24 h from REC5, against 1.2 times the baseline's p90 of
# 90 s. Its window exceeds 1 h, so it is evaluated every hour (ADR-0054).
# Verifies d012 R15, R20, R60
run "alr19_tickets_a_24h_p90_of_rec5s_run_time_above_its_threshold" {
  command = plan

  assert {
    condition     = local.alr19_duration_s == 108
    error_message = "ALR19's threshold must be 108 s, 1.2 times the baseline's p90 of 90 s."
  }

  assert {
    condition = (
      jsondecode(one(grafana_rule_group.alr19.rule).data[0].model).expr ==
      "quantile_over_time(0.9, pipeline:duration_seconds:max5m{event=~\"run_finished\"}[24h])" &&
      jsondecode(one(grafana_rule_group.alr19.rule).data[1].model).conditions[0].evaluator.type == "gt" &&
      jsondecode(one(grafana_rule_group.alr19.rule).data[1].model).conditions[0].evaluator.params[0] == local.alr19_duration_s
    )
    error_message = "ALR19 must fire when the 24 h p90 of REC5's run time passes its threshold."
  }

  assert {
    condition = (
      grafana_rule_group.alr19.interval_seconds == 3600 &&
      one(grafana_rule_group.alr19.rule).labels == tomap({ alert_id = "ALR19", urgency = "ticket", component = "pipeline" })
    )
    error_message = "ALR19 must be a ticket of the pipeline, evaluated every hour."
  }
}

# Verifies d012 R26, R28
run "alr19_stays_normal_with_no_run_and_notifies_a_failed_query" {
  command = plan

  assert {
    condition = (
      one(grafana_rule_group.alr19.rule).no_data_state == "OK" &&
      one(grafana_rule_group.alr19.rule).exec_err_state == "Error" &&
      one(grafana_rule_group.alr19.rule).for == "0s"
    )
    error_message = "ALR19 must stay Normal with no series, notify a failed query and fire at once."
  }
}

# Verifies d012 R6, R7, R35
run "alr19_links_its_runbook_entry_and_dsh4s_run_time_panel" {
  command = plan

  # The anchor follows the runbook heading's text, as the_alerts_over_rec1_link_their_runbook_entry reads it.
  assert {
    condition = (
      one(grafana_rule_group.alr19.rule).annotations.runbook_url == lookup({
        for h in regexall("(?m)^### ((ALR[0-9]+)\\. .+)$", file("../docs/observability-runbooks.md")) :
        h[1] => "${var.github_base_url}/blob/main/docs/observability-runbooks.md#${replace(replace(lower(h[0]), "/[^a-z0-9 _-]/", ""), " ", "-")}"
      }, "ALR19", "no runbook") &&
      one(grafana_rule_group.alr19.rule).annotations.__dashboardUid__ == jsondecode(grafana_dashboard.pipeline.config_json).uid &&
      one(grafana_rule_group.alr19.rule).annotations.__panelId__ == tostring(one([for p in jsondecode(grafana_dashboard.pipeline.config_json).panels : p.id if p.title == "Run time (ALR7, ALR19)"]))
    )
    error_message = "ALR19 must link the anchor of its runbook entry in the catalog, and DSH4's run time panel."
  }
}
