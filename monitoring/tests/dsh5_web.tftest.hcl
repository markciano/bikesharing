# Tests of one dashboard against a mocked provider; the dashboards' shared settings are
# tested in dashboards.tftest.hcl. Nothing reaches Grafana Cloud and the values below are
# placeholders, never real secrets.
mock_provider "grafana" {
  # The probes' IDs exist only in Grafana; the check looks them up by name.
  mock_data "grafana_synthetic_monitoring_probes" {
    defaults = {
      probes = {
        Frankfurt = 11
        Paris     = 12
        London    = 13
      }
    }
  }
}

variables {
  grafana_url                = "https://stack.example.invalid"
  grafana_auth               = "placeholder"
  grafana_sm_url             = "https://sm.example.invalid"
  grafana_sm_access_token    = "placeholder"
  watchdog_url               = "placeholder"
  loki_datasource_uid        = "loki-uid"
  prometheus_datasource_uid  = "prometheus-uid"
  usage_datasource_uid       = "usage-uid"
  page_base_url              = "https://page.example.invalid"
  irm_owner_username         = "owner"
  cloudflare_analytics_token = "placeholder-token"
  cloudflare_account_id      = "0123456789abcdef0123456789abcdef"
}

# DSH5 Web (d012 D15), with ALR3's and ALR4's state.

# Verifies d012 R34, R42
run "dsh5_holds_d15s_rows_and_panels_in_order" {
  command = plan

  assert {
    condition = [for p in jsondecode(grafana_dashboard.web.config_json).panels : [p.type, p.title]] == [
      ["row", "Service"],
      ["timeseries", "Deployments (ALR3)"],
      ["timeseries", "Check response time"],
      ["row", "Data"],
      ["state-timeline", "Published file read and fresh (ALR4)"],
    ]
    error_message = "DSH5 must hold D15's Service and Data rows, each with its panels in D15's order."
  }
}

# Verifies d012 R34
run "dsh5_lays_its_panels_out_on_the_grid" {
  command = plan

  # Two panels a line, 8 high; a line with one panel widens it to the 24 columns.
  assert {
    condition = [for p in jsondecode(grafana_dashboard.web.config_json).panels : [p.gridPos.x, p.gridPos.y, p.gridPos.w, p.gridPos.h]] == [
      [0, 0, 24, 1],
      [0, 1, 12, 8],
      [12, 1, 12, 8],
      [0, 9, 24, 1],
      [0, 10, 24, 8],
    ]
    error_message = "DSH5's panels must follow the grid of Panel sizes."
  }

  # Each panel keeps its ID, which an alert's link to its panel cites.
  assert {
    condition     = [for p in jsondecode(grafana_dashboard.web.config_json).panels : p.id] == [1, 2, 3, 4, 5]
    error_message = "DSH5's panels must keep their fixed IDs."
  }
}

# Deployments selects page_deployed and page_deploy_failed, the events
# pipeline/src/bikesharing/core/events.py writes for the page's deployment. The checks'
# series carry Synthetic Monitoring's `job` and `probe` labels; the file is the job's name
# after the checks' prefix.
# Verifies d012 R42
run "dsh5_panels_read_rec4_and_the_checks_series" {
  command = plan

  assert {
    condition = {
      for p in jsondecode(grafana_dashboard.web.config_json).panels : p.title => [for t in p.targets : [t.expr, t.legendFormat]]
      if p.type != "row"
      } == {
      "Deployments (ALR3)" = [[
        "sum by (event) (sum_over_time(pipeline:events:count5m{event=~\"page_deploy_failed|page_deployed\"}[$__interval]))",
        "{{event}}",
      ]]
      "Check response time" = [[
        "label_replace(max by (job, probe) (max_over_time(probe_duration_seconds{job=~\"published_file_age_.+\"}[$__interval])), \"file\", \"$1\", \"job\", \"published_file_age_(.+)\")",
        "{{file}} · {{probe}}",
      ]]
      "Published file read and fresh (ALR4)" = [[
        "label_replace(min by (job, probe) (min_over_time(probe_success{job=~\"published_file_age_.+\"}[$__interval])), \"file\", \"$1\", \"job\", \"published_file_age_(.+)\")",
        "{{file}} · {{probe}}",
      ]]
    }
    error_message = "Each panel of DSH5 must read D15's series: REC4's page deployments and the checks' duration and success, by file and probe."
  }

  assert {
    condition = alltrue([
      for p in jsondecode(grafana_dashboard.web.config_json).panels :
      p.datasource.uid == var.prometheus_datasource_uid if p.type != "row"
    ])
    error_message = "Every panel of DSH5 must read the metrics data source, never logs."
  }

  # Deployments are a count, as bars of an hour each; the checks' results have one sample
  # per check, every 5 min.
  assert {
    condition = {
      for p in jsondecode(grafana_dashboard.web.config_json).panels : p.title => p.interval if p.type != "row"
      } == {
      "Deployments (ALR3)"                   = "1h"
      "Check response time"                  = "5m"
      "Published file read and fresh (ALR4)" = "5m"
    }
    error_message = "DSH5's deployments must group by hour and its checks' results by the checks' 5 min cadence."
  }

  assert {
    condition = {
      for p in jsondecode(grafana_dashboard.web.config_json).panels : p.title => p.fieldConfig.defaults.custom.drawStyle
      if p.type == "timeseries"
      } == {
      "Deployments (ALR3)"  = "bars"
      "Check response time" = "line"
    }
    error_message = "Deployments must show as bars and Check response time as a line."
  }

  assert {
    condition     = one([for p in jsondecode(grafana_dashboard.web.config_json).panels : p.fieldConfig.defaults.unit if p.title == "Check response time"]) == "s"
    error_message = "Check response time must be in seconds."
  }
}

