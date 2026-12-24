# Storage's folder and DSH3 Storage, which shows R2's use per bucket, per hour: the last 30
# days' use, the lakehouse's operations per run, the operations by action type and by
# response status, the stored data, the object count, the bytes retrieved, and capture's
# write retries (d012 D13, DSH3 Storage shows R2's use per bucket, per hour). R2's metrics
# are read through Infinity from Cloudflare's GraphQL Analytics API (d012, Infinity and the
# Cloudflare token). Each panel is one local; the grid, draw styles and colours are the
# shared ones of dashboards.tf.

resource "grafana_folder" "storage" {
  title             = "Storage"
  parent_folder_uid = grafana_folder.bikesharing.uid
}

locals {
  # The bucket the pipeline reads and writes, whose operations per run ALR20 watches.
  r2_lakehouse_bucket = "bikesharing-lakehouse"

  # R2's queries (d012, Infinity and the Cloudflare token, Queries). Each is filtered on the
  # account and on its panel's time range, which Grafana writes into the query; a panel
  # groups by the dimensions it shows, so R2 sums the rest. The arguments: the dataset, any
  # filter besides the time range, and the fields.
  r2_graphql = "{ viewer { accounts(filter: {accountTag: \"%s\"}) { %s(limit: 10000, filter: {%sdatetime_geq: \"$${__from:date:iso}\", datetime_lt: \"$${__to:date:iso}\"}) { %s } } } }"

  # Class B's action types, and Class A as every type but Class B's and the free ones (DI20).
  r2_class_b_actions     = sort([for a, c in local.r2_action_classes : a if c == "B"])
  r2_not_class_a_actions = sort([for a, c in local.r2_action_classes : a if c != "A"])
  r2_class_filter = {
    A = "actionType_notin: [${join(", ", [for a in local.r2_not_class_a_actions : "\"${a}\""])}], "
    B = "actionType_in: [${join(", ", [for a in local.r2_class_b_actions : "\"${a}\""])}], "
  }

  r2_queries = {
    operations_by_action_type   = format(local.r2_graphql, var.cloudflare_account_id, "r2OperationsAdaptiveGroups", "", "dimensions { datetimeHour bucketName actionType } sum { requests }")
    operations_by_status        = format(local.r2_graphql, var.cloudflare_account_id, "r2OperationsAdaptiveGroups", "", "dimensions { datetimeHour bucketName actionStatus } sum { requests }")
    storage                     = format(local.r2_graphql, var.cloudflare_account_id, "r2StorageAdaptiveGroups", "", "dimensions { datetimeHour bucketName } max { payloadSize metadataSize objectCount }")
    bytes_retrieved             = format(local.r2_graphql, var.cloudflare_account_id, "r2OperationsAdaptiveGroups", "", "dimensions { datetimeHour bucketName } sum { responseBytes }")
    operations_by_class         = { for c, f in local.r2_class_filter : c => format(local.r2_graphql, var.cloudflare_account_id, "r2OperationsAdaptiveGroups", f, "sum { requests }") }
    lakehouse_operations_hourly = { for c, f in local.r2_class_filter : c => format(local.r2_graphql, var.cloudflare_account_id, "r2OperationsAdaptiveGroups", "bucketName: \"${local.r2_lakehouse_bucket}\", ${f}", "dimensions { datetimeHour } sum { requests }") }
  }

  # JSONata over the response, for Infinity's backend parser. An hour's value is stamped at
  # the hour's end, as a recording rule's sample is, so Infinity's bars line up with
  # REC1's and REC4's; an account-level operation, such as ListBuckets, has no bucket.
  r2_rows      = "data.viewer.accounts.%s"
  r2_hour_end  = "$fromMillis($toMillis(dimensions.datetimeHour) + 3600000)"
  r2_bucket    = "(dimensions.bucketName = \"\" ? \"account\" : dimensions.bucketName)"
  r2_time      = { selector = "time", text = "Time", type = "timestamp" }
  r2_bucket_by = { selector = "bucket", text = "bucket", type = "string" }

  # Infinity returns the rows long, one per hour and label values, which a time series panel
  # draws as one unlabelled series; Grafana's Partition by values splits them into one series
  # per label values, as labels, which the panels' display names read.
  r2_partition = {
    for k, fields in { bucket = ["bucket"], action_type = ["bucket", "action_type"], status = ["bucket", "status"] } :
    k => { id = "partitionByValues", options = { fields = fields, naming = { asLabels = true } } }
  }

  # ALR18's measures, which its DSH3 stats show too: storage as its mean over the range's
  # hours, the account's buckets summed in each hour, in bytes; and the operations summed.
  r2_storage_hours  = "$count($distinct(${format(local.r2_rows, "r2StorageAdaptiveGroups")}.dimensions.datetimeHour))"
  r2_storage_mean   = "$sum(${format(local.r2_rows, "r2StorageAdaptiveGroups")}.(max.payloadSize + max.metadataSize)) / ${local.r2_storage_hours}"
  r2_operations_sum = "$sum(${format(local.r2_rows, "r2OperationsAdaptiveGroups")}.sum.requests)"

  dsh3_prometheus = { type = "prometheus", uid = var.prometheus_datasource_uid }
  dsh3_infinity   = { type = grafana_data_source.cloudflare_analytics.type, uid = grafana_data_source.cloudflare_analytics.uid }

  # What every Infinity query of DSH3 shares: a GraphQL POST to Cloudflare's API with the
  # backend parser, the one alerts can read.
  dsh3_infinity_query = {
    datasource = local.dsh3_infinity
    type       = "graphql"
    source     = "url"
    parser     = "backend"
    url        = "https://api.cloudflare.com/client/v4/graphql"
    filters    = []
  }

  dsh3_capture_events  = local.recording_rules["REC1"].metric
  dsh3_pipeline_events = local.recording_rules["REC4"].metric

  # Panels, in D13's order. `height` places the panel on the grid and is not sent to Grafana.

  # ALR18's measures, over the fixed last 30 days the alert reads: storage as its mean over
  # the hours, the GB-month R2 bills, and the operations summed by class.
  dsh3_stat = {
    type     = "stat"
    height   = local.panel_grid.stat_height
    timeFrom = "30d"
    options = {
      reduceOptions = { calcs = ["lastNotNull"], fields = "", values = false }
      colorMode     = "value"
      graphMode     = "none"
      textMode      = "value"
    }
  }

  dsh3_storage_30d = merge(local.dsh3_stat, {
    id         = 2
    title      = "Storage over 30 days (ALR18)"
    datasource = local.dsh3_infinity
    targets = [merge(local.dsh3_infinity_query, {
      refId         = "A"
      format        = "table"
      url_options   = { method = "POST", body_type = "graphql", body_graphql_query = local.r2_queries.storage, body_graphql_variables = "{}" }
      root_selector = format(local.infinity_jsonata, "[{\"storage\": ${local.r2_storage_mean}}]")
      columns       = [{ selector = "storage", text = "Storage", type = "number" }]
    })]
    fieldConfig = { defaults = { color = { mode = "fixed", fixedColor = local.colours.neutral }, unit = "decbytes" }, overrides = [] }
  })

  dsh3_operations_30d = {
    for c, id in { A = 3, B = 4 } : c => merge(local.dsh3_stat, {
      id         = id
      title      = "Class ${c} operations over 30 days (ALR18)"
      datasource = local.dsh3_infinity
      targets = [merge(local.dsh3_infinity_query, {
        refId         = "A"
        format        = "table"
        url_options   = { method = "POST", body_type = "graphql", body_graphql_query = local.r2_queries.operations_by_class[c], body_graphql_variables = "{}" }
        root_selector = format(local.infinity_jsonata, "[{\"operations\": ${local.r2_operations_sum}}]")
        columns       = [{ selector = "operations", text = "Class ${c} operations", type = "number" }]
      })]
      fieldConfig = { defaults = { color = { mode = "fixed", fixedColor = local.colours.neutral }, unit = "short" }, overrides = [] }
    })
  }

  # Each hour's operations of the lakehouse over its runs, as bars, and the moving 24 h
  # mean ALR20 reads, as a line: the ratio of the 24 h means of operations and runs, which
  # is that of their 24 h sums. The classes are not stacked, since each has its own
  # threshold. Infinity's rows are hourly whatever the range, so `maxDataPoints` keeps the
  # runs' step at the 1 h `interval` on ranges up to a year, not only on the 14 days
  # Grafana keeps metrics for.
  dsh3_operations_per_run = {
    id            = 5
    type          = "timeseries"
    title         = "Operations per run (ALR20)"
    height        = local.panel_grid.height
    datasource    = { type = "datasource", uid = "-- Mixed --" }
    interval      = "1h"
    maxDataPoints = 10000
    targets = concat(
      [
        for c in ["A", "B"] : merge(local.dsh3_infinity_query, {
          refId         = c
          format        = "timeseries"
          url_options   = { method = "POST", body_type = "graphql", body_graphql_query = local.r2_queries.lakehouse_operations_hourly[c], body_graphql_variables = "{}" }
          root_selector = format(local.infinity_jsonata, "[${format(local.r2_rows, "r2OperationsAdaptiveGroups")}.{\"time\": ${local.r2_hour_end}, \"requests\": sum.requests}]")
          columns       = [local.r2_time, { selector = "requests", text = "Class ${c} operations", type = "number" }]
        })
      ],
      [{
        refId        = "C"
        datasource   = local.dsh3_prometheus
        expr         = "sum(sum_over_time(${local.dsh3_pipeline_events}{event=\"run_finished\"}[$__interval]))"
        legendFormat = "Runs"
      }],
    )
    transformations = concat(
      [{ id = "joinByField", options = { byField = "Time", mode = "outer" } }],
      [
        for c in ["A", "B"] : {
          id      = "calculateField"
          options = { mode = "binary", binary = { left = "Class ${c} operations", operator = "/", right = "Runs" }, alias = "Class ${c} per run", replaceFields = false }
        }
      ],
      [
        for f in ["Class A operations", "Class B operations", "Runs"] : {
          id = "calculateField"
          options = {
            mode          = "windowFunctions"
            window        = { field = f, windowSize = 24, windowSizeMode = "fixed", windowAlignment = "trailing", reducer = "mean" }
            alias         = "${f}, 24 h"
            replaceFields = false
          }
        }
      ],
      [
        for c in ["A", "B"] : {
          id      = "calculateField"
          options = { mode = "binary", binary = { left = "Class ${c} operations, 24 h", operator = "/", right = "Runs, 24 h" }, alias = "Class ${c} per run, 24 h mean", replaceFields = false }
        }
      ],
      [{
        id = "organize"
        options = {
          excludeByName = {
            for f in ["Class A operations", "Class B operations", "Runs", "Class A operations, 24 h", "Class B operations, 24 h", "Runs, 24 h"] : f => true
          }
        }
      }],
    )
    fieldConfig = {
      defaults = { color = local.colour_by_label, unit = "short", custom = merge(local.bars, { stacking = { mode = "none", group = "A" } }) }
      overrides = [{
        matcher    = { id = "byRegexp", options = ".*, 24 h mean$" }
        properties = [{ id = "custom.drawStyle", value = "line" }, { id = "custom.lineWidth", value = 2 }]
      }]
    }
    options = local.timeseries_options
  }

  # Grafana names a series by its labels: the bucket and the dimension a panel shows.
  dsh3_operations_by_action_type = {
    id         = 6
    type       = "timeseries"
    title      = "Operations by action type"
    height     = local.panel_grid.height
    datasource = local.dsh3_infinity
    targets = [merge(local.dsh3_infinity_query, {
      refId         = "A"
      format        = "timeseries"
      url_options   = { method = "POST", body_type = "graphql", body_graphql_query = local.r2_queries.operations_by_action_type, body_graphql_variables = "{}" }
      root_selector = format(local.infinity_jsonata, "[${format(local.r2_rows, "r2OperationsAdaptiveGroups")}.{\"time\": ${local.r2_hour_end}, \"bucket\": ${local.r2_bucket}, \"action_type\": dimensions.actionType, \"requests\": sum.requests}]")
      columns       = [local.r2_time, local.r2_bucket_by, { selector = "action_type", text = "action_type", type = "string" }, { selector = "requests", text = "Operations", type = "number" }]
    })]
    transformations = [local.r2_partition.action_type]
    fieldConfig     = { defaults = { color = local.colour_by_label, unit = "short", displayName = "$${__field.labels.bucket} · $${__field.labels.action_type}", custom = local.bars }, overrides = [] }
    options         = local.timeseries_options
  }

  dsh3_operations_by_status = {
    id         = 7
    type       = "timeseries"
    title      = "Operations by response status"
    height     = local.panel_grid.height
    datasource = local.dsh3_infinity
    targets = [merge(local.dsh3_infinity_query, {
      refId         = "A"
      format        = "timeseries"
      url_options   = { method = "POST", body_type = "graphql", body_graphql_query = local.r2_queries.operations_by_status, body_graphql_variables = "{}" }
      root_selector = format(local.infinity_jsonata, "[${format(local.r2_rows, "r2OperationsAdaptiveGroups")}.{\"time\": ${local.r2_hour_end}, \"bucket\": ${local.r2_bucket}, \"status\": dimensions.actionStatus, \"requests\": sum.requests}]")
      columns       = [local.r2_time, local.r2_bucket_by, { selector = "status", text = "status", type = "string" }, { selector = "requests", text = "Operations", type = "number" }]
    })]
    transformations = [local.r2_partition.status]
    fieldConfig     = { defaults = { color = local.colour_by_label, unit = "short", decimals = 0, displayName = "$${__field.labels.bucket} · $${__field.labels.status}", custom = local.bars }, overrides = [] }
    options         = local.timeseries_options
  }

  # A level, what R2 holds in each hour, so a line.
  dsh3_stored_data = {
    id         = 8
    type       = "timeseries"
    title      = "Stored data"
    height     = local.panel_grid.height
    datasource = local.dsh3_infinity
    targets = [merge(local.dsh3_infinity_query, {
      refId         = "A"
      format        = "timeseries"
      url_options   = { method = "POST", body_type = "graphql", body_graphql_query = local.r2_queries.storage, body_graphql_variables = "{}" }
      root_selector = format(local.infinity_jsonata, "[${format(local.r2_rows, "r2StorageAdaptiveGroups")}.{\"time\": ${local.r2_hour_end}, \"bucket\": ${local.r2_bucket}, \"size\": max.payloadSize + max.metadataSize}]")
      columns       = [local.r2_time, local.r2_bucket_by, { selector = "size", text = "Stored data", type = "number" }]
    })]
    transformations = [local.r2_partition.bucket]
    fieldConfig     = { defaults = { color = local.colour_by_label, unit = "decbytes", displayName = "$${__field.labels.bucket}", custom = local.line }, overrides = [] }
    options         = local.timeseries_options
  }

  dsh3_object_count = {
    id         = 9
    type       = "timeseries"
    title      = "Object count"
    height     = local.panel_grid.height
    datasource = local.dsh3_infinity
    targets = [merge(local.dsh3_infinity_query, {
      refId         = "A"
      format        = "timeseries"
      url_options   = { method = "POST", body_type = "graphql", body_graphql_query = local.r2_queries.storage, body_graphql_variables = "{}" }
      root_selector = format(local.infinity_jsonata, "[${format(local.r2_rows, "r2StorageAdaptiveGroups")}.{\"time\": ${local.r2_hour_end}, \"bucket\": ${local.r2_bucket}, \"objects\": max.objectCount}]")
      columns       = [local.r2_time, local.r2_bucket_by, { selector = "objects", text = "Objects", type = "number" }]
    })]
    transformations = [local.r2_partition.bucket]
    fieldConfig     = { defaults = { color = local.colour_by_label, unit = "short", displayName = "$${__field.labels.bucket}", custom = local.line }, overrides = [] }
    options         = local.timeseries_options
  }

  dsh3_bytes_retrieved = {
    id         = 10
    type       = "timeseries"
    title      = "Bytes retrieved"
    height     = local.panel_grid.height
    datasource = local.dsh3_infinity
    targets = [merge(local.dsh3_infinity_query, {
      refId         = "A"
      format        = "timeseries"
      url_options   = { method = "POST", body_type = "graphql", body_graphql_query = local.r2_queries.bytes_retrieved, body_graphql_variables = "{}" }
      root_selector = format(local.infinity_jsonata, "[${format(local.r2_rows, "r2OperationsAdaptiveGroups")}.{\"time\": ${local.r2_hour_end}, \"bucket\": ${local.r2_bucket}, \"bytes\": sum.responseBytes}]")
      columns       = [local.r2_time, local.r2_bucket_by, { selector = "bytes", text = "Bytes retrieved", type = "number" }]
    })]
    transformations = [local.r2_partition.bucket]
    fieldConfig     = { defaults = { color = local.colour_by_label, unit = "decbytes", displayName = "$${__field.labels.bucket}", custom = local.bars }, overrides = [] }
    options         = local.timeseries_options
  }

  # Capture's events that log the attempts of a write to R2, from the registry: the feeds'
  # and the index's.
  dsh3_write_events = sort(distinct([for e in local.registry.events : e.event if e.component == "capture" && contains(e.fields, "write_attempts")]))

  # Capture's writes of an object to R2 that needed a retry, by hour (d012 #1). The index's
  # events have no feed, so their series shows as the system's index.
  dsh3_write_retries = {
    id         = 11
    type       = "timeseries"
    title      = "Write retries"
    height     = local.panel_grid.height
    datasource = local.dsh3_prometheus
    interval   = "1h"
    targets = [{
      refId        = "A"
      datasource   = local.dsh3_prometheus
      expr         = "label_replace(sum by (system, feed) (sum_over_time(${local.dsh3_capture_events}{event=~\"${join("|", local.dsh3_write_events)}\", write_attempts!~\"|1\"}[$__interval])), \"feed\", \"index\", \"feed\", \"\")"
      legendFormat = "{{system}} · {{feed}}"
    }]
    fieldConfig = { defaults = { color = { mode = "fixed", fixedColor = local.colours.warning }, decimals = 0, custom = local.bars }, overrides = [] }
    options     = local.timeseries_options
  }

  # D13's Service row, its only one, as lines of panels in D13's order, placed by the shared
  # grid of dashboards.tf. The three stats share one line. IDs are fixed, since an alert's
  # link to its panel cites one.
  dsh3_rows = [
    {
      id    = 1
      title = "Service"
      lines = [
        [local.dsh3_storage_30d, local.dsh3_operations_30d["A"], local.dsh3_operations_30d["B"]],
        [local.dsh3_operations_per_run, local.dsh3_operations_by_action_type, local.dsh3_operations_by_status],
        [local.dsh3_stored_data, local.dsh3_object_count, local.dsh3_bytes_retrieved],
        [local.dsh3_write_retries],
      ]
    },
  ]
}

