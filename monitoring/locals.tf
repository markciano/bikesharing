# Every threshold and event list the alert rules use, the recording rules, and the
# catalog's events table and artefact IDs. A threshold that depends on the pipeline's settings is derived from
# run_settings.json, so a change of cadence, time budget or container size changes it
# with no rewrite; a fixed one states its reason. Event lists come from the event
# registry, never written by hand (d009 D5, Observability catalog; d009, Thresholds).

locals {
  registry          = jsondecode(file("${path.module}/../contracts/log-events.registry.json"))
  run_settings_file = jsondecode(file("${path.module}/../pipeline/src/bikesharing/core/run_settings.json"))

  # The pipeline's cadence and timeout, which a test sets through var.run_settings, since
  # terraform test cannot change the file (d012, Recording rule windows).
  run_settings = var.run_settings != null ? var.run_settings : {
    cadence_min = local.run_settings_file.cadence_min
    timeout_s   = local.run_settings_file.timeout_s
  }

  # Thresholds derived from the pipeline's settings.

  # ALR4 fires at the target the page promises its visitor: a run's cadence plus its
  # time budget (d009 D8, Page data age keeps its target).
  alr4_max_age_s = local.run_settings.cadence_min * 60 + local.run_settings_file.time_budget_s

  # ALR7 warns at 80% of each limit that ends a run, the practice for capacity limits.
  alr7_duration_s = local.run_settings.timeout_s * 0.8
  # Modal sizes the container in MiB and the event's peak_memory_mb is decimal MB.
  alr7_memory_mb = ceil(local.run_settings_file.container_memory_mib * 1048576 / 1000000 * 0.8)

  # ALR8 lets one lost send go, since the copy is best-effort (d009 D2, The copy to
  # Grafana never affects a run): the pipeline is silent after 2 cadences.
  alr8_pipeline_silent_s = local.run_settings.cadence_min * 2 * 60

  # ALR22 lets a single failed evaluation go: it fires when failures last two of the
  # pipeline's cadences (d012 D22).
  alr22_failing_s = local.run_settings.cadence_min * 2 * 60

  # Fixed thresholds.

  # Capture runs one pass a minute (d004, Bronze data capture), so 5 minutes with no
  # event is five passes missing: a broken send, not a single failure (R42).
  alr8_capture_silent_s = 300

  # The check runs more often than the pipeline's cadence, so a stale file is seen
  # within one run's interval.
  synthetic_check_frequency_s = 300

  # Longer than a request to a static file needs, so a slow answer is read and judged
  # by the age of its data and not cut off; the check's frequency stays well above it.
  synthetic_check_timeout_ms = 30000

  # ALR4 fires when at least two of the three probes fail a file, since the age of a
  # file is the same from every location and a single failing probe points to its own
  # network (d009 D14, The synthetic check confirms a failure from two of three probes).
  alr4_probes_to_confirm = 2

  # Prefix of every check's job, which ALR4 selects in Prometheus.
  synthetic_check_job_prefix = "published_file_age_"

  # The feeds capture fetches in every pass (d004 D3, Feed cadence): station_status
  # of each source and free_bike_status of AMBici. A static feed is fetched once a day,
  # so the alerts that count a feed's minutes leave it out. It duplicates capture's
  # source table, so a new dynamic feed is added here too.
  capture_dynamic_feeds = ["free_bike_status", "station_status"]

  # The feed that holds the station stock, whose clean captures are the minutes DQM7
  # counts and so the ones ALR6 measures (d009 D7, Capture completeness target per
  # system). It duplicates capture's source table, as the list above does.
  alr6_stock_feed = "station_status"

  dynamic_feeds_filter = "feed=~\"${join("|", local.capture_dynamic_feeds)}\""

  # The error types of capture's failures that d009 D9's table gives a cause: an HTTP
  # error status, a timeout reaching the provider and a failed write to R2. Any other
  # is a cause the table does not list, which ALR11 reports.
  classified_error_types = ["http", "timeout", "write"]

  # The causes d009 D9 gives to the provider; every other failure of a feed is a minute
  # given to capture, so ALR15 counts it.
  provider_error_types = ["http", "timeout"]

  # The cadence and window of the alerts that fire on an event: evaluated every minute
  # over the last 5 min, so an event that reaches Loki a few minutes late still falls in
  # a window.
  event_rules_interval_s = 60
  event_rules_window_s   = 300

  # A rule whose shortest window exceeds 1 h is evaluated every hour, over a series with a
  # step of 5 min or more (ADR-0054, Monitoring rules bounded by window and cadence).
  long_window_rules_interval_s = 3600

  # Cadence by response (ADR-0054, Cadence by response; d012 DI32): a rule is evaluated no
  # faster than its alert can be acted on, so a faster evaluation spends query use for nothing.
  # A page is acted on within 30 min, so ALR6's page levels are evaluated every 30 min.
  # ALR8's pipeline rule, a ticket, is evaluated as often: its silence threshold is two runs'
  # cadences, 30 min, and a rule evaluated less often would add more than that to its delay.
  page_rules_interval_s = 1800

  # A ticket is read within hours, and ALR16's second day without a vacuum leaves a day to
  # act: ALR6's ticket level and ALR16 are evaluated every 6 h.
  ticket_rules_interval_s = 21600

  # ALR15's target is a 7-day window of a monthly target, so a day's delay loses no time to
  # act: it is evaluated once a day.
  daily_rules_interval_s = 86400

  # The watchdog policy's repeat_interval: the signal must reach Healthchecks.io well
  # inside its period of 5 min and grace of 10 min.
  alr12_repeat_interval = "5m"

  # The Free tier's limits a month that ALR13 reads as figures: 50 GB of logs and 100k
  # synthetic check executions; and the metrics query allowance, 20 billion MQU per 1,000
  # billable series (docs/sources/grafana-cloud.md, Free tier). The query allowances' and
  # the active series' other terms are metrics of grafanacloud-usage.
  free_tier_logs_gb              = 50
  free_tier_synthetic_executions = 100000
  mqu_billion_per_1000_series    = 20

  # ALR13 warns at 80% of each Free tier limit, as ALR7 does for a capacity limit.
  alr13_percent              = 80
  alr13_logs_gb              = local.free_tier_logs_gb * local.alr13_percent / 100
  alr13_synthetic_executions = local.free_tier_synthetic_executions * local.alr13_percent / 100

  # The 7-day share of DQM11's target of 30 minutes a month given to capture per feed
  # (d009 D10, A target on capture's own missed minutes only).
  alr15_minutes_given_to_capture = 7

  # Grafana keeps 14 days of events and cannot add up a calendar month, so ALR15 follows
  # a rolling window of the 7 days the threshold above is shared for.
  alr15_window = "7d"

  # ALR16 fires on the second maintenance day without a vacuum, one before its files stay in
  # R2 unreferenced. Two days are 48 h, or 49 h across the change to winter time, since the
  # maintenance starts at 04:00 Madrid time; 50 h leaves 1 h of margin (d012 D6, ALR16
  # warns on the second day without a vacuum).
  alr16_window = "50h"

  # The tables ALR16 watches: those with a vacuum outcome within a week, so a table whose
  # maintenance stops stays watched, and a retired one leaves the alert after 7 days.
  alr16_reference_window = "7d"

  # ALR17 warns at 80% of each Workers limit of the Free plan, the margin ALR7 uses: 10 ms
  # of CPU time per Cron Trigger invocation, against the day's p50, and 50 subrequests per
  # invocation, against the day's mean (d012 D5, ALR17).
  alr17_cpu_time_ms = 8
  alr17_subrequests = 40

  # R2's free tier for a month, taken per account (docs/sources/cloudflare.md, R2: pricing
  # and operations), which ALR18 compares with the last 30 days' use (d012 D5, ALR18).
  # Storage is read in decimal GB, the smaller reading if Cloudflare bills in GiB, so the
  # alert never reads short.
  r2_free_tier = {
    storage_gb_month   = 10
    class_a_operations = 1000000
    class_b_operations = 10000000
  }

  # ALR19 and ALR20 report a run that grows slower or reads more than its baseline, read on
  # DSH4 and DSH3 over the 24 h up to 2026-12-24, at 4 runs an hour. Their window is 24 h, so
  # one long run such as the daily maintenance does not move them (d012 D5, ALR19 and ALR20).
  # The baseline is measured again after a change that adds models or tables, as their
  # runbooks in docs/observability-runbooks.md set, and these change with it.
  regression_window_h = 24

  # Baseline: the runs' p90 of 90 s, with most runs between 50 s and 65 s since the night of
  # 2026-12-23. The threshold is 1.2 times that p90, not twice: it holds some hours of slower
  # runs with no more work, so twice it would only report runs about three times slower.
  alr19_duration_s = 108

  # Twice the baseline on bikesharing-lakehouse: about 80 Class A and 770 Class B operations
  # per run.
  alr20_operations_per_run = { A = 160, B = 1540 }

  # ALR21 warns at 80% of the run's memory request of 3328 MiB, 3,490 MB, the margin ALR7
  # uses; a peak above the request is billed and granted only when the worker has memory
  # free (d012 D7, ALR21 warns when a run's memory nears its request). The request is set in
  # pipeline/modal_image.py, which Terraform cannot read.
  # TODO(T083): derive from the memory request in run_settings.json
  alr21_memory_mb = 2792

  # Recording rules (d012 D4, One event counter per component, and one rule per measure;
  # d012, Recording rule windows).

  # Capture runs one pass a minute (d004, Bronze data capture), so its rules read one
  # minute each.
  capture_rule_interval_s = 60

  # An event of capture takes at most 200 s to be queryable in Loki after its own time, and
  # a window is read only once it is complete. A pass sends its events when it ends:
  #   60 s  its fetches, in parallel, each within timeoutMs, its 403 retry included
  #   10 s  its heartbeat, within heartbeatTimeoutMs
  #   10 s  its push, within otlpTimeoutMs
  #   60 s  its writes to R2, which have no time limit
  #   60 s  the margin for Loki's ingestion
  # The limits are LIMITS in capture/src/fetch.js, which Terraform cannot read, so a change
  # there changes this value. The 200 s are rounded up to 240 s, a whole minute, so each
  # rule cuts its windows at the second it evaluates, away from the second the passes'
  # events carry: a cut next to them puts two events in one window and none in the next
  # (d012, Recording rule windows).
  capture_rule_offset_s = 240

  # Fixed at 5 min. Grafana sets the minute of each evaluation, not the runs' schedule, so a
  # window one cadence long could hold the end of two runs and the next one none. At half
  # the cadence or less, which a test checks, a window holds the end of one run at most when
  # runs last far less than their timeout, and always with a cadence of 15 min and a timeout
  # of 600 s; the windows between runs hold none. A run's events may still fall in two
  # windows, where a measure keeps the largest and a count the sum (d012 D4, Recording rule
  # windows).
  pipeline_rule_interval_s = 300

  # The longest an event of the pipeline can take to be queryable in Loki after its own
  # time. A run sends its events when it ends, at most timeout_s after the first one; the
  # export takes up to 10 s and the rest of the 60 s is Loki's ingestion margin.
  pipeline_rule_offset_s = local.run_settings.timeout_s + 60

  # The systems of objects_discovered, which holds one object per system: its fields in
  # the registry but `feed`, which names the event's feed and not a system, so a new
  # system changes no rule.
  discovered_systems = [for f in one([for e in local.registry.events : e.fields if e.component == "pipeline" && e.event == "objects_discovered"]) : f if f != "feed"]

  # Each rule's attributes, by REC ID; recording_rules adds the expression built from
  # them. An empty `events` list reads every event of the stream; `field` is null for a
  # counter; `systems` lists the systems of an event that holds the field once per system,
  # as <system>_<field>, and is empty otherwise; `filters` lists the LogQL label filters
  # the parsed events must pass; `scale` converts the field to Prometheus's base units.
  recording_rule_specs = {
    REC1 = {
      title      = "REC1 Capture events"
      component  = "capture"
      metric     = "capture:events:count1m"
      kind       = "counter"
      selector   = "{service_name=\"capture\"}"
      events     = []
      field      = null
      systems    = []
      filters    = []
      scale      = 1
      labels     = ["event", "system", "feed", "error_type", "write_attempts", "unknown_feeds", "version"]
      interval_s = local.capture_rule_interval_s
      offset_s   = local.capture_rule_offset_s
    }
    REC2 = {
      title      = "REC2 Provider latency"
      component  = "capture"
      metric     = "capture:provider_latency_seconds:max1m"
      kind       = "measure"
      selector   = "{service_name=\"capture\"}"
      events     = ["feed_captured", "feed_failed", "index_refreshed", "index_rejected"]
      field      = "latency_ms"
      systems    = []
      filters    = []
      scale      = 0.001
      labels     = ["system", "feed"]
      interval_s = local.capture_rule_interval_s
      offset_s   = local.capture_rule_offset_s
    }
    REC3 = {
      title      = "REC3 Response size"
      component  = "capture"
      metric     = "capture:response_size_bytes:max1m"
      kind       = "measure"
      selector   = "{service_name=\"capture\"}"
      events     = ["feed_captured", "index_refreshed"]
      field      = "bytes"
      systems    = []
      filters    = []
      scale      = 1
      labels     = ["system", "feed"]
      interval_s = local.capture_rule_interval_s
      offset_s   = local.capture_rule_offset_s
    }
    REC4 = {
      title      = "REC4 Pipeline events"
      component  = "pipeline"
      metric     = "pipeline:events:count5m"
      kind       = "counter"
      selector   = "{service_name=\"pipeline\"}"
      events     = []
      field      = null
      systems    = []
      filters    = []
      scale      = 1
      labels     = ["event", "outcome", "rule", "rule_severity", "status", "system", "change", "table", "task", "version"]
      interval_s = local.pipeline_rule_interval_s
      offset_s   = local.pipeline_rule_offset_s
    }
    REC5 = {
      title      = "REC5 Duration"
      component  = "pipeline"
      metric     = "pipeline:duration_seconds:max5m"
      kind       = "measure"
      selector   = "{service_name=\"pipeline\"}"
      events     = ["run_finished", "node_finished", "table_compacted", "table_vacuumed", "retention_applied", "log_cleaned"]
      field      = "duration_s"
      systems    = []
      filters    = []
      scale      = 1
      labels     = ["event", "node", "table"]
      interval_s = local.pipeline_rule_interval_s
      offset_s   = local.pipeline_rule_offset_s
    }
    # The *_mb fields are decimal MB, so their rules scale them to bytes.
    REC6 = {
      title      = "REC6 Run peak memory"
      component  = "pipeline"
      metric     = "pipeline:run_peak_memory_bytes:max5m"
      kind       = "measure"
      selector   = "{service_name=\"pipeline\"}"
      events     = ["run_finished"]
      field      = "peak_memory_mb"
      systems    = []
      filters    = []
      scale      = 1000000
      labels     = []
      interval_s = local.pipeline_rule_interval_s
      offset_s   = local.pipeline_rule_offset_s
    }
    # REC7, the rows the run inserted, is retired: REC18 gives them by table (d014 D2, REC7
    # is retired, replaced by rows added per run).
    # REC8, rows per dbt model, is retired: node_finished carries no rows, which dbt-duckdb
    # does not report (d012 D4, One event counter per component, and one rule per measure).
    # A rule in error could not be checked, so its failing rows are unknown: its event
    # holds null, or 0 in older logs, and is left out (d014 D3, A rule that could not be
    # checked has no failing rows count).
    REC9 = {
      title      = "REC9 Failing rows"
      component  = "pipeline"
      metric     = "pipeline:test_failing_rows:max5m"
      kind       = "measure"
      selector   = "{service_name=\"pipeline\"}"
      events     = ["rule_checked"]
      field      = "failures"
      systems    = []
      filters    = ["status!=\"error\""]
      scale      = 1
      labels     = ["rule"]
      interval_s = local.pipeline_rule_interval_s
      offset_s   = local.pipeline_rule_offset_s
    }
    REC10 = {
      title      = "REC10 Pending objects"
      component  = "pipeline"
      metric     = "pipeline:objects_pending:max5m"
      kind       = "measure"
      selector   = "{service_name=\"pipeline\"}"
      events     = ["objects_discovered"]
      field      = "pending"
      systems    = local.discovered_systems
      filters    = []
      scale      = 1
      labels     = ["system", "feed"]
      interval_s = local.pipeline_rule_interval_s
      offset_s   = local.pipeline_rule_offset_s
    }
    REC11 = {
      title      = "REC11 Compaction files removed"
      component  = "pipeline"
      metric     = "pipeline:compaction_files_removed:max5m"
      kind       = "measure"
      selector   = "{service_name=\"pipeline\"}"
      events     = ["table_compacted"]
      field      = "files_removed"
      systems    = []
      filters    = []
      scale      = 1
      labels     = ["table"]
      interval_s = local.pipeline_rule_interval_s
      offset_s   = local.pipeline_rule_offset_s
    }
    REC12 = {
      title      = "REC12 Compaction files added"
      component  = "pipeline"
      metric     = "pipeline:compaction_files_added:max5m"
      kind       = "measure"
      selector   = "{service_name=\"pipeline\"}"
      events     = ["table_compacted"]
      field      = "files_added"
      systems    = []
      filters    = []
      scale      = 1
      labels     = ["table"]
      interval_s = local.pipeline_rule_interval_s
      offset_s   = local.pipeline_rule_offset_s
    }
    REC13 = {
      title      = "REC13 Vacuum files deleted"
      component  = "pipeline"
      metric     = "pipeline:vacuum_files_deleted:max5m"
      kind       = "measure"
      selector   = "{service_name=\"pipeline\"}"
      events     = ["table_vacuumed"]
      field      = "files_deleted"
      systems    = []
      filters    = []
      scale      = 1
      labels     = ["table"]
      interval_s = local.pipeline_rule_interval_s
      offset_s   = local.pipeline_rule_offset_s
    }
    REC14 = {
      title      = "REC14 Retention partitions deleted"
      component  = "pipeline"
      metric     = "pipeline:retention_partitions_deleted:max5m"
      kind       = "measure"
      selector   = "{service_name=\"pipeline\"}"
      events     = ["retention_applied"]
      field      = "partitions_deleted"
      systems    = []
      filters    = []
      scale      = 1
      labels     = ["table"]
      interval_s = local.pipeline_rule_interval_s
      offset_s   = local.pipeline_rule_offset_s
    }
    REC15 = {
      title      = "REC15 Retention rows deleted"
      component  = "pipeline"
      metric     = "pipeline:retention_rows_deleted:max5m"
      kind       = "measure"
      selector   = "{service_name=\"pipeline\"}"
      events     = ["retention_applied"]
      field      = "rows_deleted"
      systems    = []
      filters    = []
      scale      = 1
      labels     = ["table"]
      interval_s = local.pipeline_rule_interval_s
      offset_s   = local.pipeline_rule_offset_s
    }
    REC16 = {
      title      = "REC16 Page deployment peak memory"
      component  = "pipeline"
      metric     = "pipeline:deploy_peak_memory_bytes:max5m"
      kind       = "measure"
      selector   = "{service_name=\"pipeline\"}"
      events     = ["page_deployed"]
      field      = "deploy_peak_memory_mb"
      systems    = []
      filters    = []
      scale      = 1000000
      labels     = []
      interval_s = local.pipeline_rule_interval_s
      offset_s   = local.pipeline_rule_offset_s
    }
    REC18 = {
      title      = "REC18 Rows added"
      component  = "pipeline"
      metric     = "pipeline:table_rows_added:max5m"
      kind       = "measure"
      selector   = "{service_name=\"pipeline\"}"
      events     = ["table_merged"]
      field      = "rows"
      systems    = []
      filters    = []
      scale      = 1
      labels     = ["table"]
      interval_s = local.pipeline_rule_interval_s
      offset_s   = local.pipeline_rule_offset_s
    }
    REC19 = {
      title      = "REC19 Rows published"
      component  = "pipeline"
      metric     = "pipeline:table_rows_published:max5m"
      kind       = "measure"
      selector   = "{service_name=\"pipeline\"}"
      events     = ["file_built"]
      field      = "rows"
      systems    = []
      filters    = []
      scale      = 1
      labels     = ["table"]
      interval_s = local.pipeline_rule_interval_s
      offset_s   = local.pipeline_rule_offset_s
    }
  }

  # The field each rule reads: its own, or one per system, as Loki's json parser flattens a
  # nested field.
  recording_rule_fields = {
    for id, r in local.recording_rule_specs : id => length(r.systems) > 0 ? [for s in r.systems : "${s}_${r.field}"] : [r.field]
  }

  # Each rule's range aggregations over its window: one per field. Each reads one interval
  # that ends `offset_s` before the evaluation, set by LogQL's `offset` after the range, so
  # consecutive windows touch and each event is read once. A counter counts its events and
  # a measure takes the largest value of its field.
  recording_rule_ranges = {
    for id, r in local.recording_rule_specs : id => [
      for field in local.recording_rule_fields[id] : format(
        "%s(%s%s | json%s%s [%ds] offset %ds)",
        r.kind == "counter" ? "count_over_time" : "max_over_time",
        r.selector,
        length(r.events) > 0 ? " | event=~\"${join("|", r.events)}\"" : "",
        join("", [for f in r.filters : " | ${f}"]),
        r.kind == "counter" ? "" : " | unwrap ${field}",
        r.interval_s,
        r.offset_s,
      )
    ]
  }

  # The single definition of every recording rule, which the rules, backtest.sh and the
  # tests read. A counter sums its events and a measure takes the largest value, scaled to
  # base units; a field held per system joins its systems' values with `or`, each labelled
  # with its system.
  recording_rules = {
    for id, r in local.recording_rule_specs : id => merge(r, {
      expr = format(
        "%s by (%s) (%s)%s",
        r.kind == "counter" ? "sum" : "max",
        join(", ", r.labels),
        length(r.systems) > 0 ? join(" or ", [
          for i, s in r.systems : format("label_replace(%s, \"system\", \"%s\", \"\", \"\")", local.recording_rule_ranges[id][i], s)
        ]) : one(local.recording_rule_ranges[id]),
        r.scale == 1 ? "" : " * ${r.scale}",
      )
    })
  }

  # R2's operation classes (d012, Infinity and the Cloudflare token): each action type's
  # class as Cloudflare's R2 pricing lists it (docs/sources/cloudflare.md, R2: pricing and
  # operations). The free operations count in neither class. A query counts Class B's types
  # as Class B and every other type but the free ones as Class A, so a type the pricing does
  # not list counts as Class A, the smaller free tier (DI20).
  r2_action_classes = merge(
    {
      for a in [
        "ListBuckets", "PutBucket", "ListObjects", "PutObject", "CopyObject", "CreateMultipartUpload",
        "UploadPart", "UploadPartCopy", "CompleteMultipartUpload", "ListMultipartUploads", "ListParts",
        "LifecycleStorageTierTransition", "PutBucketEncryption", "PutBucketCors", "PutBucketLifecycleConfiguration",
      ] : a => "A"
    },
    {
      for a in [
        "HeadBucket", "HeadObject", "GetObject", "UsageSummary", "GetBucketEncryption",
        "GetBucketLocation", "GetBucketCors", "GetBucketLifecycleConfiguration",
      ] : a => "B"
    },
    { for a in ["DeleteObject", "DeleteBucket", "AbortMultipartUpload"] : a => "free" },
  )

  # Event selectors, built from the registry.

  # The same event name may be registered by two components, so every list is distinct.
  alert_ids = sort(distinct(flatten([for e in local.registry.events : e.alerts])))

  # Each alert's events: those whose `alerts` list holds its ID.
  alert_events = {
    for id in local.alert_ids :
    id => sort(distinct([for e in local.registry.events : e.event if contains(e.alerts, id)]))
  }

  # The same lists as a LogQL regular expression for `event=~"..."`.
  alert_event_regex = { for id, names in local.alert_events : id => join("|", names) }

  # The catalog's events table, rendered from the registry so that the registry stays the
  # events' only source (d012 D3, CI keeps the catalog in step with the code). A pipe in a
  # description is escaped, since it would end the Markdown cell.
  events_table = join("\n", concat(
    [
      "| Component | Event | Levels | Fields | Needs action | Alerts | Description |",
      "|---|---|---|---|---|---|---|",
    ],
    [
      for e in local.registry.events : format(
        "| %s | `%s` | %s | %s | %s | %s | %s |",
        e.component,
        e.event,
        join(", ", [for l in e.levels : "`${l}`"]),
        length(e.fields) > 0 ? join(", ", [for f in e.fields : "`${f}`"]) : "—",
        e.needs_action ? "yes" : "no",
        length(e.alerts) > 0 ? join(", ", e.alerts) : "—",
        replace(e.description, "|", "\\|"),
      )
    ],
  ))

  # The document that holds each alert's runbook; an alert's runbook_url adds its entry's
  # anchor (d012 D8, Each alert links to its runbook in the catalog).
  runbook_base_url = "${var.github_base_url}/blob/main/docs/observability-runbooks.md"

  # The REC, DSH and ALR IDs that start the titles of the artefacts, which the catalog
  # tests match against the catalog's rows (d012, Catalog checks). Kept in one place, so
  # a new artefact's titles are added here once; titles with no ID, such as a rule
  # group's, add nothing. DSH8's title is for its visitors and carries no ID (d012 D18), so
  # its ID is read from its uid.
  artefact_ids = toset(concat([upper(regex("^dsh[0-9]+", jsondecode(grafana_dashboard.showcase.config_json).uid))], flatten([
    for title in concat(
      [grafana_rule_group.watchdog.name], [for r in grafana_rule_group.watchdog.rule : r.name],
      flatten([for g in [grafana_rule_group.alr13, grafana_rule_group.alr8_capture, grafana_rule_group.alr8_pipeline, grafana_rule_group.alr3, grafana_rule_group.alr4, grafana_rule_group.alr10, grafana_rule_group.alr11, grafana_rule_group.alr15, grafana_rule_group.alr16, grafana_rule_group.alr17, grafana_rule_group.alr18, grafana_rule_group.alr19, grafana_rule_group.alr20, grafana_rule_group.alr1, grafana_rule_group.alr2, grafana_rule_group.alr7, grafana_rule_group.alr21, grafana_rule_group.alr22] : concat([g.name], [for r in g.rule : r.name])]),
      flatten([for m in module.error_budget_alert : m.titles]),
      [for g in grafana_rule_group.capture_recording : g.name],
      flatten([for g in grafana_rule_group.capture_recording : [for r in g.rule : r.name]]),
      [grafana_rule_group.rec17.name], [for r in grafana_rule_group.rec17.rule : r.name],
      [for g in grafana_rule_group.pipeline_recording : g.name],
      flatten([for g in grafana_rule_group.pipeline_recording : [for r in g.rule : r.name]]),
      [jsondecode(grafana_dashboard.source.config_json).title],
      [jsondecode(grafana_dashboard.capture.config_json).title],
      [jsondecode(grafana_dashboard.storage.config_json).title],
      [jsondecode(grafana_dashboard.pipeline.config_json).title],
      [jsondecode(grafana_dashboard.web.config_json).title],
      [jsondecode(grafana_dashboard.monitoring.config_json).title],
      [jsondecode(grafana_dashboard.home.config_json).title],
    ) : regexall("^(?:REC|DSH|ALR)[0-9]+", title)
  ])))
}
