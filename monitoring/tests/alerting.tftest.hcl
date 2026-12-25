# Tests of the alerting configuration against a mocked provider: nothing reaches
# Grafana Cloud and no credential is needed (d009, Test plan). terraform.tfvars and
# mocks/grafana/ hold the placeholder values and mock data every test shares.
# Each component's alerts are tested in alerting_<component>.tftest.hcl.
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
    condition     = local.alert_events["ALR1"] == tolist(["batch_failed", "file_invalid", "fixed_table_failed", "gold_day_failed", "rule_checked"]) && local.alert_event_regex["ALR15"] == "feed_captured|feed_failed|index_rejected"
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

# Verifies d009 R35, as T091 changes it
run "a_ticket_chain_notifies_the_owner_once_as_not_important" {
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

  # The steps that wait and repeat hang from the pages' chain, so the ticket's only step
  # notifies once.
  assert {
    condition     = grafana_oncall_escalation.ticket_notify.escalation_chain_id == "ticket-chain" && grafana_oncall_escalation.ticket_notify.position == 0
    error_message = "The ticket's step must be the first of the tickets' chain."
  }

  assert {
    condition     = grafana_oncall_escalation.ticket_notify.type == "notify_persons" && grafana_oncall_escalation.ticket_notify.important == false && grafana_oncall_escalation.ticket_notify.persons_to_notify == grafana_oncall_escalation.page_notify.persons_to_notify
    error_message = "The ticket's step must notify the owner, as not important."
  }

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
    error_message = "Every step of a page must belong to the pages' chain."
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

# Verifies d012 R15
run "the_alerts_over_the_pipelines_series_read_the_metrics_data_source_never_loki" {
  command = plan

  assert {
    condition = alltrue([
      for r in concat([one(grafana_rule_group.alr1.rule), one(grafana_rule_group.alr2.rule), one(grafana_rule_group.alr3.rule), one(grafana_rule_group.alr16.rule), one(grafana_rule_group.alr19.rule)], tolist(grafana_rule_group.alr7.rule), tolist(grafana_rule_group.alr21.rule)) :
      r.data[0].datasource_uid == var.prometheus_datasource_uid &&
      strcontains(jsondecode(r.data[0].model).expr, "pipeline:") &&
      !strcontains(jsondecode(r.data[0].model).expr, "{service_name=") &&
      alltrue([for d in r.data : d.datasource_uid != var.loki_datasource_uid])
    ])
    error_message = "ALR1, ALR2, ALR3, ALR7, ALR16, ALR19 and ALR21 must read the pipeline's series in the metrics data source, and no query of theirs Loki."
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
        for h in regexall("(?m)^### ((ALR[0-9]+)\\. .+)$", file("../docs/observability-runbooks.md")) :
        h[1] => "${var.github_base_url}/blob/main/docs/observability-runbooks.md#${replace(replace(lower(h[0]), "/[^a-z0-9 _-]/", ""), " ", "-")}"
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
      one(grafana_rule_group.alr1.rule).annotations.events_query == "{service_name=\"pipeline\"} | event=~\"batch_failed|file_invalid|fixed_table_failed|gold_day_failed|rule_checked\" | status=~\"|error|fail|given_up\"" &&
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

# The alerts over capture's events are each the one rule of their own group (s020 P3);
# one() fails the run if a group holds none or several. ALR10 and ALR11 count REC1's
# samples over the window the event rules read today, so an event fires them for as long
# as before; ALR15 counts REC17's over its 7 days (ADR-0054).

# Verifies d012 R15
run "the_alerts_over_rec1_read_the_metrics_data_source_never_loki" {
  command = plan

  assert {
    condition = alltrue([
      for r in [one(grafana_rule_group.alr10.rule), one(grafana_rule_group.alr11.rule), one(grafana_rule_group.alr15.rule)] :
      r.data[0].datasource_uid == var.prometheus_datasource_uid &&
      strcontains(jsondecode(r.data[0].model).expr, r.labels.alert_id == "ALR15" ? "capture:events:count5m{" : "capture:events:count1m{") &&
      !strcontains(jsondecode(r.data[0].model).expr, "{service_name=") &&
      alltrue([for d in r.data : d.datasource_uid != var.loki_datasource_uid])
    ])
    error_message = "ALR10 and ALR11 must read REC1, and ALR15 REC17, in the metrics data source, and no query of theirs Loki."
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

  # Each runbook is a heading `### ALRn. <Name>` of docs/observability-runbooks.md; its
  # anchor is the heading's text in lower case, with GitHub's rule: punctuation dropped,
  # spaces as hyphens.
  assert {
    condition = alltrue([
      for r in [one(grafana_rule_group.alr10.rule), one(grafana_rule_group.alr11.rule), one(grafana_rule_group.alr15.rule)] :
      r.annotations.runbook_url == lookup({
        for h in regexall("(?m)^### ((ALR[0-9]+)\\. .+)$", file("../docs/observability-runbooks.md")) :
        h[1] => "${var.github_base_url}/blob/main/docs/observability-runbooks.md#${replace(replace(lower(h[0]), "/[^a-z0-9 _-]/", ""), " ", "-")}"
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

# The threshold rules are looked up by name; one() fails the run if a rule is missing
# or declared twice.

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
        tolist(grafana_rule_group.alr16.rule),
        tolist(grafana_rule_group.alr1.rule),
        tolist(grafana_rule_group.alr2.rule),
        tolist(grafana_rule_group.alr7.rule),
        tolist(grafana_rule_group.alr19.rule),
        tolist(grafana_rule_group.alr20.rule),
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
    system                    = "ambici"
    target                    = 0.995
    folder_uid                = "folder-uid"
    prometheus_datasource_uid = "prometheus-uid"
    series                    = "capture:events:count5m"
    guard_series              = "capture:events:count1m"
    group_intervals_s         = { page = 300, ticket = 3600 }
    events_selector           = "{service_name=\"capture\"}"
    capture_silent_s          = 300
    stock_feed                = "station_status"
    runbook_url               = "runbook-url"
    dashboard_uid             = "dsh2-capture"
    panel_id                  = 9
  }

  assert {
    condition = alltrue(flatten([
      for r in flatten([for g in grafana_rule_group.this : g.rule]) : [
        for d in r.data : try(d.query_type == jsondecode(d.model).queryType, false)
        if can(jsondecode(d.model).queryType)
      ]
    ]))
    error_message = "A data block of ALR6 must set query_type to its model's queryType."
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
        [for g in [grafana_rule_group.alr8_capture, grafana_rule_group.alr8_pipeline, grafana_rule_group.alr10, grafana_rule_group.alr11, grafana_rule_group.alr15, grafana_rule_group.alr16, grafana_rule_group.alr19, grafana_rule_group.alr1, grafana_rule_group.alr2, grafana_rule_group.alr3, grafana_rule_group.alr4] : one(g.rule).labels.alert_id],
        [for r in grafana_rule_group.alr7.rule : r.labels.alert_id],
        [for r in grafana_rule_group.alr20.rule : r.labels.alert_id],
        [for r in grafana_rule_group.alr21.rule : r.labels.alert_id],
        ["ALR6"],
      ), id)
    ])
    error_message = "The registry cites an alert ID that no rule declares."
  }
}
