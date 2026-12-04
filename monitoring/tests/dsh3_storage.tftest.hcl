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

# DSH3 Storage (d012 D13), with its panels over Infinity and REC1; Steps 33 and 45 add
# ALR18's and ALR20's state.

# Verifies d012 R34, R40
run "dsh3_holds_d13s_service_row_and_panels_in_order" {
  command = plan

  assert {
    condition = [for p in jsondecode(grafana_dashboard.storage.config_json).panels : [p.type, p.title]] == [
      ["row", "Service"],
      ["stat", "Storage over 30 days (ALR18)"],
      ["stat", "Class A operations over 30 days (ALR18)"],
      ["stat", "Class B operations over 30 days (ALR18)"],
      ["timeseries", "Operations per run (ALR20)"],
      ["timeseries", "Operations by action type"],
      ["timeseries", "Operations by response status"],
      ["timeseries", "Stored data"],
      ["timeseries", "Object count"],
      ["timeseries", "Bytes retrieved"],
      ["timeseries", "Write retries"],
    ]
    error_message = "DSH3 must hold D13's Service row only, with its panels in D13's order."
  }
}

# Verifies d012 R34
run "dsh3_lays_its_panels_out_on_the_grid" {
  command = plan

  # The three stats share one line, 4 high; three panels a line, 8 high; a line with one
  # panel fills the 24 columns.
  assert {
    condition = [for p in jsondecode(grafana_dashboard.storage.config_json).panels : [p.gridPos.x, p.gridPos.y, p.gridPos.w, p.gridPos.h]] == [
      [0, 0, 24, 1],
      [0, 1, 8, 4],
      [8, 1, 8, 4],
      [16, 1, 8, 4],
      [0, 5, 8, 8],
      [8, 5, 8, 8],
      [16, 5, 8, 8],
      [0, 13, 8, 8],
      [8, 13, 8, 8],
      [16, 13, 8, 8],
      [0, 21, 24, 8],
    ]
    error_message = "DSH3's panels must follow the grid of Panel sizes."
  }

  assert {
    condition     = length(distinct([for p in jsondecode(grafana_dashboard.storage.config_json).panels : p.id])) == 11
    error_message = "Every panel of DSH3 must have its own ID."
  }
}

