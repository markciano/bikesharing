# Tests of the alerts in storage.tf against a mocked provider: nothing reaches
# Grafana Cloud and no credential is needed (d009, Test plan). terraform.tfvars and
# mocks/grafana/ hold the placeholder values and mock data every test shares.
mock_provider "grafana" {
  source = "./tests/mocks/grafana"
}

# ALR18's three measures are rules of one group, keyed by name. Each reads R2's use over the
# last 30 days through Infinity's backend parser as a table with no time column, one row:
# storage as its mean over the hours in GB-month, guarded so that no hour gives no series;
# the operations of a class summed over the account's buckets.
# Verifies d012 R15, R19
run "alr18_alerts_when_r2s_use_over_30_days_exceeds_its_monthly_free_tier_as_tickets" {
  command = plan

  assert {
    condition = local.r2_free_tier == {
      storage_gb_month   = 10
      class_a_operations = 1000000
      class_b_operations = 10000000
    }
    error_message = "R2's monthly free tier must be 10 GB-month, 1M Class A and 10M Class B operations."
  }

  assert {
    condition = {
      for r in grafana_rule_group.alr18.rule : r.name => [
        jsondecode(r.data[0].model).root_selector,
        jsondecode(r.data[1].model).conditions[0].evaluator.params[0],
      ]
      } == {
      "ALR18 storage"            = ["($count($distinct(data.viewer.accounts.r2StorageAdaptiveGroups.dimensions.datetimeHour)) = 0 ? [] : [{\"storage\": $sum(data.viewer.accounts.r2StorageAdaptiveGroups.(max.payloadSize + max.metadataSize)) / $count($distinct(data.viewer.accounts.r2StorageAdaptiveGroups.dimensions.datetimeHour)) / 1000000000}])", 10]
      "ALR18 Class A operations" = ["([{\"operations\": $sum(data.viewer.accounts.r2OperationsAdaptiveGroups.sum.requests)}])", 1000000]
      "ALR18 Class B operations" = ["([{\"operations\": $sum(data.viewer.accounts.r2OperationsAdaptiveGroups.sum.requests)}])", 10000000]
    }
    error_message = "ALR18 must fire when the 30 days' mean storage in GB-month, or a class's summed operations, exceed R2's monthly free tier."
  }

  # Each rule reads its DSH3 stat's query: storage by hour and bucket, and each class's
  # operations with no dimension, Class B by its listed types and Class A as every other but the free ones (DI20).
  assert {
    condition = {
      for r in grafana_rule_group.alr18.rule : r.name => jsondecode(r.data[0].model).url_options.body_graphql_query
      } == {
      "ALR18 storage"            = local.r2_queries.storage
      "ALR18 Class A operations" = local.r2_queries.operations_by_class["A"]
      "ALR18 Class B operations" = local.r2_queries.operations_by_class["B"]
    }
    error_message = "ALR18's rules must read R2's storage and each class's operations."
  }

  assert {
    condition = alltrue([
      for r in grafana_rule_group.alr18.rule :
      r.data[0].datasource_uid == "cloudflare-analytics" &&
      r.data[0].relative_time_range[0].from == 2592000 &&
      r.data[0].relative_time_range[0].to == 0 &&
      jsondecode(r.data[0].model).parser == "backend" &&
      jsondecode(r.data[0].model).format == "table" &&
      jsondecode(r.data[0].model).url_options.method == "POST" &&
      strcontains(jsondecode(r.data[0].model).url_options.body_graphql_query, "datetime_geq: \"$${__from:date:iso}\", datetime_lt: \"$${__to:date:iso}\"") &&
      jsondecode(r.data[1].model).conditions[0].evaluator.type == "gt" &&
      r.labels == tomap({ alert_id = "ALR18", urgency = "ticket", component = "storage" })
    ])
    error_message = "ALR18 must be a ticket of storage that reads R2 over now-30d to now through Infinity and fires above the free tier."
  }
}

# Verifies d012 R26, R28
run "alr18_stays_normal_with_no_use_and_notifies_a_failed_query" {
  command = plan

  assert {
    condition = alltrue([
      for r in grafana_rule_group.alr18.rule :
      r.no_data_state == "OK" && r.exec_err_state == "Error" && r.for == "0s"
    ])
    error_message = "ALR18 must stay Normal with no series, notify a failed query and fire at once."
  }
}

# Verifies d012 R6, R7, R35
run "alr18_links_its_runbook_entry_and_the_stat_of_each_measure" {
  command = plan

  # The anchor follows the runbook heading's text, as the_alerts_over_rec1_link_their_runbook_entry reads it.
  assert {
    condition = alltrue([
      for r in grafana_rule_group.alr18.rule :
      r.annotations.runbook_url == lookup({
        for h in regexall("(?m)^### ((ALR[0-9]+)\\. .+)$", file("../docs/observability-runbooks.md")) :
        h[1] => "${var.github_base_url}/blob/main/docs/observability-runbooks.md#${replace(replace(lower(h[0]), "/[^a-z0-9 _-]/", ""), " ", "-")}"
      }, r.labels.alert_id, "no runbook") &&
      r.annotations.__dashboardUid__ == "dsh3-storage"
    ])
    error_message = "ALR18 must link the anchor of its runbook entry in the catalog, and DSH3."
  }

  assert {
    condition = {
      for r in grafana_rule_group.alr18.rule : r.name => r.annotations.__panelId__
      } == {
      for name, title in {
        "ALR18 storage"            = "Storage over 30 days (ALR18)"
        "ALR18 Class A operations" = "Class A operations over 30 days (ALR18)"
        "ALR18 Class B operations" = "Class B operations over 30 days (ALR18)"
      } : name => tostring(one([for p in jsondecode(grafana_dashboard.storage.config_json).panels : p.id if p.title == title]))
    }
    error_message = "Each of ALR18's rules must link the DSH3 stat that shows its measure."
  }
}

