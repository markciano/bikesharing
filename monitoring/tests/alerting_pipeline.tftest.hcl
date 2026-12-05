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
      "sum by (system, version, rule) (sum_over_time(pipeline:events:count5m{event=~\"batch_failed|file_invalid|rule_checked\", status=~\"|error|fail\"}[5m]))"
    )
    error_message = "ALR1 must count REC4's failed batches and files and its rules checked with status fail or error, by system and rule."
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
run "alr21_alerts_on_rec6s_and_rec16s_peak_memory_near_the_request_as_tickets" {
  command = plan

  assert {
    condition     = local.alr21_memory_mb == 1718
    error_message = "ALR21's threshold must be 1,718 MB, 80% of the 2,147 MB request."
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