# Verifies d012 R40
run "dsh3_reads_r2_through_infinity_with_the_account_and_the_panels_range" {
  command = plan

  # Every Infinity query POSTs GraphQL to Cloudflare's API with the backend parser, the
  # one alerts can read, filtered on the account and on the panel's time range.
  assert {
    condition = alltrue(flatten([
      for p in jsondecode(grafana_dashboard.storage.config_json).panels : [
        for t in p.targets : (
          t.type == "graphql" &&
          t.parser == "backend" &&
          t.url == "https://api.cloudflare.com/client/v4/graphql" &&
          t.url_options.method == "POST" &&
          strcontains(t.url_options.body_graphql_query, "accountTag: \"${var.cloudflare_account_id}\"") &&
          strcontains(t.url_options.body_graphql_query, "datetime_geq: \"$${__from:date:iso}\", datetime_lt: \"$${__to:date:iso}\"")
        ) if t.datasource.type == "yesoreyeram-infinity-datasource"
      ] if p.type != "row"
    ]))
    error_message = "Every Infinity query of DSH3 must POST GraphQL to Cloudflare's API with the backend parser, the account and the panel's range."
  }

  assert {
    condition = alltrue(flatten([
      for p in jsondecode(grafana_dashboard.storage.config_json).panels : [
        for t in p.targets : t.datasource.uid == "cloudflare-analytics"
        if t.datasource.type == "yesoreyeram-infinity-datasource"
      ] if p.type != "row"
    ]))
    error_message = "DSH3's Infinity queries must read the Cloudflare Analytics data source."
  }

  # Each panel reads its dataset of the Queries table.
  assert {
    condition = {
      for p in jsondecode(grafana_dashboard.storage.config_json).panels : p.title => join(", ", sort(distinct([
        for t in p.targets : regex("r2(?:Operations|Storage)AdaptiveGroups", t.url_options.body_graphql_query)
        if t.datasource.type == "yesoreyeram-infinity-datasource"
      ]))) if p.type != "row" && p.title != "Write retries"
      } == {
      "Storage over 30 days (ALR18)"            = "r2StorageAdaptiveGroups"
      "Class A operations over 30 days (ALR18)" = "r2OperationsAdaptiveGroups"
      "Class B operations over 30 days (ALR18)" = "r2OperationsAdaptiveGroups"
      "Operations per run (ALR20)"              = "r2OperationsAdaptiveGroups"
      "Operations by action type"               = "r2OperationsAdaptiveGroups"
      "Operations by response status"           = "r2OperationsAdaptiveGroups"
      "Stored data"                             = "r2StorageAdaptiveGroups"
      "Object count"                            = "r2StorageAdaptiveGroups"
      "Bytes retrieved"                         = "r2OperationsAdaptiveGroups"
    }
    error_message = "Each Infinity panel of DSH3 must read its R2 dataset."
  }

  # Each panel groups by the dimensions it shows, so R2 sums them.
  assert {
    condition = {
      for p in jsondecode(grafana_dashboard.storage.config_json).panels : p.title => one(p.targets).url_options.body_graphql_query
      if contains(["Operations by action type", "Operations by response status", "Stored data", "Bytes retrieved"], p.title)
      } == {
      "Operations by action type"     = "{ viewer { accounts(filter: {accountTag: \"0123456789abcdef0123456789abcdef\"}) { r2OperationsAdaptiveGroups(limit: 10000, filter: {datetime_geq: \"$${__from:date:iso}\", datetime_lt: \"$${__to:date:iso}\"}) { dimensions { datetimeHour bucketName actionType } sum { requests } } } } }"
      "Operations by response status" = "{ viewer { accounts(filter: {accountTag: \"0123456789abcdef0123456789abcdef\"}) { r2OperationsAdaptiveGroups(limit: 10000, filter: {datetime_geq: \"$${__from:date:iso}\", datetime_lt: \"$${__to:date:iso}\"}) { dimensions { datetimeHour bucketName actionStatus } sum { requests } } } } }"
      "Stored data"                   = "{ viewer { accounts(filter: {accountTag: \"0123456789abcdef0123456789abcdef\"}) { r2StorageAdaptiveGroups(limit: 10000, filter: {datetime_geq: \"$${__from:date:iso}\", datetime_lt: \"$${__to:date:iso}\"}) { dimensions { datetimeHour bucketName } max { payloadSize metadataSize objectCount } } } } }"
      "Bytes retrieved"               = "{ viewer { accounts(filter: {accountTag: \"0123456789abcdef0123456789abcdef\"}) { r2OperationsAdaptiveGroups(limit: 10000, filter: {datetime_geq: \"$${__from:date:iso}\", datetime_lt: \"$${__to:date:iso}\"}) { dimensions { datetimeHour bucketName } sum { responseBytes } } } } }"
    }
    error_message = "DSH3's panels by bucket must group R2's metrics by hour, bucket and the dimension they show."
  }

  # An hour's value is stamped at the hour's end, as a recording rule's sample is, so
  # Infinity's bars line up with REC1's and REC4's.
  assert {
    condition = alltrue(flatten([
      for p in jsondecode(grafana_dashboard.storage.config_json).panels : [
        for t in p.targets : strcontains(t.root_selector, "$fromMillis($toMillis(dimensions.datetimeHour) + 3600000)")
        if t.datasource.type == "yesoreyeram-infinity-datasource"
      ] if p.type == "timeseries" && p.title != "Write retries"
    ]))
    error_message = "DSH3's hourly Infinity series must stamp each hour at its end."
  }
}

# Verifies d012 R40
run "dsh3_counts_r2_operations_by_class_from_the_pricing" {
  command = plan

  # The class map holds Cloudflare's pricing lists (docs/sources/cloudflare.md, R2:
  # pricing and operations).
  assert {
    condition = sort([for a, c in local.r2_action_classes : a if c == "B"]) == sort([
      "HeadBucket", "HeadObject", "GetObject", "UsageSummary", "GetBucketEncryption",
      "GetBucketLocation", "GetBucketCors", "GetBucketLifecycleConfiguration",
    ])
    error_message = "Class B must be the action types Cloudflare's pricing lists as Class B."
  }

  assert {
    condition = sort([for a, c in local.r2_action_classes : a if c == "A"]) == sort([
      "ListBuckets", "PutBucket", "ListObjects", "PutObject", "CopyObject", "CreateMultipartUpload",
      "UploadPart", "UploadPartCopy", "CompleteMultipartUpload", "ListMultipartUploads", "ListParts",
      "LifecycleStorageTierTransition", "PutBucketEncryption", "PutBucketCors", "PutBucketLifecycleConfiguration",
    ])
    error_message = "Class A must be the action types Cloudflare's pricing lists as Class A."
  }

  assert {
    condition     = sort([for a, c in local.r2_action_classes : a if c == "free"]) == sort(["DeleteObject", "DeleteBucket", "AbortMultipartUpload"])
    error_message = "The free class must be the action types Cloudflare's pricing lists as free operations."
  }

  # Class B selects its listed types and Class A every type but Class B's and the free ones,
  # so a type the pricing does not list counts as Class A (DI20).
  assert {
    condition = alltrue(flatten([
      for p in jsondecode(grafana_dashboard.storage.config_json).panels : [
        for t in p.targets : (
          strcontains(t.url_options.body_graphql_query, "actionType_notin: [\"AbortMultipartUpload\", \"DeleteBucket\", \"DeleteObject\", \"GetBucketCors\", \"GetBucketEncryption\", \"GetBucketLifecycleConfiguration\", \"GetBucketLocation\", \"GetObject\", \"HeadBucket\", \"HeadObject\", \"UsageSummary\"]")
          ) if t.datasource.type == "yesoreyeram-infinity-datasource" && (
          t.refId == "A"
        )
      ] if contains(["Class A operations over 30 days (ALR18)", "Operations per run (ALR20)"], p.title)
    ]))
    error_message = "Class A must count every action type but Class B's and the free ones."
  }

  assert {
    condition = alltrue(flatten([
      for p in jsondecode(grafana_dashboard.storage.config_json).panels : [
        for t in p.targets : (
          strcontains(t.url_options.body_graphql_query, "actionType_in: [\"GetBucketCors\", \"GetBucketEncryption\", \"GetBucketLifecycleConfiguration\", \"GetBucketLocation\", \"GetObject\", \"HeadBucket\", \"HeadObject\", \"UsageSummary\"]")
          ) if t.datasource.type == "yesoreyeram-infinity-datasource" && (
          (p.title == "Class B operations over 30 days (ALR18)" && t.refId == "A") || (p.title == "Operations per run (ALR20)" && t.refId == "B")
        )
      ] if contains(["Class B operations over 30 days (ALR18)", "Operations per run (ALR20)"], p.title)
    ]))
    error_message = "Class B must count Class B's action types only."
  }
}

