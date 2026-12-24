# The web's folder, its synthetic check, and DSH5 Web, which shows the page's deployment and
# its published files (d012 D15, DSH5 Web shows the page's deployment and its published
# files). Each panel is one local; the grid, draw styles and colours are the shared ones of
# dashboards.tf.

resource "grafana_folder" "web" {
  title             = "Web"
  parent_folder_uid = grafana_folder.bikesharing.uid
}

locals {
  dsh5_datasource = { type = "prometheus", uid = var.prometheus_datasource_uid }

  # The page's deployments as REC4 counts them: those that succeeded and those ALR3 reads.
  dsh5_deployment_events = join("|", sort(setunion(["page_deployed"], local.alert_events["ALR3"])))

  # A check writes one sample per run, so its panels read the checks' cadence. Each check's
  # job is the prefix and its file, which the panels show as the `file` label.
  dsh5_check_interval = "${local.synthetic_check_frequency_s / 60}m"
  dsh5_checks         = "{job=~\"${local.synthetic_check_job_prefix}.+\"}"
  dsh5_file_label     = "\"file\", \"$1\", \"job\", \"${local.synthetic_check_job_prefix}(.+)\""

  # Panels, by row. `height` places the panel on the grid and is not sent to Grafana.

  # ALR3 fires on any failed deployment, so the panel draws no line.
  dsh5_deployments = {
    id         = 2
    type       = "timeseries"
    title      = "Deployments (ALR3)"
    height     = local.panel_grid.height
    datasource = local.dsh5_datasource
    interval   = "1h"
    targets = [{
      refId        = "A"
      expr         = "sum by (event) (sum_over_time(${local.recording_rules["REC4"].metric}{event=~\"${local.dsh5_deployment_events}\"}[$__interval]))"
      legendFormat = "{{event}}"
    }]
    fieldConfig = {
      defaults = { color = local.colour_by_label, decimals = 0, custom = local.bars }
      overrides = [
        for event, colour in { page_deployed = local.colours.ok, page_deploy_failed = local.colours.failure } : {
          matcher                            = { id = "byName", options = event }
          properties                         = [{ id = "color", value = { mode = "fixed", fixedColor = colour } }]
        }
      ]
    }
    options = local.timeseries_options
  }

  dsh5_response_time = {
    id         = 3
    type       = "timeseries"
    title      = "Check response time"
    height     = local.panel_grid.height
    datasource = local.dsh5_datasource
    interval   = local.dsh5_check_interval
    targets = [{
      refId        = "A"
      expr         = "label_replace(max by (job, probe) (max_over_time(probe_duration_seconds${local.dsh5_checks}[$__interval])), ${local.dsh5_file_label})"
      legendFormat = "{{file}} · {{probe}}"
    }]
    fieldConfig = { defaults = { color = local.colour_by_label, unit = "s", custom = local.line }, overrides = [] }
    options     = local.timeseries_options
  }

  # A check passes when it reads the file with data within ALR4's target, and fails
  # otherwise; a step with no sample shows as Grafana's empty state.
  dsh5_published_file = {
    id         = 5
    type       = "state-timeline"
    title      = "Published file read and fresh (ALR4)"
    height     = local.panel_grid.height
    datasource = local.dsh5_datasource
    interval   = local.dsh5_check_interval
    targets = [{
      refId        = "A"
      expr         = "label_replace(min by (job, probe) (min_over_time(probe_success${local.dsh5_checks}[$__interval])), ${local.dsh5_file_label})"
      legendFormat = "{{file}} · {{probe}}"
    }]
    fieldConfig = {
      defaults = {
        color = { mode = "thresholds" }
        thresholds = {
          mode  = "absolute"
          steps = [{ color = local.colours.failure, value = null }, { color = local.colours.ok, value = 1 }]
        }
        mappings = [{
          type = "value"
          options = {
            "0" = { text = "stale or unreadable", color = local.colours.failure }
            "1" = { text = "read and fresh", color = local.colours.ok }
          }
        }]
        custom = { fillOpacity = 80, lineWidth = 0 }
      }
      overrides = []
    }
    options = {
      showValue   = "never"
      mergeValues = true
      rowHeight   = 0.9
      alignValue  = "left"
      legend      = { displayMode = "list", placement = "bottom", showLegend = true }
      tooltip     = { mode = "single", sort = "none" }
    }
  }

  # D15's rows, Service and Data, each as lines of panels in D15's order, placed by the
  # shared grid of dashboards.tf. IDs are fixed, since an alert's link to its panel cites
  # one.
  dsh5_rows = [
    {
      id    = 1
      title = "Service"
      lines = [[local.dsh5_deployments, local.dsh5_response_time]]
    },
    {
      id    = 4
      title = "Data"
      lines = [[local.dsh5_published_file]]
    },
  ]
}

