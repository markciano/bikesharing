# Monitoring's folder, DSH6 Monitoring, which shows the copy to Grafana and the Free tier's
# use (d012 D16, DSH6 Monitoring shows the copy to Grafana and the Free tier's use), and the
# alerts on the monitoring itself: the copy of each component's events to Grafana, the Free
# tier's use and Grafana's own evaluation. Each panel is one local; the grid, draw styles
# and colours are the shared ones of dashboards.tf.

resource "grafana_folder" "monitoring" {
  title             = "Monitoring"
  parent_folder_uid = grafana_folder.bikesharing.uid
}

locals {
  dsh6_prometheus = { type = "prometheus", uid = var.prometheus_datasource_uid }
  dsh6_usage      = { type = "prometheus", uid = var.usage_datasource_uid }

  # The Free tier's measures in D16's order, each as its use over its limit, which ALR13,
  # the stat and the line read (docs/sources/grafana-cloud.md, Free tier; d012 DI22). The
  # logs query allowance is the query-to-ingest ratio times the month's logs written, and
  # the metrics query allowance, in billions of MQU, follows the billable series. A derived
  # allowance of 0, such as no logs written yet at the start of a month, gives no series
  # rather than +Inf, which would make ALR13 fire.
  free_tier_use = {
    "Logs ingested"    = "max(grafanacloud_org_logs_usage) / ${local.free_tier_logs_gb}"
    "Logs queried"     = "max(grafanacloud_logs_instance_query_usage) / (max(grafanacloud_org_logs_included_query_to_ingest_ratio) * max(grafanacloud_org_logs_usage) > 0)"
    "Metrics queried"  = "max(grafanacloud_instance_metrics_query_unadjusted_usage) / (${local.mqu_billion_per_1000_series} * max(grafanacloud_org_metrics_billable_series) / 1000 > 0)"
    "Active series"    = "max(grafanacloud_instance_active_series) / max(grafanacloud_org_metrics_included_series)"
    "Check executions" = "max(grafanacloud_org_sm_billable_check_executions) / ${local.free_tier_synthetic_executions}"
  }
  free_tier_measures = ["Logs ingested", "Logs queried", "Metrics queried", "Active series", "Check executions"]

  dsh6_free_tier_targets = [
    for i, m in local.free_tier_measures : { refId = substr("ABCDE", i, 1), expr = local.free_tier_use[m], legendFormat = m }
  ]

  # ALR13's threshold as the share of a limit, in a ticket's colour.
  dsh6_alr13_thresholds = {
    mode  = "absolute"
    steps = [{ color = local.colours.ok, value = null }, { color = local.threshold_colours.ticket, value = local.alr13_percent / 100 }]
  }

  # Panels, by row. `height` places the panel on the grid and is not sent to Grafana.

  # ALR8 fires on silence, so the panel shows the events that arrive and draws no line.
  dsh6_events = {
    id         = 2
    type       = "timeseries"
    title      = "Events reaching Grafana (ALR8)"
    height     = local.panel_grid.height
    datasource = local.dsh6_prometheus
    interval   = "1h"
    targets = [
      for i, id in ["REC1", "REC4"] : {
        refId        = substr("AB", i, 1)
        expr         = "sum(sum_over_time(${local.recording_rules[id].metric}[$__interval]))"
        legendFormat = local.recording_rules[id].component
      }
    ]
    fieldConfig = { defaults = { color = local.colour_by_label, decimals = 0, custom = local.bars }, overrides = [] }
    options     = local.timeseries_options
  }

  # One stat per measure, the latest of the month so far.
  dsh6_free_tier_stat = {
    id         = 3
    type       = "stat"
    title      = "The month's use of the Free tier (ALR13)"
    height     = local.panel_grid.height
    datasource = local.dsh6_usage
    targets    = local.dsh6_free_tier_targets
    fieldConfig = {
      defaults  = { color = { mode = "thresholds" }, thresholds = local.dsh6_alr13_thresholds, unit = "percentunit" }
      overrides = []
    }
    options = {
      reduceOptions = { calcs = ["lastNotNull"], fields = "", values = false }
      colorMode     = "value"
      graphMode     = "none"
      textMode      = "value_and_name"
    }
  }

  dsh6_free_tier_over_time = {
    id         = 4
    type       = "timeseries"
    title      = "The Free tier's use over time"
    height     = local.panel_grid.height
    datasource = local.dsh6_usage
    targets    = local.dsh6_free_tier_targets
    fieldConfig = {
      defaults = {
        color      = local.colour_by_label
        thresholds = local.dsh6_alr13_thresholds
        unit       = "percentunit"
        custom     = merge(local.line, { thresholdsStyle = local.threshold_style })
      }
      overrides = []
    }
    options = local.timeseries_options
  }

  # The stack's failed rule evaluations per second, with no rule's name (Grafana Cloud ›
  # Alerting).
  dsh6_rule_failures = {
    id         = 5
    type       = "timeseries"
    title      = "Rule evaluation failures (ALR22)"
    height     = local.panel_grid.height
    datasource = local.dsh6_usage
    targets = [{
      refId        = "A"
      expr         = "sum(grafanacloud_grafana_instance_alerting_rule_evaluation_failures_total:rate5m)"
      legendFormat = "Failed evaluations"
    }]
    fieldConfig = {
      defaults  = { color = { mode = "fixed", fixedColor = local.colours.failure }, unit = "ops", custom = local.line }
      overrides = []
    }
    options = local.timeseries_options
  }

  # D16's Service row, as lines of panels in D16's order, placed by the shared grid of
  # dashboards.tf. IDs are fixed, since an alert's link to its panel cites one.
  dsh6_rows = [
    {
      id    = 1
      title = "Service"
      lines = [
        [local.dsh6_events, local.dsh6_free_tier_stat],
        [local.dsh6_free_tier_over_time, local.dsh6_rule_failures],
      ]
    },
  ]
}