# Write retries selects write_attempts over 1: writeObject in capture/src/storage.js
# writes 1 to 3, and a failure before any write writes none. Its events are capture's that
# the registry lists with write_attempts, the feeds' and the index's; the index has no feed.
# Verifies d012 R40
run "dsh3_operations_per_run_and_write_retries_read_the_recording_rules" {
  command = plan

  assert {
    condition = [
      for p in jsondecode(grafana_dashboard.storage.config_json).panels : one(p.targets).expr if p.title == "Write retries"
    ] == ["label_replace(sum by (system, feed) (sum_over_time(capture:events:count1m{event=~\"feed_captured|feed_failed|index_refreshed|index_rejected\", write_attempts!~\"|1\"}[$__interval])), \"feed\", \"index\", \"feed\", \"\")"]
    error_message = "Write retries must count REC1's feed and index writes with write_attempts over 1, by feed, the index as one."
  }

  # Infinity's rows are hourly whatever the range, so the runs' step must stay at 1 h on
  # ranges past 14 days too, or the per-run ratios and the 24-row window drift.
  assert {
    condition = [
      for p in jsondecode(grafana_dashboard.storage.config_json).panels : [p.interval, p.maxDataPoints] if p.title == "Operations per run (ALR20)"
    ] == [["1h", 10000]]
    error_message = "Operations per run must keep its step at 1 h on any range up to a year."
  }

  # Operations per run joins the lakehouse's operations by class with REC4's runs.
  assert {
    condition = [
      for p in jsondecode(grafana_dashboard.storage.config_json).panels : [
        for t in p.targets : t.expr if t.datasource.type == "prometheus"
      ] if p.title == "Operations per run (ALR20)"
    ][0] == ["sum(sum_over_time(pipeline:events:count5m{event=\"run_finished\"}[$__interval]))"]
    error_message = "Operations per run must divide by REC4's run_finished count."
  }

  assert {
    condition = alltrue(flatten([
      for p in jsondecode(grafana_dashboard.storage.config_json).panels : [
        for t in p.targets : strcontains(t.url_options.body_graphql_query, "bucketName: \"bikesharing-lakehouse\"")
        if t.datasource.type == "yesoreyeram-infinity-datasource"
      ] if p.title == "Operations per run (ALR20)"
    ]))
    error_message = "Operations per run must read bikesharing-lakehouse's operations only."
  }

  # Each hour's operations over its runs as bars, and the moving 24 h mean as a line: the
  # ratio of the 24 h means of operations and runs, which is that of their 24 h sums.
  assert {
    condition = [
      for p in jsondecode(grafana_dashboard.storage.config_json).panels : [
        for t in p.transformations : t.options.alias if t.id == "calculateField"
      ] if p.title == "Operations per run (ALR20)"
      ][0] == [
      "Class A per run", "Class B per run",
      "Class A operations, 24 h", "Class B operations, 24 h", "Runs, 24 h",
      "Class A per run, 24 h mean", "Class B per run, 24 h mean",
    ]
    error_message = "Operations per run must compute each hour's ratio and the ratio of the 24 h means."
  }

  assert {
    condition = alltrue(flatten([
      for p in jsondecode(grafana_dashboard.storage.config_json).panels : [
        for t in p.transformations : t.options.window.windowSize == 24 && t.options.window.reducer == "mean"
        if t.id == "calculateField" && t.options.mode == "windowFunctions"
      ] if p.title == "Operations per run (ALR20)"
    ]))
    error_message = "Operations per run's moving mean must span 24 hours."
  }
}

