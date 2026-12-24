# Capture's folder, recording rules, alerts and DSH2 Capture, which shows its passes, limits
# and completeness (d012 D12, DSH2 Capture shows its passes, limits and completeness): its
# panels read capture's series, and its limits Cloudflare's GraphQL Analytics API through
# Infinity. Each panel is one local; the grid, draw styles and colours are the shared ones
# of dashboards.tf.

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

# REC17, REC1 summed over 5 min, the series that rules over windows longer than 1 h read
# (ADR-0054). It reads REC1 in the metrics data source, not Loki, so it sits outside
# recording_rules. REC1 writes each minute once and never rewrites it, so REC17 reads it
# 1 min behind, the margin for a sample REC1 has just written to become queryable: each
# group evaluates at its own second, and a window read before its last sample arrives
# would miss it for good. Its windows touch, so each of REC1's samples is read once (d012,
# Recording rule windows).
locals {
  rec17 = {
    title      = "REC17 Capture events over 5 min"
    metric     = "capture:events:count5m"
    labels     = ["event", "system", "feed", "error_type"]
    interval_s = 300
    offset_s   = 60
  }
  rec17_expr = "sum by (${join(", ", local.rec17.labels)}) (sum_over_time(${local.recording_rules["REC1"].metric}[${local.rec17.interval_s / 60}m] offset ${local.rec17.offset_s / 60}m))"
}

resource "grafana_rule_group" "rec17" {
  name             = local.rec17.title
  folder_uid       = grafana_folder.capture.uid
  interval_seconds = local.rec17.interval_s

  rule {
    name = local.rec17.title

    record {
      metric                = local.rec17.metric
      from                  = "A"
      target_datasource_uid = var.prometheus_datasource_uid
    }

    data {
      ref_id         = "A"
      datasource_uid = var.prometheus_datasource_uid
      query_type     = "instant"

      relative_time_range {
        from = local.rec17.interval_s + local.rec17.offset_s
        to   = 0
      }

      model = jsonencode({
        refId     = "A"
        queryType = "instant"
        instant   = true
        expr      = local.rec17_expr
      })
    }
  }
}

# ALR6, the error budget burn over REC17: two rule groups per system, from its DQM7 target
# (d009 D7, Capture completeness target per system), its page levels at REC17's step and
# its ticket level every hour (ADR-0054), linked to DSH2's Burn rate panel and to its
# runbook. A new system is one more entry of the variable. The panel draws the module's
# levels, so the link reads the dashboard's UID and the panel's ID from locals, not from
# the dashboard, which would make a cycle.
module "error_budget_alert" {
  source   = "./modules/error_budget_alert"
  for_each = var.dqm7_targets

  system                    = each.key
  target                    = each.value
  folder_uid                = grafana_folder.capture.uid
  group_intervals_s         = { page = local.page_rules_interval_s, ticket = local.ticket_rules_interval_s }
  prometheus_datasource_uid = var.prometheus_datasource_uid
  series                    = local.rec17.metric
  guard_series              = local.recording_rules["REC1"].metric
  events_selector           = local.recording_rules["REC1"].selector
  stock_feed                = local.alr6_stock_feed
  capture_silent_s          = local.alr8_capture_silent_s
  runbook_url               = "${local.runbook_base_url}#alr6-capture-burns-a-systems-monthly-error-budget-at-a-rate-that-would-exhaust-it"
  dashboard_uid             = local.dashboard_uids.DSH2
  panel_id                  = local.dsh2_burn_rate_id
}

