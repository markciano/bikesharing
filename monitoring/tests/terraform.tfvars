# Values of the variables with no default, shared by every test in this directory, which
# terraform test loads before each file's runs; a run's own variables block overrides them.
# They are placeholders: no test reaches Grafana Cloud or Cloudflare, and real values live
# only in .env. In the order of variables.tf.

# Grafana stack and Synthetic Monitoring
grafana_url             = "https://stack.example.invalid"
grafana_auth            = "placeholder"
grafana_sm_url          = "https://sm.example.invalid"
grafana_sm_access_token = "placeholder"

# Watchdog
watchdog_url = "placeholder"

# Data sources
loki_datasource_uid       = "loki-uid"
prometheus_datasource_uid = "prometheus-uid"
usage_datasource_uid      = "usage-uid"

# Page and IRM
page_base_url      = "https://page.example.invalid"
irm_owner_username = "owner"

# Cloudflare
cloudflare_analytics_token = "placeholder-token"
cloudflare_account_id      = "0123456789abcdef0123456789abcdef"
