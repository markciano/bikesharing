# Tests of one dashboard against a mocked provider; the dashboards' shared settings are
# tested in dashboards.tftest.hcl. Nothing reaches Grafana Cloud; terraform.tfvars and
# mocks/grafana/ hold the placeholder values and mock data every test shares.
mock_provider "grafana" {
  source = "./tests/mocks/grafana"
}

# DSH8 Showcase (d012 D18), shared read-only with anyone who has its link: each component's
# status as a dot, DSH7's key figures but Storage's, and the trends of capture, the pipeline
# and the page, each panel built from its panel of origin.

# Verifies d012 R45
run "dsh8_is_titled_for_the_portfolios_visitors" {
  command = plan

  assert {
    condition     = jsondecode(grafana_dashboard.showcase.config_json).title == "Barcelona bike sharing [live]"
    error_message = "DSH8 must be titled for the portfolio's visitors."
  }
}

# Verifies d012 R45
run "dsh8_is_shared_read_only_with_anyone_who_has_its_link" {
  command = plan

  assert {
    condition = (
      grafana_dashboard_public.showcase.dashboard_uid == jsondecode(grafana_dashboard.showcase.config_json).uid &&
      grafana_dashboard_public.showcase.is_enabled &&
      grafana_dashboard_public.showcase.share == "public"
    )
    error_message = "DSH8 must be shared, enabled, with anyone who has its link."
  }

  # The viewer keeps the saved range and sees no annotation (D18).
  assert {
    condition     = !grafana_dashboard_public.showcase.time_selection_enabled && !grafana_dashboard_public.showcase.annotations_enabled
    error_message = "DSH8's share must enable neither the time picker nor annotations."
  }
}

# Verifies d012 R45
run "dsh8_holds_d18s_panels_in_order" {
  command = plan

  assert {
    condition = [for p in jsondecode(grafana_dashboard.showcase.config_json).panels : [p.type, p.title]] == [
      ["row", "Key figures"],
      ["stat", "Source"],
      ["stat", "Capture"],
      ["stat", "Storage"],
      ["stat", "Pipeline"],
      ["stat", "Web"],
      ["stat", "Monitoring"],
      ["stat", "Provider's minutes (DQM11)"],
      ["stat", "Clean minutes (DQM7)"],
      ["stat", "Runs that succeeded"],
      ["stat", "Published file checks that passed"],
      ["stat", "Free tier used this month"],
      ["row", "Over time"],
      ["timeseries", "Captured and missed minutes"],
      ["timeseries", "Runs by outcome"],
      ["timeseries", "Run time (ALR7, ALR19)"],
      ["state-timeline", "Published file read and fresh (ALR4)"],
    ]
    error_message = "DSH8 must hold D18's panels: the statuses, the key figures, then the trends."
  }
}

# Verifies d012 R45
run "dsh8_lays_its_panels_out_on_the_grid" {
  command = plan

  # The six dots on one line, 2 high and 4 wide; the key figures three a line, the last two
  # widened; the trends three a line, the last widened.
  assert {
    condition = [for p in jsondecode(grafana_dashboard.showcase.config_json).panels : [p.gridPos.x, p.gridPos.y, p.gridPos.w, p.gridPos.h]] == [
      [0, 0, 24, 1],
      [0, 1, 4, 2], [4, 1, 4, 2], [8, 1, 4, 2], [12, 1, 4, 2], [16, 1, 4, 2], [20, 1, 4, 2],
      [0, 3, 8, 4], [8, 3, 8, 4], [16, 3, 8, 4],
      [0, 7, 12, 4], [12, 7, 12, 4],
      [0, 11, 24, 1],
      [0, 12, 8, 8], [8, 12, 8, 8], [16, 12, 8, 8],
      [0, 20, 24, 8],
    ]
    error_message = "DSH8's panels must follow the grid of Panel sizes."
  }

  assert {
    condition     = [for p in jsondecode(grafana_dashboard.showcase.config_json).panels : p.id] == [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17]
    error_message = "DSH8's panels must keep their fixed IDs."
  }
}

# Verifies d012 R46
run "dsh8_reads_series_only_over_a_fixed_24_h" {
  command = plan

  # Every panel reads Prometheus, so a visit runs no query over logs and no call to
  # Cloudflare's API through Infinity; no panel sets a range of its own.
  assert {
    condition = alltrue([
      for p in jsondecode(grafana_dashboard.showcase.config_json).panels :
      p.datasource.type == "prometheus" && !can(p.timeFrom) if p.type != "row"
    ])
    error_message = "Every DSH8 panel must read series, over the dashboard's range."
  }

  assert {
    condition     = jsondecode(grafana_dashboard.showcase.config_json).time == { from = "now-24h", to = "now" }
    error_message = "DSH8 must show the last 24 h."
  }
}

