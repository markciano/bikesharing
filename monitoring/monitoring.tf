# The alerts on the monitoring itself.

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