# Infinity returns R2's rows long, one row per hour and label values; a time series panel
# draws them as one unlabelled series, so each panel partitions them into one series per
# label values, the labels its display name reads.
# Verifies d012 R40
run "dsh3_r2_panels_draw_one_series_per_bucket_and_label" {
  command = plan

  assert {
    condition = {
      for p in jsondecode(grafana_dashboard.storage.config_json).panels : p.title => [
        for t in p.transformations : [t.options.fields, t.options.naming.asLabels] if t.id == "partitionByValues"
      ]
      if contains(["Operations by action type", "Operations by response status", "Stored data", "Object count", "Bytes retrieved"], p.title)
      } == {
      "Operations by action type"     = [[["bucket", "action_type"], true]]
      "Operations by response status" = [[["bucket", "status"], true]]
      "Stored data"                   = [[["bucket"], true]]
      "Object count"                  = [[["bucket"], true]]
      "Bytes retrieved"               = [[["bucket"], true]]
    }
    error_message = "R2's panels by bucket must partition their rows by bucket and their other label, as labels."
  }
}

# Verifies d012 R36
run "dsh3_opens_on_the_last_24_h_and_its_stats_read_the_last_30_days" {
  command = plan

  assert {
    condition     = jsondecode(grafana_dashboard.storage.config_json).time == { from = "now-24h", to = "now" }
    error_message = "DSH3 must open on the last 24 h."
  }

  # ALR18's measures read a fixed relative range, as the alert does.
  assert {
    condition = alltrue([
      for p in jsondecode(grafana_dashboard.storage.config_json).panels : p.timeFrom == "30d" if p.type == "stat"
    ])
    error_message = "DSH3's stats must read the last 30 days."
  }
}

# Verifies d012 R40
run "dsh3_has_no_variable_and_carries_the_alerts_state_and_both_writers_deployments" {
  command = plan

  assert {
    condition     = jsondecode(grafana_dashboard.storage.config_json).templating.list == []
    error_message = "DSH3 must have no variable, since its series are per bucket."
  }

  assert {
    condition     = [for a in jsondecode(grafana_dashboard.storage.config_json).annotations.list : a.name] == ["Annotations & Alerts", "Capture deployments", "Pipeline deployments"]
    error_message = "DSH3 must carry the alerts' state changes and the deployment annotations of capture and the pipeline."
  }
}

# Verifies d012 R48
run "dsh3_colours_follow_d19" {
  command = plan

  assert {
    condition = {
      for p in jsondecode(grafana_dashboard.storage.config_json).panels : p.title => p.fieldConfig.defaults.color if p.type != "row"
      } == {
      "Storage over 30 days (ALR18)"            = { mode = "fixed", fixedColor = "blue" }
      "Class A operations over 30 days (ALR18)" = { mode = "fixed", fixedColor = "blue" }
      "Class B operations over 30 days (ALR18)" = { mode = "fixed", fixedColor = "blue" }
      "Operations per run (ALR20)"              = { mode = "palette-classic" }
      "Operations by action type"               = { mode = "palette-classic" }
      "Operations by response status"           = { mode = "palette-classic" }
      "Stored data"                             = { mode = "palette-classic" }
      "Object count"                            = { mode = "palette-classic" }
      "Bytes retrieved"                         = { mode = "palette-classic" }
      "Write retries"                           = { mode = "fixed", fixedColor = "orange" }
    }
    error_message = "DSH3's colours must follow D19: a measure of one series blue, retries orange, series by a label the classic palette."
  }
}

run "dsh3_is_titled_with_its_id_in_storages_folder" {
  command = plan

  override_resource {
    target          = grafana_folder.storage
    values          = { uid = "storage-folder" }
    override_during = plan
  }

  assert {
    condition     = grafana_folder.storage.title == "Storage" && grafana_dashboard.storage.folder == "storage-folder"
    error_message = "DSH3 must be in Storage's folder."
  }

  assert {
    condition = (
      jsondecode(grafana_dashboard.storage.config_json).title == "DSH3 Storage" &&
      jsondecode(grafana_dashboard.storage.config_json).uid == "dsh3-storage" &&
      contains(local.artefact_ids, "DSH3")
    )
    error_message = "DSH3 must be titled with its ID, keep a fixed uid, and be an artefact the catalog checks."
  }
}
