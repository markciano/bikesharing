# Secrets and values that depend on the account have no default and come from .env as
# TF_VAR_<name>; never in code or in a .tfvars file (d009 R37).

variable "grafana_url" {
  description = "The stack's URL, for the provider's alerting and IRM resources."
  type        = string
}

variable "grafana_auth" {
  description = "Token of the stack service account for alerting and IRM; needs plugins.app:access."
  type        = string
  sensitive   = true
}

variable "grafana_sm_url" {
  description = "The stack's Synthetic Monitoring API URL, for ALR4's check."
  type        = string
}

variable "grafana_sm_access_token" {
  description = "Synthetic Monitoring access token, for ALR4's check."
  type        = string
  sensitive   = true
}

variable "watchdog_url" {
  description = "Signal URL of the watchdog's check in Healthchecks.io; kept only in Grafana's notification setting."
  type        = string
  sensitive   = true
}

variable "loki_datasource_uid" {
  description = "UID of the stack's Loki data source, where the events of capture and the pipeline land."
  type        = string
}

variable "prometheus_datasource_uid" {
  description = "UID of the stack's Prometheus data source, where the synthetic check's results and the recording rules' series land."
  type        = string
}

variable "usage_datasource_uid" {
  description = "UID of the stack's usage data source, which ALR13 reads."
  type        = string
}

# TODO(T041): set it to the custom domain, if one is bought.
variable "page_base_url" {
  description = "Base URL of the page as web/'s deployment serves it, without a trailing slash; set in .env, so that the owner's account name stays out of the repository."
  type        = string

  validation {
    condition     = startswith(var.page_base_url, "https://") && !endswith(var.page_base_url, "/")
    error_message = "The page's base URL must start with https:// and have no trailing slash."
  }
}

variable "irm_owner_username" {
  description = "Username of the owner's Grafana IRM user, whom the pages' escalation chain notifies; set in .env, so that it stays out of the repository."
  type        = string
}

variable "cloudflare_analytics_token" {
  description = "Cloudflare token with Account Analytics: Read on the project's account only, which Infinity sends to Cloudflare's GraphQL Analytics API (d012 R56, R57)."
  type        = string
  sensitive   = true

  validation {
    condition     = length(trimspace(var.cloudflare_analytics_token)) > 0
    error_message = "The Cloudflare analytics token must not be empty; set TF_VAR_cloudflare_analytics_token in .env."
  }
}

variable "cloudflare_account_id" {
  description = "ID of the project's Cloudflare account, on which the GraphQL Analytics queries filter; not secret, set in .env so that it stays out of the repository."
  type        = string

  validation {
    condition     = can(regex("^[0-9a-f]{32}$", var.cloudflare_account_id))
    error_message = "The Cloudflare account ID must be 32 lowercase hexadecimal characters."
  }
}

variable "published_files" {
  description = "Files the page serves, under its base URL, whose data age ALR4's check reads; a child that publishes another file adds it."
  type        = list(string)
  default     = ["latest-station-count.json"]
}

variable "probes" {
  description = "Names of the synthetic check's three probe locations, all in Europe, near the owner and the stack."
  type        = list(string)
  default     = ["Frankfurt", "Paris", "London"]

  validation {
    condition     = length(var.probes) == 3
    error_message = "The synthetic check runs from exactly three probes."
  }
}

variable "github_base_url" {
  description = "The repository's base URL on GitHub, where the notifications link the catalogs."
  type        = string
  default     = "https://github.com/markciano/bikesharing"
}

variable "run_settings" {
  description = "The pipeline's cadence in minutes and timeout in seconds, in place of run_settings.json's; only tests set it, since terraform test cannot change a file a local reads (d012, Recording rule windows)."
  type = object({
    cadence_min = number
    timeout_s   = number
  })
  default = null

  # The pipeline requires a run to end within its cadence, so runs never overlap.
  validation {
    condition     = var.run_settings == null ? true : var.run_settings.timeout_s > 0 && var.run_settings.timeout_s < var.run_settings.cadence_min * 60
    error_message = "The timeout must be positive and below the cadence."
  }
}

variable "dqm7_targets" {
  description = "Each system's DQM7 target as a fraction of the minutes of a calendar month; its error budget is 1 - target (d009 D7)."
  type        = map(number)
  default = {
    ambici = 0.995
    bicing = 0.97
  }
}
