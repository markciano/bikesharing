# ALR6, the error budget burn of one system, as the SRE Workbook's multiwindow,
# multi-burn-rate alert over REC1's series: a level fires when its long and its short
# window both burn the budget faster than its rate (d009, Error budget alerts; d012, ALR6
# over series). The version of the provider is set by the root configuration.

terraform {
  required_providers {
    grafana = {
      source = "grafana/grafana"
    }
  }
}

locals {
  levels = {
    page_1h   = { urgency = "page", burn_rate = 14.4, long = "1h", short = "5m" }
    page_6h   = { urgency = "page", burn_rate = 6, long = "6h", short = "30m" }
    ticket_3d = { urgency = "ticket", burn_rate = 1, long = "3d", short = "6h" }
  }

  # The events ALR6 reads come from the registry, never written by hand. A pass writes
  # one of them for each dynamic feed, so the largest count among a system's feeds is
  # its passes that reached Grafana; a clean minute is an event of the feed that holds
  # the station stock, the minutes DQM7 counts, of info level. REC1 has no level label,
  # so the level is read from the registry, where each event has one (d012, ALR6 over
  # series).
  registry     = jsondecode(file("${path.module}/../../../contracts/log-events.registry.json"))
  events_regex = join("|", sort(distinct([for e in local.registry.events : e.event if contains(e.alerts, "ALR6")])))
  clean_regex  = join("|", sort(distinct([for e in local.registry.events : e.event if contains(e.alerts, "ALR6") && contains(e.levels, "info")])))

  budget = 1 - var.target

  # The error rate over a window: one minus the clean minutes over the passes that reached
  # Grafana, each the sum of REC1's counts over the window. A window with passes and no
  # clean minute has no series for the clean side, so the `or` gives it 0 (a series of the
  # passes' labels times 0): the error rate is then 1, not an empty result that never
  # fires, which would silence the alert in a total outage of a system's captures.
  passes = {
    for window in distinct(flatten([for v in local.levels : [v.long, v.short]])) : window => (
      "max by (system) (sum by (system, feed) (sum_over_time(${var.series}{event=~\"${local.events_regex}\", system=\"${var.system}\"}[${window}])))"
    )
  }
  clean = {
    for window in keys(local.passes) : window => (
      "max by (system) (sum by (system, feed) (sum_over_time(${var.series}{event=~\"${local.clean_regex}\", feed=\"${var.stock_feed}\", system=\"${var.system}\"}[${window}])))"
    )
  }
  error_rate = {
    for window in keys(local.passes) : window => "1 - (${local.clean[window]} or (0 * ${local.passes[window]})) / ${local.passes[window]}"
  }

  # Any series of REC1 within ALR8's silence threshold.
  guard = "sum(count_over_time(${var.series}[${var.capture_silent_s}s]))"
}

resource "grafana_rule_group" "this" {
  name             = "ALR6 ${var.system}"
  folder_uid       = var.folder_uid
  interval_seconds = 60

  dynamic "rule" {
    for_each = local.levels

    content {
      # Paused: the 3-day level reads 3 days of REC1 every minute, which exceeds the Free
      # tier's metrics query allowance (d012 DI27).
      # TODO(T078.2): resume ALR6 once its query cost fits the Free tier's allowance.
      is_paused = true
      name      = "ALR6 ${var.system} ${rule.key}"
      condition = "E"
      for       = "0s"
      # No series means the condition does not hold, not a missing measure.
      no_data_state  = "OK"
      exec_err_state = "Error"

      labels = {
        alert_id  = "ALR6"
        urgency   = rule.value.urgency
        system    = var.system
        component = "capture"
      }

      # The template skips an annotation that is absent. The events link is the LogQL of
      # the passes the alert counts, from REC1's selector; the alert never runs it.
      annotations = {
        summary          = "${var.system} spends its error budget ${rule.value.burn_rate} times faster than it allows"
        value            = "{{ printf \"%.4f\" $values.A.Value }} error rate in ${rule.value.long}"
        threshold        = "over ${rule.value.burn_rate * local.budget} in ${rule.value.long} and ${rule.value.short}"
        checks           = "DQM7"
        catalog_section  = "quality-indicators"
        events_query     = "${var.events_selector} | event=~\"${local.events_regex}\" | system=\"${var.system}\""
        runbook_url      = var.runbook_url
        __dashboardUid__ = var.dashboard_uid
        __panelId__      = tostring(var.panel_id)
      }

      data {
        ref_id         = "A"
        datasource_uid = var.prometheus_datasource_uid
        query_type     = "instant"

        relative_time_range {
          from = 300
          to   = 0
        }

        model = jsonencode({
          refId     = "A"
          queryType = "instant"
          instant   = true
          expr      = local.error_rate[rule.value.long]
        })
      }

      data {
        ref_id         = "B"
        datasource_uid = var.prometheus_datasource_uid
        query_type     = "instant"

        relative_time_range {
          from = 300
          to   = 0
        }

        model = jsonencode({
          refId     = "B"
          queryType = "instant"
          instant   = true
          expr      = local.error_rate[rule.value.short]
        })
      }

      data {
        ref_id         = "C"
        datasource_uid = var.prometheus_datasource_uid
        query_type     = "instant"

        relative_time_range {
          from = 300
          to   = 0
        }

        model = jsonencode({
          refId     = "C"
          queryType = "instant"
          instant   = true
          expr      = local.guard
        })
      }

      # Both windows over the threshold and the guard with data. The guard is a single
      # series with no labels, which Grafana joins with every series of the rates.
      data {
        ref_id         = "D"
        datasource_uid = "__expr__"

        relative_time_range {
          from = 0
          to   = 0
        }

        model = jsonencode({
          refId      = "D"
          type       = "math"
          expression = "($A > ${rule.value.burn_rate * local.budget}) && ($B > ${rule.value.burn_rate * local.budget}) && $C"
        })
      }

      data {
        ref_id         = "E"
        datasource_uid = "__expr__"

        relative_time_range {
          from = 0
          to   = 0
        }

        model = jsonencode({
          refId      = "E"
          type       = "threshold"
          expression = "D"
          conditions = [{ evaluator = { type = "gt", params = [0] } }]
        })
      }
    }
  }
}
