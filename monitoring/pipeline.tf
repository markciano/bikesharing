# The pipeline's folder and recording rules (d012 D4, One event counter per component, and
# one rule per measure). Its rules evaluate once per run, over a window that follows the
# pipeline's cadence and timeout (d012, Recording rule windows).

resource "grafana_folder" "pipeline" {
  title             = "Pipeline"
  parent_folder_uid = grafana_folder.bikesharing.uid
}

# One group per recording rule, so each evaluates on its own (d012, Carried-over inputs).
# Each reads its window of the pipeline's events in Loki and writes its series to the
# metrics data source, which dashboards and alerts read instead of the logs (ADR-0053,
# Monitoring reads metrics from recording rules).
resource "grafana_rule_group" "pipeline_recording" {
  for_each = { for id, r in local.recording_rules : id => r if r.component == "pipeline" }

  name             = each.value.title
  folder_uid       = grafana_folder.pipeline.uid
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
