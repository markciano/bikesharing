# What the root configuration and its tests read of the module.

output "titles" {
  description = "The titles, a list of strings, of the rule group and its rules, each starting with the alert's ID; the catalog test matches that ID against the catalog's rows (d012, Catalog checks)."
  value       = concat([grafana_rule_group.this.name], [for r in grafana_rule_group.this.rule : r.name])
}