# No `system` variable and no deployment annotation, since Monitoring deploys no code of
# its own (D16).
resource "grafana_dashboard" "monitoring" {
  folder = grafana_folder.monitoring.uid
  config_json = jsonencode({
    uid         = local.dashboard_uids.DSH6
    title       = "DSH6 Monitoring"
    time        = local.dashboard_defaults.time
    templating  = { list = [] }
    annotations = { list = [local.alert_annotation] }
    panels      = local.dashboard_panels["DSH6"]
  })
}

# ALR8 on capture, over REC1 (d012 D5), in its own rule group (s020 P3). absent_over_time
# returns a series only while REC1 has none in the window, so the alert fires on its own
# expression and no series is the normal state; a failed query notifies as DatasourceError
# with the alert's urgency (d012 D21). The absent series has no labels, so the component
# is named here. A rule writes an event its offset after it, so the notification states
# the silence plus that offset, the shortest time with no event that fires the alert.
resource "grafana_rule_group" "alr8_capture" {
  name             = "ALR8 Capture sends no events"
  folder_uid       = grafana_folder.monitoring.uid
  interval_seconds = local.event_rules_interval_s

  rule {
    name           = "ALR8 Capture sends no events"
    condition      = "B"
    for            = "0s"
    no_data_state  = "OK"
    exec_err_state = "Error"

    labels = { alert_id = "ALR8", urgency = "ticket", component = "capture" }

    annotations = {
      summary          = "A component sends no events to Grafana"
      threshold        = "no event in ${(local.alr8_capture_silent_s + local.capture_rule_offset_s) / 60} min"
      events_query     = local.recording_rules["REC1"].selector
      runbook_url      = "${local.runbook_base_url}#alr8-a-component-sends-no-events-to-grafana"
      __dashboardUid__ = jsondecode(grafana_dashboard.monitoring.config_json).uid
      __panelId__      = tostring(local.dsh6_events.id)
    }

    data {
      ref_id         = "A"
      datasource_uid = var.prometheus_datasource_uid
      query_type     = "instant"

      relative_time_range {
        from = local.alr8_capture_silent_s
        to   = 0
      }

      model = jsonencode({
        refId     = "A"
        queryType = "instant"
        instant   = true
        expr      = "absent_over_time(${local.recording_rules["REC1"].metric}[${local.alr8_capture_silent_s}s])"
      })
    }

    data {
      ref_id         = "B"
      datasource_uid = "__expr__"

      relative_time_range {
        from = 0
        to   = 0
      }

      model = jsonencode({
        refId      = "B"
        type       = "threshold"
        expression = "A"
        conditions = [{ evaluator = { type = "gt", params = [0] } }]
      })
    }
  }
}

