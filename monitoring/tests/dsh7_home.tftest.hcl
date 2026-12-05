# Tests of one dashboard against a mocked provider; the dashboards' shared settings are
# tested in dashboards.tftest.hcl. Nothing reaches Grafana Cloud; terraform.tfvars and
# mocks/grafana/ hold the placeholder values and mock data every test shares.
mock_provider "grafana" {
  source = "./tests/mocks/grafana"
}

# DSH7 Home (d012 D17), one card per component: its status above, its key figure below.

# Verifies d012 R44
run "dsh7_holds_a_card_per_component_in_d10s_order" {
  command = plan

  assert {
    condition = [for p in jsondecode(grafana_dashboard.home.config_json).panels : [p.type, p.title]] == [
      ["row", "Components"],
      ["stat", "Source"],
      ["stat", "Capture"],
      ["stat", "Storage"],
      ["stat", "Provider's minutes (DQM11)"],
      ["stat", "Clean minutes (DQM7)"],
      ["stat", "R2's free tier used over 30 days"],
      ["stat", "Pipeline"],
      ["stat", "Web"],
      ["stat", "Monitoring"],
      ["stat", "Runs that succeeded"],
      ["stat", "Published file checks that passed"],
      ["stat", "Free tier used this month"],
    ]
    error_message = "DSH7 must hold one card per component in D10's order, each status above its key figure."
  }
}

# Verifies d012 R44
run "dsh7_lays_its_cards_out_on_the_grid" {
  command = plan

  # Three cards a line, each a status and a key figure of a stat's height.
  assert {
    condition = [for p in jsondecode(grafana_dashboard.home.config_json).panels : [p.gridPos.x, p.gridPos.y, p.gridPos.w, p.gridPos.h]] == [
      [0, 0, 24, 1],
      [0, 1, 8, 4], [8, 1, 8, 4], [16, 1, 8, 4],
      [0, 5, 8, 4], [8, 5, 8, 4], [16, 5, 8, 4],
      [0, 9, 8, 4], [8, 9, 8, 4], [16, 9, 8, 4],
      [0, 13, 8, 4], [8, 13, 8, 4], [16, 13, 8, 4],
    ]
    error_message = "DSH7's cards must follow the grid of Panel sizes."
  }

  assert {
    condition     = [for p in jsondecode(grafana_dashboard.home.config_json).panels : p.id] == [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13]
    error_message = "DSH7's panels must keep their fixed IDs."
  }
}

# Verifies d012 R44
run "each_card_links_to_its_components_dashboard" {
  command = plan

  assert {
    condition = {
      for p in jsondecode(grafana_dashboard.home.config_json).panels : p.title => [for l in p.links : l.url]
      if p.type != "row"
      } == {
      "Source"                            = ["/d/${jsondecode(grafana_dashboard.source.config_json).uid}"]
      "Provider's minutes (DQM11)"        = ["/d/${jsondecode(grafana_dashboard.source.config_json).uid}"]
      "Capture"                           = ["/d/${jsondecode(grafana_dashboard.capture.config_json).uid}"]
      "Clean minutes (DQM7)"              = ["/d/${jsondecode(grafana_dashboard.capture.config_json).uid}"]
      "Storage"                           = ["/d/${jsondecode(grafana_dashboard.storage.config_json).uid}"]
      "R2's free tier used over 30 days"  = ["/d/${jsondecode(grafana_dashboard.storage.config_json).uid}"]
      "Pipeline"                          = ["/d/${jsondecode(grafana_dashboard.pipeline.config_json).uid}"]
      "Runs that succeeded"               = ["/d/${jsondecode(grafana_dashboard.pipeline.config_json).uid}"]
      "Web"                               = ["/d/${jsondecode(grafana_dashboard.web.config_json).uid}"]
      "Published file checks that passed" = ["/d/${jsondecode(grafana_dashboard.web.config_json).uid}"]
      "Monitoring"                        = ["/d/${jsondecode(grafana_dashboard.monitoring.config_json).uid}"]
      "Free tier used this month"         = ["/d/${jsondecode(grafana_dashboard.monitoring.config_json).uid}"]
    }
    error_message = "Both panels of a card must link to its component's dashboard."
  }
}