locals {
  dsh2_capture_events = local.recording_rules["REC1"].metric
  dsh2_datasource     = { type = "prometheus", uid = var.prometheus_datasource_uid }

  # ALR6's and ALR15's panels read REC17, as the alerts do (d012 D12).
  dsh2_capture_events_5m = local.rec17.metric

  # REC17 has no level label, so an event's level is read from the registry (d012, ALR6
  # over series): ALR6's clean minutes are its events of info level, and ALR15's failures
  # its events of error level.
  dsh2_alr6_clean_events = join("|", sort(distinct([for e in local.registry.events : e.event if contains(e.alerts, "ALR6") && contains(e.levels, "info")])))
  alr15_failure_events   = join("|", sort(distinct([for e in local.registry.events : e.event if contains(e.alerts, "ALR15") && contains(e.levels, "error")])))

  # ALR6's levels are the same for every system, so any instance of the module gives them.
  dsh2_alr6_levels = module.error_budget_alert[keys(var.dqm7_targets)[0]].levels

  # Each system's burn rate in each level's long window, as ALR6 computes its error rate:
  # one minus the clean minutes of the stock feed over the passes, with 0 clean minutes
  # when a window has passes and none; then over the system's budget, one minus its target.
  dsh2_burn_rate_targets = flatten([
    for system, target in var.dqm7_targets : [
      for name, level in local.dsh2_alr6_levels : {
        refId        = "${system}_${name}"
        legendFormat = "{{system}} · ${level.long}"
        expr = format(
          "(1 - (%s or (0 * %s)) / %s) / (1 - %s)",
          "max by (system) (sum by (system, feed) (sum_over_time(${local.dsh2_capture_events_5m}{event=~\"${local.dsh2_alr6_clean_events}\", feed=\"${local.alr6_stock_feed}\", system=\"${system}\", system=~\"$system\"}[${level.long}])))",
          "max by (system) (sum by (system, feed) (sum_over_time(${local.dsh2_capture_events_5m}{event=~\"${local.alert_event_regex["ALR6"]}\", system=\"${system}\", system=~\"$system\"}[${level.long}])))",
          "max by (system) (sum by (system, feed) (sum_over_time(${local.dsh2_capture_events_5m}{event=~\"${local.alert_event_regex["ALR6"]}\", system=\"${system}\", system=~\"$system\"}[${level.long}])))",
          target,
        )
      }
    ]
  ])

  # ALR6's burn rates as threshold steps, in ascending order as Grafana reads them, each in
  # its urgency's colour.
  dsh2_burn_rate_levels = [
    for key in sort([for name, level in local.dsh2_alr6_levels : format("%012.4f %s", level.burn_rate, name)]) :
    local.dsh2_alr6_levels[split(" ", key)[1]]
  ]
  dsh2_burn_rate_steps = [
    for level in local.dsh2_burn_rate_levels : { color = local.threshold_colours[level.urgency], value = level.burn_rate }
  ]

  # ALR15's count over REC17, one definition that the alert reads and its panel draws with
  # the dashboard's system variable: the passes are the largest count of a system's feeds;
  # a dynamic feed's passes with no event are the passes minus its events; the failures
  # given to capture are its failures with an error type that DQM11 does not give to the
  # provider. A feed with no such failure keeps its passes with no event through `or`.
  alr15_expr = {
    for use, matchers in { alert = "", panel = ", system=~\"$system\"" } : use => format(
      "(%[1]s + on (system, feed) (%[2]s)) or %[1]s",
      format(
        "(max by (system) (sum by (system, feed) (sum_over_time(%s{event=~\"%s\"%s}[%s]))) - on (system) group_right () (sum by (system, feed) (sum_over_time(%s{event=~\"%s\", %s%s}[%s]))))",
        local.dsh2_capture_events_5m, local.alert_event_regex["ALR15"], matchers, local.alr15_window,
        local.dsh2_capture_events_5m, local.alert_event_regex["ALR15"], local.dynamic_feeds_filter, matchers, local.alr15_window,
      ),
      "sum by (system, feed) (sum_over_time(${local.dsh2_capture_events_5m}{event=~\"${local.alr15_failure_events}\", error_type!~\"${join("|", local.provider_error_types)}\"${matchers}}[${local.alr15_window}]))",
    )
  }
  alr15_urgency = "ticket"

  # Capture's invocations, read through Infinity from Cloudflare's GraphQL Analytics API
  # (d012, Infinity and the Cloudflare token), with R2's pattern of storage.tf: filtered on
  # the account, on capture's script, named in capture/wrangler.jsonc, and on the panel's
  # time range, which Grafana writes into the query. One script captures both systems, so
  # the limits are not by system. The arguments: any filter besides the script and the time
  # range, and the fields.
  capture_script = "bikesharing-capture"
  capture_invocations_graphql = format(
    "{ viewer { accounts(filter: {accountTag: \"%s\"}) { workersInvocationsAdaptive(limit: 10000, filter: {scriptName: \"%s\", %%sdatetime_geq: \"$${__from:date:iso}\", datetime_lt: \"$${__to:date:iso}\"}) { %%s } } } }",
    var.cloudflare_account_id, local.capture_script,
  )
  capture_invocations_queries = {
    # CPU time's quantiles, and the sums of invocations and subrequests, by hour.
    hourly = format(local.capture_invocations_graphql, "", "dimensions { datetimeHour } sum { requests subrequests } quantiles { cpuTimeP50 cpuTimeP99 }")
    # The invocations cut off for CPU, by hour (DI19).
    cut_off_hourly = format(local.capture_invocations_graphql, "status: \"exceededCpu\", ", "dimensions { datetimeHour } sum { requests }")
    # The same over the whole range, with no dimension, as one row: ALR17's day.
    total         = format(local.capture_invocations_graphql, "", "sum { requests subrequests } quantiles { cpuTimeP50 }")
    cut_off_total = format(local.capture_invocations_graphql, "status: \"exceededCpu\", ", "sum { requests }")
  }
  alr17_urgency = "ticket"

  # JSONata over the response, for Infinity's backend parser: each hour's value is stamped
  # at the hour's end, as a recording rule's sample is, so the bars line up with REC1's.
  dsh2_invocation_rows = "data.viewer.accounts.workersInvocationsAdaptive"
  dsh2_hour_end        = "$fromMillis($toMillis(dimensions.datetimeHour) + 3600000)"
  dsh2_time            = { selector = "time", text = "Time", type = "timestamp" }

  dsh2_infinity = { type = grafana_data_source.cloudflare_analytics.type, uid = grafana_data_source.cloudflare_analytics.uid }

  # What every Infinity query of DSH2 shares: a GraphQL POST to Cloudflare's API with the
  # backend parser, the one alerts can read.
  dsh2_infinity_query = {
    refId      = "A"
    datasource = local.dsh2_infinity
    type       = "graphql"
    source     = "url"
    parser     = "backend"
    url        = "https://api.cloudflare.com/client/v4/graphql"
    format     = "timeseries"
    filters    = []
  }

  # A series of an event takes its meaning's colour, matched by its name in the legend.
  dsh2_colour_by_event = {
    heartbeat_sent   = local.colours.ok
    heartbeat_failed = local.colours.warning
    feed_captured    = local.colours.ok
    feed_failed      = local.colours.failure
  }
  dsh2_event_overrides = {
    for event, colour in local.dsh2_colour_by_event : event => {
      matcher    = { id = "byRegexp", options = ".*${event}.*" }
      properties = [{ id = "color", value = { mode = "fixed", fixedColor = colour } }]
    }
  }

  # Panels, by row. `height` places the panel on the grid and is not sent to Grafana.

  # The heartbeat's events carry no system, so the panel shows both systems' passes as one.
  dsh2_passes = {
    id         = 2
    type       = "timeseries"
    title      = "Passes"
    height     = local.panel_grid.height
    datasource = local.dsh2_datasource
    interval   = "1h"
    targets = [{
      refId        = "A"
      expr         = "sum by (event) (sum_over_time(${local.dsh2_capture_events}{event=~\"heartbeat_failed|heartbeat_sent\"}[$__interval]))"
      legendFormat = "{{event}}"
    }]
    fieldConfig = {
      defaults  = { color = local.colour_by_label, decimals = 0, custom = local.bars }
      overrides = [local.dsh2_event_overrides["heartbeat_sent"], local.dsh2_event_overrides["heartbeat_failed"]]
    }
    options = local.timeseries_options
  }

  # ALR11 fires on any count, so its panel draws no threshold line. The index's events
  # carry no feed, so their series is named `index` beside the feeds.
  dsh2_new_causes = {
    id         = 3
    type       = "timeseries"
    title      = "New causes of a missed minute (ALR11)"
    height     = local.panel_grid.height
    datasource = local.dsh2_datasource
    interval   = "1h"
    targets = [{
      refId        = "A"
      expr         = "label_replace(sum by (system, feed, error_type) (sum_over_time(${local.dsh2_capture_events}{event=~\"${local.alert_event_regex["ALR11"]}\", error_type!~\"${join("|", local.classified_error_types)}\", system=~\"$system\"}[$__interval])), \"feed\", \"index\", \"feed\", \"\")"
      legendFormat = "{{system}} · {{feed}} · {{error_type}}"
    }]
    fieldConfig = { defaults = { color = local.colour_by_label, decimals = 0, custom = local.bars }, overrides = [] }
    options     = local.timeseries_options
  }

  # The limits of capture's Workers (ALR17). Cloudflare gives CPU time in microseconds.
  dsh2_cpu_time = {
    id         = 4
    type       = "timeseries"
    title      = "CPU time (ALR17)"
    height     = local.panel_grid.height
    datasource = local.dsh2_infinity
    targets = [merge(local.dsh2_infinity_query, {
      url_options   = { method = "POST", body_type = "graphql", body_graphql_query = local.capture_invocations_queries.hourly, body_graphql_variables = "{}" }
      root_selector = format(local.infinity_jsonata, "[${local.dsh2_invocation_rows}.{\"time\": ${local.dsh2_hour_end}, \"p50\": quantiles.cpuTimeP50 / 1000, \"p99\": quantiles.cpuTimeP99 / 1000}]")
      columns       = [local.dsh2_time, { selector = "p50", text = "p50", type = "number" }, { selector = "p99", text = "p99", type = "number" }]
    })]
    fieldConfig = {
      defaults = {
        color      = local.colour_by_label
        unit       = "ms"
        custom     = merge(local.line, { thresholdsStyle = local.threshold_style })
        thresholds = { mode = "absolute", steps = [{ color = "transparent", value = null }, { color = local.threshold_colours[local.alr17_urgency], value = local.alr17_cpu_time_ms }] }
      }
      overrides = []
    }
    options = local.timeseries_options
  }

  # The mean per invocation, the sum of subrequests over the sum of invocations, since
  # Cloudflare gives no maximum per invocation (DI18).
  dsh2_subrequests = {
    id         = 5
    type       = "timeseries"
    title      = "Subrequests"
    height     = local.panel_grid.height
    datasource = local.dsh2_infinity
    targets = [merge(local.dsh2_infinity_query, {
      url_options   = { method = "POST", body_type = "graphql", body_graphql_query = local.capture_invocations_queries.hourly, body_graphql_variables = "{}" }
      root_selector = format(local.infinity_jsonata, "[${local.dsh2_invocation_rows}.{\"time\": ${local.dsh2_hour_end}, \"subrequests\": sum.subrequests / sum.requests}]")
      columns       = [local.dsh2_time, { selector = "subrequests", text = "Subrequests per invocation", type = "number" }]
    })]
    fieldConfig = {
      defaults = {
        color      = { mode = "fixed", fixedColor = local.colours.neutral }
        unit       = "none"
        custom     = merge(local.line, { thresholdsStyle = local.threshold_style })
        thresholds = { mode = "absolute", steps = [{ color = "transparent", value = null }, { color = local.threshold_colours[local.alr17_urgency], value = local.alr17_subrequests }] }
      }
      overrides = []
    }
    options = local.timeseries_options
  }

  # A cut-off invocation is a pass that failed, so it takes the failure's colour.
  dsh2_cut_off_invocations = {
    id         = 6
    type       = "timeseries"
    title      = "Cut-off invocations"
    height     = local.panel_grid.height
    datasource = local.dsh2_infinity
    targets = [merge(local.dsh2_infinity_query, {
      url_options   = { method = "POST", body_type = "graphql", body_graphql_query = local.capture_invocations_queries.cut_off_hourly, body_graphql_variables = "{}" }
      root_selector = format(local.infinity_jsonata, "[${local.dsh2_invocation_rows}.{\"time\": ${local.dsh2_hour_end}, \"invocations\": sum.requests}]")
      columns       = [local.dsh2_time, { selector = "invocations", text = "Cut-off invocations", type = "number" }]
    })]
    fieldConfig = { defaults = { color = { mode = "fixed", fixedColor = local.colours.failure }, unit = "short", decimals = 0, custom = local.bars }, overrides = [] }
    options     = local.timeseries_options
  }

  dsh2_minutes = {
    id         = 8
    type       = "timeseries"
    title      = "Captured and missed minutes"
    height     = local.panel_grid.height
    datasource = local.dsh2_datasource
    interval   = "1h"
    targets = [{
      refId        = "A"
      expr         = "sum by (system, feed, event) (sum_over_time(${local.dsh2_capture_events}{event=~\"feed_captured|feed_failed\", system=~\"$system\"}[$__interval]))"
      legendFormat = "{{system}} · {{feed}} · {{event}}"
    }]
    fieldConfig = {
      defaults  = { color = local.colour_by_label, decimals = 0, custom = local.bars }
      overrides = [local.dsh2_event_overrides["feed_captured"], local.dsh2_event_overrides["feed_failed"]]
    }
    options = local.timeseries_options
  }

  # A point every 5 min, ALR6's shortest window, so the 3-day window is not read again
  # every minute of the range. ALR6's module reads its ID.
  dsh2_burn_rate_id = 9
  dsh2_burn_rate = {
    id         = local.dsh2_burn_rate_id
    type       = "timeseries"
    title      = "Burn rate (ALR6)"
    height     = local.panel_grid.height
    datasource = local.dsh2_datasource
    interval   = "5m"
    targets    = local.dsh2_burn_rate_targets
    fieldConfig = {
      defaults = {
        color      = local.colour_by_label
        unit       = "none"
        custom     = merge(local.line, { thresholdsStyle = local.threshold_style })
        thresholds = { mode = "absolute", steps = concat([{ color = "transparent", value = null }], local.dsh2_burn_rate_steps) }
      }
      overrides = []
    }
    options = local.timeseries_options
  }

  # A moving 7-day sum changes slowly, so a point an hour shows it.
  dsh2_given_minutes = {
    id         = 10
    type       = "timeseries"
    title      = "Capture's minutes over 7 days (ALR15)"
    height     = local.panel_grid.height
    datasource = local.dsh2_datasource
    interval   = "1h"
    targets = [{
      refId        = "A"
      expr         = local.alr15_expr.panel
      legendFormat = "{{system}} · {{feed}}"
    }]
    fieldConfig = {
      defaults = {
        color  = local.colour_by_label
        unit   = "none"
        custom = merge(local.line, { thresholdsStyle = local.threshold_style })
        thresholds = {
          mode = "absolute"
          steps = [
            { color = "transparent", value = null },
            { color = local.threshold_colours[local.alr15_urgency], value = local.alr15_minutes_given_to_capture },
          ]
        }
      }
      overrides = []
    }
    options = local.timeseries_options
  }

  # The index's events carry no feed, so its series is named `index` beside the feeds.
  dsh2_response_size = {
    id         = 11
    type       = "timeseries"
    title      = "Response size"
    height     = local.panel_grid.height
    datasource = local.dsh2_datasource
    targets = [{
      refId        = "A"
      expr         = "label_replace(max by (system, feed) (${local.recording_rules["REC3"].metric}{system=~\"$system\"}), \"feed\", \"index\", \"feed\", \"\")"
      legendFormat = "{{system}} · {{feed}}"
    }]
    fieldConfig = { defaults = { color = local.colour_by_label, unit = "decbytes", custom = local.line }, overrides = [] }
    options     = local.timeseries_options
  }

  # D12's rows, Service before Data, each as lines of panels in D12's order, placed by the
  # shared grid of dashboards.tf. Response size, out of the playlist, takes the last line.
  # IDs are fixed, since an alert's link to its panel cites one.
  dsh2_rows = [
    {
      id    = 1
      title = "Service"
      lines = [
        [local.dsh2_passes, local.dsh2_new_causes, local.dsh2_cpu_time],
        [local.dsh2_subrequests, local.dsh2_cut_off_invocations],
      ]
    },
    {
      id    = 7
      title = "Data"
      lines = [
        [local.dsh2_minutes, local.dsh2_burn_rate, local.dsh2_given_minutes],
        [local.dsh2_response_size],
      ]
    },
  ]
}

