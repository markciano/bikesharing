# What the root configuration and its tests read of the module.

output "titles" {
  description = "The titles, a list of strings, of the rule group and its rules, each starting with the alert's ID; the catalog test matches that ID against the catalog's rows (d012, Catalog checks)."
  value       = concat([grafana_rule_group.this.name], [for r in grafana_rule_group.this.rule : r.name])
}

output "annotations" {
  description = "Each rule's annotations, a map by rule name of maps of strings; the root's tests check its links to the runbook, the panel and the events (d012 D8, R35, R32)."
  value       = { for r in grafana_rule_group.this.rule : r.name => r.annotations }
}

output "levels" {
  description = "The alert's levels, a map by name of objects with their urgency, burn rate and long and short windows; DSH2's burn rate panel draws them (d012 D12)."
  value       = local.levels
}
