# Tests of the alerts in capture.tf against a mocked provider: nothing reaches
# Grafana Cloud and no credential is needed (d009, Test plan). terraform.tfvars and
# mocks/grafana/ hold the placeholder values and mock data every test shares.
mock_provider "grafana" {
  source = "./tests/mocks/grafana"
}

# The alerts over REC1 are each the one rule of their own group (s020 P3); one() fails
# the run if a group holds none or several. Each counts REC1's samples over the window the
# event rules read today, so an event fires them for as long as before.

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
run "alr15_adds_rec17s_passes_with_no_event_to_the_failures_given_to_capture_over_seven_days" {
  command = plan

  # The passes are the largest count of a system's feeds; the passes with no event are
  # counted for the dynamic feeds only, since a static feed is fetched less often. REC17
  # has no level label, so the failures are the registry's events of level error that list
  # ALR15.
  assert {
    condition = (
      jsondecode(one(grafana_rule_group.alr15.rule).data[0].model).expr ==
      "((max by (system) (sum by (system, feed) (sum_over_time(capture:events:count5m{event=~\"feed_captured|feed_failed|index_rejected\"}[7d]))) - on (system) group_right () (sum by (system, feed) (sum_over_time(capture:events:count5m{event=~\"feed_captured|feed_failed|index_rejected\", feed=~\"free_bike_status|station_status\"}[7d])))) + on (system, feed) (sum by (system, feed) (sum_over_time(capture:events:count5m{event=~\"feed_failed|index_rejected\", error_type!~\"http|timeout\"}[7d])))) or (max by (system) (sum by (system, feed) (sum_over_time(capture:events:count5m{event=~\"feed_captured|feed_failed|index_rejected\"}[7d]))) - on (system) group_right () (sum by (system, feed) (sum_over_time(capture:events:count5m{event=~\"feed_captured|feed_failed|index_rejected\", feed=~\"free_bike_status|station_status\"}[7d]))))"
    )
    error_message = "ALR15 must add a feed's failures the provider is not given to its passes with no event, over REC17."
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

# ALR15's 7-day window reads REC17, whose step is 5 min, and evaluates once a day, since
# its shortest window exceeds 1 h and a day leaves time to act (ADR-0054, d012 DI32).
# Verifies d012 R60
run "alr15_reads_rec17_once_a_day_and_is_not_paused" {
  command = plan

  assert {
    condition = (
      grafana_rule_group.alr15.interval_seconds == 86400 &&
      one(grafana_rule_group.alr15.rule).is_paused != true
    )
    error_message = "ALR15 must evaluate once a day and not be paused."
  }

  assert {
    condition = (
      strcontains(jsondecode(one(grafana_rule_group.alr15.rule).data[0].model).expr, "capture:events:count5m{") &&
      !strcontains(jsondecode(one(grafana_rule_group.alr15.rule).data[0].model).expr, "capture:events:count1m")
    )
    error_message = "ALR15 must read REC17, never REC1's per-minute series."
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
        for h in regexall("(?m)^### ((ALR[0-9]+)\\. .+)$", file("../docs/observability-runbooks.md")) :
        h[1] => "${var.github_base_url}/blob/main/docs/observability-runbooks.md#${replace(replace(lower(h[0]), "/[^a-z0-9 _-]/", ""), " ", "-")}"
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

# ALR6's links are read from the root, through the module's annotations: its runbook
# entry, DSH2's Burn rate panel and the events it counts, from REC1's selector.
# Verifies d012 R7, R32, R35
run "alr6_links_its_runbook_entry_its_panel_and_the_events_it_counts" {
  command = plan

  assert {
    condition     = toset(keys(module.error_budget_alert)) == toset(keys(var.dqm7_targets))
    error_message = "ALR6 must have one instance per system."
  }

  # The anchor follows the runbook heading's text, as the_alerts_over_rec1_link_their_runbook_entry reads it.
  assert {
    condition = alltrue(flatten([
      for system, m in module.error_budget_alert : [
        for name, a in m.annotations :
        a.runbook_url == lookup({
          for h in regexall("(?m)^### ((ALR[0-9]+)\\. .+)$", file("../docs/observability-runbooks.md")) :
          h[1] => "${var.github_base_url}/blob/main/docs/observability-runbooks.md#${replace(replace(lower(h[0]), "/[^a-z0-9 _-]/", ""), " ", "-")}"
        }, "ALR6", "no runbook") &&
        a.__dashboardUid__ == "dsh2-capture" &&
        a.__panelId__ == tostring(one([for p in jsondecode(grafana_dashboard.capture.config_json).panels : p.id if p.title == "Burn rate (ALR6)"]))
      ]
    ]))
    error_message = "Every ALR6 rule must link the anchor of its runbook entry in the catalog, and DSH2's Burn rate panel."
  }

  # The link is REC1's selector, the registry's events that list ALR6 and the system; the
  # alert never runs it.
  assert {
    condition = alltrue(flatten([
      for system, m in module.error_budget_alert : [
        for name, a in m.annotations :
        a.events_query == "{service_name=\"capture\"} | event=~\"feed_captured|feed_failed\" | system=\"${system}\"" &&
        startswith(a.events_query, local.recording_rules["REC1"].selector)
      ]
    ]))
    error_message = "Every ALR6 rule must link the events it counts of its system, from REC1's selector."
  }
}

# ALR6's module is planned on its own: a run block that names the module reads its rule
# groups directly, one per cadence. The rules are looked up by name; one() fails the run if
# a level is missing or declared twice. A rule has five steps: the error rate over the long
# window (A) and over the short one (B), the guard's query (C), the math that holds both
# windows over the threshold while C has data (D) and its threshold (E). A and B read
# REC17's series and C REC1's, in the metrics data source.

# Verifies d009 R12
run "alr6_has_three_levels_per_system_with_their_burn_rates_windows_and_thresholds" {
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
    condition = toset([for r in flatten([for g in grafana_rule_group.this : g.rule]) : r.name]) == toset([
      "ALR6 ambici page_1h", "ALR6 ambici page_6h", "ALR6 ambici ticket_3d",
    ])
    error_message = "The module must build one rule per level."
  }

  # The budget is 1 - target = 0.005, so the thresholds are 14.4, 6 and 1 times it.
  assert {
    condition = (
      strcontains(jsondecode(one([for r in flatten([for g in grafana_rule_group.this : g.rule]) : r if endswith(r.name, "page_1h")]).data[0].model).expr, "[1h]") &&
      strcontains(jsondecode(one([for r in flatten([for g in grafana_rule_group.this : g.rule]) : r if endswith(r.name, "page_1h")]).data[1].model).expr, "[30m]") &&
      jsondecode(one([for r in flatten([for g in grafana_rule_group.this : g.rule]) : r if endswith(r.name, "page_1h")]).data[3].model).expression == "($A > ${14.4 * (1 - 0.995)}) && ($B > ${14.4 * (1 - 0.995)}) && $C"
    )
    error_message = "The 1 h level must compare 1 h and 30 min with 14.4 times the budget."
  }

  assert {
    condition = (
      strcontains(jsondecode(one([for r in flatten([for g in grafana_rule_group.this : g.rule]) : r if endswith(r.name, "page_6h")]).data[0].model).expr, "[6h]") &&
      strcontains(jsondecode(one([for r in flatten([for g in grafana_rule_group.this : g.rule]) : r if endswith(r.name, "page_6h")]).data[1].model).expr, "[30m]") &&
      jsondecode(one([for r in flatten([for g in grafana_rule_group.this : g.rule]) : r if endswith(r.name, "page_6h")]).data[3].model).expression == "($A > ${6 * (1 - 0.995)}) && ($B > ${6 * (1 - 0.995)}) && $C"
    )
    error_message = "The 6 h level must compare 6 h and 30 min with 6 times the budget."
  }

  assert {
    condition = (
      strcontains(jsondecode(one([for r in flatten([for g in grafana_rule_group.this : g.rule]) : r if endswith(r.name, "ticket_3d")]).data[0].model).expr, "[3d]") &&
      strcontains(jsondecode(one([for r in flatten([for g in grafana_rule_group.this : g.rule]) : r if endswith(r.name, "ticket_3d")]).data[1].model).expr, "[6h]") &&
      jsondecode(one([for r in flatten([for g in grafana_rule_group.this : g.rule]) : r if endswith(r.name, "ticket_3d")]).data[3].model).expression == "($A > ${1 * (1 - 0.995)}) && ($B > ${1 * (1 - 0.995)}) && $C"
    )
    error_message = "The 3 d level must compare 3 d and 6 h with 1 times the budget."
  }

  assert {
    condition = (
      alltrue([for g in grafana_rule_group.this : g.folder_uid == "folder-uid"]) &&
      alltrue([for r in flatten([for g in grafana_rule_group.this : g.rule]) : r.labels == tomap({ alert_id = "ALR6", urgency = r.labels.urgency, system = "ambici", component = "capture" })])
    )
    error_message = "Every rule must carry the system, ALR6's ID and capture's component, in the given folder."
  }
}

# ALR6's windows read REC17, whose step is 5 min, and its guard REC1 within 5 min
# (ADR-0054); no rule is paused.
# Verifies d012 R15, R60
run "alr6_reads_rec17_and_no_logs_and_is_not_paused" {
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
    condition = alltrue([
      for r in flatten([for g in grafana_rule_group.this : g.rule]) :
      r.is_paused != true &&
      alltrue([for d in slice(r.data, 0, 3) : d.datasource_uid == "prometheus-uid" && !strcontains(jsondecode(d.model).expr, "{service_name=")])
    ])
    error_message = "No ALR6 rule may be paused, and each must query only the metrics data source, with no LogQL."
  }

  assert {
    condition = alltrue([
      for r in flatten([for g in grafana_rule_group.this : g.rule]) :
      strcontains(jsondecode(r.data[0].model).expr, "capture:events:count5m{") &&
      strcontains(jsondecode(r.data[1].model).expr, "capture:events:count5m{") &&
      !strcontains(jsondecode(r.data[0].model).expr, "capture:events:count1m") &&
      !strcontains(jsondecode(r.data[1].model).expr, "capture:events:count1m")
    ])
    error_message = "Every ALR6 window must read REC17, never REC1's per-minute series."
  }
}

# The page levels evaluate at REC17's step, and the ticket level, whose shortest window
# exceeds 1 h, every hour (ADR-0054). The page group keeps the name of the single group it
# replaces, which with its folder and address lets an apply change it in place.
# Verifies d012 R60
run "alr6_evaluates_its_page_levels_every_5_min_and_its_ticket_level_every_hour" {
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
    condition = (
      grafana_rule_group.this["page"].name == "ALR6 ambici" &&
      grafana_rule_group.this["page"].interval_seconds == 300 &&
      toset([for r in grafana_rule_group.this["page"].rule : r.name]) == toset(["ALR6 ambici page_1h", "ALR6 ambici page_6h"])
    )
    error_message = "The page levels must be one group, named ALR6 and the system, every 300 s."
  }

  assert {
    condition = (
      grafana_rule_group.this["ticket"].name == "ALR6 ambici ticket" &&
      grafana_rule_group.this["ticket"].interval_seconds == 3600 &&
      toset([for r in grafana_rule_group.this["ticket"].rule : r.name]) == toset(["ALR6 ambici ticket_3d"])
    )
    error_message = "The ticket level must be its own group every 3,600 s."
  }
}

# The page levels' windows exceed 1 h, so they read a series with a step of 5 min or more
# and evaluate no more often than it; the ticket level evaluates every hour (ADR-0054).
# Verifies d012 R60
run "alr6_rejects_a_page_interval_under_5_min" {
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
    group_intervals_s         = { page = 60, ticket = 3600 }
    events_selector           = "{service_name=\"capture\"}"
    capture_silent_s          = 300
    stock_feed                = "station_status"
    runbook_url               = "runbook-url"
    dashboard_uid             = "dsh2-capture"
    panel_id                  = 9
  }

  expect_failures = [var.group_intervals_s]
}