# ALR8 on the pipeline, over REC4 (d012 D5), in its own rule group (s020 P3), as on capture.
# The threshold is two cadences, so one late or missed run never fires it.
resource "grafana_rule_group" "alr8_pipeline" {
  name             = "ALR8 Pipeline sends no events"
  folder_uid       = grafana_folder.monitoring.uid
  interval_seconds = local.page_rules_interval_s

  rule {
    name           = "ALR8 Pipeline sends no events"
    condition      = "B"
    for            = "0s"
    no_data_state  = "OK"
    exec_err_state = "Error"

    labels = { alert_id = "ALR8", urgency = "ticket", component = "pipeline" }

    annotations = {
      summary          = "A component sends no events to Grafana"
      threshold        = "no event in ${(local.alr8_pipeline_silent_s + local.pipeline_rule_offset_s) / 60} min"
      events_query     = local.recording_rules["REC4"].selector
      runbook_url      = "${local.runbook_base_url}#alr8-a-component-sends-no-events-to-grafana"
      __dashboardUid__ = jsondecode(grafana_dashboard.monitoring.config_json).uid
      __panelId__      = tostring(local.dsh6_events.id)
    }

    data {
      ref_id         = "A"
      datasource_uid = var.prometheus_datasource_uid
      query_type     = "instant"

      relative_time_range {
        from = local.alr8_pipeline_silent_s
        to   = 0
      }

      model = jsonencode({
        refId     = "A"
        queryType = "instant"
        instant   = true
        expr      = "absent_over_time(${local.recording_rules["REC4"].metric}[${local.alr8_pipeline_silent_s}s])"
      })
    }

    data {
      ref_id         = "B"
      datasource_uid = "__expr__"

      relative_time_range {
        from = 0
        to   = 0
      }

      model = jsonencode({
        refId      = "B"
        type       = "threshold"
        expression = "A"
        conditions = [{ evaluator = { type = "gt", params = [0] } }]
      })
    }
  }
}

# ALR13 over grafanacloud-usage (d012 D5), in its own rule group (s020 P3), linked to its
# stat of DSH6 and to its runbook: logs written and check executions against the Free
# tier's figures, and the query allowances and active series as their use over their limit
# (d012 DI22). No series means the condition does not hold; a failed query notifies as
# DatasourceError with the alert's urgency (d012 D21).
locals {
  alr13_rules = {
    "ALR13 logs" = {
      summary   = "The month's logs are close to the Free tier's limit"
      expr      = "max(grafanacloud_org_logs_usage)"
      threshold = local.alr13_logs_gb
      value     = "{{ printf \"%.1f\" $values.A.Value }} GB"
      text      = "over ${local.alr13_logs_gb} GB"
    }
    "ALR13 checks" = {
      summary   = "The month's synthetic check executions are close to the Free tier's limit"
      expr      = "max(grafanacloud_org_sm_billable_check_executions)"
      threshold = local.alr13_synthetic_executions
      value     = "{{ printf \"%.0f\" $values.A.Value }} executions"
      text      = "over ${local.alr13_synthetic_executions} executions"
    }
    "ALR13 logs queried" = {
      summary   = "The month's logs queries are close to the Free tier's allowance"
      expr      = local.free_tier_use["Logs queried"]
      threshold = local.alr13_percent / 100
      value     = "{{ humanizePercentage $values.A.Value }} of the allowance"
      text      = "over ${local.alr13_percent}% of the allowance"
    }
    "ALR13 metrics queried" = {
      summary   = "The month's metrics queries are close to the Free tier's allowance"
      expr      = local.free_tier_use["Metrics queried"]
      threshold = local.alr13_percent / 100
      value     = "{{ humanizePercentage $values.A.Value }} of the allowance"
      text      = "over ${local.alr13_percent}% of the allowance"
    }
    "ALR13 active series" = {
      summary   = "The active series are close to the Free tier's limit"
      expr      = local.free_tier_use["Active series"]
      threshold = local.alr13_percent / 100
      value     = "{{ humanizePercentage $values.A.Value }} of the limit"
      text      = "over ${local.alr13_percent}% of the limit"
    }
  }
}

