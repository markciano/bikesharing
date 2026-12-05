# The settings every dashboard shares: D10's defaults (the time range, the system variable,
# the deployment annotations), D19's colours by meaning and the grid of Panel sizes. Each
# dashboard reads them from here, so a setting has one definition (d012 D10, Every
# dashboard shares one layout; D19, Every dashboard gives a colour one meaning; d012,
# Dashboards as code, Panel sizes).

locals {
  # Each dashboard's uid, fixed so that a link to it holds. Every dashboard reads its own
  # here, and DSH7 links to the others with it, since reading it from their config would
  # make the shared grid depend on itself.
  dashboard_uids = {
    DSH1 = "dsh1-source"
    DSH2 = "dsh2-capture"
    DSH3 = "dsh3-storage"
    DSH4 = "dsh4-pipeline"
    DSH5 = "dsh5-web"
    DSH6 = "dsh6-monitoring"
    DSH7 = "dsh7-home"
  }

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
    DSH7 = local.dsh7_rows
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

  # DSH7 Home (d012 D17, DSH7 Home shows each component's status and key figure): one card
  # per component in D10's order, three a line, each a status above its key figure, both
  # linking to the component's dashboard.
  dsh7_prometheus = { type = "prometheus", uid = var.prometheus_datasource_uid }

  # A status reads GRAFANA_ALERTS, where Grafana Cloud writes each firing or pending alert
  # with its labels (docs/sources/grafana-cloud.md, Alerting; d012 DI23): 2 when a page of
  # the component's folder fires, 1 when a ticket does, 0 when none does; -1 when ALR12's
  # series is missing, since the watchdog always fires and the states are then unknown.
  # The watchdog fires with urgency page, so Monitoring's card leaves it out.
  dsh7_cards = [
    { name = "Source", dashboard = "DSH1", folder = grafana_folder.source.title, filter = "" },
    { name = "Capture", dashboard = "DSH2", folder = grafana_folder.capture.title, filter = "" },
    { name = "Storage", dashboard = "DSH3", folder = grafana_folder.storage.title, filter = "" },
    { name = "Pipeline", dashboard = "DSH4", folder = grafana_folder.pipeline.title, filter = "" },
    { name = "Web", dashboard = "DSH5", folder = grafana_folder.web.title, filter = "" },
    { name = "Monitoring", dashboard = "DSH6", folder = grafana_folder.monitoring.title, filter = ", alert_id!=\"ALR12\"" },
  ]
  dsh7_watchdog = "count(GRAFANA_ALERTS{alertstate=\"firing\", alert_id=\"ALR12\"})"

  dsh7_status_thresholds = {
    mode = "absolute"
    steps = [
      { color = local.colours.unknown, value = null },
      { color = local.colours.ok, value = 0 },
      { color = local.threshold_colours.ticket, value = 1 },
      { color = local.threshold_colours.page, value = 2 },
    ]
  }
  dsh7_status_mappings = [{
    type = "value"
    options = {
      "-1" = { text = "Unknown", color = local.colours.unknown, index = 0 }
      "0"  = { text = "OK", color = local.colours.ok, index = 1 }
      "1"  = { text = "Ticket firing", color = local.threshold_colours.ticket, index = 2 }
      "2"  = { text = "Page firing", color = local.threshold_colours.page, index = 3 }
    }
  }]

  # Each card's panel IDs: its line's statuses, then its line's key figures.
  dsh7_status_id = { for i, c in local.dsh7_cards : c.name => 2 + floor(i / 3) * 6 + i % 3 }

  dsh7_status = {
    for c in local.dsh7_cards : c.name => {
      id         = local.dsh7_status_id[c.name]
      type       = "stat"
      title      = c.name
      height     = local.panel_grid.stat_height
      datasource = local.dsh7_prometheus
      links      = [{ title = "${c.name} dashboard", url = "/d/${local.dashboard_uids[c.dashboard]}" }]
      targets = [{
        refId   = "A"
        instant = true
        expr = format(
          "(2 * clamp_max(count(%s), 1) or clamp_max(count(%s), 1) or vector(0)) and on() %s or on() vector(-1)",
          "GRAFANA_ALERTS{alertstate=\"firing\", grafana_folder=\"${c.folder}\"${c.filter}, urgency=\"page\"}",
          "GRAFANA_ALERTS{alertstate=\"firing\", grafana_folder=\"${c.folder}\"${c.filter}, urgency=\"ticket\"}",
          local.dsh7_watchdog,
        )
      }]
      fieldConfig = {
        defaults  = { color = { mode = "thresholds" }, thresholds = local.dsh7_status_thresholds, mappings = local.dsh7_status_mappings }
        overrides = []
      }
      options = {
        reduceOptions = { calcs = ["lastNotNull"], fields = "", values = false }
        colorMode     = "background"
        graphMode     = "none"
        textMode      = "value"
      }
    }
  }

  # Each key figure reads what its dashboard reads, over the dashboard's range and with no
  # system variable, except Storage's, ALR18's three measures over the last 30 days, each
  # as its share of its free tier, and Monitoring's, the month's use of each Free tier limit.
  # Clean minutes are the worst system's, each against its own passes as ALR6 counts them.
  dsh7_clean_minutes = "max by (system) (sum by (system, feed) (sum_over_time(${local.dsh2_capture_events}{event=~\"${local.dsh2_alr6_clean_events}\", feed=\"${local.alr6_stock_feed}\"}[$__range])))"
  dsh7_passes        = "max by (system) (sum by (system, feed) (sum_over_time(${local.dsh2_capture_events}{event=~\"${local.alert_event_regex["ALR6"]}\"}[$__range])))"
  dsh7_runs          = "sum(sum_over_time(${local.dsh4_events}{event=\"run_finished\"%s}[$__range]))"

  dsh7_key_figures = {
    Source = {
      title      = "Provider's minutes (DQM11)"
      datasource = local.dsh7_prometheus
      unit       = "none"
      expr       = "sum(sum_over_time(${local.dsh1_capture_events}{event=\"feed_failed\", error_type=~\"${join("|", local.provider_error_types)}\"}[$__range]))"
    }
    Capture = {
      title      = "Clean minutes (DQM7)"
      datasource = local.dsh7_prometheus
      unit       = "percentunit"
      expr       = format("min((%s or (0 * %s)) / %s)", local.dsh7_clean_minutes, local.dsh7_passes, local.dsh7_passes)
    }
    Pipeline = {
      title      = "Runs that succeeded"
      datasource = local.dsh7_prometheus
      unit       = "percentunit"
      expr       = format("%s / %s", format(local.dsh7_runs, ", outcome=\"succeeded\""), format(local.dsh7_runs, ""))
    }
    Web = {
      title      = "Published file checks that passed"
      datasource = local.dsh7_prometheus
      unit       = "percentunit"
      expr       = "avg(avg_over_time(probe_success${local.dsh5_checks}[$__range]))"
    }
    Monitoring = {
      title      = "Free tier used this month"
      datasource = local.dsh6_usage
      unit       = "percentunit"
      expr       = format("max(%s)", join(" or ", [for m in local.free_tier_measures : "label_replace(${local.free_tier_use[m]}, \"measure\", \"${m}\", \"\", \"\")"]))
    }
  }

  dsh7_key_figure_style = {
    type   = "stat"
    height = local.panel_grid.stat_height
    fieldConfig = {
      defaults = {
        color = { mode = "fixed", fixedColor = "text" }
        mappings = [{
          type    = "special"
          options = { match = "null+nan", result = { text = "No data", color = local.colours.unknown, index = 0 } }
        }]
      }
      overrides = []
    }
    options = {
      reduceOptions = { calcs = ["lastNotNull"], fields = "", values = false }
      colorMode     = "value"
      graphMode     = "none"
      textMode      = "value"
    }
  }

  dsh7_key_figure = merge(
    {
      for c in local.dsh7_cards : c.name => merge(local.dsh7_key_figure_style, {
        id          = local.dsh7_status_id[c.name] + 3
        title       = local.dsh7_key_figures[c.name].title
        datasource  = local.dsh7_key_figures[c.name].datasource
        links       = local.dsh7_status[c.name].links
        targets     = [{ refId = "A", instant = true, expr = local.dsh7_key_figures[c.name].expr }]
        fieldConfig = merge(local.dsh7_key_figure_style.fieldConfig, { defaults = merge(local.dsh7_key_figure_style.fieldConfig.defaults, { unit = local.dsh7_key_figures[c.name].unit }) })
      }) if c.name != "Storage"
    },
    {
      # Infinity gives each measure as one row of the column `share`, the merge puts the
      # three in one table, and the stat shows the highest.
      Storage = merge(local.dsh7_key_figure_style, {
        id         = local.dsh7_status_id["Storage"] + 3
        title      = "R2's free tier used over 30 days"
        datasource = local.dsh3_infinity
        links      = local.dsh7_status["Storage"].links
        timeFrom   = "30d"
        targets = [
          for i, k in ["ALR18 storage", "ALR18 Class A operations", "ALR18 Class B operations"] : merge(local.dsh3_infinity_query, {
            refId         = substr("ABC", i, 1)
            format        = "table"
            url_options   = { method = "POST", body_type = "graphql", body_graphql_query = local.alr18_rules[k].query, body_graphql_variables = "{}" }
            root_selector = format(local.infinity_jsonata, "[(${local.alr18_rules[k].selector}).{\"share\": ${local.alr18_rules[k].column} / ${local.alr18_rules[k].threshold}}]")
            columns       = [{ selector = "share", text = "Share", type = "number" }]
          })
        ]
        transformations = [{ id = "merge", options = {} }]
        fieldConfig     = merge(local.dsh7_key_figure_style.fieldConfig, { defaults = merge(local.dsh7_key_figure_style.fieldConfig.defaults, { unit = "percentunit" }) })
        options         = merge(local.dsh7_key_figure_style.options, { reduceOptions = { calcs = ["max"], fields = "", values = false } })
      })
    },
  )

  # One row, as lines of three statuses, each line followed by its key figures, placed by
  # the shared grid above. IDs are fixed, as on every dashboard.
  dsh7_rows = [
    {
      id    = 1
      title = "Components"
      lines = [
        [for c in slice(local.dsh7_cards, 0, 3) : local.dsh7_status[c.name]],
        [for c in slice(local.dsh7_cards, 0, 3) : local.dsh7_key_figure[c.name]],
        [for c in slice(local.dsh7_cards, 3, 6) : local.dsh7_status[c.name]],
        [for c in slice(local.dsh7_cards, 3, 6) : local.dsh7_key_figure[c.name]],
      ]
    },
  ]
}

# In the root folder, since it shows every component; no `system` variable and no
# deployment annotation, since it compares no systems and shows no time series (D17).
resource "grafana_dashboard" "home" {
  folder = grafana_folder.bikesharing.uid
  config_json = jsonencode({
    uid         = local.dashboard_uids.DSH7
    title       = "DSH7 Home"
    time        = local.dashboard_defaults.time
    templating  = { list = [] }
    annotations = { list = [local.alert_annotation] }
    panels      = local.dashboard_panels["DSH7"]
  })
}
