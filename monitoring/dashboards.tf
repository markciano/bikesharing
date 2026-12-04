# The settings every dashboard shares: D10's defaults (the time range, the system variable,
# the deployment annotations), D19's colours by meaning and the grid of Panel sizes. Each
# dashboard reads them from here, so a setting has one definition (d012 D10, Every
# dashboard shares one layout; D19, Every dashboard gives a colour one meaning; d012,
# Dashboards as code, Panel sizes).

locals {
  # D10's defaults.

  # The window of the daily alerts. The reader widens it up to the 14 days metrics are
  # kept; Grafana opens the saved range again on the next visit.
  dashboard_defaults = {
    time = { from = "now-24h", to = "now" }
  }

  # Shows one system or both on the dashboards whose panels compare them; a panel selects
  # its series with system=~"$system". The systems are read from the metrics, so a new one
  # shows with no change here.
  system_variable = {
    name       = "system"
    label      = "System"
    type       = "query"
    datasource = { type = "prometheus", uid = var.prometheus_datasource_uid }
    query      = "label_values(system)"
    definition = "label_values(system)"
    refresh    = 1
    sort       = 1
    multi      = true
    includeAll = true
    current    = { text = "All", value = "$__all" }
  }

  # Grafana's own annotation, which shows the alerts' state changes on their panels.
  alert_annotation = {
    name       = "Annotations & Alerts"
    builtIn    = 1
    type       = "dashboard"
    datasource = { type = "grafana", uid = "-- Grafana --" }
    enable     = true
    hide       = true
    iconColor  = "rgba(0, 211, 255, 1)"
  }

  # One annotation per component whose events rule carries `version`, by component: it
  # marks a deployment at the first sample of a version with none of it in the day before.
  # The step is at least the rule's interval, and Grafana raises it over a wide range; the
  # look-back ends one step earlier, at $__interval, the step Grafana uses, so each version
  # is marked once whatever the range.
  deployment_annotations = {
    for id, r in local.recording_rules : r.component => {
      name       = "${title(r.component)} deployments"
      datasource = { type = "prometheus", uid = var.prometheus_datasource_uid }
      enable     = true
      iconColor  = local.colours.neutral
      expr = format(
        "count by (version) (%s) unless count by (version) (last_over_time(%s[1d] offset $__interval))",
        r.metric, r.metric,
      )
      step            = "${r.interval_s}s"
      titleFormat     = "${title(r.component)} deployed"
      textFormat      = "{{version}}"
      useValueForTime = false
    } if contains(r.labels, "version")
  }

  # D19's colours, Grafana's named colours. Grafana's named palette has no grey, so unknown
  # takes a mid grey that reads alike in both themes.
  colours = {
    ok      = "green"
    warning = "orange"
    failure = "red"
    unknown = "#808080"
    neutral = "blue"
  }

  # Several series by a label (feed, table, node…).
  colour_by_label = { mode = "palette-classic" }

  # An alert's threshold, drawn as a dashed line in its urgency's colour.
  threshold_colours = {
    ticket = local.colours.warning
    page   = local.colours.failure
  }
  threshold_style = { mode = "dashed" }

  # The grid of Panel sizes: Grafana's 24 columns, a panel 8 high and a stat 4, which
  # shares its panel's line. A line with fewer panels widens them to fill its columns.
  panel_grid = {
    columns     = 24
    height      = 8
    stat_height = 4
  }

  # Each dashboard's panel width: 12, two a line, where the dashboard fits one screen at
  # that width; 8, three a line, otherwise.
  panel_width = {
    DSH1 = 8
    DSH2 = 8
    DSH3 = 8
    DSH4 = 8
    DSH5 = 12
    DSH6 = 12
    DSH7 = 8
    DSH8 = 8
  }

  # How a time series draws: a count as stacked bars of an hour each, so a day reads as 24
  # bars and a wider range as wider ones; a measure as a line, or as points where it has
  # one value per run, which do not add up and leave gaps between runs. A panel with an
  # alert's threshold sets its thresholdsStyle to threshold_style.
  bars = {
    drawStyle       = "bars"
    fillOpacity     = 80
    lineWidth       = 1
    stacking        = { mode = "normal", group = "A" }
    thresholdsStyle = { mode = "off" }
  }
  line = {
    drawStyle       = "line"
    fillOpacity     = 0
    lineWidth       = 1
    stacking        = { mode = "none", group = "A" }
    thresholdsStyle = { mode = "off" }
  }
  points = {
    drawStyle       = "points"
    fillOpacity     = 0
    pointSize       = 5
    showPoints      = "always"
    stacking        = { mode = "none", group = "A" }
    thresholdsStyle = { mode = "off" }
  }
  timeseries_options = {
    legend  = { displayMode = "list", placement = "bottom", showLegend = true }
    tooltip = { mode = "multi", sort = "desc" }
  }

  # The grid of Panel sizes applied to each dashboard. Its file defines its rows, Service
  # before Data, each as lines of panels in its decision's order; a stat shares its panel's
  # line, and `height` places a panel and is not sent to Grafana.
  dashboard_rows = {
    DSH1 = local.dsh1_rows
    DSH2 = local.dsh2_rows
    DSH3 = local.dsh3_rows
    DSH4 = local.dsh4_rows
    DSH5 = local.dsh5_rows
    DSH6 = local.dsh6_rows
  }

  # Each line is as high as its highest panel, and each row starts below the previous one
  # and its one-unit header.
  dashboard_line_heights = {
    for id, rows in local.dashboard_rows : id => [for r in rows : [for l in r.lines : max([for p in l : p.height]...)]]
  }
  dashboard_row_y = {
    for id, rows in local.dashboard_rows : id => [
      for i, r in rows :
      sum(concat([0], [for j in range(i) : 1 + sum(concat([0], local.dashboard_line_heights[id][j]))]))
    ]
  }

  # Each dashboard's panels with their places on the grid, at its own width; a line with
  # fewer panels than that width allows widens them to fill it.
  dashboard_panels = {
    for id, rows in local.dashboard_rows : id => flatten([
      for i, r in rows : concat(
        [{
          id        = r.id
          type      = "row"
          title     = r.title
          collapsed = false
          panels    = []
          gridPos   = { x = 0, y = local.dashboard_row_y[id][i], w = local.panel_grid.columns, h = 1 }
        }],
        flatten([
          for k, l in r.lines : [
            for m, p in l : merge({ for key, v in p : key => v if key != "height" }, {
              gridPos = {
                x = m * max(local.panel_width[id], floor(local.panel_grid.columns / length(l)))
                y = local.dashboard_row_y[id][i] + 1 + sum(concat([0], slice(local.dashboard_line_heights[id][i], 0, k)))
                w = max(local.panel_width[id], floor(local.panel_grid.columns / length(l)))
                h = p.height
              }
            })
          ]
        ]),
      )
    ])
  }
}
