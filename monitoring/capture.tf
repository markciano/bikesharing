# Capture's alerts.

# ALR6, the error budget burn: one rule group per system, from its DQM7 target (d009 D7,
# Capture completeness target per system). A new system is one more entry of the
# variable.
module "error_budget_alert" {
  source   = "./modules/error_budget_alert"
  for_each = var.dqm7_targets

  system              = each.key
  target              = each.value
  folder_uid          = grafana_folder.alerts.uid
  loki_datasource_uid = var.loki_datasource_uid
  stock_feed          = local.alr6_stock_feed
  capture_silent_s    = local.alr8_capture_silent_s
  paused              = contains(local.paused_alerts, "ALR6")
}