# Verifies d012 R60
run "alr6_rejects_a_ticket_interval_shorter_than_an_hour" {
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
    group_intervals_s         = { page = 300, ticket = 1800 }
    events_selector           = "{service_name=\"capture\"}"
    capture_silent_s          = 300
    stock_feed                = "station_status"
    runbook_url               = "runbook-url"
    dashboard_uid             = "dsh2-capture"
    panel_id                  = 9
  }

  expect_failures = [var.group_intervals_s]
}

# The root gives ALR6 REC17 for its windows and REC1 for its guard, at ADR-0054's cadences.
# Verifies d012 R60
run "alr6_reads_rec17_at_adr_0054s_cadences_in_every_system" {
  command = plan

  assert {
    condition = alltrue(flatten([
      for system, m in module.error_budget_alert : [
        for name, r in m.reads :
        r.interval_seconds == (strcontains(name, " ticket_") ? 21600 : 1800) &&
        alltrue([for q in slice(r.queries, 0, 2) : strcontains(q, "capture:events:count5m{") && !strcontains(q, "count1m")]) &&
        r.queries[2] == "sum(count_over_time(capture:events:count1m[300s]))"
      ]
    ]))
    error_message = "Every ALR6 instance must read REC17 in its windows and REC1 in its guard, its page group every 1,800 s and its ticket group every 21,600 s."
  }
}

