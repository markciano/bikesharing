# Source's folder and DSH1 Source, which shows the provider as capture sees it: the minutes
# DQM11 gives to the provider, its blocked requests, its response time and its feed index,
# and the pipeline's schema drift (d012 D11, DSH1 Source shows the provider as capture sees
# it). Each panel is one local; the grid, draw styles and colours are the shared ones of
# dashboards.tf.

resource "grafana_folder" "source" {
  title             = "Source"
  parent_folder_uid = grafana_folder.bikesharing.uid
}

locals {
  dsh1_capture_events = local.recording_rules["REC1"].metric

  # REC4's series (d012, Series names); slice 4 adds its rule, so the panel shows no data
  # until then.
  # TODO(T078.2): read REC4's series from recording_rules once slice 4 adds it.
  dsh1_pipeline_events = "pipeline:events:count_run"

  # The failures DQM11 gives to the provider, an HTTP error status or a timeout.
  dsh1_provider_failures = "${local.dsh1_capture_events}{event=\"feed_failed\", error_type=~\"${join("|", local.provider_error_types)}\", system=~\"$system\"}"

  dsh1_datasource = { type = "prometheus", uid = var.prometheus_datasource_uid }

  # Panels, by row. `height` places the panel on the grid and is not sent to Grafana.

  dsh1_provider_minutes = {
    id         = 2
    type       = "timeseries"
    title      = "Provider's minutes (DQM11)"
    height     = local.panel_grid.height
    datasource = local.dsh1_datasource
    interval   = "1h"
    targets = [{
      refId        = "A"
      expr         = "sum by (system, feed, error_type) (sum_over_time(${local.dsh1_provider_failures}[$__interval]))"
      legendFormat = "{{system}} · {{feed}} · {{error_type}}"
    }]
    fieldConfig = { defaults = { color = local.colour_by_label, custom = local.bars }, overrides = [] }
    options     = local.timeseries_options
  }

  # The range the reader chooses, so over 7 days it gives the week's figure.
  dsh1_provider_minutes_total = {
    id         = 3
    type       = "stat"
    title      = "Provider's minutes in the range"
    height     = local.panel_grid.stat_height
    datasource = local.dsh1_datasource
    targets = [{
      refId   = "A"
      expr    = "sum(sum_over_time(${local.dsh1_provider_failures}[$__range]))"
      instant = true
    }]
    fieldConfig = { defaults = { color = { mode = "fixed", fixedColor = local.colours.failure }, unit = "none" }, overrides = [] }
    options = {
      reduceOptions = { calcs = ["lastNotNull"], fields = "", values = false }
      colorMode     = "value"
      graphMode     = "none"
      textMode      = "value"
    }
  }

  dsh1_blocked_requests = {
    id         = 4
    type       = "timeseries"
    title      = "Blocked requests"
    height     = local.panel_grid.height
    datasource = local.dsh1_datasource
    interval   = "1h"
    targets = [{
      refId        = "A"
      expr         = "sum by (system, feed) (sum_over_time(${local.dsh1_capture_events}{event=\"fetch_retried\", system=~\"$system\"}[$__interval]))"
      legendFormat = "{{system}} · {{feed}}"
    }]
    fieldConfig = { defaults = { color = { mode = "fixed", fixedColor = local.colours.warning }, custom = local.bars }, overrides = [] }
    options     = local.timeseries_options
  }

  # The index's events carry no feed, so its series is named `index` beside the feeds.
  dsh1_response_time = {
    id         = 5
    type       = "timeseries"
    title      = "Response time"
    height     = local.panel_grid.height
    datasource = local.dsh1_datasource
    targets = [{
      refId        = "A"
      expr         = "label_replace(max by (system, feed) (${local.recording_rules["REC2"].metric}{system=~\"$system\"}), \"feed\", \"index\", \"feed\", \"\")"
      legendFormat = "{{system}} · {{feed}}"
    }]
    fieldConfig = { defaults = { color = local.colour_by_label, unit = "s", custom = local.line }, overrides = [] }
    options     = local.timeseries_options
  }

  dsh1_feed_index = {
    id         = 6
    type       = "timeseries"
    title      = "Feed index"
    height     = local.panel_grid.height
    datasource = local.dsh1_datasource
    interval   = "1h"
    targets = [{
      refId        = "A"
      expr         = "sum by (system) (sum_over_time(${local.dsh1_capture_events}{event=\"index_rejected\", system=~\"$system\"}[$__interval]))"
      legendFormat = "{{system}}"
    }]
    fieldConfig = { defaults = { color = local.colour_by_label, custom = local.bars }, overrides = [] }
    options     = local.timeseries_options
  }

  # ALR10 fires on any count, so its panel draws no threshold line.
  dsh1_unknown_feeds = {
    id         = 7
    type       = "timeseries"
    title      = "Unknown feeds (ALR10)"
    height     = local.panel_grid.height
    datasource = local.dsh1_datasource
    interval   = "1h"
    targets = [{
      refId        = "A"
      expr         = "sum by (system, unknown_feeds) (sum_over_time(${local.dsh1_capture_events}{event=\"index_refreshed\", unknown_feeds!=\"\", system=~\"$system\"}[$__interval]))"
      legendFormat = "{{system}} · {{unknown_feeds}}"
    }]
    fieldConfig = { defaults = { color = local.colour_by_label, custom = local.bars }, overrides = [] }
    options     = local.timeseries_options
  }

  dsh1_schema_drift = {
    id         = 9
    type       = "timeseries"
    title      = "Schema drift"
    height     = local.panel_grid.height
    datasource = local.dsh1_datasource
    interval   = "1h"
    targets = [{
      refId        = "A"
      expr         = "sum by (system, change) (sum_over_time(${local.dsh1_pipeline_events}{event=\"schema_drift_field\", system=~\"$system\"}[$__interval]))"
      legendFormat = "{{system}} · {{change}}"
    }]
    fieldConfig = { defaults = { color = local.colour_by_label, custom = local.bars }, overrides = [] }
    options     = local.timeseries_options
  }

  # D11's rows, Service before Data, each as lines of panels in D11's order, placed by the
  # shared grid of dashboards.tf. The stat shares its panel's line. IDs are fixed, since an
  # alert's link to its panel cites one.
  dsh1_rows = [
    {
      id    = 1
      title = "Service"
      lines = [
        [local.dsh1_provider_minutes, local.dsh1_provider_minutes_total, local.dsh1_blocked_requests],
        [local.dsh1_response_time, local.dsh1_feed_index, local.dsh1_unknown_feeds],
      ]
    },
    {
      id    = 8
      title = "Data"
      lines = [[local.dsh1_schema_drift]]
    },
  ]
}

