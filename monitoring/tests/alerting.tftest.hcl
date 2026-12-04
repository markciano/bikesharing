# Tests of the alerting configuration against a mocked provider: nothing reaches
# Grafana Cloud and no credential is needed (d009, Test plan). terraform.tfvars and
# mocks/grafana/ hold the placeholder values and mock data every test shares.
mock_provider "grafana" {
  source = "./tests/mocks/grafana"
}

# Verifies d009 R37
run "watchdog_url_is_sensitive" {
  command = plan

  assert {
    condition     = issensitive(var.watchdog_url)
    error_message = "The watchdog's signal URL must be a sensitive variable."
  }
}

# Verifies d009 R14
run "alr7_thresholds_are_80_percent_of_the_timeout_and_the_container_memory" {
  command = plan

  assert {
    condition     = local.alr7_duration_s == jsondecode(file("../pipeline/src/bikesharing/core/run_settings.json")).timeout_s * 0.8
    error_message = "ALR7's duration threshold must be 80% of the timeout."
  }

  # Modal measures memory in MiB and the event's field is in decimal MB.
  assert {
    condition     = local.alr7_memory_mb == ceil(jsondecode(file("../pipeline/src/bikesharing/core/run_settings.json")).container_memory_mib * 1048576 / 1000000 * 0.8)
    error_message = "ALR7's memory threshold must be 80% of the container's memory, in decimal MB."
  }
}

# Verifies d009 R15
run "alr8_thresholds_are_two_cadences_for_the_pipeline_and_five_minutes_for_capture" {
  command = plan

  assert {
    condition     = local.alr8_pipeline_silent_s == jsondecode(file("../pipeline/src/bikesharing/core/run_settings.json")).cadence_min * 2 * 60
    error_message = "ALR8's pipeline threshold must be 2 cadences."
  }

  assert {
    condition     = local.alr8_capture_silent_s == 300
    error_message = "ALR8's capture threshold must be 5 minutes."
  }
}

# Verifies d009 R10
run "alr4_threshold_is_the_cadence_plus_the_time_budget" {
  command = plan

  assert {
    condition     = local.alr4_max_age_s == jsondecode(file("../pipeline/src/bikesharing/core/run_settings.json")).cadence_min * 60 + jsondecode(file("../pipeline/src/bikesharing/core/run_settings.json")).time_budget_s
    error_message = "ALR4's threshold must be the cadence plus the time budget."
  }
}

# Verifies d009 R11, R19, R21, R39
run "fixed_thresholds_hold_the_values_of_the_design" {
  command = plan

  assert {
    condition = alltrue([
      local.synthetic_check_frequency_s == 300,
      local.alr12_repeat_interval == "5m",
      local.alr13_logs_gb == 40,
      local.alr13_synthetic_executions == 80000,
      local.alr13_percent == 80,
      local.free_tier_logs_gb == 50,
      local.free_tier_synthetic_executions == 100000,
      local.mqu_billion_per_1000_series == 20,
      local.alr15_minutes_given_to_capture == 7,
    ])
    error_message = "A fixed threshold differs from the design's Thresholds table."
  }
}

# Verifies d009 R16
run "each_alert_selects_the_events_that_list_it" {
  command = plan

  assert {
    condition = alltrue([
      for id, names in local.alert_events :
      toset(names) == toset([for e in jsondecode(file("../contracts/log-events.registry.json")).events : e.event if contains(e.alerts, id)])
    ])
    error_message = "An alert's events must be exactly the registry's events that list its ID."
  }

  assert {
    condition     = local.alert_events["ALR1"] == tolist(["batch_failed", "file_invalid", "rule_checked"]) && local.alert_event_regex["ALR15"] == "feed_captured|feed_failed|index_rejected"
    error_message = "ALR1's events or ALR15's regular expression differ from the registry's."
  }
}

# Verifies d009 R34, R35
run "every_alert_reaches_irm_by_default" {
  command = plan

  assert {
    condition     = grafana_notification_policy.root.contact_point == grafana_contact_point.irm.name
    error_message = "The root policy's default contact point must be IRM."
  }

  assert {
    condition     = toset(grafana_notification_policy.root.group_by) == toset(["alert_id", "system"]) && grafana_notification_policy.root.repeat_interval == "4h"
    error_message = "The root policy must group by alert ID and system and repeat every 4 h."
  }

  assert {
    condition     = grafana_oncall_integration.alerting.type == "grafana_alerting"
    error_message = "The IRM integration must be of type grafana_alerting."
  }
}

# Verifies d009 R34
run "a_page_chain_notifies_the_owner_as_important_waits_five_minutes_and_repeats" {
  command = plan

  assert {
    condition     = grafana_oncall_escalation.page_notify.type == "notify_persons" && grafana_oncall_escalation.page_notify.important == true && grafana_oncall_escalation.page_notify.position == 0
    error_message = "A page's first step must notify the owner as important."
  }

  assert {
    condition     = grafana_oncall_escalation.page_wait.type == "wait" && grafana_oncall_escalation.page_wait.duration == 300 && grafana_oncall_escalation.page_wait.position == 1
    error_message = "A page's second step must wait 5 min."
  }

  assert {
    condition     = grafana_oncall_escalation.page_repeat.type == "repeat_escalation" && grafana_oncall_escalation.page_repeat.position == 2
    error_message = "A page's third step must repeat the chain from the beginning."
  }

  assert {
    condition     = grafana_oncall_route.page.routing_type == "jinja2" && strcontains(grafana_oncall_route.page.routing_regex, "commonLabels.urgency") && strcontains(grafana_oncall_route.page.routing_regex, "page")
    error_message = "The pages' route must match the alert's urgency label."
  }
}

# Verifies d009 R35
run "a_ticket_chain_has_no_steps" {
  command = plan

  # An id exists only after apply; a known one lets the plan compare which chain a step hangs from.
  override_resource {
    target          = grafana_oncall_escalation_chain.page
    values          = { id = "page-chain" }
    override_during = plan
  }

  override_resource {
    target          = grafana_oncall_escalation_chain.ticket
    values          = { id = "ticket-chain" }
    override_during = plan
  }

  # The chain exists and is the integration's default route; every step declared in
  # irm.tf hangs from the pages' chain, so the ticket's has none.
  assert {
    condition     = grafana_oncall_escalation_chain.ticket.name == "ticket" && grafana_oncall_escalation_chain.page.name == "page"
    error_message = "Both escalation chains must exist."
  }

  assert {
    condition = alltrue([
      for s in [
        grafana_oncall_escalation.page_notify,
        grafana_oncall_escalation.page_wait,
        grafana_oncall_escalation.page_repeat,
      ] : s.escalation_chain_id == "page-chain"
    ])
    error_message = "Every escalation step must belong to the pages' chain."
  }
}

# Verifies d009 R44
run "the_pages_policy_is_active_from_08_to_23_madrid_time_and_no_other_has_an_interval" {
  command = plan

  assert {
    condition = (
      grafana_mute_timing.pages_active.intervals[0].times[0].start == "08:00" &&
      grafana_mute_timing.pages_active.intervals[0].times[0].end == "23:00" &&
      grafana_mute_timing.pages_active.intervals[0].location == "Europe/Madrid"
    )
    error_message = "The pages' interval must be 08:00 to 23:00, Europe/Madrid."
  }

  assert {
    condition = (
      toset(grafana_notification_policy.root.policy[1].active_timings) == toset([grafana_mute_timing.pages_active.name]) &&
      length(coalesce(grafana_notification_policy.root.policy[0].active_timings, [])) == 0
    )
    error_message = "Only the pages' policy has an active time interval."
  }
}

