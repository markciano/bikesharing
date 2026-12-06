# The inputs of ALR6's rule group for one system (d009, Error budget alert module).

variable "system" {
  description = "Bike sharing system the alert covers, as capture's events name it in `system`."
  type        = string
}

variable "target" {
  description = "The system's DQM7 target as a fraction; its budget is 1 - target."
  type        = number

  validation {
    condition     = var.target > 0 && var.target < 1
    error_message = "target is a fraction between 0 and 1."
  }
}

variable "folder_uid" {
  description = "Grafana folder that holds the rule group."
  type        = string
}

variable "prometheus_datasource_uid" {
  description = "Metrics data source that holds REC1's series, where the queries run."
  type        = string
}

variable "series" {
  description = "REC1's metric, capture's events per minute by event, system and feed, which the queries read."
  type        = string
}

variable "events_selector" {
  description = "REC1's LogQL stream selector, which starts the link to the events the alert counts."
  type        = string
}

variable "stock_feed" {
  description = "Feed that holds the station stock, as capture's events name it in `feed`; its clean captures are the minutes DQM7 counts."
  type        = string
}

variable "capture_silent_s" {
  description = "Seconds with no capture event after which ALR8 fires; the rules hold only while REC1 has a series within them, so a broken send never pages for data that R2 holds."
  type        = number
}

variable "runbook_url" {
  description = "URL of ALR6's runbook entry in the catalog, which the notification links."
  type        = string
}

variable "dashboard_uid" {
  description = "UID of the dashboard whose panel draws the alert's burn rate."
  type        = string
}

variable "panel_id" {
  description = "ID of the panel that draws the alert's burn rate, in the dashboard of dashboard_uid."
  type        = number
}
