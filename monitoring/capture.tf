# Capture's folder, recording rules and alerts.

resource "grafana_folder" "capture" {
  title             = "Capture"
  parent_folder_uid = grafana_folder.bikesharing.uid
}

# One group per recording rule, so each evaluates on its own (d012, Carried-over inputs).
# Each reads its window of capture's events in Loki and writes its series to the metrics
# data source, which dashboards and alerts read instead of the logs (ADR-0053, Monitoring
# reads metrics from recording rules).
resource "grafana_rule_group" "capture_recording" {
  for_each = { for id, r in local.recording_rules : id => r if r.component == "capture" }

  name             = each.value.title
  folder_uid       = grafana_folder.capture.uid
  interval_seconds = each.value.interval_s

  rule {
    name = each.value.title

    record {
      metric                = each.value.metric
      from                  = "A"
      target_datasource_uid = var.prometheus_datasource_uid
    }

    data {
      ref_id         = "A"
      datasource_uid = var.loki_datasource_uid
      # Grafana stores the model's queryType here too; unset, every plan would propose
      # removing it.
      query_type = "instant"

      # The expression's `offset` sets the window; the range only has to hold it, and
      # ends at now, the fixed form Grafana supports.
      relative_time_range {
        from = each.value.interval_s + each.value.offset_s
        to   = 0
      }

      model = jsonencode({
        refId     = "A"
        queryType = "instant"
        expr      = each.value.expr
      })
    }
  }
}

# ALR6, the error budget burn: one rule group per system, from its DQM7 target (d009 D7,
# Capture completeness target per system). A new system is one more entry of the
# variable.
module "error_budget_alert" {
  source   = "./modules/error_budget_alert"
  for_each = var.dqm7_targets

  system              = each.key
  target              = each.value
  folder_uid          = grafana_folder.alerts.uid
  loki_datasource_uid = var.loki_datasource_uid
  stock_feed          = local.alr6_stock_feed
  capture_silent_s    = local.alr8_capture_silent_s
  paused              = contains(local.paused_alerts, "ALR6")
}
