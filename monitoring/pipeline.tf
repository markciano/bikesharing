# The pipeline's folder and recording rules (d012 D4, One event counter per component, and
# one rule per measure), and DSH4 Pipeline, which shows its runs, its maintenance and its
# data (d012 D14, DSH4 Pipeline shows its runs, its maintenance and its data). Its rules
# evaluate every 5 min, over a window that lags the pipeline's timeout (d012, Recording
# rule windows). Each panel is one local; the grid, draw styles and colours are the shared
# ones of dashboards.tf.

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

locals {
  dsh4_events     = local.recording_rules["REC4"].metric
  dsh4_durations  = local.recording_rules["REC5"].metric
  dsh4_datasource = { type = "prometheus", uid = var.prometheus_datasource_uid }

  # A count shows as bars of an hour each. A measure has one sample per run, written at the
  # rules' interval, so a panel that reads it at that step shows each run as one point
  # instead of repeating it over Prometheus's look-back. Grafana widens the step over a
  # long range, so a measure takes its largest sample in each step, max_over_time over
  # $__interval: no run falls between two steps.
  dsh4_count_interval   = "1h"
  dsh4_measure_interval = "${local.pipeline_rule_interval_s / 60}m"

  # ALR7 warns before a limit ends a run, an action that can wait for days, so it is a
  # ticket (d009 D11, Pages for what waiting makes worse, tickets for the rest).
  alr7_urgency = "ticket"

  # ALR21 warns before a peak passes the memory request, whose action, raising it, can wait
  # for days, so it is a ticket (d012 D7).
  alr21_urgency = "ticket"

  # ALR19 reports a regression, whose action, finding its cause, can wait for days, so it is
  # a ticket (d012 D5, ALR19 and ALR20).
  alr19_urgency = "ticket"

  # ALR16 warns a day before a vacuum's delay leaves files in R2 unreferenced, which waiting
  # makes worse, so it is a page (d012 D6, ALR16 warns on the second day without a vacuum).
  alr16_urgency = "page"

  # ALR16's tables: those with the vacuum task's outcome over its reference window, unless
  # one was vacuumed over its window, Prometheus's pattern for a series that disappears.
  # table_vacuumed has no task label, which the matcher reads as "".
  alr16_matchers = "event=~\"${local.alert_event_regex["ALR16"]}\", task=~\"|vacuum\""
  alr16_expr     = "sum by (table) (sum_over_time(${local.dsh4_events}{${local.alr16_matchers}}[${local.alr16_reference_window}])) unless sum by (table) (sum_over_time(${local.dsh4_events}{event=\"table_vacuumed\"}[${local.alr16_window}]))"

  # The statuses of rule_checked that ALR1 and ALR2 select. REC4 has no level label, and the
  # pipeline writes a check at a level set by its status: fail and error at error, warn at
  # warn, pass at info. A rule of severity warn that fails has status warn, so the severity
  # does not tell the alerts apart (d012 DI17). An event with no status has no such label,
  # which the matcher reads as "", so each alert's other events pass it.
  alr1_rule_statuses = ["error", "fail"]
  alr2_rule_statuses = ["warn"]
  # ALR1 counts a failed daily update only on the day's last attempt: the earlier ones are
  # retried on their own. No rule_checked has this status.
  alr1_day_statuses = ["given_up"]
  alr1_status_regex = "|${join("|", concat(local.alr1_rule_statuses, local.alr1_day_statuses))}"
  alr1_matchers     = "event=~\"${local.alert_event_regex["ALR1"]}\", status=~\"${local.alr1_status_regex}\""
  alr2_matchers     = "event=~\"${local.alert_event_regex["ALR2"]}\", status=~\"|${join("|", local.alr2_rule_statuses)}\""

  # The pipeline's alerts read one interval of its rules, which holds one sample of each
  # series; evaluated every minute, an alert sees each sample for that interval.
  pipeline_alert_window = "${local.pipeline_rule_interval_s / 60}m"

  # The maintenance tasks' events among REC5's: all but the run's and its dbt nodes'.
  dsh4_maintenance_events = join("|", sort(setsubtract(local.recording_rules["REC5"].events, ["run_finished", "node_finished"])))

  dsh4_neutral = { mode = "fixed", fixedColor = local.colours.neutral }

  # A run that succeeded takes ok's colour and one that failed failure's.
  dsh4_colour_by_outcome = {
    succeeded = local.colours.ok
    failed    = local.colours.failure
  }
  dsh4_outcome_overrides = [
    for outcome, colour in local.dsh4_colour_by_outcome : {
      matcher    = { id = "byName", options = outcome }
      properties = [{ id = "color", value = { mode = "fixed", fixedColor = colour } }]
    }
  ]

  # A panel with two measures, such as files removed and added, stacks each apart, so the
  # bars of one never add to the other's.
  dsh4_stack_apart = [
    for ref in ["A", "B"] : {
      matcher    = { id = "byFrameRefID", options = ref }
      properties = [{ id = "custom.stacking", value = { mode = "normal", group = ref } }]
    }
  ]

  # Panels, by row. `height` places the panel on the grid and is not sent to Grafana.

  dsh4_runs = {
    id         = 2
    type       = "timeseries"
    title      = "Runs by outcome"
    height     = local.panel_grid.height
    datasource = local.dsh4_datasource
    interval   = local.dsh4_count_interval
    targets = [{
      refId        = "A"
      expr         = "sum by (outcome) (sum_over_time(${local.dsh4_events}{event=\"run_finished\"}[$__interval]))"
      legendFormat = "{{outcome}}"
    }]
    fieldConfig = { defaults = { color = local.colour_by_label, decimals = 0, custom = local.bars }, overrides = local.dsh4_outcome_overrides }
    options     = local.timeseries_options
  }

  # Each run's time as a point and the moving p90 over 24 h, the window ALR19 reads, as a
  # line, with ALR19's and ALR7's thresholds; steps ascend, as Grafana reads them. The unit
  # is a plain suffix, since Grafana's `s` turns 90 s into 1.5 min.
  dsh4_run_time = {
    id         = 3
    type       = "timeseries"
    title      = "Run time (ALR7, ALR19)"
    height     = local.panel_grid.height
    datasource = local.dsh4_datasource
    interval   = local.dsh4_measure_interval
    targets = [
      {
        refId        = "A"
        expr         = "max(max_over_time(${local.dsh4_durations}{event=\"run_finished\"}[$__interval]))"
        legendFormat = "run"
      },
      {
        refId        = "B"
        expr         = "quantile_over_time(0.9, ${local.dsh4_durations}{event=\"run_finished\"}[${local.regression_window_h}h])"
        legendFormat = "p90 over ${local.regression_window_h} h"
      },
    ]
    fieldConfig = {
      defaults = {
        color  = local.dsh4_neutral
        unit   = "suffix:s"
        custom = merge(local.points, { thresholdsStyle = local.threshold_style })
        thresholds = {
          mode = "absolute"
          steps = [
            { color = "transparent", value = null },
            { color = local.threshold_colours[local.alr19_urgency], value = local.alr19_duration_s },
            { color = local.threshold_colours[local.alr7_urgency], value = local.alr7_duration_s },
          ]
        }
      }
      overrides = [{
        matcher    = { id = "byFrameRefID", options = "B" }
        properties = [{ id = "custom.drawStyle", value = "line" }, { id = "custom.showPoints", value = "never" }]
      }]
    }
    options = local.timeseries_options
  }

  # The run's and the page deployment's peak memory, in bytes as their rules write them.
  # ALR21 links here; ALR7's memory threshold is a line only, since ALR7 links to Run time.
  dsh4_peak_memory = {
    id         = 4
    type       = "timeseries"
    title      = "Peak memory (ALR21)"
    height     = local.panel_grid.height
    datasource = local.dsh4_datasource
    interval   = local.dsh4_measure_interval
    targets = [
      { refId = "A", expr = "max(max_over_time(${local.recording_rules["REC6"].metric}[$__interval]))", legendFormat = "run" },
      { refId = "B", expr = "max(max_over_time(${local.recording_rules["REC16"].metric}[$__interval]))", legendFormat = "page deployment" },
    ]
    fieldConfig = {
      defaults = {
        color  = local.colour_by_label
        unit   = "decbytes"
        custom = merge(local.points, { thresholdsStyle = local.threshold_style })
        thresholds = {
          mode = "absolute"
          steps = [
            { color = "transparent", value = null },
            { color = local.threshold_colours[local.alr21_urgency], value = local.alr21_memory_mb * 1000000 },
            { color = local.threshold_colours[local.alr7_urgency], value = local.alr7_memory_mb * 1000000 },
          ]
        }
      }
      overrides = []
    }
    options = local.timeseries_options
  }

  # dbt's node IDs start with their resource type, so models and tests take separate panels
  # by prefix; tests are short and many, and would hide the models' time.
  dsh4_node_time = {
    for kind in ["model", "test"] : kind => {
      id         = kind == "model" ? 5 : 6
      type       = "timeseries"
      title      = "dbt ${kind} time"
      height     = local.panel_grid.height
      datasource = local.dsh4_datasource
      interval   = local.dsh4_measure_interval
      targets = [{
        refId        = "A"
        expr         = "max by (node) (max_over_time(${local.dsh4_durations}{event=\"node_finished\", node=~\"${kind}[.].*\"}[$__interval]))"
        legendFormat = "{{node}}"
      }]
      fieldConfig = { defaults = { color = local.colour_by_label, unit = "s", custom = local.points }, overrides = [] }
      options     = local.timeseries_options
    }
  }

  # REC10's is the only series of DSH4 that carries a system. It draws one line per system
  # and feed, so a failed station_information batch shows as its own lines rising while the
  # counts' stay flat.
  dsh4_backlog = {
    id         = 7
    type       = "timeseries"
    title      = "Discovery backlog"
    height     = local.panel_grid.height
    datasource = local.dsh4_datasource
    interval   = local.dsh4_measure_interval
    targets = [{
      refId        = "A"
      expr         = "max by (system, feed) (max_over_time(${local.recording_rules["REC10"].metric}{system=~\"$system\"}[$__interval]))"
      legendFormat = "{{system}} · {{feed}}"
    }]
    fieldConfig = { defaults = { color = local.colour_by_label, unit = "none", decimals = 0, custom = local.points }, overrides = [] }
    options     = local.timeseries_options
  }

  # A bar marks when a catch-up ended.
  dsh4_stage_drained = {
    id         = 8
    type       = "timeseries"
    title      = "Stage drained"
    height     = local.panel_grid.height
    datasource = local.dsh4_datasource
    interval   = local.dsh4_count_interval
    targets = [{
      refId        = "A"
      expr         = "sum by (event) (sum_over_time(${local.dsh4_events}{event=\"stage_drained\"}[$__interval]))"
      legendFormat = "{{event}}"
    }]
    fieldConfig = { defaults = { color = local.dsh4_neutral, decimals = 0, custom = local.bars }, overrides = [] }
    options     = local.timeseries_options
  }

  # The maintenance tasks run once a day per table, so an hour's sum is one task's figure.
  dsh4_compaction = {
    id         = 10
    type       = "timeseries"
    title      = "Compaction"
    height     = local.panel_grid.height
    datasource = local.dsh4_datasource
    interval   = local.dsh4_count_interval
    targets = [
      {
        refId        = "A"
        expr         = "sum by (table) (sum_over_time(${local.recording_rules["REC11"].metric}[$__interval]))"
        legendFormat = "{{table}} · removed"
      },
      {
        refId        = "B"
        expr         = "sum by (table) (sum_over_time(${local.recording_rules["REC12"].metric}[$__interval]))"
        legendFormat = "{{table}} · added"
      },
    ]
    fieldConfig = { defaults = { color = local.colour_by_label, decimals = 0, custom = local.bars }, overrides = local.dsh4_stack_apart }
    options     = local.timeseries_options
  }

  # ALR16 fires on the absence of a vacuum, so its panel draws no threshold line.
  dsh4_vacuum = {
    id         = 11
    type       = "timeseries"
    title      = "Vacuum (ALR16)"
    height     = local.panel_grid.height
    datasource = local.dsh4_datasource
    interval   = local.dsh4_count_interval
    targets = [
      {
        refId        = "A"
        expr         = "sum by (table) (sum_over_time(${local.dsh4_events}{event=\"table_vacuumed\"}[$__interval]))"
        legendFormat = "{{table}} · vacuums"
      },
      {
        refId        = "B"
        expr         = "sum by (table) (sum_over_time(${local.recording_rules["REC13"].metric}[$__interval]))"
        legendFormat = "{{table}} · files deleted"
      },
    ]
    fieldConfig = { defaults = { color = local.colour_by_label, decimals = 0, custom = local.bars }, overrides = local.dsh4_stack_apart }
    options     = local.timeseries_options
  }

  dsh4_retention = {
    id         = 12
    type       = "timeseries"
    title      = "Retention"
    height     = local.panel_grid.height
    datasource = local.dsh4_datasource
    interval   = local.dsh4_count_interval
    targets = [
      {
        refId        = "A"
        expr         = "sum by (table) (sum_over_time(${local.recording_rules["REC14"].metric}[$__interval]))"
        legendFormat = "{{table}} · partitions deleted"
      },
      {
        refId        = "B"
        expr         = "sum by (table) (sum_over_time(${local.recording_rules["REC15"].metric}[$__interval]))"
        legendFormat = "{{table}} · rows deleted"
      },
    ]
    fieldConfig = { defaults = { color = local.colour_by_label, decimals = 0, custom = local.bars }, overrides = local.dsh4_stack_apart }
    options     = local.timeseries_options
  }

  dsh4_maintenance_time = {
    id         = 13
    type       = "timeseries"
    title      = "Maintenance time"
    height     = local.panel_grid.height
    datasource = local.dsh4_datasource
    interval   = local.dsh4_measure_interval
    targets = [{
      refId        = "A"
      expr         = "max by (event, table) (max_over_time(${local.dsh4_durations}{event=~\"${local.dsh4_maintenance_events}\"}[$__interval]))"
      legendFormat = "{{event}} · {{table}}"
    }]
    fieldConfig = { defaults = { color = local.colour_by_label, unit = "s", custom = local.points }, overrides = [] }
    options     = local.timeseries_options
  }

  dsh4_maintenance_failures = {
    id         = 14
    type       = "timeseries"
    title      = "Maintenance failures"
    height     = local.panel_grid.height
    datasource = local.dsh4_datasource
    interval   = local.dsh4_count_interval
    targets = [{
      refId        = "A"
      expr         = "sum by (table, task) (sum_over_time(${local.dsh4_events}{event=\"maintenance_failed\"}[$__interval]))"
      legendFormat = "{{table}} · {{task}}"
    }]
    fieldConfig = { defaults = { color = local.colour_by_label, decimals = 0, custom = local.bars }, overrides = [] }
    options     = local.timeseries_options
  }

  # ALR1 and ALR2 fire on any failing rule, so their panel draws no threshold line. ALR2 also
  # shows its state here for the schema drift it covers, which DSH1 shows. Target B shows
  # the other events ALR1 counts, from the registry, as ALR1 selects them.
  dsh4_failing_rules = {
    id         = 16
    type       = "timeseries"
    title      = "Failing rules and batches (ALR1, ALR2)"
    height     = local.panel_grid.height
    datasource = local.dsh4_datasource
    interval   = local.dsh4_count_interval
    targets = [
      {
        refId        = "A"
        expr         = "sum by (rule, rule_severity) (sum_over_time(${local.dsh4_events}{event=\"rule_checked\", status=~\"${join("|", sort(concat(local.alr1_rule_statuses, local.alr2_rule_statuses)))}\"}[$__interval]))"
        legendFormat = "{{rule}} · {{rule_severity}}"
      },
      {
        refId        = "B"
        expr         = "sum by (event) (sum_over_time(${local.dsh4_events}{event=~\"${join("|", sort(setsubtract(local.alert_events["ALR1"], ["rule_checked"])))}\", status=~\"|${join("|", local.alr1_day_statuses)}\"}[$__interval]))"
        legendFormat = "{{event}}"
      },
    ]
    fieldConfig = { defaults = { color = local.colour_by_label, decimals = 0, custom = local.bars }, overrides = [] }
    options     = local.timeseries_options
  }

  # A failing rule reports its rows in every run until it is fixed, so an hour shows the
  # largest count, not the sum of its runs.
  dsh4_failing_rows = {
    id         = 17
    type       = "timeseries"
    title      = "Failing rows per rule"
    height     = local.panel_grid.height
    datasource = local.dsh4_datasource
    interval   = local.dsh4_count_interval
    targets = [{
      refId        = "A"
      expr         = "max by (rule) (max_over_time(${local.recording_rules["REC9"].metric}[$__interval]))"
      legendFormat = "{{rule}}"
    }]
    fieldConfig = { defaults = { color = local.colour_by_label, decimals = 0, custom = local.bars }, overrides = [] }
    options     = local.timeseries_options
  }

  dsh4_rows_added = {
    id         = 18
    type       = "timeseries"
    title      = "Rows added per run"
    height     = local.panel_grid.height
    datasource = local.dsh4_datasource
    interval   = local.dsh4_measure_interval
    targets = [{
      refId        = "A"
      expr         = "max by (table) (max_over_time(${local.recording_rules["REC18"].metric}[$__interval]))"
      legendFormat = "{{table}}"
    }]
    fieldConfig = { defaults = { color = local.colour_by_label, unit = "locale", decimals = 0, custom = local.points }, overrides = [] }
    options     = local.timeseries_options
  }

  dsh4_rows_published = {
    id         = 19
    type       = "timeseries"
    title      = "Rows published"
    height     = local.panel_grid.height
    datasource = local.dsh4_datasource
    interval   = local.dsh4_measure_interval
    targets = [{
      refId        = "A"
      expr         = "max by (table) (max_over_time(${local.recording_rules["REC19"].metric}[$__interval]))"
      legendFormat = "{{table}}"
    }]
    fieldConfig = { defaults = { color = local.colour_by_label, unit = "locale", decimals = 0, custom = local.points }, overrides = [] }
    options     = local.timeseries_options
  }

  # D14's rows, Service · Runs, Service · Maintenance and Data, each as lines of panels in
  # order, placed by the shared grid of dashboards.tf. The Data row has a line for the
  # data's quality and one for its volume. The playlist shows the Runs row, which fits one
  # screen. IDs are fixed, since an alert's link to its panel cites one.
  dsh4_rows = [
    {
      id    = 1
      title = "Service · Runs"
      lines = [
        [local.dsh4_runs, local.dsh4_run_time, local.dsh4_peak_memory],
        [local.dsh4_node_time["model"], local.dsh4_node_time["test"], local.dsh4_backlog],
        [local.dsh4_stage_drained],
      ]
    },
    {
      id    = 9
      title = "Service · Maintenance"
      lines = [
        [local.dsh4_compaction, local.dsh4_vacuum, local.dsh4_retention],
        [local.dsh4_maintenance_time, local.dsh4_maintenance_failures],
      ]
    },
    {
      id    = 15
      title = "Data"
      lines = [
        [local.dsh4_failing_rules, local.dsh4_failing_rows],
        [local.dsh4_rows_added, local.dsh4_rows_published],
      ]
    },
  ]
}