# A status reads GRAFANA_ALERTS, where Grafana Cloud writes each firing alert with its
# labels: 2 when a page of its folder fires, 1 when a ticket does, 0 when none does, and -1
# when ALR12's series is missing, since the watchdog always fires (d012 DI23;
# docs/sources/grafana-cloud.md, Alerting).
# Verifies d012 R44
run "each_status_reads_the_alerts_firing_in_its_components_folder" {
  command = plan

  assert {
    condition = one([
      for p in jsondecode(grafana_dashboard.home.config_json).panels : [for t in p.targets : t.expr] if p.title == "Capture"
      ]) == [
      "(2 * clamp_max(count(GRAFANA_ALERTS{alertstate=\"firing\", grafana_folder=\"Capture\", urgency=\"page\"}), 1) or clamp_max(count(GRAFANA_ALERTS{alertstate=\"firing\", grafana_folder=\"Capture\", urgency=\"ticket\"}), 1) or vector(0)) and on() count(GRAFANA_ALERTS{alertstate=\"firing\", alert_id=\"ALR12\"}) or on() vector(-1)",
    ]
    error_message = "A status must give 2 for a page, 1 for a ticket, 0 for none and -1 without the watchdog's series."
  }

  # The watchdog always fires with urgency page, so Monitoring's status leaves it out.
  assert {
    condition = one([
      for p in jsondecode(grafana_dashboard.home.config_json).panels : [for t in p.targets : t.expr] if p.title == "Monitoring"
      ]) == [
      "(2 * clamp_max(count(GRAFANA_ALERTS{alertstate=\"firing\", grafana_folder=\"Monitoring\", alert_id!=\"ALR12\", urgency=\"page\"}), 1) or clamp_max(count(GRAFANA_ALERTS{alertstate=\"firing\", grafana_folder=\"Monitoring\", alert_id!=\"ALR12\", urgency=\"ticket\"}), 1) or vector(0)) and on() count(GRAFANA_ALERTS{alertstate=\"firing\", alert_id=\"ALR12\"}) or on() vector(-1)",
    ]
    error_message = "Monitoring's status must leave ALR12 out."
  }

  assert {
    condition = {
      for p in jsondecode(grafana_dashboard.home.config_json).panels : p.title => join(", ", distinct(flatten([for t in p.targets : regexall("grafana_folder=\"([^\"]+)\"", t.expr)])))
      if contains(["Source", "Capture", "Storage", "Pipeline", "Web", "Monitoring"], p.title)
      } == {
      "Source"     = grafana_folder.source.title
      "Capture"    = grafana_folder.capture.title
      "Storage"    = grafana_folder.storage.title
      "Pipeline"   = grafana_folder.pipeline.title
      "Web"        = grafana_folder.web.title
      "Monitoring" = grafana_folder.monitoring.title
    }
    error_message = "Each status must read only its own component's folder."
  }

  assert {
    condition = alltrue([
      for p in jsondecode(grafana_dashboard.home.config_json).panels :
      p.datasource.uid == var.prometheus_datasource_uid && alltrue([for t in p.targets : t.instant])
      if contains(["Source", "Capture", "Storage", "Pipeline", "Web", "Monitoring"], p.title)
    ])
    error_message = "Each status must read the current alert states from the metrics data source."
  }
}

# Verifies d012 R44, R48
run "a_status_takes_the_colour_of_the_highest_urgency_firing_or_grey" {
  command = plan

  assert {
    condition = alltrue([
      for p in jsondecode(grafana_dashboard.home.config_json).panels :
      p.fieldConfig.defaults.color == { mode = "thresholds" } &&
      p.fieldConfig.defaults.thresholds.steps == [
        { color = "#808080", value = null },
        { color = "green", value = 0 },
        { color = "orange", value = 1 },
        { color = "red", value = 2 },
      ] &&
      p.options.colorMode == "background"
      if contains(["Source", "Capture", "Storage", "Pipeline", "Web", "Monitoring"], p.title)
    ])
    error_message = "A status must show grey when unknown, green with none firing, orange for a ticket and red for a page, as its background."
  }

  assert {
    condition = alltrue([
      for p in jsondecode(grafana_dashboard.home.config_json).panels :
      p.fieldConfig.defaults.mappings == [{
        type = "value"
        options = {
          "-1" = { text = "Unknown", color = "#808080", index = 0 }
          "0"  = { text = "OK", color = "green", index = 1 }
          "1"  = { text = "Ticket firing", color = "orange", index = 2 }
          "2"  = { text = "Page firing", color = "red", index = 3 }
        }
      }]
      if contains(["Source", "Capture", "Storage", "Pipeline", "Web", "Monitoring"], p.title)
    ])
    error_message = "A status must read as words, each in its colour."
  }
}