# Verifies d009 R19
run "alr12_goes_to_the_watchdog_every_five_minutes_first_and_nothing_else_reaches_it" {
  command = plan

  assert {
    condition = (
      grafana_notification_policy.root.policy[0].contact_point == grafana_contact_point.watchdog.name &&
      grafana_notification_policy.root.policy[0].repeat_interval == local.alr12_repeat_interval &&
      grafana_notification_policy.root.policy[0].continue == false &&
      one(grafana_notification_policy.root.policy[0].matcher).value == "ALR12"
    )
    error_message = "ALR12's policy must be the first, match its ID, repeat every 5 min and not continue."
  }

  assert {
    condition = (
      one(grafana_notification_policy.root.policy[1].matcher).value == "page" &&
      grafana_notification_policy.root.policy[1].contact_point == grafana_contact_point.irm.name &&
      length(grafana_notification_policy.root.policy) == 2
    )
    error_message = "The pages' policy must go to IRM and no other policy may exist."
  }

  assert {
    condition     = one(grafana_contact_point.watchdog.webhook).url == var.watchdog_url
    error_message = "The watchdog's contact point must use the sensitive URL variable."
  }
}

# Verifies d009 R23, R24
run "the_template_shows_the_ids_and_links_the_catalogs_and_the_events" {
  command = plan

  assert {
    condition = alltrue([
      strcontains(grafana_message_template.notification.template, ".Labels.alert_id"),
      strcontains(grafana_message_template.notification.template, ".Annotations.checks"),
      strcontains(grafana_message_template.notification.template, "docs/data-quality.md"),
      strcontains(grafana_message_template.notification.template, "docs/observability.md"),
      strcontains(grafana_message_template.notification.template, "/explore?left="),
      strcontains(grafana_message_template.notification.template, var.github_base_url),
    ])
    error_message = "The template must show the alert ID and checked IDs, and link the catalogs and Explore."
  }
}

# Verifies d012 R7
run "the_template_links_this_alert_to_its_runbook_url" {
  command = plan

  assert {
    condition     = strcontains(grafana_message_template.notification.template, "\n  → this alert: {{ with .Annotations.runbook_url }}{{ . }}{{ else }}")
    error_message = "The alert's link must target its runbook_url annotation."
  }
}

# Verifies d012 R32
run "the_template_links_the_catalogs_alerts_when_there_is_no_runbook_url" {
  command = plan

  assert {
    condition     = strcontains(grafana_message_template.notification.template, "{{ else }}${var.github_base_url}/blob/main/docs/observability.md#alerts{{ end }}\n")
    error_message = "An alert with no runbook_url must keep its link to the catalog's Alerts."
  }
}