resource "grafana_dashboard" "pipeline" {
  folder = grafana_folder.pipeline.uid
  config_json = jsonencode({
    uid         = local.dashboard_uids.DSH4
    title       = "DSH4 Pipeline"
    time        = local.dashboard_defaults.time
    templating  = { list = [local.system_variable] }
    annotations = { list = [local.alert_annotation, local.deployment_annotations["pipeline"]] }
    panels      = local.dashboard_panels["DSH4"]
  })
}

# ALR1, ALR2 and ALR16 over REC4, ALR7 over REC5 and REC6, ALR19 over REC5, and ALR21 over REC6 and REC16 (d012 D5),
# each in its own rule group (s020 P3), linked to its panel of DSH4 and to its runbook. No
# series is nothing to count or measure; a failed query notifies as DatasourceError with the
# alert's urgency (d012 D21).
# The system, rule and version come from the series.

# ALR1, a rule checked with a status of level error, a failed batch or fixed table, an
# invalid published file or a daily update given up: any of REC4's over the window.
resource "grafana_rule_group" "alr1" {
  name             = "ALR1 Failed rules and batches"
  folder_uid       = grafana_folder.pipeline.uid
  interval_seconds = local.event_rules_interval_s

  rule {
    name           = "ALR1 Failed rules and batches"
    condition      = "B"
    for            = "0s"
    no_data_state  = "OK"
    exec_err_state = "Error"

    labels = { alert_id = "ALR1", urgency = "ticket", component = "pipeline" }

    annotations = {
      summary          = "A runtime rule failed at level error, or a batch, fixed table or daily update failed: {{ $labels.event }}"
      checks           = "{{ $labels.rule }}"
      catalog_section  = "runtime-rules"
      events_query     = "${local.recording_rules["REC4"].selector} | event=~\"${local.alert_event_regex["ALR1"]}\" | status=~\"${local.alr1_status_regex}\""
      runbook_url      = "${local.runbook_base_url}#alr1-a-runtime-rule-failed-at-level-error-or-a-batch-failed"
      __dashboardUid__ = jsondecode(grafana_dashboard.pipeline.config_json).uid
      __panelId__      = tostring(local.dsh4_failing_rules.id)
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
        expr      = "sum by (system, version, rule, event) (sum_over_time(${local.dsh4_events}{${local.alr1_matchers}}[${local.pipeline_alert_window}]))"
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

# ALR2, a rule checked with a status of level warn, or a field added to or dropped from a
# system's feed: any of REC4's over the window.
resource "grafana_rule_group" "alr2" {
  name             = "ALR2 Rules failed at warn and schema drift"
  folder_uid       = grafana_folder.pipeline.uid
  interval_seconds = local.event_rules_interval_s

  rule {
    name           = "ALR2 Rules failed at warn and schema drift"
    condition      = "B"
    for            = "0s"
    no_data_state  = "OK"
    exec_err_state = "Error"

    labels = { alert_id = "ALR2", urgency = "ticket", component = "pipeline" }

    annotations = {
      summary          = "A runtime rule failed at level warn, or a feed's schema changed"
      checks           = "{{ $labels.rule }}"
      catalog_section  = "runtime-rules"
      events_query     = "${local.recording_rules["REC4"].selector} | event=~\"${local.alert_event_regex["ALR2"]}\" | status=~\"|${join("|", local.alr2_rule_statuses)}\""
      runbook_url      = "${local.runbook_base_url}#alr2-a-runtime-rule-failed-at-level-warn-or-a-feeds-schema-changed"
      __dashboardUid__ = jsondecode(grafana_dashboard.pipeline.config_json).uid
      __panelId__      = tostring(local.dsh4_failing_rules.id)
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
        expr      = "sum by (system, version, rule) (sum_over_time(${local.dsh4_events}{${local.alr2_matchers}}[${local.pipeline_alert_window}]))"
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

# ALR16, a table with the vacuum task's outcome over 7 d and no vacuum over 50 h: any table
# the expression returns. Its windows exceed 1 h, so it is evaluated every hour (ADR-0054,
# Monitoring rules bounded by window and cadence). Every table vacuumed returns no series,
# which is Normal (d012 D21, An alert with no series follows its meaning).
resource "grafana_rule_group" "alr16" {
  name             = "ALR16 A table not vacuumed for two days"
  folder_uid       = grafana_folder.pipeline.uid
  interval_seconds = local.ticket_rules_interval_s

  rule {
    name           = "ALR16 A table not vacuumed for two days"
    condition      = "B"
    for            = "0s"
    no_data_state  = "OK"
    exec_err_state = "Error"

    labels = { alert_id = "ALR16", urgency = local.alr16_urgency, component = "pipeline" }

    annotations = {
      summary          = "Table {{ $labels.table }} has had no vacuum for ${local.alr16_window}"
      events_query     = "${local.recording_rules["REC4"].selector} | event=~\"${local.alert_event_regex["ALR16"]}\""
      runbook_url      = "${local.runbook_base_url}#alr16-a-table-has-not-been-vacuumed-for-two-maintenance-days"
      __dashboardUid__ = jsondecode(grafana_dashboard.pipeline.config_json).uid
      __panelId__      = tostring(local.dsh4_vacuum.id)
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
        expr      = local.alr16_expr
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

# ALR19, the runs' p90 over 24 h from REC5 above twice its baseline. Its window exceeds 1 h,
# so it is evaluated every hour (ADR-0054). No run over 24 h is no series, which is Normal;
# ALR8 reports the silence.
resource "grafana_rule_group" "alr19" {
  name             = "ALR19 Runs grow slower"
  folder_uid       = grafana_folder.pipeline.uid
  interval_seconds = local.long_window_rules_interval_s

  rule {
    name           = "ALR19 Runs grow slower"
    condition      = "B"
    for            = "0s"
    no_data_state  = "OK"
    exec_err_state = "Error"

    labels = { alert_id = "ALR19", urgency = local.alr19_urgency, component = "pipeline" }

    annotations = {
      summary          = "The pipeline's runs grew slower over ${local.regression_window_h} h"
      value            = "p90 {{ printf \"%.0f\" $values.A.Value }} s"
      threshold        = "over ${local.alr19_duration_s} s"
      events_query     = "${local.recording_rules["REC5"].selector} | event=~\"${local.alert_event_regex["ALR19"]}\""
      runbook_url      = "${local.runbook_base_url}#alr19-the-pipelines-runs-grow-slower"
      __dashboardUid__ = jsondecode(grafana_dashboard.pipeline.config_json).uid
      __panelId__      = tostring(local.dsh4_run_time.id)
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
        expr      = "quantile_over_time(0.9, ${local.dsh4_durations}{event=~\"${local.alert_event_regex["ALR19"]}\"}[${local.regression_window_h}h])"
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
        conditions = [{ evaluator = { type = "gt", params = [local.alr19_duration_s] } }]
      })
    }
  }
}

locals {
  # ALR7's two measures: a run's duration from REC5 and its peak memory from REC6, which
  # writes bytes and is read back in decimal MB, the unit of its threshold. Both link to Run
  # time; the memory threshold shows on Peak memory as a line only (d012 D14, DSH4 Pipeline
  # shows its runs, its maintenance and its data).
  alr7_rules = {
    "ALR7 duration" = {
      summary   = "A pipeline run lasted close to the timeout"
      expr      = "max(max_over_time(${local.dsh4_durations}{event=~\"${local.alert_event_regex["ALR7"]}\"}[${local.pipeline_alert_window}]))"
      threshold = local.alr7_duration_s
      value     = "{{ printf \"%.0f\" $values.A.Value }} s"
      text      = "over ${local.alr7_duration_s} s"
    }
    "ALR7 memory" = {
      summary   = "A pipeline run used close to the container's memory"
      expr      = "max(max_over_time(${local.recording_rules["REC6"].metric}[${local.pipeline_alert_window}])) / ${local.recording_rules["REC6"].scale}"
      threshold = local.alr7_memory_mb
      value     = "{{ printf \"%.0f\" $values.A.Value }} MB"
      text      = "over ${local.alr7_memory_mb} MB"
    }
  }
}

# ALR7, a run whose duration or peak memory passed 80% of its limit.
resource "grafana_rule_group" "alr7" {
  name             = "ALR7 Run limits"
  folder_uid       = grafana_folder.pipeline.uid
  interval_seconds = local.event_rules_interval_s

  dynamic "rule" {
    for_each = local.alr7_rules

    content {
      name           = rule.key
      condition      = "B"
      for            = "0s"
      no_data_state  = "OK"
      exec_err_state = "Error"

      labels = { alert_id = "ALR7", urgency = local.alr7_urgency, component = "pipeline" }

      annotations = {
        summary          = rule.value.summary
        value            = rule.value.value
        threshold        = rule.value.text
        events_query     = "${local.recording_rules["REC5"].selector} | event=~\"${local.alert_event_regex["ALR7"]}\""
        runbook_url      = "${local.runbook_base_url}#alr7-a-run-nears-its-time-or-memory-limit"
        __dashboardUid__ = jsondecode(grafana_dashboard.pipeline.config_json).uid
        __panelId__      = tostring(local.dsh4_run_time.id)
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

locals {
  # ALR21's two peaks, the Python process's from REC6 and wrangler's from REC16, each on its
  # own, since their sum is not the container's memory (d012 D7). Both rules write bytes,
  # read back in decimal MB, the unit of the threshold. Each rule links ALR21's events that
  # its own series reads.
  alr21_rules = {
    "ALR21 run" = {
      summary = "A pipeline run used close to its memory request"
      rule    = "REC6"
    }
    "ALR21 page deployment" = {
      summary = "A page deployment used close to the run's memory request"
      rule    = "REC16"
    }
  }
}

# ALR21, a run or a page deployment whose peak memory passed 80% of the run's request.
resource "grafana_rule_group" "alr21" {
  name             = "ALR21 Memory near the request"
  folder_uid       = grafana_folder.pipeline.uid
  interval_seconds = local.event_rules_interval_s

  dynamic "rule" {
    for_each = local.alr21_rules

    content {
      name           = rule.key
      condition      = "B"
      for            = "0s"
      no_data_state  = "OK"
      exec_err_state = "Error"

      labels = { alert_id = "ALR21", urgency = local.alr21_urgency, component = "pipeline" }

      annotations = {
        summary          = rule.value.summary
        value            = "{{ printf \"%.0f\" $values.A.Value }} MB"
        threshold        = "over ${local.alr21_memory_mb} MB"
        events_query     = "${local.recording_rules[rule.value.rule].selector} | event=~\"${join("|", sort(setintersection(local.alert_events["ALR21"], local.recording_rules[rule.value.rule].events)))}\""
        runbook_url      = "${local.runbook_base_url}#alr21-a-runs-memory-nears-its-request"
        __dashboardUid__ = jsondecode(grafana_dashboard.pipeline.config_json).uid
        __panelId__      = tostring(local.dsh4_peak_memory.id)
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
          expr      = "max(max_over_time(${local.recording_rules[rule.value.rule].metric}[${local.pipeline_alert_window}])) / ${local.recording_rules[rule.value.rule].scale}"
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
          conditions = [{ evaluator = { type = "gt", params = [local.alr21_memory_mb] } }]
        })
      }
    }
  }
}