# Each key figure reads what its dashboard reads, over the dashboard's range, with no
# system variable. Pipeline's selects the outcome succeeded, of run_finished's outcome
# Literal in pipeline/src/bikesharing/core/events.py. A count with no sample reads 0 while
# its component sends events, so a figure shows no data only when they stop (D17).
# Verifies d012 R44
run "each_key_figure_reads_its_components_measure" {
  command = plan

  assert {
    condition = {
      for p in jsondecode(grafana_dashboard.home.config_json).panels : p.title => [for t in p.targets : t.expr]
      if contains(["Provider's minutes (DQM11)", "Clean minutes (DQM7)", "Runs that succeeded", "Published file checks that passed", "Free tier used this month"], p.title)
      } == {
      "Provider's minutes (DQM11)" = [
        "sum(sum_over_time(capture:events:count1m{event=\"feed_failed\", error_type=~\"${join("|", local.provider_error_types)}\"}[$__range])) or 0 * sum(sum_over_time(capture:events:count1m[$__range]))",
      ]
      "Clean minutes (DQM7)" = [
        format(
          "min((%s or (0 * %s)) / %s)",
          "max by (system) (sum by (system, feed) (sum_over_time(capture:events:count1m{event=~\"${local.dsh2_alr6_clean_events}\", feed=\"station_status\"}[$__range])))",
          "max by (system) (sum by (system, feed) (sum_over_time(capture:events:count1m{event=~\"${local.alert_event_regex["ALR6"]}\"}[$__range])))",
          "max by (system) (sum by (system, feed) (sum_over_time(capture:events:count1m{event=~\"${local.alert_event_regex["ALR6"]}\"}[$__range])))",
        ),
      ]
      "Runs that succeeded" = [
        "(sum(sum_over_time(pipeline:events:count5m{event=\"run_finished\", outcome=\"succeeded\"}[$__range])) or 0 * sum(sum_over_time(pipeline:events:count5m{event=\"run_finished\"}[$__range]))) / sum(sum_over_time(pipeline:events:count5m{event=\"run_finished\"}[$__range]))",
      ]
      "Published file checks that passed" = [
        "avg(avg_over_time(probe_success{job=~\"${local.synthetic_check_job_prefix}.+\"}[$__range]))",
      ]
      "Free tier used this month" = [
        format("max(%s)", join(" or ", [for m in local.free_tier_measures : "label_replace(${local.free_tier_use[m]}, \"measure\", \"${m}\", \"\", \"\")"])),
      ]
    }
    error_message = "Each key figure must read its component's measure over the range: the provider's minutes, the worst system's clean minutes, the runs that succeeded, the checks that passed and the highest share of a Free tier limit."
  }

  assert {
    condition = {
      for p in jsondecode(grafana_dashboard.home.config_json).panels : p.title => p.datasource.uid
      if contains(["Provider's minutes (DQM11)", "Clean minutes (DQM7)", "R2's free tier used over 30 days", "Runs that succeeded", "Published file checks that passed", "Free tier used this month"], p.title)
      } == {
      "Provider's minutes (DQM11)"        = var.prometheus_datasource_uid
      "Clean minutes (DQM7)"              = var.prometheus_datasource_uid
      "R2's free tier used over 30 days"  = grafana_data_source.cloudflare_analytics.uid
      "Runs that succeeded"               = var.prometheus_datasource_uid
      "Published file checks that passed" = var.prometheus_datasource_uid
      "Free tier used this month"         = var.usage_datasource_uid
    }
    error_message = "Each key figure must read the data source its dashboard reads it from, never logs."
  }
}

