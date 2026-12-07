# What the root configuration and its tests read of the module.

output "titles" {
  description = "The titles, a list of strings, of the rule groups and their rules, each starting with the alert's ID; the catalog test matches that ID against the catalog's rows (d012, Catalog checks)."
  value       = flatten([for g in grafana_rule_group.this : concat([g.name], [for r in g.rule : r.name])])
}

output "annotations" {
  description = "Each rule's annotations, a map by rule name of maps of strings; the root's tests check its links to the runbook, the panel and the events (d012 D8, R35, R32)."
  value       = merge([for g in grafana_rule_group.this : { for r in g.rule : r.name => r.annotations }]...)
}

output "reads" {
  description = "What each rule reads and how often, a map by rule name of objects with its group's interval_seconds and its queries, a list of strings in the order A, B, C; the root's tests check them against ADR-0054's limits (d012 R60)."
  value = merge([
    for g in grafana_rule_group.this : {
      for r in g.rule : r.name => {
        interval_seconds = g.interval_seconds
        queries          = [for d in r.data : jsondecode(d.model).expr if d.datasource_uid != "__expr__"]
      }
    }
  ]...)
}

output "levels" {
  description = "The alert's levels, a map by name of objects with their urgency, burn rate and long and short windows; DSH2's burn rate panel draws them (d012 D12)."
  value       = local.levels
}
