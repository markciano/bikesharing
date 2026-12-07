---
paths:
  - "monitoring/**/*.tf"
  - "monitoring/**/*.tftest.hcl"
---

# Terraform code and testing rules

## Code comments

General comment rules are in `general.md`.

- Every variable and output has a `description`; a variable also has a `type`, and a `validation` block when only some values are valid.
- Comments use `#`, never `//` or `/* */`.

## Style

- `terraform fmt` sets the layout and `terraform validate` checks the configuration; `monitoring/scripts/check-monitoring.sh` runs both with `terraform test`, as CI does. The Claude Code hook `.claude/hooks/terraform-fmt.sh` formats each edited file.
- Names follow HashiCorp's style: snake_case for resources, variables and locals; a resource's name does not repeat its type.

## Structure

The configuration declares Grafana Cloud's recording rules, alerting, dashboards, synthetic check and watchdog, and the owner applies it from the owner's machine, with its state kept there and ignored by Git ([ADR-0051](../../../docs/decisions/0051-monitoring-configuration-as-code.md)).

- Files follow HashiCorp's standard module structure and its style guide's logical grouping: `versions.tf`, `providers.tf`, `variables.tf`, `locals.tf`; then one file per component, named after its Grafana folder (`source.tf`, `capture.tf`, `storage.tf`, `pipeline.tf`, `web.tf`, `monitoring.tf`), with its recording rules, alerts and dashboard; and one file per shared concern, such as notifications, IRM, the dashboards' shared settings or a data source.
- A module lives in `modules/<name>/` with its own `main.tf` and `variables.tf`, only for a repeated pattern, never to wrap one component.

### Recording rules

- A recording rule over Loki is an entry of the `recording_rules` local, by its REC ID; its expression is derived from the entry's attributes, never written by hand. Where the rule reads the pipeline, its offset follows the timeout in `run_settings.json`, and its interval is fixed and at most half the cadence there, which a test checks.
- A recording rule over another rule's series, such as REC17, is a rule group of its own in its component's file: its attributes are a local, its expression is derived from them, and it reads its window 1 min behind, so a sample just written is queryable.
- Only a recording rule queries Loki, over its last interval; an alert rule, a dashboard panel or an annotation reads the series of a recording rule or an existing metric, never logs ([ADR-0053](../../../docs/decisions/0053-monitoring-reads-metrics-from-recording-rules.md)).

### Alerts

- Every alert's event list is built from the event registry, never written by hand: an alert selects the events whose `alerts` list its ID.
- Every alert rule carries the labels `alert_id` and `urgency` (`page` or `ticket`), `system` where it applies, and the annotations the message template reads; the template reads only labels and annotations.

### Dashboards

- A dashboard's `config_json` is `jsonencode()` of Terraform values: each panel is one local, and the colours and shared settings are locals that every dashboard reads, so a panel shown on two dashboards has one definition.

### Thresholds and queries

- Every threshold is a named local in `locals.tf`, never a literal figure in a rule. One that depends on other data is derived from it, `pipeline/src/bikesharing/core/run_settings.json` or the event registry `contracts/log-events.registry.json`, read with `jsondecode(file(...))`; a fixed one states its reason in a comment. A condition that fires on any occurrence, `gt 0`, is not a threshold and is written as it is.
- A query that filters a label by a value, such as `status=~"fail|error"` or `outcome="failed"`, uses only values its producer writes: they are checked in the function that emits the event (its `Literal` type or its docstring), and the test that asserts the query cites that function in a comment. TODO(T085): the registry declares each categorical field's values and tests check alerts, panels and producers against them, replacing this manual check.

### Secrets and deployment

- A secret, such as a token or the watchdog's signal URL, is a `sensitive` variable with no default, set from `.env` as `TF_VAR_<name>`; never in code or in a `.tfvars` file.
- `terraform plan` and `apply` against Grafana Cloud are operational actions, run by the owner only, with `bash monitoring/scripts/deploy.sh` from the project root; its header lists its checks and steps, including the deployment annotation with the commit's SHA ([ADR-0044](../../../docs/decisions/0044-deployments-tagged-with-their-commit.md)). Claude states beforehand the count of changes and the resources it expects; an extra change or any destroy in the summary is answered no until it is explained.

## Testing

General principles are in `testing.md`; reasons and detail in the [testing strategy](../../../docs/testing-strategy.md) (Monitoring section).

- Tool: `terraform test`, with `mock_provider "grafana"` and `command = plan`, so no test reaches Grafana Cloud or needs a credential.
- Every test file shares its setup, never repeating it: each `mock_provider "grafana"` takes its mock data from `source = "./tests/mocks/grafana"`, and the variables with no default take their placeholders from `monitoring/tests/terraform.tfvars`, never a real value; `plan` and `apply` from `monitoring/` do not load it. A `variables` block sets only what a run changes.
- `bash monitoring/scripts/check-monitoring.sh` runs every check, from the project root. Claude runs the tests only with it, the whole suite each time, since it takes seconds and prints only failures and the summary; never `terraform test` directly, filtered or not, which `.claude/settings.json` denies.
- Tests assert the planned attributes: each rule's query, threshold, labels and annotations, and each policy's routing. Whether Grafana evaluates and notifies them is shown end to end, never in a test.
- Files in `monitoring/tests/`, named `<subject>.tftest.hcl`; each `run` block is named for the behaviour it checks.