# Verifies d009 R38
run "the_template_reads_no_event_body_or_value" {
  command = plan

  assert {
    condition     = length(regexall("\\.(Values|ValueString|Body|SilenceURL|GeneratorURL)", grafana_message_template.notification.template)) == 0
    error_message = "The template may read only an alert's labels and annotations, and its own state and times."
  }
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

# Verifies d012 R15
run "the_alerts_over_the_pipelines_series_read_the_metrics_data_source_never_loki" {
  command = plan

  assert {
    condition = alltrue([
      for r in concat([one(grafana_rule_group.alr1.rule), one(grafana_rule_group.alr2.rule), one(grafana_rule_group.alr3.rule)], tolist(grafana_rule_group.alr7.rule), tolist(grafana_rule_group.alr21.rule)) :
      r.data[0].datasource_uid == var.prometheus_datasource_uid &&
      strcontains(jsondecode(r.data[0].model).expr, "pipeline:") &&
      !strcontains(jsondecode(r.data[0].model).expr, "{service_name=") &&
      alltrue([for d in r.data : d.datasource_uid != var.loki_datasource_uid])
    ])
    error_message = "ALR1, ALR2, ALR3, ALR7 and ALR21 must read the pipeline's series in the metrics data source, and no query of theirs Loki."
  }
}

# Verifies d012 R26, R28
run "the_alerts_over_the_pipelines_series_stay_normal_with_no_series_and_notify_a_failed_query" {
  command = plan

  assert {
    condition = alltrue([
      for r in concat([one(grafana_rule_group.alr1.rule), one(grafana_rule_group.alr2.rule), one(grafana_rule_group.alr3.rule)], tolist(grafana_rule_group.alr7.rule), tolist(grafana_rule_group.alr21.rule)) :
      r.no_data_state == "OK" && r.exec_err_state == "Error" && r.condition == "B" && r.for == "0s" &&
      r.data[0].relative_time_range[0].from == local.pipeline_rule_interval_s
    ])
    error_message = "ALR1, ALR2, ALR3, ALR7 and ALR21 must stay Normal with no series, notify a failed query, fire at once and read one interval of the pipeline's rules."
  }
}

# Verifies d012 R7
run "the_alerts_over_the_pipelines_series_link_their_runbook_entry" {
  command = plan

  assert {
    condition = alltrue([
      for r in concat([one(grafana_rule_group.alr1.rule), one(grafana_rule_group.alr2.rule), one(grafana_rule_group.alr3.rule)], tolist(grafana_rule_group.alr7.rule), tolist(grafana_rule_group.alr21.rule)) :
      r.annotations.runbook_url == lookup({
        for h in regexall("(?m)^#### ((ALR[0-9]+)\\. .+)$", file("../docs/observability.md")) :
        h[1] => "${var.github_base_url}/blob/main/docs/observability.md#${replace(replace(lower(h[0]), "/[^a-z0-9 _-]/", ""), " ", "-")}"
      }, r.labels.alert_id, "no runbook")
    ])
    error_message = "ALR1, ALR2, ALR3, ALR7 and ALR21 must link the anchor of their runbook entry in the catalog."
  }
}

# Verifies d012 R35
run "the_alerts_over_the_pipelines_series_link_their_panel" {
  command = plan

  assert {
    condition = alltrue(concat(
      [
        for r in [one(grafana_rule_group.alr1.rule), one(grafana_rule_group.alr2.rule)] :
        r.annotations.__dashboardUid__ == "dsh4-pipeline" &&
        r.annotations.__panelId__ == tostring(one([for p in jsondecode(grafana_dashboard.pipeline.config_json).panels : p.id if p.title == "Failing rules and batches (ALR1, ALR2)"]))
      ],
      [
        for r in grafana_rule_group.alr7.rule :
        r.annotations.__dashboardUid__ == "dsh4-pipeline" &&
        r.annotations.__panelId__ == tostring(one([for p in jsondecode(grafana_dashboard.pipeline.config_json).panels : p.id if p.title == "Run time (ALR7, ALR19)"]))
      ],
      [
        for r in grafana_rule_group.alr21.rule :
        r.annotations.__dashboardUid__ == "dsh4-pipeline" &&
        r.annotations.__panelId__ == tostring(one([for p in jsondecode(grafana_dashboard.pipeline.config_json).panels : p.id if p.title == "Peak memory (ALR21)"]))
      ],
    ))
    error_message = "ALR1 and ALR2 must link DSH4's Failing rules and batches, ALR7 its Run time and ALR21 its Peak memory."
  }
}

# Verifies d012 R32
run "the_alerts_over_the_pipelines_series_link_the_events_they_count" {
  command = plan

  # The link is the rule's selector, the registry's events that list the alert and the
  # alert's own filters, in LogQL; the alert never runs it. A rule of ALR21 links only the
  # events of the series it reads.
  assert {
    condition = (
      one(grafana_rule_group.alr1.rule).annotations.events_query == "{service_name=\"pipeline\"} | event=~\"batch_failed|file_invalid|rule_checked\" | status=~\"|error|fail\"" &&
      one(grafana_rule_group.alr2.rule).annotations.events_query == "{service_name=\"pipeline\"} | event=~\"rule_checked|schema_drift_field\" | status=~\"|warn\"" &&
      one(grafana_rule_group.alr3.rule).annotations.events_query == "{service_name=\"pipeline\"} | event=~\"page_deploy_failed\"" &&
      alltrue([for r in grafana_rule_group.alr7.rule : r.annotations.events_query == "{service_name=\"pipeline\"} | event=~\"run_finished\""]) &&
      { for r in grafana_rule_group.alr21.rule : r.name => r.annotations.events_query } == {
        "ALR21 run"             = "{service_name=\"pipeline\"} | event=~\"run_finished\""
        "ALR21 page deployment" = "{service_name=\"pipeline\"} | event=~\"page_deployed\""
      }
    )
    error_message = "ALR1, ALR2, ALR3, ALR7 and ALR21 must link the events they count, from their rule's selector."
  }
}

# Verifies d009 R41
run "alr1_alr2_and_alr3_group_by_system_and_name_none" {
  command = plan

  assert {
    condition = alltrue([
      for r in [one(grafana_rule_group.alr1.rule), one(grafana_rule_group.alr2.rule), one(grafana_rule_group.alr3.rule)] :
      length(regexall("by \\(system[,)]", jsondecode(r.data[0].model).expr)) > 0 &&
      length(regexall("(?i)ambici|bicing", join("", [for d in r.data : d.model]))) == 0
    ])
    error_message = "ALR1, ALR2 and ALR3 must group by system and name no system."
  }
}

# ALR3 is the one rule of its own group in Web's folder (s020 P3).
# Verifies d009 R9, R23, d012 R15, R16
run "alr3_counts_rec4s_failed_page_deployments_as_a_ticket_in_webs_folder" {
  command = plan

  # A folder's uid exists only after apply; a known one lets the plan compare it.
  override_resource {
    target          = grafana_folder.bikesharing
    values          = { uid = "bikesharing-folder" }
    override_during = plan
  }

  override_resource {
    target          = grafana_folder.web
    values          = { uid = "web-folder" }
    override_during = plan
  }

  assert {
    condition = (
      jsondecode(one(grafana_rule_group.alr3.rule).data[0].model).expr ==
      "sum by (system, version) (sum_over_time(pipeline:events:count5m{event=~\"page_deploy_failed\"}[5m]))"
    )
    error_message = "ALR3 must count REC4's failed page deployments over one interval of the pipeline's rules."
  }

  assert {
    condition = (
      jsondecode(one(grafana_rule_group.alr3.rule).data[1].model).type == "threshold" &&
      jsondecode(one(grafana_rule_group.alr3.rule).data[1].model).expression == "A" &&
      jsondecode(one(grafana_rule_group.alr3.rule).data[1].model).conditions[0].evaluator.type == "gt" &&
      jsondecode(one(grafana_rule_group.alr3.rule).data[1].model).conditions[0].evaluator.params[0] == 0 &&
      one(grafana_rule_group.alr3.rule).labels == tomap({ alert_id = "ALR3", urgency = "ticket", component = "pipeline" }) &&
      startswith(one(grafana_rule_group.alr3.rule).name, "ALR3") &&
      length(one(grafana_rule_group.alr3.rule).annotations.summary) > 0 &&
      grafana_rule_group.alr3.folder_uid == grafana_folder.web.uid &&
      grafana_folder.web.parent_folder_uid == grafana_folder.bikesharing.uid
    )
    error_message = "ALR3 must be a ticket of the pipeline with a summary, fire on one failed deployment and live in Web's folder."
  }
}

# Verifies d012 R35
run "alr3_and_alr4_link_their_panel_of_dsh5" {
  command = plan

  assert {
    condition = (
      one(grafana_rule_group.alr3.rule).annotations.__dashboardUid__ == "dsh5-web" &&
      one(grafana_rule_group.alr3.rule).annotations.__panelId__ == tostring(one([for p in jsondecode(grafana_dashboard.web.config_json).panels : p.id if p.title == "Deployments (ALR3)"])) &&
      one(grafana_rule_group.alr4.rule).annotations.__dashboardUid__ == "dsh5-web" &&
      one(grafana_rule_group.alr4.rule).annotations.__panelId__ == tostring(one([for p in jsondecode(grafana_dashboard.web.config_json).panels : p.id if p.title == "Published file read and fresh (ALR4)"]))
    )
    error_message = "ALR3 must link DSH5's Deployments and ALR4 its Published file read and fresh."
  }
}

# The alerts over REC1 are each the one rule of their own group (s020 P3); one() fails
# the run if a group holds none or several. Each counts REC1's samples over the window the
# event rules read today, so an event fires them for as long as before.

# Verifies d009 R17, d012 R15, R16
run "alr10_counts_rec1s_index_refreshes_with_unknown_feeds_as_a_ticket" {
  command = plan

  # Capture's sender writes an array field as its JSON text, so no unknown feed is "[]".
  assert {
    condition = (
      jsondecode(one(grafana_rule_group.alr10.rule).data[0].model).expr ==
      "sum by (system, version) (sum_over_time(capture:events:count1m{event=~\"index_refreshed\", unknown_feeds!=\"\", unknown_feeds!=\"[]\"}[5m]))"
    )
    error_message = "ALR10 must count REC1's index refreshes whose unknown_feeds is not empty."
  }

  assert {
    condition = (
      jsondecode(one(grafana_rule_group.alr10.rule).data[1].model).conditions[0].evaluator.type == "gt" &&
      jsondecode(one(grafana_rule_group.alr10.rule).data[1].model).conditions[0].evaluator.params[0] == 0 &&
      one(grafana_rule_group.alr10.rule).labels == tomap({ alert_id = "ALR10", urgency = "ticket", component = "capture" })
    )
    error_message = "ALR10 must be a ticket of capture that fires on any count."
  }
}

# Verifies d009 R18, d012 R15, R16
run "alr11_counts_rec1s_missed_minute_causes_outside_d9s_table_as_a_ticket" {
  command = plan

  # A failure with no error_type has no such label, which the matcher reads as "", so it
  # fires too: the fail-safe default of d009 D9.
  assert {
    condition = (
      jsondecode(one(grafana_rule_group.alr11.rule).data[0].model).expr ==
      "sum by (system, version, feed, error_type) (sum_over_time(capture:events:count1m{event=~\"feed_failed|index_rejected\", error_type!~\"http|timeout|write\"}[5m]))"
    )
    error_message = "ALR11 must count REC1's failures whose error_type is none of D9's causes."
  }

  assert {
    condition = (
      jsondecode(one(grafana_rule_group.alr11.rule).data[1].model).conditions[0].evaluator.type == "gt" &&
      jsondecode(one(grafana_rule_group.alr11.rule).data[1].model).conditions[0].evaluator.params[0] == 0 &&
      one(grafana_rule_group.alr11.rule).labels == tomap({ alert_id = "ALR11", urgency = "ticket", component = "capture" }) &&
      one(grafana_rule_group.alr11.rule).annotations.checks == "DQM11" &&
      one(grafana_rule_group.alr11.rule).annotations.catalog_section == "quality-indicators"
    )
    error_message = "ALR11 must be a ticket of capture that fires on any count and checks DQM11, in the quality indicators' section."
  }
}

# Verifies d009 R39, d012 R15, R16
run "alr15_adds_rec1s_passes_with_no_event_to_the_failures_given_to_capture_over_seven_days" {
  command = plan

  # The passes are the largest count of a system's feeds; the passes with no event are
  # counted for the dynamic feeds only, since a static feed is fetched less often. REC1 has
  # no level label, so the failures are the registry's events of level error that list ALR15.
  assert {
    condition = (
      jsondecode(one(grafana_rule_group.alr15.rule).data[0].model).expr ==
      "((max by (system) (sum by (system, feed) (sum_over_time(capture:events:count1m{event=~\"feed_captured|feed_failed|index_rejected\"}[7d]))) - on (system) group_right () (sum by (system, feed) (sum_over_time(capture:events:count1m{event=~\"feed_captured|feed_failed|index_rejected\", feed=~\"free_bike_status|station_status\"}[7d])))) + on (system, feed) (sum by (system, feed) (sum_over_time(capture:events:count1m{event=~\"feed_failed|index_rejected\", error_type!~\"http|timeout\"}[7d])))) or (max by (system) (sum by (system, feed) (sum_over_time(capture:events:count1m{event=~\"feed_captured|feed_failed|index_rejected\"}[7d]))) - on (system) group_right () (sum by (system, feed) (sum_over_time(capture:events:count1m{event=~\"feed_captured|feed_failed|index_rejected\", feed=~\"free_bike_status|station_status\"}[7d]))))"
    )
    error_message = "ALR15 must add a feed's failures the provider is not given to its passes with no event, over REC1."
  }

  assert {
    condition = (
      jsondecode(one(grafana_rule_group.alr15.rule).data[1].model).conditions[0].evaluator.type == "gt" &&
      jsondecode(one(grafana_rule_group.alr15.rule).data[1].model).conditions[0].evaluator.params[0] == local.alr15_minutes_given_to_capture &&
      one(grafana_rule_group.alr15.rule).labels == tomap({ alert_id = "ALR15", urgency = "ticket", component = "capture" }) &&
      one(grafana_rule_group.alr15.rule).annotations.checks == "DQM11"
    )
    error_message = "ALR15 must be a ticket of capture that fires over the minutes given to capture of 7 days and checks DQM11."
  }

  # The panel draws the alert's own expression, with the dashboard's system variable.
  assert {
    condition = (
      replace(local.alr15_expr.panel, ", system=~\"$system\"", "") == local.alr15_expr.alert &&
      jsondecode(one(grafana_rule_group.alr15.rule).data[0].model).expr == local.alr15_expr.alert
    )
    error_message = "ALR15 and its panel must share one expression."
  }
}

# D5 resumes ALR15 as it rebuilds it; ALR6 resumes in slice 7.
# Verifies d012 R15
run "alr15_is_resumed_and_only_alr6_stays_paused" {
  command = plan

  assert {
    condition     = !coalesce(one(grafana_rule_group.alr15.rule).is_paused, false) && local.paused_alerts == ["ALR6"]
    error_message = "ALR15 must be evaluated, and only ALR6 stay paused until slice 7."
  }
}

# Verifies d012 R15
run "the_alerts_over_rec1_read_the_metrics_data_source_never_loki" {
  command = plan

  assert {
    condition = alltrue([
      for r in [one(grafana_rule_group.alr10.rule), one(grafana_rule_group.alr11.rule), one(grafana_rule_group.alr15.rule)] :
      r.data[0].datasource_uid == var.prometheus_datasource_uid &&
      strcontains(jsondecode(r.data[0].model).expr, "capture:events:count1m{") &&
      !strcontains(jsondecode(r.data[0].model).expr, "{service_name=") &&
      alltrue([for d in r.data : d.datasource_uid != var.loki_datasource_uid])
    ])
    error_message = "ALR10, ALR11 and ALR15 must read REC1 in the metrics data source, and no query of theirs Loki."
  }
}

# Verifies d012 R26, R28
run "the_alerts_over_rec1_stay_normal_with_no_series_and_notify_a_failed_query" {
  command = plan

  assert {
    condition = alltrue([
      for r in [one(grafana_rule_group.alr10.rule), one(grafana_rule_group.alr11.rule), one(grafana_rule_group.alr15.rule)] :
      r.no_data_state == "OK" && r.exec_err_state == "Error" && r.condition == "B" && r.for == "0s"
    ])
    error_message = "ALR10, ALR11 and ALR15 must stay Normal with no series, notify a failed query and fire at once."
  }
}

# Verifies d012 R7
run "the_alerts_over_rec1_link_their_runbook_entry" {
  command = plan

  # Each runbook is a catalog heading `#### ALRn. <Summary>`; its anchor is the heading's
  # text in lower case, with GitHub's rule: punctuation dropped, spaces as hyphens.
  assert {
    condition = alltrue([
      for r in [one(grafana_rule_group.alr10.rule), one(grafana_rule_group.alr11.rule), one(grafana_rule_group.alr15.rule)] :
      r.annotations.runbook_url == lookup({
        for h in regexall("(?m)^#### ((ALR[0-9]+)\\. .+)$", file("../docs/observability.md")) :
        h[1] => "${var.github_base_url}/blob/main/docs/observability.md#${replace(replace(lower(h[0]), "/[^a-z0-9 _-]/", ""), " ", "-")}"
      }, r.labels.alert_id, "no runbook")
    ])
    error_message = "ALR10, ALR11 and ALR15 must link the anchor of their runbook entry in the catalog."
  }
}

# Verifies d012 R35
run "the_alerts_over_rec1_link_their_panel" {
  command = plan

  assert {
    condition = (
      one(grafana_rule_group.alr10.rule).annotations.__dashboardUid__ == "dsh1-source" &&
      one(grafana_rule_group.alr10.rule).annotations.__panelId__ == tostring(one([for p in jsondecode(grafana_dashboard.source.config_json).panels : p.id if p.title == "Unknown feeds (ALR10)"])) &&
      one(grafana_rule_group.alr11.rule).annotations.__dashboardUid__ == "dsh2-capture" &&
      one(grafana_rule_group.alr11.rule).annotations.__panelId__ == tostring(one([for p in jsondecode(grafana_dashboard.capture.config_json).panels : p.id if p.title == "New causes of a missed minute (ALR11)"])) &&
      one(grafana_rule_group.alr15.rule).annotations.__dashboardUid__ == "dsh2-capture" &&
      one(grafana_rule_group.alr15.rule).annotations.__panelId__ == tostring(one([for p in jsondecode(grafana_dashboard.capture.config_json).panels : p.id if p.title == "Capture's minutes over 7 days (ALR15)"]))
    )
    error_message = "ALR10, ALR11 and ALR15 must link the panel that shows their state."
  }
}

# Verifies d012 R32
run "the_alerts_over_rec1_link_the_events_they_count" {
  command = plan

  # The link is REC1's selector, the registry's events that list the alert and the
  # alert's own filters, in LogQL; the alert never runs it.
  assert {
    condition = (
      one(grafana_rule_group.alr10.rule).annotations.events_query == "{service_name=\"capture\"} | event=~\"index_refreshed\" | unknown_feeds!=\"\" | unknown_feeds!=\"[]\"" &&
      one(grafana_rule_group.alr11.rule).annotations.events_query == "{service_name=\"capture\"} | event=~\"feed_failed|index_rejected\" | error_type!~\"http|timeout|write\"" &&
      one(grafana_rule_group.alr15.rule).annotations.events_query == "{service_name=\"capture\"} | event=~\"feed_captured|feed_failed|index_rejected\"" &&
      alltrue([
        for r in [one(grafana_rule_group.alr10.rule), one(grafana_rule_group.alr11.rule), one(grafana_rule_group.alr15.rule)] :
        startswith(r.annotations.events_query, local.recording_rules["REC1"].selector)
      ])
    )
    error_message = "ALR10, ALR11 and ALR15 must link the events they count, from REC1's selector."
  }
}

# Verifies d009 R41
run "the_alerts_over_rec1_group_by_system_and_name_none" {
  command = plan

  assert {
    condition = alltrue([
      for r in [one(grafana_rule_group.alr10.rule), one(grafana_rule_group.alr11.rule), one(grafana_rule_group.alr15.rule)] :
      length(regexall("by \\(system[,)]", jsondecode(r.data[0].model).expr)) > 0 &&
      length(regexall("(?i)ambici|bicing", join("", [for d in r.data : d.model]))) == 0
    ])
    error_message = "ALR10, ALR11 and ALR15 must group by system and name no system."
  }
}

# ALR17's three measures are rules of one group, keyed by name. Each reads capture's
# invocations over the last day through Infinity's backend parser as a table with no time
# column, one row with no dimension, so the day's own p50 and sums; Cloudflare gives CPU
# time in microseconds, so the CPU rule reads it in ms, the unit of its threshold. A row
# with no invocation is dropped, so the rule has no series rather than a division by zero.
# Verifies d012 R15, R18
run "alr17_alerts_on_captures_cut_off_invocations_cpu_time_and_subrequests_over_a_day_as_tickets" {
  command = plan

  assert {
    condition     = local.alr17_cpu_time_ms == 8 && local.alr17_subrequests == 40
    error_message = "ALR17's thresholds must be 8 ms and 40 subrequests, 80% of the Free plan's limits."
  }

  assert {
    condition = {
      for r in grafana_rule_group.alr17.rule : r.name => [
        jsondecode(r.data[0].model).root_selector,
        jsondecode(r.data[1].model).conditions[0].evaluator.params[0],
      ]
      } == {
      "ALR17 cut-off invocations" = ["([data.viewer.accounts.workersInvocationsAdaptive[sum.requests > 0].{\"invocations\": sum.requests}])", 0]
      "ALR17 CPU time"            = ["([data.viewer.accounts.workersInvocationsAdaptive[sum.requests > 0].{\"p50\": quantiles.cpuTimeP50 / 1000}])", local.alr17_cpu_time_ms]
      "ALR17 subrequests"         = ["([data.viewer.accounts.workersInvocationsAdaptive[sum.requests > 0].{\"subrequests\": sum.subrequests / sum.requests}])", local.alr17_subrequests]
    }
    error_message = "ALR17 must fire on any cut-off invocation, a day's CPU time p50 in ms above its threshold, or a day's mean subrequests per invocation above its threshold."
  }

  # Only the cut-off rule filters on the status Cloudflare gives an invocation cut off for
  # CPU (DI19); no query groups by a dimension, so each returns the whole day as one row.
  assert {
    condition = {
      for r in grafana_rule_group.alr17.rule : r.name => [
        strcontains(jsondecode(r.data[0].model).url_options.body_graphql_query, "status: \"exceededCpu\""),
        strcontains(jsondecode(r.data[0].model).url_options.body_graphql_query, "dimensions"),
      ]
      } == {
      "ALR17 cut-off invocations" = [true, false]
      "ALR17 CPU time"            = [false, false]
      "ALR17 subrequests"         = [false, false]
    }
    error_message = "Only ALR17's cut-off rule must filter on exceededCpu, and no rule group by a dimension."
  }

  assert {
    condition = alltrue([
      for r in grafana_rule_group.alr17.rule :
      r.data[0].datasource_uid == "cloudflare-analytics" &&
      r.data[0].relative_time_range[0].from == 86400 &&
      r.data[0].relative_time_range[0].to == 0 &&
      jsondecode(r.data[0].model).parser == "backend" &&
      jsondecode(r.data[0].model).format == "table" &&
      jsondecode(r.data[0].model).url_options.method == "POST" &&
      strcontains(jsondecode(r.data[0].model).url_options.body_graphql_query, "scriptName: \"bikesharing-capture\"") &&
      strcontains(jsondecode(r.data[0].model).url_options.body_graphql_query, "datetime_geq: \"$${__from:date:iso}\", datetime_lt: \"$${__to:date:iso}\"") &&
      jsondecode(r.data[1].model).conditions[0].evaluator.type == "gt" &&
      r.labels == tomap({ alert_id = "ALR17", urgency = "ticket", component = "capture" })
    ])
    error_message = "ALR17 must be a ticket of capture that reads capture's script over the last 24 h through Infinity and fires above its thresholds."
  }
}

# Verifies d012 R26, R28
run "alr17_stays_normal_with_no_invocation_and_notifies_a_failed_query" {
  command = plan

  assert {
    condition = alltrue([
      for r in grafana_rule_group.alr17.rule :
      r.no_data_state == "OK" && r.exec_err_state == "Error" && r.for == "0s"
    ])
    error_message = "ALR17 must stay Normal with no series, notify a failed query and fire at once."
  }
}

# Each rule links the panel that draws its measure; those with a threshold draw it as a line.
# Verifies d012 R6, R7, R35
run "alr17_links_its_runbook_entry_and_the_panel_of_each_measure" {
  command = plan

  # The anchor follows the runbook heading's text, as the_alerts_over_rec1_link_their_runbook_entry reads it.
  assert {
    condition = alltrue([
      for r in grafana_rule_group.alr17.rule :
      r.annotations.runbook_url == lookup({
        for h in regexall("(?m)^#### ((ALR[0-9]+)\\. .+)$", file("../docs/observability.md")) :
        h[1] => "${var.github_base_url}/blob/main/docs/observability.md#${replace(replace(lower(h[0]), "/[^a-z0-9 _-]/", ""), " ", "-")}"
      }, r.labels.alert_id, "no runbook") &&
      r.annotations.__dashboardUid__ == "dsh2-capture"
    ])
    error_message = "ALR17 must link the anchor of its runbook entry in the catalog, and DSH2."
  }

  assert {
    condition = {
      for r in grafana_rule_group.alr17.rule : r.name => r.annotations.__panelId__
      } == {
      for name, title in {
        "ALR17 cut-off invocations" = "Cut-off invocations"
        "ALR17 CPU time"            = "CPU time (ALR17)"
        "ALR17 subrequests"         = "Subrequests"
      } : name => tostring(one([for p in jsondecode(grafana_dashboard.capture.config_json).panels : p.id if p.title == title]))
    }
    error_message = "Each of ALR17's rules must link the DSH2 panel that draws its measure."
  }

  assert {
    condition = {
      for p in jsondecode(grafana_dashboard.capture.config_json).panels : p.title => [
        p.fieldConfig.defaults.custom.thresholdsStyle.mode,
        p.fieldConfig.defaults.thresholds.steps[1],
      ] if contains(["CPU time (ALR17)", "Subrequests"], p.title)
      } == {
      "CPU time (ALR17)" = [local.threshold_style.mode, { color = local.threshold_colours.ticket, value = local.alr17_cpu_time_ms }]
      "Subrequests"      = [local.threshold_style.mode, { color = local.threshold_colours.ticket, value = local.alr17_subrequests }]
    }
    error_message = "DSH2's CPU time and Subrequests panels must draw ALR17's thresholds as lines."
  }
}

# ALR18's three measures are rules of one group, keyed by name. Each reads R2's use over the
# last 30 days through Infinity's backend parser as a table with no time column, one row:
# storage as its mean over the hours in GB-month, guarded so that no hour gives no series;
# the operations of a class summed over the account's buckets.
# Verifies d012 R15, R19
run "alr18_alerts_when_r2s_use_over_30_days_exceeds_its_monthly_free_tier_as_tickets" {
  command = plan

  assert {
    condition = local.r2_free_tier == {
      storage_gb_month   = 10
      class_a_operations = 1000000
      class_b_operations = 10000000
    }
    error_message = "R2's monthly free tier must be 10 GB-month, 1M Class A and 10M Class B operations."
  }

  assert {
    condition = {
      for r in grafana_rule_group.alr18.rule : r.name => [
        jsondecode(r.data[0].model).root_selector,
        jsondecode(r.data[1].model).conditions[0].evaluator.params[0],
      ]
      } == {
      "ALR18 storage"            = ["($count($distinct(data.viewer.accounts.r2StorageAdaptiveGroups.dimensions.datetimeHour)) = 0 ? [] : [{\"storage\": $sum(data.viewer.accounts.r2StorageAdaptiveGroups.(max.payloadSize + max.metadataSize)) / $count($distinct(data.viewer.accounts.r2StorageAdaptiveGroups.dimensions.datetimeHour)) / 1000000000}])", 10]
      "ALR18 Class A operations" = ["([{\"operations\": $sum(data.viewer.accounts.r2OperationsAdaptiveGroups.sum.requests)}])", 1000000]
      "ALR18 Class B operations" = ["([{\"operations\": $sum(data.viewer.accounts.r2OperationsAdaptiveGroups.sum.requests)}])", 10000000]
    }
    error_message = "ALR18 must fire when the 30 days' mean storage in GB-month, or a class's summed operations, exceed R2's monthly free tier."
  }

  # Each rule reads its DSH3 stat's query: storage by hour and bucket, and each class's
  # operations with no dimension, Class B by its listed types and Class A as every other but the free ones (DI20).
  assert {
    condition = {
      for r in grafana_rule_group.alr18.rule : r.name => jsondecode(r.data[0].model).url_options.body_graphql_query
      } == {
      "ALR18 storage"            = local.r2_queries.storage
      "ALR18 Class A operations" = local.r2_queries.operations_by_class["A"]
      "ALR18 Class B operations" = local.r2_queries.operations_by_class["B"]
    }
    error_message = "ALR18's rules must read R2's storage and each class's operations."
  }

  assert {
    condition = alltrue([
      for r in grafana_rule_group.alr18.rule :
      r.data[0].datasource_uid == "cloudflare-analytics" &&
      r.data[0].relative_time_range[0].from == 2592000 &&
      r.data[0].relative_time_range[0].to == 0 &&
      jsondecode(r.data[0].model).parser == "backend" &&
      jsondecode(r.data[0].model).format == "table" &&
      jsondecode(r.data[0].model).url_options.method == "POST" &&
      strcontains(jsondecode(r.data[0].model).url_options.body_graphql_query, "datetime_geq: \"$${__from:date:iso}\", datetime_lt: \"$${__to:date:iso}\"") &&
      jsondecode(r.data[1].model).conditions[0].evaluator.type == "gt" &&
      r.labels == tomap({ alert_id = "ALR18", urgency = "ticket", component = "storage" })
    ])
    error_message = "ALR18 must be a ticket of storage that reads R2 over now-30d to now through Infinity and fires above the free tier."
  }
}

# Verifies d012 R26, R28
run "alr18_stays_normal_with_no_use_and_notifies_a_failed_query" {
  command = plan

  assert {
    condition = alltrue([
      for r in grafana_rule_group.alr18.rule :
      r.no_data_state == "OK" && r.exec_err_state == "Error" && r.for == "0s"
    ])
    error_message = "ALR18 must stay Normal with no series, notify a failed query and fire at once."
  }
}

# Verifies d012 R6, R7, R35
run "alr18_links_its_runbook_entry_and_the_stat_of_each_measure" {
  command = plan

  # The anchor follows the runbook heading's text, as the_alerts_over_rec1_link_their_runbook_entry reads it.
  assert {
    condition = alltrue([
      for r in grafana_rule_group.alr18.rule :
      r.annotations.runbook_url == lookup({
        for h in regexall("(?m)^#### ((ALR[0-9]+)\\. .+)$", file("../docs/observability.md")) :
        h[1] => "${var.github_base_url}/blob/main/docs/observability.md#${replace(replace(lower(h[0]), "/[^a-z0-9 _-]/", ""), " ", "-")}"
      }, r.labels.alert_id, "no runbook") &&
      r.annotations.__dashboardUid__ == "dsh3-storage"
    ])
    error_message = "ALR18 must link the anchor of its runbook entry in the catalog, and DSH3."
  }

  assert {
    condition = {
      for r in grafana_rule_group.alr18.rule : r.name => r.annotations.__panelId__
      } == {
      for name, title in {
        "ALR18 storage"            = "Storage over 30 days (ALR18)"
        "ALR18 Class A operations" = "Class A operations over 30 days (ALR18)"
        "ALR18 Class B operations" = "Class B operations over 30 days (ALR18)"
      } : name => tostring(one([for p in jsondecode(grafana_dashboard.storage.config_json).panels : p.id if p.title == title]))
    }
    error_message = "Each of ALR18's rules must link the DSH3 stat that shows its measure."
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
        for h in regexall("(?m)^#### ((ALR[0-9]+)\\. .+)$", file("../docs/observability.md")) :
        h[1] => "${var.github_base_url}/blob/main/docs/observability.md#${replace(replace(lower(h[0]), "/[^a-z0-9 _-]/", ""), " ", "-")}"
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
        for h in regexall("(?m)^#### ((ALR[0-9]+)\\. .+)$", file("../docs/observability.md")) :
        h[1] => "${var.github_base_url}/blob/main/docs/observability.md#${replace(replace(lower(h[0]), "/[^a-z0-9 _-]/", ""), " ", "-")}"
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
      "ALR13 logs queried"    = ["max(grafanacloud_logs_instance_query_usage) / (max(grafanacloud_org_logs_included_query_to_ingest_ratio) * max(grafanacloud_org_logs_usage))", "gt", local.alr13_percent / 100]
      "ALR13 metrics queried" = ["max(grafanacloud_instance_metrics_query_unadjusted_usage) / (20 * max(grafanacloud_org_metrics_billable_series) / 1000)", "gt", local.alr13_percent / 100]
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
        for h in regexall("(?m)^#### ((ALR[0-9]+)\\. .+)$", file("../docs/observability.md")) :
        h[1] => "${var.github_base_url}/blob/main/docs/observability.md#${replace(replace(lower(h[0]), "/[^a-z0-9 _-]/", ""), " ", "-")}"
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

# Only ALR6 is left in the alerts' folder, until Step 43 moves it (d012, Terraform layout).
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

# Verifies d009 R41
run "no_threshold_rule_names_a_system" {
  command = plan

  assert {
    condition = alltrue([
      for r in concat(grafana_rule_group.alr13.rule, grafana_rule_group.alr4.rule, grafana_rule_group.watchdog.rule, grafana_rule_group.alr8_capture.rule, grafana_rule_group.alr8_pipeline.rule) :
      length(regexall("(?i)ambici|bicing", join("", [for d in r.data : d.model]))) == 0
    ])
    error_message = "No threshold rule may name a system."
  }
}

# Verifies d009 R23
run "every_threshold_rule_carries_its_id_urgency_and_a_summary" {
  command = plan

  assert {
    condition     = toset([for r in grafana_rule_group.alr13.rule : r.name]) == toset(["ALR13 logs", "ALR13 checks", "ALR13 logs queried", "ALR13 metrics queried", "ALR13 active series"])
    error_message = "The threshold rules must be ALR13's."
  }

  assert {
    condition = alltrue([
      for r in grafana_rule_group.alr13.rule :
      startswith(r.name, r.labels.alert_id) && contains(["page", "ticket"], r.labels.urgency) && length(r.annotations.summary) > 0
    ])
    error_message = "Every threshold rule must carry its ID, an urgency and a summary."
  }
}

# Grafana copies a query model's queryType to the data block's query_type; a block that
# leaves it unset gets a change in every plan.
run "every_data_block_whose_model_has_a_query_type_declares_it" {
  command = plan

  assert {
    condition = alltrue(flatten([
      for r in concat(
        tolist(grafana_rule_group.alr13.rule),
        tolist(grafana_rule_group.alr4.rule),
        tolist(grafana_rule_group.watchdog.rule),
        tolist(grafana_rule_group.alr8_capture.rule),
        tolist(grafana_rule_group.alr8_pipeline.rule),
        tolist(grafana_rule_group.alr3.rule),
        tolist(grafana_rule_group.alr10.rule),
        tolist(grafana_rule_group.alr11.rule),
        tolist(grafana_rule_group.alr15.rule),
        tolist(grafana_rule_group.alr1.rule),
        tolist(grafana_rule_group.alr2.rule),
        tolist(grafana_rule_group.alr7.rule),
        tolist(grafana_rule_group.alr21.rule),
        ) : [
        for d in r.data : try(d.query_type == jsondecode(d.model).queryType, false)
        if can(jsondecode(d.model).queryType)
      ]
    ]))
    error_message = "A data block must set query_type to its model's queryType."
  }
}

run "every_alr6_data_block_whose_model_has_a_query_type_declares_it" {
  command = plan

  module {
    source = "./modules/error_budget_alert"
  }

  variables {
    system              = "ambici"
    target              = 0.995
    folder_uid          = "folder-uid"
    loki_datasource_uid = "loki-uid"
    capture_silent_s    = 300
    stock_feed          = "station_status"
  }

  assert {
    condition = alltrue(flatten([
      for r in grafana_rule_group.this.rule : [
        for d in r.data : try(d.query_type == jsondecode(d.model).queryType, false)
        if can(jsondecode(d.model).queryType)
      ]
    ]))
    error_message = "A data block of ALR6 must set query_type to its model's queryType."
  }
}

# ALR6's module is planned on its own: its only output holds the titles, and a run block
# that names the module reads its whole rule group directly. The rules are looked up by
# name; one() fails the run if a level is missing or declared twice. A rule has five
# steps: the error rate over the long window (A) and over the short one (B), the guard's
# query (C), the math that holds both windows over the threshold while C has data (D) and
# its threshold (E).

# Verifies d009 R12
run "alr6_has_three_levels_per_system_with_their_burn_rates_windows_and_thresholds" {
  command = plan

  module {
    source = "./modules/error_budget_alert"
  }

  variables {
    system              = "ambici"
    target              = 0.995
    folder_uid          = "folder-uid"
    loki_datasource_uid = "loki-uid"
    capture_silent_s    = 300
    stock_feed          = "station_status"
  }

  assert {
    condition = toset([for r in grafana_rule_group.this.rule : r.name]) == toset([
      "ALR6 ambici page_1h", "ALR6 ambici page_6h", "ALR6 ambici ticket_3d",
    ])
    error_message = "The module must build one rule per level."
  }

  # The budget is 1 - target = 0.005, so the thresholds are 14.4, 6 and 1 times it.
  assert {
    condition = (
      strcontains(jsondecode(one([for r in grafana_rule_group.this.rule : r if endswith(r.name, "page_1h")]).data[0].model).expr, "[1h]") &&
      strcontains(jsondecode(one([for r in grafana_rule_group.this.rule : r if endswith(r.name, "page_1h")]).data[1].model).expr, "[5m]") &&
      jsondecode(one([for r in grafana_rule_group.this.rule : r if endswith(r.name, "page_1h")]).data[3].model).expression == "($A > ${14.4 * (1 - 0.995)}) && ($B > ${14.4 * (1 - 0.995)}) && $C"
    )
    error_message = "The 1 h level must compare 1 h and 5 min with 14.4 times the budget."
  }

  assert {
    condition = (
      strcontains(jsondecode(one([for r in grafana_rule_group.this.rule : r if endswith(r.name, "page_6h")]).data[0].model).expr, "[6h]") &&
      strcontains(jsondecode(one([for r in grafana_rule_group.this.rule : r if endswith(r.name, "page_6h")]).data[1].model).expr, "[30m]") &&
      jsondecode(one([for r in grafana_rule_group.this.rule : r if endswith(r.name, "page_6h")]).data[3].model).expression == "($A > ${6 * (1 - 0.995)}) && ($B > ${6 * (1 - 0.995)}) && $C"
    )
    error_message = "The 6 h level must compare 6 h and 30 min with 6 times the budget."
  }

  assert {
    condition = (
      strcontains(jsondecode(one([for r in grafana_rule_group.this.rule : r if endswith(r.name, "ticket_3d")]).data[0].model).expr, "[3d]") &&
      strcontains(jsondecode(one([for r in grafana_rule_group.this.rule : r if endswith(r.name, "ticket_3d")]).data[1].model).expr, "[6h]") &&
      jsondecode(one([for r in grafana_rule_group.this.rule : r if endswith(r.name, "ticket_3d")]).data[3].model).expression == "($A > ${1 * (1 - 0.995)}) && ($B > ${1 * (1 - 0.995)}) && $C"
    )
    error_message = "The 3 d level must compare 3 d and 6 h with 1 times the budget."
  }

  assert {
    condition     = grafana_rule_group.this.folder_uid == "folder-uid" && alltrue([for r in grafana_rule_group.this.rule : r.labels.system == "ambici" && r.labels.alert_id == "ALR6"])
    error_message = "Every rule must carry the system and ALR6's ID, in the given folder."
  }
}

# Verifies d009 R12
run "alr6_computes_the_error_rate_from_the_clean_captures_over_the_passes_that_reached_grafana" {
  command = plan

  module {
    source = "./modules/error_budget_alert"
  }

  variables {
    system              = "bicing"
    target              = 0.97
    folder_uid          = "folder-uid"
    loki_datasource_uid = "loki-uid"
    capture_silent_s    = 300
    stock_feed          = "station_status"
  }

  # The passes are the largest count of a feed's events; a clean capture is an event of
  # info level, as the registry gives it, of the feed that holds the station stock, which is what
  # DQM7 counts. The events come from the registry.
  assert {
    condition = (
      jsondecode(one([for r in grafana_rule_group.this.rule : r if endswith(r.name, "page_1h")]).data[0].model).expr ==
      "1 - (max by (system) (sum by (system, feed) (count_over_time({service_name=\"capture\"} | detected_level=\"info\" | event=~\"feed_captured|feed_failed\" | system=\"bicing\" | feed=\"station_status\" [1h]))) or (0 * max by (system) (sum by (system, feed) (count_over_time({service_name=\"capture\"} | event=~\"feed_captured|feed_failed\" | system=\"bicing\" [1h]))))) / max by (system) (sum by (system, feed) (count_over_time({service_name=\"capture\"} | event=~\"feed_captured|feed_failed\" | system=\"bicing\" [1h])))"
    )
    error_message = "The error rate must be one minus the clean captures over the passes in the window."
  }

  # A system with passes and no clean capture has no numerator series; the `or` gives it
  # 0, so its error rate is 1 and not an empty result that never fires.
  assert {
    condition = alltrue([
      for r in grafana_rule_group.this.rule :
      strcontains(jsondecode(r.data[0].model).expr, ") or (0 * max by (system)") &&
      strcontains(jsondecode(r.data[1].model).expr, ") or (0 * max by (system)")
    ])
    error_message = "The error rate must count a window with no clean capture as 0 clean captures."
  }

  # Bicing's target of 97% leaves a budget of 0.03.
  assert {
    condition     = jsondecode(one([for r in grafana_rule_group.this.rule : r if endswith(r.name, "ticket_3d")]).data[3].model).expression == "($A > ${1 * (1 - 0.97)}) && ($B > ${1 * (1 - 0.97)}) && $C"
    error_message = "The threshold must follow the system's own target."
  }
}

# Verifies d009 R13
run "alr6_pages_on_the_fast_levels_and_tickets_on_the_slow_one" {
  command = plan

  module {
    source = "./modules/error_budget_alert"
  }

  variables {
    system              = "ambici"
    target              = 0.995
    folder_uid          = "folder-uid"
    loki_datasource_uid = "loki-uid"
    capture_silent_s    = 300
    stock_feed          = "station_status"
  }

  assert {
    condition = (
      one([for r in grafana_rule_group.this.rule : r if endswith(r.name, "page_1h")]).labels.urgency == "page" &&
      one([for r in grafana_rule_group.this.rule : r if endswith(r.name, "page_6h")]).labels.urgency == "page" &&
      one([for r in grafana_rule_group.this.rule : r if endswith(r.name, "ticket_3d")]).labels.urgency == "ticket"
    )
    error_message = "The 1 h and 6 h levels must be pages and the 3 d level a ticket."
  }
}

# Verifies d009 R42
run "alr6_holds_only_while_capture_has_events_within_the_silence_threshold" {
  command = plan

  module {
    source = "./modules/error_budget_alert"
  }

  variables {
    system              = "ambici"
    target              = 0.995
    folder_uid          = "folder-uid"
    loki_datasource_uid = "loki-uid"
    capture_silent_s    = 300
    stock_feed          = "station_status"
  }

  assert {
    condition = alltrue([
      for r in grafana_rule_group.this.rule :
      jsondecode(r.data[2].model).expr == "sum(count_over_time({service_name=\"capture\"} [300s]))" &&
      strcontains(jsondecode(r.data[3].model).expression, "$C") &&
      r.condition == "E"
    ])
    error_message = "Every ALR6 rule must fire only when capture has events in the silence threshold's window."
  }
}

# Verifies d009 R12
run "alr6_rejects_a_target_outside_zero_and_one" {
  command = plan

  module {
    source = "./modules/error_budget_alert"
  }

  variables {
    system              = "ambici"
    target              = 1
    folder_uid          = "folder-uid"
    loki_datasource_uid = "loki-uid"
    capture_silent_s    = 300
    stock_feed          = "station_status"
  }

  expect_failures = [var.target]
}

# The check is looked up by the file it reads; one() fails the run if there is none or
# two. The probes' IDs come from the mock above.

# Verifies d009 R10
run "alr4_check_reads_each_published_file_every_five_minutes_from_the_three_probes" {
  command = plan

  assert {
    condition = (
      one(values(grafana_synthetic_monitoring_check.published_file_age)).frequency == local.synthetic_check_frequency_s * 1000 &&
      local.synthetic_check_frequency_s == 300 &&
      toset(one(values(grafana_synthetic_monitoring_check.published_file_age)).probes) == toset([11, 12, 13])
    )
    error_message = "The check must run every 5 min from the three probes named in the variable."
  }

  assert {
    condition     = one(values(grafana_synthetic_monitoring_check.published_file_age)).timeout == local.synthetic_check_timeout_ms && local.synthetic_check_timeout_ms == 30000
    error_message = "The check's timeout must be the named local, 30 s."
  }

  assert {
    condition     = length(grafana_synthetic_monitoring_check.published_file_age) == length(var.published_files) && contains(keys(grafana_synthetic_monitoring_check.published_file_age), "latest-station-count.json")
    error_message = "There must be one check for each published file."
  }
}

# Verifies d009 R10
run "alr4_check_script_carries_the_file_url_and_the_threshold_and_measures_the_data_age" {
  command = plan

  assert {
    condition = (
      strcontains(one(one(one(values(grafana_synthetic_monitoring_check.published_file_age)).settings).scripted).script, "\"max_age_s\":${local.alr4_max_age_s}") &&
      strcontains(one(one(one(values(grafana_synthetic_monitoring_check.published_file_age)).settings).scripted).script, "\"url\":\"${var.page_base_url}/latest-station-count.json\"")
    )
    error_message = "The script must carry the file's URL under the page's base URL and ALR4's threshold."
  }

  assert {
    condition = (
      strcontains(one(one(one(values(grafana_synthetic_monitoring_check.published_file_age)).settings).scripted).script, "data_instant") &&
      !strcontains(one(one(one(values(grafana_synthetic_monitoring_check.published_file_age)).settings).scripted).script, "Last-Modified")
    )
    error_message = "The script must measure the age from data_instant and not from Last-Modified."
  }
}

# Verifies d009 R10
run "alr4_check_script_sends_no_credential" {
  command = plan

  assert {
    condition = alltrue([
      for word in ["Authorization", "Bearer", "token", "headers", "params"] :
      !strcontains(one(one(one(values(grafana_synthetic_monitoring_check.published_file_age)).settings).scripted).script, word)
    ])
    error_message = "The script may fetch the public file only, with no header or credential."
  }
}

# ALR4 is the one rule of its own group in Web's folder (s020 P3).
# Verifies d009 R10
run "alr4_fires_when_at_least_two_of_the_three_probes_fail_as_a_page" {
  command = plan

  assert {
    condition = (
      jsondecode(one(grafana_rule_group.alr4.rule).data[0].model).expr ==
      "sum by (job, instance) (1 - last_over_time(probe_success{job=~\"published_file_age_.+\"}[10m]))" &&
      one(grafana_rule_group.alr4.rule).data[0].datasource_uid == var.prometheus_datasource_uid
    )
    error_message = "ALR4 must count the probes that fail each published file, in the Prometheus data source."
  }

  # Failing probes are above 1 when at least two of the three fail.
  assert {
    condition = (
      local.alr4_probes_to_confirm == 2 &&
      jsondecode(one(grafana_rule_group.alr4.rule).data[1].model).conditions[0].evaluator.type == "gt" &&
      jsondecode(one(grafana_rule_group.alr4.rule).data[1].model).conditions[0].evaluator.params[0] == local.alr4_probes_to_confirm - 1 &&
      one(grafana_rule_group.alr4.rule).labels.urgency == "page"
    )
    error_message = "ALR4 must be a page that fires on more than one failing probe."
  }
}

# Verifies d012 R7
run "alr4_lives_in_webs_folder_and_links_its_runbook_entry" {
  command = plan

  override_resource {
    target          = grafana_folder.web
    values          = { uid = "web-folder" }
    override_during = plan
  }

  assert {
    condition = (
      grafana_rule_group.alr4.folder_uid == "web-folder" &&
      startswith(one(grafana_rule_group.alr4.rule).name, "ALR4") &&
      one(grafana_rule_group.alr4.rule).labels.alert_id == "ALR4" &&
      length(one(grafana_rule_group.alr4.rule).annotations.summary) > 0 &&
      one(grafana_rule_group.alr4.rule).annotations.checks == "DQM10" &&
      one(grafana_rule_group.alr4.rule).annotations.catalog_section == "quality-indicators"
    )
    error_message = "ALR4 must be the one rule of its group, in Web's folder, with a summary and the indicator it checks."
  }

  assert {
    condition = one(grafana_rule_group.alr4.rule).annotations.runbook_url == lookup({
      for h in regexall("(?m)^#### ((ALR[0-9]+)\\. .+)$", file("../docs/observability.md")) :
      h[1] => "${var.github_base_url}/blob/main/docs/observability.md#${replace(replace(lower(h[0]), "/[^a-z0-9 _-]/", ""), " ", "-")}"
    }, "ALR4", "no runbook")
    error_message = "ALR4 must link the anchor of its runbook entry in the catalog."
  }
}

# Verifies d009 R16, R22
run "every_alert_the_registry_cites_is_declared_by_terraform" {
  command = plan

  # ALR6 is declared by the module, whose rule group the root cannot read; its own runs
  # test it.
  assert {
    condition = alltrue([
      for id in local.alert_ids :
      contains(concat(
        [for r in grafana_rule_group.alr13.rule : r.labels.alert_id],
        [for r in grafana_rule_group.watchdog.rule : r.labels.alert_id],
        [for g in [grafana_rule_group.alr8_capture, grafana_rule_group.alr8_pipeline, grafana_rule_group.alr10, grafana_rule_group.alr11, grafana_rule_group.alr15, grafana_rule_group.alr1, grafana_rule_group.alr2, grafana_rule_group.alr3, grafana_rule_group.alr4] : one(g.rule).labels.alert_id],
        [for r in grafana_rule_group.alr7.rule : r.labels.alert_id],
        [for r in grafana_rule_group.alr21.rule : r.labels.alert_id],
        ["ALR6"],
      ), id)
    ])
    error_message = "The registry cites an alert ID that no rule declares."
  }
}