resource "grafana_dashboard" "source" {
  folder = grafana_folder.source.uid
  config_json = jsonencode({
    uid         = "dsh1-source"
    title       = "DSH1 Source"
    time        = local.dashboard_defaults.time
    templating  = { list = [local.system_variable] }
    annotations = { list = [local.alert_annotation, local.deployment_annotations["capture"]] }
    panels      = local.dashboard_panels["DSH1"]
  })
}

# ALR10, a feed the provider's index lists and capture does not know (d012 D5): any of
# REC1's index refreshes with a non-empty unknown_feeds over the event rules' window, in
# its own rule group (s020 P3). Capture's sender writes an array field as its JSON text,
# so an empty list is "[]". The system and version come from the series.
resource "grafana_rule_group" "alr10" {
  name             = "ALR10 Unknown feeds"
  folder_uid       = grafana_folder.source.uid
  interval_seconds = local.event_rules_interval_s

  rule {
    name      = "ALR10 Unknown feeds"
    condition = "B"
    for       = "0s"
    # No series is nothing to count; a failed query notifies as DatasourceError with the
    # alert's urgency (d012 D21).
    no_data_state  = "OK"
    exec_err_state = "Error"

    labels = { alert_id = "ALR10", urgency = "ticket", component = "capture" }

    annotations = {
      summary          = "A provider's index lists a feed capture does not know"
      events_query     = "${local.recording_rules["REC1"].selector} | event=~\"${local.alert_event_regex["ALR10"]}\" | unknown_feeds!=\"\" | unknown_feeds!=\"[]\""
      runbook_url      = "${local.runbook_base_url}#alr10-a-providers-index-lists-a-feed-capture-does-not-know"
      __dashboardUid__ = jsondecode(grafana_dashboard.source.config_json).uid
      __panelId__      = tostring(local.dsh1_unknown_feeds.id)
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
        expr      = "sum by (system, version) (sum_over_time(${local.dsh1_capture_events}{event=~\"${local.alert_event_regex["ALR10"]}\", unknown_feeds!=\"\", unknown_feeds!=\"[]\"}[${local.event_rules_window_s / 60}m]))"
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
