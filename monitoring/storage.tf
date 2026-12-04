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

  # Class B's action types, and Class A as every other type (DI20).
  r2_class_b_actions = sort([for a, c in local.r2_action_classes : a if c == "B"])
  r2_class_filter = {
    A = "actionType_notin: [${join(", ", [for a in local.r2_class_b_actions : "\"${a}\""])}], "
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
      root_selector = "[{\"storage\": $sum(${format(local.r2_rows, "r2StorageAdaptiveGroups")}.(max.payloadSize + max.metadataSize)) / $count($distinct(${format(local.r2_rows, "r2StorageAdaptiveGroups")}.dimensions.datetimeHour))}]"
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
        root_selector = "[{\"operations\": $sum(${format(local.r2_rows, "r2OperationsAdaptiveGroups")}.sum.requests)}]"
        columns       = [{ selector = "operations", text = "Class ${c} operations", type = "number" }]
      })]
      fieldConfig = { defaults = { color = { mode = "fixed", fixedColor = local.colours.neutral }, unit = "short" }, overrides = [] }
    })
  }

  # Each hour's operations of the lakehouse over its runs, as bars, and the moving 24 h
  # mean ALR20 reads, as a line: the ratio of the 24 h means of operations and runs, which
  # is that of their 24 h sums. The classes are not stacked, since each has its own
  # threshold.
  dsh3_operations_per_run = {
    id         = 5
    type       = "timeseries"
    title      = "Operations per run (ALR20)"
    height     = local.panel_grid.height
    datasource = { type = "datasource", uid = "-- Mixed --" }
    interval   = "1h"
    targets = concat(
      [
        for c in ["A", "B"] : merge(local.dsh3_infinity_query, {
          refId         = c
          format        = "timeseries"
          url_options   = { method = "POST", body_type = "graphql", body_graphql_query = local.r2_queries.lakehouse_operations_hourly[c], body_graphql_variables = "{}" }
          root_selector = "[${format(local.r2_rows, "r2OperationsAdaptiveGroups")}.{\"time\": ${local.r2_hour_end}, \"requests\": sum.requests}]"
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
      root_selector = "[${format(local.r2_rows, "r2OperationsAdaptiveGroups")}.{\"time\": ${local.r2_hour_end}, \"bucket\": ${local.r2_bucket}, \"action_type\": dimensions.actionType, \"requests\": sum.requests}]"
      columns       = [local.r2_time, local.r2_bucket_by, { selector = "action_type", text = "action_type", type = "string" }, { selector = "requests", text = "Operations", type = "number" }]
    })]
    fieldConfig = { defaults = { color = local.colour_by_label, unit = "short", displayName = "$${__field.labels.bucket} · $${__field.labels.action_type}", custom = local.bars }, overrides = [] }
    options     = local.timeseries_options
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
      root_selector = "[${format(local.r2_rows, "r2OperationsAdaptiveGroups")}.{\"time\": ${local.r2_hour_end}, \"bucket\": ${local.r2_bucket}, \"status\": dimensions.actionStatus, \"requests\": sum.requests}]"
      columns       = [local.r2_time, local.r2_bucket_by, { selector = "status", text = "status", type = "string" }, { selector = "requests", text = "Operations", type = "number" }]
    })]
    fieldConfig = { defaults = { color = local.colour_by_label, unit = "short", displayName = "$${__field.labels.bucket} · $${__field.labels.status}", custom = local.bars }, overrides = [] }
    options     = local.timeseries_options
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
      root_selector = "[${format(local.r2_rows, "r2StorageAdaptiveGroups")}.{\"time\": ${local.r2_hour_end}, \"bucket\": ${local.r2_bucket}, \"size\": max.payloadSize + max.metadataSize}]"
      columns       = [local.r2_time, local.r2_bucket_by, { selector = "size", text = "Stored data", type = "number" }]
    })]
    fieldConfig = { defaults = { color = local.colour_by_label, unit = "decbytes", displayName = "$${__field.labels.bucket}", custom = local.line }, overrides = [] }
    options     = local.timeseries_options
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
      root_selector = "[${format(local.r2_rows, "r2StorageAdaptiveGroups")}.{\"time\": ${local.r2_hour_end}, \"bucket\": ${local.r2_bucket}, \"objects\": max.objectCount}]"
      columns       = [local.r2_time, local.r2_bucket_by, { selector = "objects", text = "Objects", type = "number" }]
    })]
    fieldConfig = { defaults = { color = local.colour_by_label, unit = "short", displayName = "$${__field.labels.bucket}", custom = local.line }, overrides = [] }
    options     = local.timeseries_options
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
      root_selector = "[${format(local.r2_rows, "r2OperationsAdaptiveGroups")}.{\"time\": ${local.r2_hour_end}, \"bucket\": ${local.r2_bucket}, \"bytes\": sum.responseBytes}]"
      columns       = [local.r2_time, local.r2_bucket_by, { selector = "bytes", text = "Bytes retrieved", type = "number" }]
    })]
    fieldConfig = { defaults = { color = local.colour_by_label, unit = "decbytes", displayName = "$${__field.labels.bucket}", custom = local.bars }, overrides = [] }
    options     = local.timeseries_options
  }

  # Capture's writes of an object to R2 that needed a retry, by hour (d012 #1).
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
      expr         = "sum by (system, feed) (sum_over_time(${local.dsh3_capture_events}{event=~\"feed_captured|feed_failed\", write_attempts!~\"|1\"}[$__interval]))"
      legendFormat = "{{system}} · {{feed}}"
    }]
    fieldConfig = { defaults = { color = { mode = "fixed", fixedColor = local.colours.warning }, custom = local.bars }, overrides = [] }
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
    uid         = "dsh3-storage"
    title       = "DSH3 Storage"
    time        = local.dashboard_defaults.time
    templating  = { list = [] }
    annotations = { list = [local.alert_annotation, local.deployment_annotations["capture"], local.deployment_annotations["pipeline"]] }
    panels      = local.dashboard_panels["DSH3"]
  })
}