# No window of any level is shorter than its rule group's interval (ADR-0054, Cadence by
# response): a shorter window would leave evaluations with a burst between them unseen.
# A window is a number and a unit, s, m, h or d.
# Verifies d012 R60
run "alr6_has_no_window_shorter_than_its_evaluation_interval_in_any_level" {
  command = plan

  assert {
    condition = alltrue(flatten([
      for system, m in module.error_budget_alert : [
        for level, v in m.levels : [
          for window in [v.long, v.short] :
          tonumber(substr(window, 0, length(window) - 1)) * lookup({ s = 1, m = 60, h = 3600, d = 86400 }, substr(window, length(window) - 1, 1), 0) >=
          one([for name, r in m.reads : r.interval_seconds if endswith(name, level)])
        ]
      ]
    ]))
    error_message = "Every window of every ALR6 level must be at least as long as its rule group's interval."
  }
}

# Verifies d009 R12, d012 R16
run "alr6_computes_the_error_rate_from_the_clean_minutes_over_the_passes_in_rec17" {
  command = plan

  module {
    source = "./modules/error_budget_alert"
  }

  variables {
    system                    = "bicing"
    target                    = 0.97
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

  # The passes are the largest count of a feed's events; a clean minute is an event of the
  # feed that holds the station stock, which is what DQM7 counts, of info level as the
  # registry gives it, since REC17 has no level label. The events come from the registry.
  assert {
    condition = (
      jsondecode(one([for r in flatten([for g in grafana_rule_group.this : g.rule]) : r if endswith(r.name, "page_1h")]).data[0].model).expr ==
      "1 - (max by (system) (sum by (system, feed) (sum_over_time(capture:events:count5m{event=~\"feed_captured\", feed=\"station_status\", system=\"bicing\"}[1h] offset 1m))) or (0 * max by (system) (sum by (system, feed) (sum_over_time(capture:events:count5m{event=~\"feed_captured|feed_failed\", system=\"bicing\"}[1h] offset 1m))))) / max by (system) (sum by (system, feed) (sum_over_time(capture:events:count5m{event=~\"feed_captured|feed_failed\", system=\"bicing\"}[1h] offset 1m)))"
    )
    error_message = "The error rate must be one minus REC17's clean minutes over its passes in the window, 1 min behind."
  }

  # Every window reads 1 min behind, so the sample REC17 has just written is queryable: a
  # 5 min window then always holds one of REC17's samples.
  assert {
    condition = alltrue([
      for r in flatten([for g in grafana_rule_group.this : g.rule]) :
      length(regexall("\\[[0-9]+[mhd]\\] offset 1m\\)", jsondecode(r.data[0].model).expr)) == 3 &&
      length(regexall("\\[[0-9]+[mhd]\\] offset 1m\\)", jsondecode(r.data[1].model).expr)) == 3
    ])
    error_message = "Every window of ALR6's error rates must read REC17 1 min behind."
  }

  # A system with passes and no clean capture has no numerator series; the `or` gives it
  # 0, so its error rate is 1 and not an empty result that never fires.
  assert {
    condition = alltrue([
      for r in flatten([for g in grafana_rule_group.this : g.rule]) :
      strcontains(jsondecode(r.data[0].model).expr, ") or (0 * max by (system)") &&
      strcontains(jsondecode(r.data[1].model).expr, ") or (0 * max by (system)")
    ])
    error_message = "The error rate must count a window with no clean capture as 0 clean captures."
  }

  # Bicing's target of 97% leaves a budget of 0.03.
  assert {
    condition     = jsondecode(one([for r in flatten([for g in grafana_rule_group.this : g.rule]) : r if endswith(r.name, "ticket_3d")]).data[3].model).expression == "($A > ${1 * (1 - 0.97)}) && ($B > ${1 * (1 - 0.97)}) && $C"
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
    condition = (
      one([for r in flatten([for g in grafana_rule_group.this : g.rule]) : r if endswith(r.name, "page_1h")]).labels.urgency == "page" &&
      one([for r in flatten([for g in grafana_rule_group.this : g.rule]) : r if endswith(r.name, "page_6h")]).labels.urgency == "page" &&
      one([for r in flatten([for g in grafana_rule_group.this : g.rule]) : r if endswith(r.name, "ticket_3d")]).labels.urgency == "ticket"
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

  # Any series of REC1 within ALR8's silence threshold, so a silent capture is ALR8's.
  assert {
    condition = alltrue([
      for r in flatten([for g in grafana_rule_group.this : g.rule]) :
      jsondecode(r.data[2].model).expr == "sum(count_over_time(capture:events:count1m[300s]))" &&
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
    system                    = "ambici"
    target                    = 1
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

  expect_failures = [var.target]
}

# The module passes its links through to every rule; the root's run above checks the
# values capture.tf gives them.
# Verifies d012 R7, R35
run "alr6_annotates_each_rule_with_its_runbook_and_its_panel" {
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
    condition = alltrue([
      for r in flatten([for g in grafana_rule_group.this : g.rule]) :
      r.annotations.runbook_url == "runbook-url" &&
      r.annotations.__dashboardUid__ == "dsh2-capture" &&
      r.annotations.__panelId__ == "9"
    ])
    error_message = "Every ALR6 rule must carry its runbook_url and the link to its panel."
  }
}
