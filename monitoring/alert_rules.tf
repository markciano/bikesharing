# The alerts' folder and the `thresholds` rule group, whose alerts belong to several
# components; the other alerts are in their component's file. Each rule here carries
# `alert_id`, `urgency` and the annotations the message template reads, and its query names
# no system, so a new system needs no change (d009 D3, D4, R41).

resource "grafana_folder" "alerts" {
  title = "Bike sharing alerts"
}

# Alerts whose rules stay defined but Grafana does not evaluate: their queries read days
# of logs every minute, so they are paused until their cost is reviewed.
# TODO(T078): review the cost of ALR6's queries and resume it.
locals {
  paused_alerts = ["ALR6"]

  # The catalog that holds each alert's runbook; an alert's runbook_url adds its entry's
  # anchor (d012 D8, Each alert links to its runbook in the catalog).
  runbook_base_url = "${var.github_base_url}/blob/main/docs/observability.md"
}

# The cadence and window of the alerts that fire on an event, which every component's file
# reads.

locals {
  # Evaluated every minute over the last 5 min, so an event that reaches Loki a few
  # minutes late still falls in a window.
  event_rules_interval_s = 60
  event_rules_window_s   = 300

  # The error types of capture's failures that d009 D9's table gives a cause: an HTTP
  # error status, a timeout reaching the provider and a failed write to R2. Any other
  # is a cause the table does not list, which ALR11 reports.
  classified_error_types = ["http", "timeout", "write"]
}

# Rules that fire on a count or a measure over a window. Each rule is one query (A) and
# its threshold (B).

locals {
  # The causes d009 D9 gives to the provider; every other failure of a feed is a minute
  # given to capture, so ALR15 counts it.
  provider_error_types = ["http", "timeout"]

  dynamic_feeds_filter = "feed=~\"${join("|", local.capture_dynamic_feeds)}\""

  # Fields every rule defines, so the rules share one type.
  threshold_rules = {
    # A failing probe has `probe_success` 0 for its latest result, read over two
    # cadences of the check so that one late result is still seen; the rule fires when
    # more probes fail than one, so a single probe's network never pages (d009 D14).
    ALR4 = {
      alert_id        = "ALR4"
      urgency         = "page"
      summary         = "A file the page serves has data older than its target, or cannot be read"
      datasource_uid  = var.prometheus_datasource_uid
      expr            = "sum by (job, instance) (1 - last_over_time(probe_success{job=~\"${local.synthetic_check_job_prefix}.+\"}[${local.synthetic_check_frequency_s * 2 / 60}m]))"
      threshold       = local.alr4_probes_to_confirm - 1
      value           = "{{ printf \"%.0f\" $values.A.Value }} of ${length(var.probes)} probes failing"
      threshold_text  = "at least ${local.alr4_probes_to_confirm} probes"
      events_query    = ""
      checks          = "DQM10"
      catalog_section = "quality-indicators"
      labels          = { component = "page" }
    }
    "ALR13 logs" = {
      alert_id        = "ALR13"
      urgency         = "ticket"
      summary         = "The month's logs are close to the Free tier's limit"
      datasource_uid  = var.usage_datasource_uid
      expr            = "max(grafanacloud_org_logs_usage)"
      threshold       = local.alr13_logs_gb
      value           = "{{ printf \"%.1f\" $values.A.Value }} GB"
      threshold_text  = "over ${local.alr13_logs_gb} GB"
      events_query    = ""
      checks          = ""
      catalog_section = ""
      labels          = { component = "grafana" }
    }
    "ALR13 checks" = {
      alert_id        = "ALR13"
      urgency         = "ticket"
      summary         = "The month's synthetic check executions are close to the Free tier's limit"
      datasource_uid  = var.usage_datasource_uid
      expr            = "max(grafanacloud_org_sm_billable_check_executions)"
      threshold       = local.alr13_synthetic_executions
      value           = "{{ printf \"%.0f\" $values.A.Value }} executions"
      threshold_text  = "over ${local.alr13_synthetic_executions} executions"
      events_query    = ""
      checks          = ""
      catalog_section = ""
      labels          = { component = "grafana" }
    }
  }
}

resource "grafana_rule_group" "thresholds" {
  name             = "thresholds"
  folder_uid       = grafana_folder.alerts.uid
  interval_seconds = local.event_rules_interval_s

  dynamic "rule" {
    for_each = local.threshold_rules

    content {
      name      = rule.key
      condition = "B"
      for       = "0s"
      is_paused = contains(local.paused_alerts, rule.value.alert_id)
      # No series means the condition does not hold, not a missing measure.
      no_data_state  = "OK"
      exec_err_state = "Error"

      labels = merge({ alert_id = rule.value.alert_id, urgency = rule.value.urgency }, rule.value.labels)

      # The template skips an annotation that is absent, so empty ones are left out.
      annotations = {
        for k, v in {
          summary         = rule.value.summary
          value           = rule.value.value
          threshold       = rule.value.threshold_text
          checks          = rule.value.checks
          catalog_section = rule.value.catalog_section
          events_query    = rule.value.events_query
        } : k => v if v != ""
      }

      data {
        ref_id         = "A"
        datasource_uid = rule.value.datasource_uid
        query_type     = "instant"

        relative_time_range {
          from = local.event_rules_window_s
          to   = 0
        }

        # `instant` serves a Prometheus-type data source and `queryType` a Loki one.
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
