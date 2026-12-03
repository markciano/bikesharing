# Monitoring's folder and the alerts on the monitoring itself: the copy of each component's
# events to Grafana, and Grafana's own evaluation.

resource "grafana_folder" "monitoring" {
  title             = "Monitoring"
  parent_folder_uid = grafana_folder.bikesharing.uid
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
      summary      = "A component sends no events to Grafana"
      threshold    = "no event in ${(local.alr8_capture_silent_s + local.capture_rule_offset_s) / 60} min"
      events_query = local.recording_rules["REC1"].selector
      runbook_url  = "${local.runbook_base_url}#alr8-a-component-sends-no-events-to-grafana"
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
  interval_seconds = local.event_rules_interval_s

  rule {
    name           = "ALR8 Pipeline sends no events"
    condition      = "B"
    for            = "0s"
    no_data_state  = "OK"
    exec_err_state = "Error"

    labels = { alert_id = "ALR8", urgency = "ticket", component = "pipeline" }

    annotations = {
      summary      = "A component sends no events to Grafana"
      threshold    = "no event in ${(local.alr8_pipeline_silent_s + local.pipeline_rule_offset_s) / 60} min"
      events_query = local.recording_rules["REC4"].selector
      runbook_url  = "${local.runbook_base_url}#alr8-a-component-sends-no-events-to-grafana"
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

# The watchdog's rule: its condition always holds, and no data fires it too, so the
# signal reaches the check as long as Grafana evaluates and notifies (d009 D13, A
# watchdog outside Grafana watches its alerting). Its own policy sends it, never IRM.
resource "grafana_rule_group" "watchdog" {
  name             = "watchdog"
  folder_uid       = grafana_folder.alerts.uid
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
