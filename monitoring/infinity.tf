# The Infinity data source over Cloudflare's GraphQL Analytics API, which DSH2, DSH3 and
# their alerts read (d012, Infinity and the Cloudflare token). The token is kept only in
# Infinity's secure fields, and Infinity's Bearer token authentication sends it as an
# `Authorization: Bearer` header to Cloudflare's API alone (d012 R57, TH3). Infinity
# matches a query's URL against each allowed host as a prefix, so the host ends in "/"
# and a look-alike host such as api.cloudflare.com.example never matches.
resource "grafana_data_source" "cloudflare_analytics" {
  type = "yesoreyeram-infinity-datasource"
  name = "Cloudflare Analytics"

  json_data_encoded = jsonencode({
    auth_method  = "bearerToken"
    allowedHosts = ["https://api.cloudflare.com/"]
  })

  secure_json_data_encoded = jsonencode({
    bearerToken = var.cloudflare_analytics_token
  })
}
