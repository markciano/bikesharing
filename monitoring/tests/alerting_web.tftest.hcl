# Tests of the alerts in web.tf against a mocked provider: nothing reaches
# Grafana Cloud and no credential is needed (d009, Test plan). terraform.tfvars and
# mocks/grafana/ hold the placeholder values and mock data every test shares.
mock_provider "grafana" {
  source = "./tests/mocks/grafana"
}

# The event rules are looked up by their alert_id label; one() fails the run if a rule
# is missing or declared twice.

# ALR3 is the one rule of its own group in Web's folder (s020 P3).
# Verifies d009 R9, R23, d012 R15, R16
run "alr3_counts_rec4s_failed_page_deployments_as_a_ticket_in_webs_folder" {
  command = plan

  # A folder's uid exists only after apply; a known one lets the plan compare it.
  override_resource {
    target          = grafana_folder.bikesharing
    values          = { uid = "bikesharing-folder" }
    override_during = plan
  }

  override_resource {
    target          = grafana_folder.web
    values          = { uid = "web-folder" }
    override_during = plan
  }

  assert {
    condition = (
      jsondecode(one(grafana_rule_group.alr3.rule).data[0].model).expr ==
      "sum by (system, version) (sum_over_time(pipeline:events:count5m{event=~\"page_deploy_failed\"}[5m]))"
    )
    error_message = "ALR3 must count REC4's failed page deployments over one interval of the pipeline's rules."
  }

  assert {
    condition = (
      jsondecode(one(grafana_rule_group.alr3.rule).data[1].model).type == "threshold" &&
      jsondecode(one(grafana_rule_group.alr3.rule).data[1].model).expression == "A" &&
      jsondecode(one(grafana_rule_group.alr3.rule).data[1].model).conditions[0].evaluator.type == "gt" &&
      jsondecode(one(grafana_rule_group.alr3.rule).data[1].model).conditions[0].evaluator.params[0] == 0 &&
      one(grafana_rule_group.alr3.rule).labels == tomap({ alert_id = "ALR3", urgency = "ticket", component = "pipeline" }) &&
      startswith(one(grafana_rule_group.alr3.rule).name, "ALR3") &&
      length(one(grafana_rule_group.alr3.rule).annotations.summary) > 0 &&
      grafana_rule_group.alr3.folder_uid == grafana_folder.web.uid &&
      grafana_folder.web.parent_folder_uid == grafana_folder.bikesharing.uid
    )
    error_message = "ALR3 must be a ticket of the pipeline with a summary, fire on one failed deployment and live in Web's folder."
  }
}

# Verifies d012 R35
run "alr3_and_alr4_link_their_panel_of_dsh5" {
  command = plan

  assert {
    condition = (
      one(grafana_rule_group.alr3.rule).annotations.__dashboardUid__ == "dsh5-web" &&
      one(grafana_rule_group.alr3.rule).annotations.__panelId__ == tostring(one([for p in jsondecode(grafana_dashboard.web.config_json).panels : p.id if p.title == "Deployments (ALR3)"])) &&
      one(grafana_rule_group.alr4.rule).annotations.__dashboardUid__ == "dsh5-web" &&
      one(grafana_rule_group.alr4.rule).annotations.__panelId__ == tostring(one([for p in jsondecode(grafana_dashboard.web.config_json).panels : p.id if p.title == "Published file read and fresh (ALR4)"]))
    )
    error_message = "ALR3 must link DSH5's Deployments and ALR4 its Published file read and fresh."
  }
}

# The check is looked up by the file it reads; one() fails the run if there is none or
# two. The probes' IDs come from the mock above.

# Verifies d009 R10
run "alr4_check_reads_each_published_file_every_five_minutes_from_the_three_probes" {
  command = plan

  assert {
    condition = (
      one(values(grafana_synthetic_monitoring_check.published_file_age)).frequency == local.synthetic_check_frequency_s * 1000 &&
      local.synthetic_check_frequency_s == 300 &&
      toset(one(values(grafana_synthetic_monitoring_check.published_file_age)).probes) == toset([11, 12, 13])
    )
    error_message = "The check must run every 5 min from the three probes named in the variable."
  }

  assert {
    condition     = one(values(grafana_synthetic_monitoring_check.published_file_age)).timeout == local.synthetic_check_timeout_ms && local.synthetic_check_timeout_ms == 30000
    error_message = "The check's timeout must be the named local, 30 s."
  }

  assert {
    condition     = length(grafana_synthetic_monitoring_check.published_file_age) == length(var.published_files) && contains(keys(grafana_synthetic_monitoring_check.published_file_age), "latest-station-count.json")
    error_message = "There must be one check for each published file."
  }
}