# No variable, since the checks are per file, and no deployment annotation, since the page
# deploys in every run.
resource "grafana_dashboard" "web" {
  folder = grafana_folder.web.uid
  config_json = jsonencode({
    uid         = local.dashboard_uids.DSH5
    title       = "DSH5 Web"
    time        = local.dashboard_defaults.time
    templating  = { list = [] }
    annotations = { list = [local.alert_annotation] }
    panels      = local.dashboard_panels["DSH5"]
  })
}

# ALR3 over REC4 (d012 D5), in its own rule group (s020 P3), linked to its panel of DSH5 and
# to its runbook: a failed deployment of the page by any of REC4's samples over the window.
# The pipeline deploys the page, so the event and the component are its own. No series is
# nothing to count; a failed query notifies as DatasourceError with the alert's urgency
# (d012 D21). The event holds no system, so the system label is empty, and the version
# comes from the series.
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
      summary          = "The page's deployment failed"
      events_query     = "${local.recording_rules["REC4"].selector} | event=~\"${local.alert_event_regex["ALR3"]}\""
      runbook_url      = "${local.runbook_base_url}#alr3-the-pages-deployment-failed"
      __dashboardUid__ = jsondecode(grafana_dashboard.web.config_json).uid
      __panelId__      = tostring(local.dsh5_deployments.id)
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

# ALR4 over the synthetic check's `probe_success`, in its own rule group (s020 P3), linked to
# its panel of DSH5 and to its runbook. A failing probe has `probe_success` 0 for its latest
# result, read over two cadences of the check so that one late result is still seen; the
# rule fires when more probes fail than one, so a single probe's network never pages (d009
# D14). No series means the condition does not hold.
resource "grafana_rule_group" "alr4" {
  name             = "ALR4 Stale or unreadable published files"
  folder_uid       = grafana_folder.web.uid
  interval_seconds = local.event_rules_interval_s

  rule {
    name           = "ALR4 Stale or unreadable published files"
    condition      = "B"
    for            = "0s"
    no_data_state  = "OK"
    exec_err_state = "Error"

    labels = { alert_id = "ALR4", urgency = "page", component = "page" }

    annotations = {
      summary          = "A file the page serves has data older than its target, or cannot be read"
      value            = "{{ printf \"%.0f\" $values.A.Value }} of ${length(var.probes)} probes failing"
      threshold        = "at least ${local.alr4_probes_to_confirm} probes"
      checks           = "DQM10"
      catalog_section  = "quality-indicators"
      runbook_url      = "${local.runbook_base_url}#alr4-a-published-file-is-older-than-its-target"
      __dashboardUid__ = jsondecode(grafana_dashboard.web.config_json).uid
      __panelId__      = tostring(local.dsh5_published_file.id)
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
        expr      = "sum by (job, instance) (1 - last_over_time(probe_success${local.dsh5_checks}[${local.synthetic_check_frequency_s * 2 / 60}m]))"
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
        conditions = [{ evaluator = { type = "gt", params = [local.alr4_probes_to_confirm - 1] } }]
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