# Verifies d012 R46
run "dsh8_has_no_variables_annotations_or_links" {
  command = plan

  assert {
    condition = (
      jsondecode(grafana_dashboard.showcase.config_json).templating.list == [] &&
      jsondecode(grafana_dashboard.showcase.config_json).annotations.list == []
    )
    error_message = "DSH8 must have no variables and no annotations."
  }

  # A visitor cannot open the full dashboards (d012 DI24).
  assert {
    condition     = alltrue([for p in jsondecode(grafana_dashboard.showcase.config_json).panels : length(try(p.links, [])) == 0])
    error_message = "No DSH8 panel may link to a full dashboard."
  }
}

# Verifies d012 R46
run "dsh8_shows_each_status_as_a_dot_in_its_colour" {
  command = plan

  # Each value of a status shows as a dot, in its colour of D19 (d012 DI24).
  assert {
    condition = alltrue(flatten([
      for p in jsondecode(grafana_dashboard.showcase.config_json).panels : [
        for v, m in p.fieldConfig.defaults.mappings[0].options : m.text == "●"
      ] if contains(["Source", "Capture", "Storage", "Pipeline", "Web", "Monitoring"], p.title)
    ]))
    error_message = "Each value of a DSH8 status must show as a dot."
  }

  assert {
    condition = alltrue([
      for p in jsondecode(grafana_dashboard.showcase.config_json).panels :
      p.options.colorMode == "value" && p.options.textMode == "value"
      if contains(["Source", "Capture", "Storage", "Pipeline", "Web", "Monitoring"], p.title)
    ])
    error_message = "A DSH8 status must colour its dot, not its background."
  }
}

# Each panel of DSH8 equals its panel of origin but for D18's departures: its ID and place,
# no link, a status as a dot, and no system variable. The panels of origin are read by
# title from their own dashboards.
# Verifies d012 R47
run "dsh8_panels_equal_their_panels_of_origin_but_for_d18s_departures" {
  command = plan

  # A key figure or a trend that reads no system variable is its panel of origin as it is.
  assert {
    condition = alltrue([
      for p in jsondecode(grafana_dashboard.showcase.config_json).panels :
      { for k, v in p : k => v if !contains(["id", "gridPos", "links"], k) } == {
        for k, v in merge(
          { for o in jsondecode(grafana_dashboard.home.config_json).panels : o.title => o... },
          { for o in jsondecode(grafana_dashboard.pipeline.config_json).panels : o.title => o... },
          { for o in jsondecode(grafana_dashboard.web.config_json).panels : o.title => o... },
        )[p.title][0] : k => v if !contains(["id", "gridPos", "links"], k)
      }
      if p.type != "row" && !contains(["Source", "Capture", "Storage", "Pipeline", "Web", "Monitoring", "Captured and missed minutes"], p.title)
    ])
    error_message = "A DSH8 key figure or trend must equal its panel of origin but for its ID, place and links."
  }

  # A status is DSH7's but for its dot: the same query and thresholds.
  assert {
    condition = alltrue([
      for p in jsondecode(grafana_dashboard.showcase.config_json).panels :
      p.targets == { for o in jsondecode(grafana_dashboard.home.config_json).panels : o.title => o... }[p.title][0].targets &&
      p.fieldConfig.defaults.thresholds == { for o in jsondecode(grafana_dashboard.home.config_json).panels : o.title => o... }[p.title][0].fieldConfig.defaults.thresholds
      if contains(["Source", "Capture", "Storage", "Pipeline", "Web", "Monitoring"], p.title)
    ])
    error_message = "A DSH8 status must read DSH7's query and thresholds."
  }

  # Captured and missed minutes reads every system, since DSH8 has no system variable.
  assert {
    condition = alltrue([
      for p in jsondecode(grafana_dashboard.showcase.config_json).panels :
      p.targets[0].expr == replace(
        { for o in jsondecode(grafana_dashboard.capture.config_json).panels : o.title => o... }[p.title][0].targets[0].expr,
        ", system=~\"$system\"", "",
      ) &&
      { for k, v in p : k => v if !contains(["id", "gridPos", "targets"], k) } ==
      { for k, v in { for o in jsondecode(grafana_dashboard.capture.config_json).panels : o.title => o... }[p.title][0] : k => v if !contains(["id", "gridPos", "targets"], k) }
      if p.title == "Captured and missed minutes"
    ])
    error_message = "DSH8's Captured and missed minutes must equal DSH2's but for the system variable."
  }

  assert {
    condition     = !strcontains(grafana_dashboard.showcase.config_json, "$system")
    error_message = "No DSH8 panel may read the system variable."
  }
}