# No variable, since DSH3's series are per bucket; both capture and the pipeline write to
# R2, so it carries the deployments of both.
resource "grafana_dashboard" "storage" {
  folder = grafana_folder.storage.uid
  config_json = jsonencode({
    uid         = local.dashboard_uids.DSH3
    title       = "DSH3 Storage"
    time        = local.dashboard_defaults.time
    templating  = { list = [] }
    annotations = { list = [local.alert_annotation, local.deployment_annotations["capture"], local.deployment_annotations["pipeline"]] }
    panels      = local.dashboard_panels["DSH3"]
  })
}

locals {
  alr18_urgency = "ticket"

  # ALR18's measures over the last 30 days (d012 D5; Infinity and the Cloudflare token,
  # ALR18's 30 days), each a rule that links the DSH3 stat showing it. `selector` is the
  # JSONata of the measure's one row, in the column `column`; storage gives no row when
  # R2 has no hour of storage, so the rule has no series rather than a division by zero.
  alr18_rules = {
    "ALR18 storage" = {
      summary   = "R2's storage over the last 30 days exceeds its monthly free tier"
      query     = local.r2_queries.storage
      column    = "storage"
      selector  = "${local.r2_storage_hours} = 0 ? [] : [{\"storage\": ${local.r2_storage_mean} / 1000000000}]"
      value     = "{{ printf \"%.2f\" $values.A.Value }} GB-month in 30 days"
      threshold = local.r2_free_tier.storage_gb_month
      unit      = " GB-month"
      panel     = local.dsh3_storage_30d.id
    }
    "ALR18 Class A operations" = {
      summary   = "R2's Class A operations over the last 30 days exceed their monthly free tier"
      query     = local.r2_queries.operations_by_class["A"]
      column    = "operations"
      selector  = "[{\"operations\": ${local.r2_operations_sum}}]"
      value     = "{{ printf \"%.0f\" $values.A.Value }} operations in 30 days"
      threshold = local.r2_free_tier.class_a_operations
      unit      = " operations"
      panel     = local.dsh3_operations_30d["A"].id
    }
    "ALR18 Class B operations" = {
      summary   = "R2's Class B operations over the last 30 days exceed their monthly free tier"
      query     = local.r2_queries.operations_by_class["B"]
      column    = "operations"
      selector  = "[{\"operations\": ${local.r2_operations_sum}}]"
      value     = "{{ printf \"%.0f\" $values.A.Value }} operations in 30 days"
      threshold = local.r2_free_tier.class_b_operations
      unit      = " operations"
      panel     = local.dsh3_operations_30d["B"].id
    }
  }

  # ALR18 reads 30 days, so an hourly evaluation is enough for a ticket and spares
  # Cloudflare's API a call a minute.
  alr18_window_s   = 30 * 86400
  alr18_interval_s = 3600
}