# Verifies d009 R10
run "alr4_check_script_carries_the_file_url_and_the_threshold_and_measures_the_data_age" {
  command = plan

  assert {
    condition = (
      strcontains(one(one(one(values(grafana_synthetic_monitoring_check.published_file_age)).settings).scripted).script, "\"max_age_s\":${local.alr4_max_age_s}") &&
      strcontains(one(one(one(values(grafana_synthetic_monitoring_check.published_file_age)).settings).scripted).script, "\"url\":\"${var.page_base_url}/latest-station-count.json\"")
    )
    error_message = "The script must carry the file's URL under the page's base URL and ALR4's threshold."
  }

  assert {
    condition = (
      strcontains(one(one(one(values(grafana_synthetic_monitoring_check.published_file_age)).settings).scripted).script, "data_instant") &&
      !strcontains(one(one(one(values(grafana_synthetic_monitoring_check.published_file_age)).settings).scripted).script, "Last-Modified")
    )
    error_message = "The script must measure the age from data_instant and not from Last-Modified."
  }
}

# Verifies d009 R10
run "alr4_check_script_sends_no_credential" {
  command = plan

  assert {
    condition = alltrue([
      for word in ["Authorization", "Bearer", "token", "headers", "params"] :
      !strcontains(one(one(one(values(grafana_synthetic_monitoring_check.published_file_age)).settings).scripted).script, word)
    ])
    error_message = "The script may fetch the public file only, with no header or credential."
  }
}

# ALR4 is the one rule of its own group in Web's folder (s020 P3).
# Verifies d009 R10
run "alr4_fires_when_at_least_two_of_the_three_probes_fail_as_a_page" {
  command = plan

  assert {
    condition = (
      jsondecode(one(grafana_rule_group.alr4.rule).data[0].model).expr ==
      "sum by (job, instance) (1 - last_over_time(probe_success{job=~\"published_file_age_.+\"}[10m]))" &&
      one(grafana_rule_group.alr4.rule).data[0].datasource_uid == var.prometheus_datasource_uid
    )
    error_message = "ALR4 must count the probes that fail each published file, in the Prometheus data source."
  }

  # Failing probes are above 1 when at least two of the three fail.
  assert {
    condition = (
      local.alr4_probes_to_confirm == 2 &&
      jsondecode(one(grafana_rule_group.alr4.rule).data[1].model).conditions[0].evaluator.type == "gt" &&
      jsondecode(one(grafana_rule_group.alr4.rule).data[1].model).conditions[0].evaluator.params[0] == local.alr4_probes_to_confirm - 1 &&
      one(grafana_rule_group.alr4.rule).labels.urgency == "page"
    )
    error_message = "ALR4 must be a page that fires on more than one failing probe."
  }
}

# Verifies d012 R7
run "alr4_lives_in_webs_folder_and_links_its_runbook_entry" {
  command = plan

  override_resource {
    target          = grafana_folder.web
    values          = { uid = "web-folder" }
    override_during = plan
  }

  assert {
    condition = (
      grafana_rule_group.alr4.folder_uid == "web-folder" &&
      startswith(one(grafana_rule_group.alr4.rule).name, "ALR4") &&
      one(grafana_rule_group.alr4.rule).labels.alert_id == "ALR4" &&
      length(one(grafana_rule_group.alr4.rule).annotations.summary) > 0 &&
      one(grafana_rule_group.alr4.rule).annotations.checks == "DQM10" &&
      one(grafana_rule_group.alr4.rule).annotations.catalog_section == "quality-indicators"
    )
    error_message = "ALR4 must be the one rule of its group, in Web's folder, with a summary and the indicator it checks."
  }

  assert {
    condition = one(grafana_rule_group.alr4.rule).annotations.runbook_url == lookup({
      for h in regexall("(?m)^### ((ALR[0-9]+)\\. .+)$", file("../docs/observability-runbooks.md")) :
      h[1] => "${var.github_base_url}/blob/main/docs/observability-runbooks.md#${replace(replace(lower(h[0]), "/[^a-z0-9 _-]/", ""), " ", "-")}"
    }, "ALR4", "no runbook")
    error_message = "ALR4 must link the anchor of its runbook entry in the catalog."
  }
}
