# Tests of the IRM integration against a mocked provider: nothing reaches Grafana Cloud
# and no credential is needed (d009, Test plan). terraform.tfvars and mocks/grafana/ hold
# the placeholder values and mock data every test shares.
mock_provider "grafana" {
  source = "./tests/mocks/grafana"
}

# Verifies d009 R23, R24 (DI7)
run "irm_shows_the_notification_layout_in_the_web_and_mobile_app" {
  command = plan

  assert {
    condition     = grafana_oncall_integration.alerting.templates[0].web[0].message == "{{ payload.message }}"
    error_message = "IRM's web message must be the payload's message, the layout of project.message."
  }

  assert {
    condition     = grafana_oncall_integration.alerting.templates[0].mobile_app[0].message == "{{ payload.message }}"
    error_message = "IRM's mobile app message must be the payload's message, the layout of project.message."
  }
}
