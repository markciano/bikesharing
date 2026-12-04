# Mock data of the grafana provider, shared by every test's mock_provider "grafana".

# The probes' IDs exist only in Grafana; the check looks them up by name.
mock_data "grafana_synthetic_monitoring_probes" {
  defaults = {
    probes = {
      Frankfurt = 11
      Paris     = 12
      London    = 13
    }
  }
}