# ALR20's two classes are rules of one group, keyed by name. Each divides, in a Math
# expression, the lakehouse's operations of its class over 24 h, read through Infinity's
# backend parser as one row with no time column, by REC4's runs over 24 h; both have no
# labels, so the expression pairs them. Its window exceeds 1 h, so it is evaluated every hour
# (ADR-0054).
# Verifies d012 R15, R21, R60
run "alr20_tickets_a_24h_mean_of_lakehouse_operations_per_run_above_twice_its_baseline" {
  command = plan

  assert {
    condition     = local.alr20_operations_per_run == { A = 160, B = 1540 }
    error_message = "ALR20's thresholds must be 160 Class A and 1,540 Class B operations per run, twice the baseline."
  }

  assert {
    condition = {
      for r in grafana_rule_group.alr20.rule : r.name => [
        jsondecode(r.data[0].model).url_options.body_graphql_query,
        jsondecode(r.data[0].model).root_selector,
        jsondecode(r.data[1].model).expr,
        jsondecode(r.data[2].model).expression,
        jsondecode(r.data[3].model).conditions[0].evaluator.params[0],
      ]
      } == {
      "ALR20 Class A operations per run" = [
        local.r2_queries.lakehouse_operations_hourly["A"],
        "([{\"operations\": $sum(data.viewer.accounts.r2OperationsAdaptiveGroups.sum.requests)}])",
        "sum(sum_over_time(pipeline:events:count5m{event=~\"run_finished\"}[24h]))",
        "$A / $B",
        160,
      ]
      "ALR20 Class B operations per run" = [
        local.r2_queries.lakehouse_operations_hourly["B"],
        "([{\"operations\": $sum(data.viewer.accounts.r2OperationsAdaptiveGroups.sum.requests)}])",
        "sum(sum_over_time(pipeline:events:count5m{event=~\"run_finished\"}[24h]))",
        "$A / $B",
        1540,
      ]
    }
    error_message = "ALR20 must fire when the lakehouse's operations of a class over 24 h, divided by REC4's runs over 24 h, exceed its threshold."
  }

  assert {
    condition = alltrue([
      for r in grafana_rule_group.alr20.rule :
      r.condition == "D" &&
      r.data[0].datasource_uid == "cloudflare-analytics" &&
      r.data[0].relative_time_range[0].from == 86400 &&
      r.data[0].relative_time_range[0].to == 0 &&
      jsondecode(r.data[0].model).parser == "backend" &&
      jsondecode(r.data[0].model).format == "table" &&
      r.data[1].datasource_uid == var.prometheus_datasource_uid &&
      jsondecode(r.data[2].model).type == "math" &&
      jsondecode(r.data[3].model).expression == "C" &&
      jsondecode(r.data[3].model).conditions[0].evaluator.type == "gt" &&
      r.labels == tomap({ alert_id = "ALR20", urgency = "ticket", component = "storage" })
    ]) && grafana_rule_group.alr20.interval_seconds == 3600
    error_message = "ALR20 must be a ticket of storage, evaluated every hour, that reads R2 over now-24h to now through Infinity and REC4 from Prometheus."
  }
}

# Verifies d012 R26, R28
run "alr20_stays_normal_with_no_run_and_notifies_a_failed_query" {
  command = plan

  assert {
    condition = alltrue([
      for r in grafana_rule_group.alr20.rule :
      r.no_data_state == "OK" && r.exec_err_state == "Error" && r.for == "0s"
    ])
    error_message = "ALR20 must stay Normal with no series, notify a failed query and fire at once."
  }
}

# Verifies d012 R6, R7, R35
run "alr20_links_its_runbook_entry_and_dsh3s_operations_per_run_panel" {
  command = plan

  # The anchor follows the runbook heading's text, as the_alerts_over_rec1_link_their_runbook_entry reads it.
  assert {
    condition = alltrue([
      for r in grafana_rule_group.alr20.rule :
      r.annotations.runbook_url == lookup({
        for h in regexall("(?m)^### ((ALR[0-9]+)\\. .+)$", file("../docs/observability-runbooks.md")) :
        h[1] => "${var.github_base_url}/blob/main/docs/observability-runbooks.md#${replace(replace(lower(h[0]), "/[^a-z0-9 _-]/", ""), " ", "-")}"
      }, "ALR20", "no runbook") &&
      r.annotations.__dashboardUid__ == "dsh3-storage" &&
      r.annotations.__panelId__ == tostring(one([for p in jsondecode(grafana_dashboard.storage.config_json).panels : p.id if p.title == "Operations per run (ALR20)"]))
    ])
    error_message = "ALR20 must link the anchor of its runbook entry in the catalog, and DSH3's operations per run panel."
  }
}
