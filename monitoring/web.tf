# The web's monitoring.

resource "grafana_folder" "web" {
  title             = "Web"
  parent_folder_uid = grafana_folder.bikesharing.uid
}

# ALR3 over REC4 (d012 D5), in its own rule group (s020 P3): a failed deployment of the page
# by any of REC4's samples over the window. The pipeline deploys the page, so the event and
# the component are its own. No series is nothing to count; a failed query notifies as
# DatasourceError with the alert's urgency (d012 D21). The event holds no system, so the
# system label is empty, and the version comes from the series.
resource "grafana_rule_group" "alr3" {
  name             = "ALR3 Failed page deployments"
  folder_uid       = grafana_folder.web.uid
  interval_seconds = local.event_rules_interval_s

  rule {
    name           = "ALR3 Failed page deployments"
    condition      = "B"
    for            = "0s"
    no_data_state  = "OK"
    exec_err_state = "Error"

    labels = { alert_id = "ALR3", urgency = "ticket", component = "pipeline" }

    annotations = {
      summary      = "The page's deployment failed"
      events_query = "${local.recording_rules["REC4"].selector} | event=~\"${local.alert_event_regex["ALR3"]}\""
      runbook_url  = "${local.runbook_base_url}#alr3-the-pages-deployment-failed"
    }

    data {
      ref_id         = "A"
      datasource_uid = var.prometheus_datasource_uid
      query_type     = "instant"

      relative_time_range {
        from = local.pipeline_rule_interval_s
        to   = 0
      }

      model = jsonencode({
        refId     = "A"
        queryType = "instant"
        instant   = true
        expr      = "sum by (system, version) (sum_over_time(${local.recording_rules["REC4"].metric}{event=~\"${local.alert_event_regex["ALR3"]}\"}[${local.pipeline_alert_window}]))"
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

# ALR4's synthetic check: a scripted k6 check that reads each file the page serves from
# three probes and measures the age of its data (d009, Synthetic check). The failures it
# reports reach ALR4 through the Prometheus data source.

# The probes' IDs exist only in Grafana, so each name of the variable is looked up.
data "grafana_synthetic_monitoring_probes" "main" {}

resource "grafana_synthetic_monitoring_check" "published_file_age" {
  for_each = toset(var.published_files)

  job       = "${local.synthetic_check_job_prefix}${each.key}"
  target    = "${var.page_base_url}/${each.key}"
  enabled   = true
  frequency = local.synthetic_check_frequency_s * 1000
  timeout   = local.synthetic_check_timeout_ms
  probes    = [for name in var.probes : data.grafana_synthetic_monitoring_probes.main.probes[name]]

  settings {
    scripted {
      # The script has no access to Terraform's variables, so its configuration is
      # written before it as a constant.
      script = "const CONFIG = ${jsonencode({
        url       = "${var.page_base_url}/${each.key}"
        max_age_s = local.alr4_max_age_s
      })};\n${file("${path.module}/checks/published_file_age.js")}"
    }
  }
}
