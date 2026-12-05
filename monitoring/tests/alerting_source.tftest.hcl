# Tests of the alerts in source.tf against a mocked provider: nothing reaches
# Grafana Cloud and no credential is needed (d009, Test plan). terraform.tfvars and
# mocks/grafana/ hold the placeholder values and mock data every test shares.
mock_provider "grafana" {
  source = "./tests/mocks/grafana"
}

# The alerts over REC1 are each the one rule of their own group (s020 P3); one() fails
# the run if a group holds none or several. Each counts REC1's samples over the window the
# event rules read today, so an event fires them for as long as before.

# Verifies d009 R17, d012 R15, R16
run "alr10_counts_rec1s_index_refreshes_with_unknown_feeds_as_a_ticket" {
  command = plan

  # Capture's sender writes an array field as its JSON text, so no unknown feed is "[]".
  assert {
    condition = (
      jsondecode(one(grafana_rule_group.alr10.rule).data[0].model).expr ==
      "sum by (system, version) (sum_over_time(capture:events:count1m{event=~\"index_refreshed\", unknown_feeds!=\"\", unknown_feeds!=\"[]\"}[5m]))"
    )
    error_message = "ALR10 must count REC1's index refreshes whose unknown_feeds is not empty."
  }

  assert {
    condition = (
      jsondecode(one(grafana_rule_group.alr10.rule).data[1].model).conditions[0].evaluator.type == "gt" &&
      jsondecode(one(grafana_rule_group.alr10.rule).data[1].model).conditions[0].evaluator.params[0] == 0 &&
      one(grafana_rule_group.alr10.rule).labels == tomap({ alert_id = "ALR10", urgency = "ticket", component = "capture" })
    )
    error_message = "ALR10 must be a ticket of capture that fires on any count."
  }
}