# ALR18, R2's use over the last 30 days against its monthly free tier, read through
# Infinity as a table of one row with no time column, so the rule sees one number.
resource "grafana_rule_group" "alr18" {
  name             = "ALR18 R2's use exceeds its free tier"
  folder_uid       = grafana_folder.storage.uid
  interval_seconds = local.alr18_interval_s

  dynamic "rule" {
    for_each = local.alr18_rules

    content {
      name           = rule.key
      condition      = "B"
      for            = "0s"
      no_data_state  = "OK"
      exec_err_state = "Error"

      labels = { alert_id = "ALR18", urgency = local.alr18_urgency, component = "storage" }

      annotations = {
        summary          = rule.value.summary
        value            = rule.value.value
        threshold        = "over ${rule.value.threshold}${rule.value.unit}"
        runbook_url      = "${local.runbook_base_url}#alr18-r2s-use-over-the-last-30-days-exceeds-its-free-tier-for-a-month"
        __dashboardUid__ = jsondecode(grafana_dashboard.storage.config_json).uid
        __panelId__      = tostring(rule.value.panel)
      }

      data {
        ref_id         = "A"
        datasource_uid = grafana_data_source.cloudflare_analytics.uid

        relative_time_range {
          from = local.alr18_window_s
          to   = 0
        }

        model = jsonencode(merge(local.dsh3_infinity_query, {
          format        = "table"
          url_options   = { method = "POST", body_type = "graphql", body_graphql_query = rule.value.query, body_graphql_variables = "{}" }
          root_selector = format(local.infinity_jsonata, rule.value.selector)
          columns       = [{ selector = rule.value.column, text = rule.value.column, type = "number" }]
        }))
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
  # ALR20 reports a regression, whose action, finding its cause, can wait for days, so it is
  # a ticket (d012 D5, ALR19 and ALR20).
  alr20_urgency = "ticket"

  # ALR20's runs: REC4's run_finished over the window, summed into one series with no labels,
  # as Infinity's row has none, so the Math expression pairs them.
  alr20_runs_expr = "sum(sum_over_time(${local.dsh3_pipeline_events}{event=~\"${local.alert_event_regex["ALR20"]}\"}[${local.regression_window_h}h]))"
}

# ALR20, the lakehouse's operations of a class per run over 24 h above twice its baseline,
# one rule per class: the class's operations from Cloudflare, read as ALR18 reads them, the
# hourly query DSH3's Operations per run shows, divided by REC4's runs in a server-side Math
# expression. Its window exceeds 1 h, so it is evaluated every hour (ADR-0054). No run over
# 24 h is no series, which is Normal; ALR8 reports the silence.
resource "grafana_rule_group" "alr20" {
  name             = "ALR20 Runs read more"
  folder_uid       = grafana_folder.storage.uid
  interval_seconds = local.long_window_rules_interval_s

  dynamic "rule" {
    for_each = local.alr20_operations_per_run

    content {
      name           = "ALR20 Class ${rule.key} operations per run"
      condition      = "D"
      for            = "0s"
      no_data_state  = "OK"
      exec_err_state = "Error"

      labels = { alert_id = "ALR20", urgency = local.alr20_urgency, component = "storage" }

      annotations = {
        summary          = "The pipeline's runs read more Class ${rule.key} operations of ${local.r2_lakehouse_bucket} over ${local.regression_window_h} h"
        value            = "{{ printf \"%.0f\" $values.C.Value }} per run"
        threshold        = "over ${rule.value} per run"
        events_query     = "${local.recording_rules["REC4"].selector} | event=~\"${local.alert_event_regex["ALR20"]}\""
        runbook_url      = "${local.runbook_base_url}#alr20-the-pipelines-runs-read-more-from-r2"
        __dashboardUid__ = jsondecode(grafana_dashboard.storage.config_json).uid
        __panelId__      = tostring(local.dsh3_operations_per_run.id)
      }

      data {
        ref_id         = "A"
        datasource_uid = grafana_data_source.cloudflare_analytics.uid

        relative_time_range {
          from = local.regression_window_h * 3600
          to   = 0
        }

        model = jsonencode(merge(local.dsh3_infinity_query, {
          format        = "table"
          url_options   = { method = "POST", body_type = "graphql", body_graphql_query = local.r2_queries.lakehouse_operations_hourly[rule.key], body_graphql_variables = "{}" }
          root_selector = format(local.infinity_jsonata, "[{\"operations\": ${local.r2_operations_sum}}]")
          columns       = [{ selector = "operations", text = "operations", type = "number" }]
        }))
      }

      data {
        ref_id         = "B"
        datasource_uid = var.prometheus_datasource_uid
        query_type     = "instant"

        relative_time_range {
          from = local.pipeline_rule_interval_s
          to   = 0
        }

        model = jsonencode({
          refId     = "B"
          queryType = "instant"
          instant   = true
          expr      = local.alr20_runs_expr
        })
      }

      data {
        ref_id         = "C"
        datasource_uid = "__expr__"

        relative_time_range {
          from = 0
          to   = 0
        }

        model = jsonencode({
          refId      = "C"
          type       = "math"
          expression = "$A / $B"
        })
      }

      data {
        ref_id         = "D"
        datasource_uid = "__expr__"

        relative_time_range {
          from = 0
          to   = 0
        }

        model = jsonencode({
          refId      = "D"
          type       = "threshold"
          expression = "C"
          conditions = [{ evaluator = { type = "gt", params = [rule.value] } }]
        })
      }
    }
  }
}
