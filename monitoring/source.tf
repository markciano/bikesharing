# Source's folder and DSH1 Source, which shows the provider as capture sees it: the minutes
# DQM11 gives to the provider, its blocked requests, its response time and its feed index,
# and the pipeline's schema drift (d012 D11, DSH1 Source shows the provider as capture sees
# it). Each panel is one local; the layout and colours are the shared ones of
# dashboards.tf.

resource "grafana_folder" "source" {
  title             = "Source"
  parent_folder_uid = grafana_folder.bikesharing.uid
}

locals {
  dsh1_capture_events = local.recording_rules["REC1"].metric

  # REC4's series, named by d012, Series names; slice 4 adds the rule, so the panel shows
  # no data until then.
  # TODO(T078.2): read REC4's series from recording_rules once slice 4 adds it.
  dsh1_pipeline_events = "pipeline:events:count_run"

  # The failures DQM11 gives to the provider, an HTTP error status or a timeout.
  dsh1_provider_failures = "${local.dsh1_capture_events}{event=\"feed_failed\", error_type=~\"${join("|", local.provider_error_types)}\", system=~\"$system\"}"

  dsh1_datasource = { type = "prometheus", uid = var.prometheus_datasource_uid }

  # A count shows as stacked bars of an hour each, so a day reads as 24 bars and a wider
  # range as wider ones; a measure shows as a line.
  dsh1_bars = {
    drawStyle       = "bars"
    fillOpacity     = 80
    lineWidth       = 1
    stacking        = { mode = "normal", group = "A" }
    thresholdsStyle = { mode = "off" }
  }
  dsh1_line = {
    drawStyle       = "line"
    fillOpacity     = 0
    lineWidth       = 1
    stacking        = { mode = "none", group = "A" }
    thresholdsStyle = { mode = "off" }
  }
  dsh1_timeseries_options = {
    legend  = { displayMode = "list", placement = "bottom", showLegend = true }
    tooltip = { mode = "multi", sort = "desc" }
  }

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
    fieldConfig = { defaults = { color = local.colour_by_label, custom = local.dsh1_bars }, overrides = [] }
    options     = local.dsh1_timeseries_options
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
    fieldConfig = { defaults = { color = { mode = "fixed", fixedColor = local.colours.warning }, custom = local.dsh1_bars }, overrides = [] }
    options     = local.dsh1_timeseries_options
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
    fieldConfig = { defaults = { color = local.colour_by_label, unit = "s", custom = local.dsh1_line }, overrides = [] }
    options     = local.dsh1_timeseries_options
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
    fieldConfig = { defaults = { color = local.colour_by_label, custom = local.dsh1_bars }, overrides = [] }
    options     = local.dsh1_timeseries_options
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
    fieldConfig = { defaults = { color = local.colour_by_label, custom = local.dsh1_bars }, overrides = [] }
    options     = local.dsh1_timeseries_options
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
    fieldConfig = { defaults = { color = local.colour_by_label, custom = local.dsh1_bars }, overrides = [] }
    options     = local.dsh1_timeseries_options
  }

  # D11's rows, Service before Data, each as lines of panels in D11's order. The stat shares
  # its panel's line. IDs are fixed, since an alert's link to its panel cites one.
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

  # Each line is as high as its highest panel, and each row starts below the previous one
  # and its one-unit header.
  dsh1_line_heights = [for r in local.dsh1_rows : [for l in r.lines : max([for p in l : p.height]...)]]
  dsh1_row_y = [
    for i, r in local.dsh1_rows :
    sum(concat([0], [for j in range(i) : 1 + sum(concat([0], local.dsh1_line_heights[j]))]))
  ]

  # A line with fewer panels than the dashboard's width allows widens them to fill it.
  dsh1_panels = flatten([
    for i, r in local.dsh1_rows : concat(
      [{
        id        = r.id
        type      = "row"
        title     = r.title
        collapsed = false
        panels    = []
        gridPos   = { x = 0, y = local.dsh1_row_y[i], w = local.panel_grid.columns, h = 1 }
      }],
      flatten([
        for k, l in r.lines : [
          for m, p in l : merge({ for key, v in p : key => v if key != "height" }, {
            gridPos = {
              x = m * max(local.panel_width["DSH1"], floor(local.panel_grid.columns / length(l)))
              y = local.dsh1_row_y[i] + 1 + sum(concat([0], slice(local.dsh1_line_heights[i], 0, k)))
              w = max(local.panel_width["DSH1"], floor(local.panel_grid.columns / length(l)))
              h = p.height
            }
          })
        ]
      ]),
    )
  ])
}

resource "grafana_dashboard" "source" {
  folder = grafana_folder.source.uid
  config_json = jsonencode({
    uid         = "dsh1-source"
    title       = "DSH1 Source"
    time        = local.dashboard_defaults.time
    templating  = { list = [local.system_variable] }
    annotations = { list = [local.alert_annotation, local.deployment_annotations["capture"]] }
    panels      = local.dsh1_panels
  })
}