resource "grafana_dashboard" "capture" {
  folder = grafana_folder.capture.uid
  config_json = jsonencode({
    uid         = local.dashboard_uids.DSH2
    title       = "DSH2 Capture"
    time        = local.dashboard_defaults.time
    templating  = { list = [local.system_variable] }
    annotations = { list = [local.alert_annotation, local.deployment_annotations["capture"]] }
    panels      = local.dashboard_panels["DSH2"]
  })
}

# ALR11 and ALR15 over REC1 (d012 D5), each in its own rule group (s020 P3), linked to its
# panel of DSH2 and to its runbook. No series is nothing to count or measure; a failed
# query notifies as DatasourceError with the alert's urgency (d012 D21). The system, feed,
# error type and version come from the series.

# ALR11, a cause of a missed minute that DQM11 does not classify: any of REC1's failures
# with such an error_type over the event rules' window. A failure with no error_type also
# fires: an unknown cause goes to capture and is reported, the fail-safe default of d009 D9.
resource "grafana_rule_group" "alr11" {
  name             = "ALR11 New causes of a missed minute"
  folder_uid       = grafana_folder.capture.uid
  interval_seconds = local.event_rules_interval_s

  rule {
    name           = "ALR11 New causes of a missed minute"
    condition      = "B"
    for            = "0s"
    no_data_state  = "OK"
    exec_err_state = "Error"

    labels = { alert_id = "ALR11", urgency = "ticket", component = "capture" }

    annotations = {
      summary          = "A pass logged a cause of a missed minute that DQM11 does not classify"
      checks           = "DQM11"
      catalog_section  = "quality-indicators"
      events_query     = "${local.recording_rules["REC1"].selector} | event=~\"${local.alert_event_regex["ALR11"]}\" | error_type!~\"${join("|", local.classified_error_types)}\""
      runbook_url      = "${local.runbook_base_url}#alr11-a-pass-logged-a-cause-of-a-missed-minute-that-dqm11-does-not-classify"
      __dashboardUid__ = jsondecode(grafana_dashboard.capture.config_json).uid
      __panelId__      = tostring(local.dsh2_new_causes.id)
    }

    data {
      ref_id         = "A"
      datasource_uid = var.prometheus_datasource_uid
      query_type     = "instant"

      relative_time_range {
        from = local.event_rules_window_s
        to   = 0
      }

      model = jsonencode({
        refId     = "A"
        queryType = "instant"
        instant   = true
        expr      = "sum by (system, version, feed, error_type) (sum_over_time(${local.dsh2_capture_events}{event=~\"${local.alert_event_regex["ALR11"]}\", error_type!~\"${join("|", local.classified_error_types)}\"}[${local.event_rules_window_s / 60}m]))"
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

# ALR15, a feed's minutes given to capture over its window above the share of DQM11's
# target, the expression its panel draws. Its 7 days read REC17 every hour (ADR-0054).
resource "grafana_rule_group" "alr15" {
  name             = "ALR15 Capture's minutes over 7 days"
  folder_uid       = grafana_folder.capture.uid
  interval_seconds = local.daily_rules_interval_s

  rule {
    name           = "ALR15 Capture's minutes over 7 days"
    condition      = "B"
    for            = "0s"
    no_data_state  = "OK"
    exec_err_state = "Error"

    labels = { alert_id = "ALR15", urgency = local.alr15_urgency, component = "capture" }

    annotations = {
      summary          = "A feed's minutes given to capture over ${local.alr15_window} are above the target's share"
      value            = "{{ printf \"%.0f\" $values.A.Value }} minutes in ${local.alr15_window}"
      threshold        = "over ${local.alr15_minutes_given_to_capture} minutes"
      checks           = "DQM11"
      catalog_section  = "quality-indicators"
      events_query     = "${local.recording_rules["REC1"].selector} | event=~\"${local.alert_event_regex["ALR15"]}\""
      runbook_url      = "${local.runbook_base_url}#alr15-a-feeds-minutes-given-to-capture-over-the-last-7-days-exceed-the-7-day-share-of-dqm11s-target"
      __dashboardUid__ = jsondecode(grafana_dashboard.capture.config_json).uid
      __panelId__      = tostring(local.dsh2_given_minutes.id)
    }

    data {
      ref_id         = "A"
      datasource_uid = var.prometheus_datasource_uid
      query_type     = "instant"

      relative_time_range {
        from = local.event_rules_window_s
        to   = 0
      }

      model = jsonencode({
        refId     = "A"
        queryType = "instant"
        instant   = true
        expr      = local.alr15_expr.alert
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
        conditions = [{ evaluator = { type = "gt", params = [local.alr15_minutes_given_to_capture] } }]
      })
    }
  }
}

locals {
  # ALR17's measures over capture's invocations of the last day (d012 D5), each a rule that
  # links the DSH2 panel drawing it: the harm, any invocation cut off for CPU; and the early
  # signals, CPU time's p50 and the mean subrequests per invocation (DI18). `expr` is the
  # JSONata of the measure's one value, returned in the column `column`. A row with no
  # invocation is dropped, so the rule has no series rather than a division by zero.
  alr17_rules = {
    "ALR17 cut-off invocations" = {
      summary   = "Capture had invocations cut off for exceeding their CPU time"
      query     = local.capture_invocations_queries.cut_off_total
      column    = "invocations"
      expr      = "sum.requests"
      value     = "{{ printf \"%.0f\" $values.A.Value }} invocations in 24 h"
      threshold = 0
      unit      = ""
      panel     = local.dsh2_cut_off_invocations.id
    }
    "ALR17 CPU time" = {
      summary   = "Capture's CPU time per invocation nears its limit"
      query     = local.capture_invocations_queries.total
      column    = "p50"
      expr      = "quantiles.cpuTimeP50 / 1000"
      value     = "p50 of {{ printf \"%.2f\" $values.A.Value }} ms in 24 h"
      threshold = local.alr17_cpu_time_ms
      unit      = " ms"
      panel     = local.dsh2_cpu_time.id
    }
    "ALR17 subrequests" = {
      summary   = "Capture's subrequests per invocation near their limit"
      query     = local.capture_invocations_queries.total
      column    = "subrequests"
      expr      = "sum.subrequests / sum.requests"
      value     = "{{ printf \"%.1f\" $values.A.Value }} per invocation in 24 h"
      threshold = local.alr17_subrequests
      unit      = ""
      panel     = local.dsh2_subrequests.id
    }
  }

  # ALR17 reads a day, the window of D5's measured p50, so an hourly evaluation is enough for
  # a ticket and spares Cloudflare's API a call a minute.
  alr17_window_s   = 86400
  alr17_interval_s = 3600
}

# ALR17, capture's invocations near the Workers limits of the Free plan, read through
# Infinity as a table of one row with no time column, so the rule sees one number.
resource "grafana_rule_group" "alr17" {
  name             = "ALR17 Capture nears its Workers limits"
  folder_uid       = grafana_folder.capture.uid
  interval_seconds = local.alr17_interval_s

  dynamic "rule" {
    for_each = local.alr17_rules

    content {
      name           = rule.key
      condition      = "B"
      for            = "0s"
      no_data_state  = "OK"
      exec_err_state = "Error"

      labels = { alert_id = "ALR17", urgency = local.alr17_urgency, component = "capture" }

      annotations = {
        summary          = rule.value.summary
        value            = rule.value.value
        threshold        = "over ${rule.value.threshold}${rule.value.unit}"
        runbook_url      = "${local.runbook_base_url}#alr17-capture-nears-its-workers-limits"
        __dashboardUid__ = jsondecode(grafana_dashboard.capture.config_json).uid
        __panelId__      = tostring(rule.value.panel)
      }

      data {
        ref_id         = "A"
        datasource_uid = grafana_data_source.cloudflare_analytics.uid

        relative_time_range {
          from = local.alr17_window_s
          to   = 0
        }

        model = jsonencode(merge(local.dsh2_infinity_query, {
          format        = "table"
          url_options   = { method = "POST", body_type = "graphql", body_graphql_query = rule.value.query, body_graphql_variables = "{}" }
          root_selector = format(local.infinity_jsonata, "[${local.dsh2_invocation_rows}[sum.requests > 0].{\"${rule.value.column}\": ${rule.value.expr}}]")
          columns       = [{ selector = rule.value.column, text = rule.value.column, type = "number" }]
        }))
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
