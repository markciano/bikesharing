# The alerts' folder, which holds ALR6 until it moves to Capture's folder (d012, Terraform
# layout), and the settings every component's alerts share; each alert is in its
# component's file.

resource "grafana_folder" "alerts" {
  title = "Bike sharing alerts"
}

# Alerts whose rules stay defined but Grafana does not evaluate: their queries read days
# of logs every minute, so they are paused until their cost is reviewed.
# TODO(T078): review the cost of ALR6's queries and resume it.
locals {
  paused_alerts = ["ALR6"]

  # The catalog that holds each alert's runbook; an alert's runbook_url adds its entry's
  # anchor (d012 D8, Each alert links to its runbook in the catalog).
  runbook_base_url = "${var.github_base_url}/blob/main/docs/observability.md"
}

# The cadence and window of the alerts that fire on an event, which every component's file
# reads.

locals {
  # Evaluated every minute over the last 5 min, so an event that reaches Loki a few
  # minutes late still falls in a window.
  event_rules_interval_s = 60
  event_rules_window_s   = 300

  # The error types of capture's failures that d009 D9's table gives a cause: an HTTP
  # error status, a timeout reaching the provider and a failed write to R2. Any other
  # is a cause the table does not list, which ALR11 reports.
  classified_error_types = ["http", "timeout", "write"]
}

# The capture feeds and causes that several alerts and panels select.

locals {
  # The causes d009 D9 gives to the provider; every other failure of a feed is a minute
  # given to capture, so ALR15 counts it.
  provider_error_types = ["http", "timeout"]

  dynamic_feeds_filter = "feed=~\"${join("|", local.capture_dynamic_feeds)}\""
}