resource "grafana_rule_group" "alr13" {
  name             = "ALR13 Free tier use"
  folder_uid       = grafana_folder.monitoring.uid
  interval_seconds = local.event_rules_interval_s

  dynamic "rule" {
    for_each = local.alr13_rules

    content {
      name           = rule.key
      condition      = "B"
      for            = "0s"
      no_data_state  = "OK"
      exec_err_state = "Error"

      labels = { alert_id = "ALR13", urgency = "ticket", component = "grafana" }

      annotations = {
        summary          = rule.value.summary
        value            = rule.value.value
        threshold        = rule.value.text
        runbook_url      = "${local.runbook_base_url}#alr13-grafanas-use-nears-a-limit-of-its-free-tier"
        __dashboardUid__ = jsondecode(grafana_dashboard.monitoring.config_json).uid
        __panelId__      = tostring(local.dsh6_free_tier_stat.id)
      }

      data {
        ref_id         = "A"
        datasource_uid = var.usage_datasource_uid
        query_type     = "instant"

        relative_time_range {
          from = local.event_rules_window_s
          to   = 0
        }

        model = jsonencode({
          refId     = "A"
          queryType = "instant"
          instant   = true
          expr      = rule.value.expr
        })
      }

      data {
        ref_id         = "B"
        datasource_uid = "__expr__"

        relative_time_range {
          from = 0
          to   = 0
        }

        model = jsonencode({
          refId      = "B"
          type       = "threshold"
          expression = "A"
          conditions = [{ evaluator = { type = "gt", params = [rule.value.threshold] } }]
        })
      }
    }
  }
}

# ALR22 over grafanacloud-usage (d012 D22), in its own rule group (s020 P3), linked to its
# panel of DSH6 and to its runbook. The metric counts the failed evaluations of alert and
# recording rules alike, per stack, so the runbook finds the rule by its health. No
# series means nothing failed; a failed query notifies as DatasourceError (d012 D21).
resource "grafana_rule_group" "alr22" {
  name             = "ALR22 Rule evaluations fail"
  folder_uid       = grafana_folder.monitoring.uid
  interval_seconds = local.event_rules_interval_s

  rule {
    name           = "ALR22 Rule evaluations fail"
    condition      = "B"
    for            = "${local.alr22_failing_s}s"
    no_data_state  = "OK"
    exec_err_state = "Error"

    labels = { alert_id = "ALR22", urgency = "ticket", component = "grafana" }

    annotations = {
      summary          = "Grafana's rule evaluations keep failing"
      value            = "{{ printf \"%.3f\" $values.A.Value }} failed evaluations per second"
      threshold        = "failing for ${local.alr22_failing_s / 60} min"
      runbook_url      = "${local.runbook_base_url}#alr22-rule-evaluations-keep-failing"
      __dashboardUid__ = jsondecode(grafana_dashboard.monitoring.config_json).uid
      __panelId__      = tostring(local.dsh6_rule_failures.id)
    }

    data {
      ref_id         = "A"
      datasource_uid = var.usage_datasource_uid
      query_type     = "instant"

      relative_time_range {
        from = local.event_rules_window_s
        to   = 0
      }

      model = jsonencode({
        refId     = "A"
        queryType = "instant"
        instant   = true
        expr      = local.dsh6_rule_failures.targets[0].expr
      })
    }

    data {
      ref_id         = "B"
      datasource_uid = "__expr__"

      relative_time_range {
        from = 0
        to   = 0
      }

      model = jsonencode({
        refId      = "B"
        type       = "threshold"
        expression = "A"
        conditions = [{ evaluator = { type = "gt", params = [0] } }]
      })
    }
  }
}

# The watchdog's rule: its condition always holds, and no data fires it too, so the
# signal reaches the check as long as Grafana evaluates and notifies (d009 D13, A
# watchdog outside Grafana watches its alerting). Its own policy sends it, never IRM.
resource "grafana_rule_group" "watchdog" {
  name             = "watchdog"
  folder_uid       = grafana_folder.monitoring.uid
  interval_seconds = local.event_rules_interval_s

  rule {
    name           = "ALR12"
    condition      = "B"
    for            = "0s"
    no_data_state  = "Alerting"
    exec_err_state = "Alerting"

    labels = {
      alert_id = "ALR12"
      urgency  = "page"
    }

    annotations = {
      summary = "The watchdog's signal: Grafana is evaluating and notifying"
    }

    data {
      ref_id         = "A"
      datasource_uid = "__expr__"

      relative_time_range {
        from = 0
        to   = 0
      }

      model = jsonencode({
        refId      = "A"
        type       = "math"
        expression = "1"
      })
    }

    data {
      ref_id         = "B"
      datasource_uid = "__expr__"

      relative_time_range {
        from = 0
        to   = 0
      }

      model = jsonencode({
        refId      = "B"
        type       = "threshold"
        expression = "A"
        conditions = [{ evaluator = { type = "gt", params = [0] } }]
      })
    }
  }
}
