# The Infinity data source over Cloudflare's GraphQL Analytics API, which DSH2, DSH3 and
# their alerts read (d012, Infinity and the Cloudflare token). The token is kept only in
# Infinity's secure fields, and Infinity's Bearer token authentication sends it as an
# `Authorization: Bearer` header to Cloudflare's API alone (d012 R57, TH3). Infinity
# sends a query only if its URL starts with an allowed host and has that host's name, so
# a look-alike host such as api.cloudflare.com.example never matches; the trailing "/"
# also rejects the same host on another port (docs/sources/grafana-cloud.md, Infinity).
locals {
  # Every query's JSONata root selector, in parentheses: Infinity's backend parser returns
  # empty values for an expression that starts with "[" and evaluates the same expression in
  # parentheses (docs/sources/grafana-cloud.md, Infinity).
  infinity_jsonata = "(%s)"
}

resource "grafana_data_source" "cloudflare_analytics" {
  type = "yesoreyeram-infinity-datasource"
  name = "Cloudflare Analytics"
  # Fixed, as a dashboard's uid is, so the panels and alerts that read it name it before
  # it exists.
  uid = "cloudflare-analytics"

  json_data_encoded = jsonencode({
    auth_method  = "bearerToken"
    allowedHosts = ["https://api.cloudflare.com/"]
  })

  secure_json_data_encoded = jsonencode({
    bearerToken = var.cloudflare_analytics_token
  })
}