# Verifies d012 R36
run "dsh5_opens_on_the_last_24_h" {
  command = plan

  assert {
    condition     = jsondecode(grafana_dashboard.web.config_json).time == { from = "now-24h", to = "now" }
    error_message = "DSH5 must open on the last 24 h."
  }
}

# Verifies d012 R35, R42
run "dsh5_has_no_variable_and_carries_the_alerts_state_only" {
  command = plan

  assert {
    condition     = jsondecode(grafana_dashboard.web.config_json).templating.list == []
    error_message = "DSH5 must have no variable, since its checks are per file."
  }

  # The page deploys in every run, so a deployment annotation would mark every run.
  assert {
    condition     = [for a in jsondecode(grafana_dashboard.web.config_json).annotations.list : a.name] == ["Annotations & Alerts"]
    error_message = "DSH5 must carry the alerts' state changes and no deployment annotation."
  }

  # ALR3 fires on any failed deployment, so its panel draws no line.
  assert {
    condition     = one([for p in jsondecode(grafana_dashboard.web.config_json).panels : p.fieldConfig.defaults.custom.thresholdsStyle.mode if p.title == "Deployments (ALR3)"]) == "off"
    error_message = "ALR3's panel must draw no threshold line."
  }
}

# Verifies d012 R48
run "dsh5_colours_follow_d19" {
  command = plan

  assert {
    condition = {
      for p in jsondecode(grafana_dashboard.web.config_json).panels : p.title => p.fieldConfig.defaults.color if p.type == "timeseries"
      } == {
      "Deployments (ALR3)"  = { mode = "palette-classic" }
      "Check response time" = { mode = "palette-classic" }
    }
    error_message = "DSH5's series by a label must take the classic palette."
  }

  assert {
    condition = [
      for p in jsondecode(grafana_dashboard.web.config_json).panels : {
        for o in p.fieldConfig.overrides : o.matcher.options => one(o.properties).value.fixedColor
      } if p.title == "Deployments (ALR3)"
    ][0] == { "page_deployed" = "green", "page_deploy_failed" = "red" }
    error_message = "A deployment must be ok and a failed one a failure."
  }

  # A check that passes reads the file with data within ALR4's target; one that fails could
  # not read it or found its data older. No sample shows as Grafana's empty state.
  assert {
    condition = [
      for p in jsondecode(grafana_dashboard.web.config_json).panels : {
        for k, v in one(p.fieldConfig.defaults.mappings).options : k => [v.text, v.color]
      } if p.title == "Published file read and fresh (ALR4)"
    ][0] == { "0" = ["stale or unreadable", "red"], "1" = ["read and fresh", "green"] }
    error_message = "Published file read and fresh must show a passing check as ok and a failing one as a failure."
  }
}

run "dsh5_is_titled_with_its_id_in_webs_folder" {
  command = plan

  override_resource {
    target          = grafana_folder.web
    values          = { uid = "web-folder" }
    override_during = plan
  }

  assert {
    condition     = grafana_dashboard.web.folder == "web-folder"
    error_message = "DSH5 must be in Web's folder."
  }

  assert {
    condition = (
      jsondecode(grafana_dashboard.web.config_json).title == "DSH5 Web" &&
      jsondecode(grafana_dashboard.web.config_json).uid == "dsh5-web" &&
      contains(local.artefact_ids, "DSH5")
    )
    error_message = "DSH5 must be titled with its ID, keep a fixed uid, and be an artefact the catalog checks."
  }
}