# Storage's key figure is ALR18's three measures, each over its free tier, of which the
# stat shows the highest: Infinity gives each measure as one row of the column `share`,
# which the merge puts in one table.
# Verifies d012 R44
run "storages_key_figure_is_the_highest_share_of_r2s_free_tier_over_30_days" {
  command = plan

  assert {
    condition = one([
      for p in jsondecode(grafana_dashboard.home.config_json).panels : [for t in p.targets : [t.url_options.body_graphql_query, t.root_selector, t.columns]]
      if p.title == "R2's free tier used over 30 days"
      ]) == [
      for k in ["ALR18 storage", "ALR18 Class A operations", "ALR18 Class B operations"] : [
        local.alr18_rules[k].query,
        "([(${local.alr18_rules[k].selector}).{\"share\": ${local.alr18_rules[k].column} / ${local.alr18_rules[k].threshold}}])",
        [{ selector = "share", text = "Share", type = "number" }],
      ]
    ]
    error_message = "Storage's key figure must read each of ALR18's measures over its free tier."
  }

  assert {
    condition = one([
      for p in jsondecode(grafana_dashboard.home.config_json).panels :
      [p.timeFrom, p.transformations, p.options.reduceOptions.calcs]
      if p.title == "R2's free tier used over 30 days"
    ]) == ["30d", [{ id = "merge", options = {} }], ["max"]]
    error_message = "Storage's key figure must show the highest of the three shares over the last 30 days."
  }
}

# A key figure sets no colour, except grey when it has no data (d012 D17, D19).
# Verifies d012 R44, R48
run "a_key_figure_turns_grey_with_no_data" {
  command = plan

  assert {
    condition = alltrue([
      for p in jsondecode(grafana_dashboard.home.config_json).panels :
      p.fieldConfig.defaults.color == { mode = "fixed", fixedColor = "text" } &&
      p.fieldConfig.defaults.mappings == [{
        type    = "special"
        options = { match = "null+nan", result = { text = "No data", color = "#808080", index = 0 } }
      }] &&
      p.options.colorMode == "value"
      if p.type != "row" && !contains(["Source", "Capture", "Storage", "Pipeline", "Web", "Monitoring"], p.title)
    ])
    error_message = "A key figure must take the text's colour, and grey with no data."
  }

  assert {
    condition = {
      for p in jsondecode(grafana_dashboard.home.config_json).panels : p.title => p.fieldConfig.defaults.unit
      if p.type != "row" && !contains(["Source", "Capture", "Storage", "Pipeline", "Web", "Monitoring"], p.title)
      } == {
      "Provider's minutes (DQM11)"        = "none"
      "Clean minutes (DQM7)"              = "percentunit"
      "R2's free tier used over 30 days"  = "percentunit"
      "Runs that succeeded"               = "percentunit"
      "Published file checks that passed" = "percentunit"
      "Free tier used this month"         = "percentunit"
    }
    error_message = "The provider's minutes must show as a count and the other key figures as percentages."
  }
}

# Verifies d012 R36
run "dsh7_opens_on_the_last_24_h_with_no_variable" {
  command = plan

  assert {
    condition     = jsondecode(grafana_dashboard.home.config_json).time == { from = "now-24h", to = "now" }
    error_message = "DSH7 must open on the last 24 h."
  }

  assert {
    condition     = jsondecode(grafana_dashboard.home.config_json).templating.list == []
    error_message = "DSH7 must have no system variable."
  }
}

# Verifies d012 R2
run "dsh7_is_titled_with_its_id_in_the_root_folder" {
  command = plan

  override_resource {
    target          = grafana_folder.bikesharing
    values          = { uid = "bikesharing-folder" }
    override_during = plan
  }

  assert {
    condition     = grafana_dashboard.home.folder == "bikesharing-folder"
    error_message = "DSH7 must be in the root folder, bikesharing."
  }

  assert {
    condition = (
      jsondecode(grafana_dashboard.home.config_json).title == "DSH7 Home" &&
      jsondecode(grafana_dashboard.home.config_json).uid == "dsh7-home" &&
      contains(local.artefact_ids, "DSH7")
    )
    error_message = "DSH7 must be titled with its ID, keep a fixed uid, and be an artefact the catalog checks."
  }
}
