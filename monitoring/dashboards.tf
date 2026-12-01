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
  # The step is the rule's interval and the look-back ends one interval earlier, so each
  # version is marked once.
  deployment_annotations = {
    for id, r in local.recording_rules : r.component => {
      name       = "${title(r.component)} deployments"
      datasource = { type = "prometheus", uid = var.prometheus_datasource_uid }
      enable     = true
      iconColor  = local.colours.neutral
      expr = format(
        "count by (version) (%s) unless count by (version) (last_over_time(%s[1d] offset %ds))",
        r.metric, r.metric, r.interval_s,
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
}
