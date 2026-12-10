# Source card — Grafana Cloud (monitoring)

Facts about the service where the owner sees how capture, the pipeline and the page run, and receives their alerts ([s018 › D2](../spikes/s018-monitoring-tool.md#d2-monitoring-tool), [ADR-0048](../decisions/0048-grafana-cloud-as-monitoring-tool.md)). Living document: update it when something new is confirmed.

## Source

| | |
|---|---|
| Provider | Grafana Labs |
| Service | Grafana Cloud on the Free tier: Loki for logs, Grafana Alerting, Synthetic Monitoring and IRM |
| Pricing page | <https://grafana.com/pricing/> |
| Licence | Commercial service; Grafana Labs' terms of service |

## Access

| | |
|---|---|
| Endpoint | `https://otlp-gateway-prod-eu-west-4.grafana.net/otlp/v1/logs`, the stack's OTLP/HTTP logs endpoint, for the events of capture and the pipeline; Grafana's Terraform provider (`grafana/grafana`) for alerting, IRM and Synthetic Monitoring ([ADR-0051](../decisions/0051-monitoring-configuration-as-code.md)) |
| Synthetic Monitoring | `https://synthetic-monitoring-api-eu-west-2.grafana.net`, the backend address the stack's Synthetic Monitoring config shows, for the provider's `sm_url` |
| Data sources | UIDs in the stack `bikesharing`: Loki `grafanacloud-logs`, Prometheus `grafanacloud-prom` (Synthetic Monitoring's results), usage `grafanacloud-usage` |
| Format | OTLP log records, JSON encoding ([ADR-0049](../decisions/0049-log-events-copied-to-monitoring-over-otlp.md)) |
| Auth | HTTP Basic on the OTLP endpoint, with the stack's OpenTelemetry instance ID `1928689` as user and an access policy token with the `logs:write` scope as password, one token per emitter; stack service account token for Terraform; Synthetic Monitoring access token |
| Update frequency | Pricing page and documentation updated by Grafana Labs |

## Facts

Facts about the Grafana Cloud services the project uses, one section per service or topic.

### Free tier

| Fact | Evidence | Confirmed |
|---|---|---|
| The Free tier includes 50 GB of logs a month, kept for 14 days | [s018 › D2](../spikes/s018-monitoring-tool.md#d2-monitoring-tool) | 2026-11-17 |
| The Free tier includes 100k synthetic check executions a month | [s018 › D2](../spikes/s018-monitoring-tool.md#d2-monitoring-tool) | 2026-11-17 |
| Loki queries count against a monthly allowance of 100 times the logs the stack writes; on a paid plan, the queried GB beyond it are billed | [Logs invoice](https://grafana.com/docs/grafana-cloud/cost-management-and-billing/understand-your-invoice/logs-invoice/) | 2026-11-24 |
| Alert rule evaluations count against the query allowance like Explore and dashboard queries; the Loki Query Fair Usage dashboard, in the GrafanaCloud folder, shows the queried bytes per query type, `grafana-alert` among them, and per rule | [Control query usage costs](https://grafana.com/docs/grafana-cloud/cost-management-and-billing/reduce-costs/logs-costs/control-query-usage-costs/) | 2026-11-24 |
| IRM is included in the Free tier, for at most 3 active IRM users, with community support | [IRM](https://grafana.com/products/cloud/irm) | 2026-11-22 |
| The Free tier needs no payment method: the project's account runs on it with none | Grafana Cloud console, billing page | 2026-11-22 |
| The project's stack runs in an EU region, Germany (`prod-eu-west-4`) | Grafana Cloud console, stack details | 2026-11-22 |
| Dashboard template variables and data links are core Grafana features, not limited by plan | [Pricing](https://grafana.com/pricing/) | 2026-11-22 |
| The SLO app is offered on the Free tier, billed through the active series its SLOs generate | [Grafana SLO](https://grafana.com/products/cloud/slo/) | 2026-11-22 |
| Grafana-managed recording rules can query the stack's Loki and write their result to its Prometheus | Grafana Cloud console, new recording rule | 2026-11-28 |
| The Free tier includes 10k active metric series, kept for 14 days | [Pricing](https://grafana.com/pricing/) | 2026-11-28 |
| A scripted k6 check can request a URL and assert on its response, such as a `Last-Modified` header against the current time, with `check()`; it counts against the 100k API executions a month | [k6 scripted checks](https://grafana.com/docs/grafana-cloud/testing/synthetic-monitoring/create-checks/checks/k6/) | 2026-11-22 |
| An IRM integration of type Webhook can have a heartbeat: a missed interval opens an alert group | [Configure integrations](https://grafana.com/docs/grafana-cloud/alerting-and-irm/irm/integrations/configure-integrations/) | 2026-11-22 |
| The Infinity data source can be added on the Free tier; alerting, recorded queries and public dashboards work only with a backend parser (JSONata or JQ) | Grafana Cloud console, new Infinity data source; [Infinity › Query](https://grafana.com/docs/plugins/yesoreyeram-infinity-datasource/latest/query/) | 2026-11-29 |
| Metrics queries are metered in metrics query units (MQU), 10 per sample read, whether they come from dashboards, Explore, alert and recording rules, or API clients; a paid stack's allowance is 20 billion MQU a month per 1,000 billable series, and use above it is billed; the documentation states no allowance for the Free tier | [Metrics pricing and usage](https://grafana.com/docs/grafana-cloud/platform/pricing-and-usage/metrics/); [Metrics invoice](https://grafana.com/docs/grafana-cloud/cost-management-and-billing/understand-your-invoice/metrics-invoice/) | 2026-12-07 |
| Each evaluation of an alert or recording rule is a separate query that reads its whole window again; within one query, a sample that overlapping range windows read counts once | [Metrics pricing and usage](https://grafana.com/docs/grafana-cloud/platform/pricing-and-usage/metrics/); [Manage query costs](https://grafana.com/docs/grafana-cloud/platform/cost-management-and-billing/analyze-costs/reduce-costs/metrics-costs/manage-query-costs/) | 2026-12-07 |
| `grafanacloud-usage` holds the stack's metrics query use in billions of MQU: `grafanacloud_instance_metrics_query_unadjusted_usage`, the total including the allowance, and `grafanacloud_instance_metrics_query_usage`, the use above it; it exposes no count of rejected or throttled queries | [Metrics usage and cost](https://grafana.com/docs/grafana-cloud/cost-management-and-billing/understand-usage-cost/metrics/) | 2026-11-30 |
| A stack holds at most 35 rule groups of 20 rules each; the stack's live limits are in `grafanacloud_instance_metrics_limits`, by `limit_name`, in `grafanacloud-usage` | [Usage limits](https://grafana.com/docs/grafana-cloud/cost-management-and-billing/manage-invoices/understand-your-invoice/usage-limits/) | 2026-11-30 |
| The usage data source `grafanacloud-usage` holds the Free tier's use and limits: logs in `grafanacloud_org_logs_usage` and `grafanacloud_org_logs_included_usage`, logs queried in `grafanacloud_logs_instance_query_usage`, `grafanacloud_logs_instance_query_overage` and `grafanacloud_logs_instance_query_bytes:rate5m`, synthetic check executions in `grafanacloud_org_sm_billable_check_executions` and `grafanacloud_org_sm_included_check_executions` | Grafana Cloud console, Explore on `grafanacloud-usage` | 2026-11-29 |
| `grafanacloud-usage` holds the active series in `grafanacloud_instance_active_series` and the Free tier's 10k limit in `grafanacloud_org_metrics_included_series` | [Active series and DPM](https://grafana.com/docs/grafana-cloud/billing-and-usage/active-series-and-dpm/); Explore on `grafanacloud-usage` | 2026-12-05 |
| The logs query allowance is `grafanacloud_org_logs_included_query_to_ingest_ratio` (100) times the month's logs written (`grafanacloud_org_logs_usage`), measured against `grafanacloud_logs_instance_query_usage`, in the same unit; on the Free tier, `grafanacloud_org_logs_query_included_usage` is 0 | [Control query usage costs](https://grafana.com/docs/grafana-cloud/cost-management-and-billing/reduce-costs/logs-costs/control-query-usage-costs/); Explore on `grafanacloud-usage`; the Query Usage Ratio panel | 2026-12-05 |
| On the project's Free stack, `grafanacloud_org_metrics_query_included_usage` is 0, and `grafanacloud_instance_metrics_query_usage`, the use above the allowance, equals the total use, `grafanacloud_instance_metrics_query_unadjusted_usage`: its readings show no MQU allowance; the billable series are in `grafanacloud_org_metrics_billable_series` | [Metrics usage and cost](https://grafana.com/docs/grafana-cloud/cost-management-and-billing/understand-usage-cost/metrics/); Explore on `grafanacloud-usage` | 2026-12-07 |
| The Free tier is never billed for use above its limits; ingestion above them, such as metric series above 10k or logs above 50 GB a month, is discarded | [Grafana's answer in its community forum](https://community.grafana.com/t/what-happens-when-my-usage-exceed-the-free-plan-limitations/102795) | 2026-12-07 |
| The billable series are the larger of the active series and the data points per minute (DPM) over the included DPM per series, both at their p95 over the billing period | [Metrics invoice](https://grafana.com/docs/grafana-cloud/cost-management-and-billing/understand-your-invoice/metrics-invoice/) | 2026-12-10 |
| On the project's Free stack, Cost Management and Billing › Usage › Metrics shows Total Series 10,257 as the sum of Plan-included series 10,000 and Billable Usage 257, which is `grafanacloud_org_metrics_billable_series`, against 198 active series and 116 DPM at p95; the documentation does not define Total Series, nor why the billable series exceed the active series, and the stack is far below its 10k | Cost Management and Billing › Usage › Metrics; Explore on `grafanacloud-usage` and `grafanacloud-prom` | 2026-12-10 |
| ALR4's scripted check writes 44 series of `probe_*` metrics per probe and published file, 132 with one file and three probes, of 158 active series in `grafanacloud-prom`; ALR4 and DSH5 read only `probe_success` and `probe_duration_seconds`; the series grow with the files and probes, not with the check's frequency | Explore on `grafanacloud-prom`: `count by (job, probe) ({__name__=~"probe_.+"})`; `monitoring/web.tf` | 2026-12-10 |
| A Synthetic Monitoring check writes a reduced set of metrics by default, `basic_metrics_only = true` in the Terraform provider, and `false` writes them all; Grafana documents neither the metrics of each set for a scripted check nor the series a check writes per probe | [Terraform provider › `synthetic_monitoring_check`](https://github.com/grafana/terraform-provider-grafana/blob/main/docs/resources/synthetic_monitoring_check.md); [k6 scripted checks](https://grafana.com/docs/grafana-cloud/testing/synthetic-monitoring/create-checks/checks/k6/) | 2026-12-10 |

### Logs

| Fact | Evidence | Confirmed |
|---|---|---|
| Over OTLP, a log record's attributes, such as `event`, `system`, `feed` and `rule`, are stored as structured metadata, not as labels; only a fixed list of resource attributes, `service.name` among them, become labels, with dots as underscores; structured metadata is filtered after the stream selector (`{service_name="…"} \| event="…"`) | [Loki › OpenTelemetry](https://grafana.com/docs/loki/latest/send-data/otel/); a test record sent to the stack matched `{service_name="…"} \| event="…"` and not `{service_name="…", event="…"}` | 2026-11-22 |
| A LogQL range aggregation takes an `offset` modifier right after its range, which moves its window back, e.g. `count_over_time({job="mysql"}[5m] offset 5m)`; after the whole aggregation it is invalid | [Loki › Metric queries](https://grafana.com/docs/loki/latest/query/metric_queries/) | 2026-11-30 |
| The `json` parser flattens a nested object's keys with `_`, e.g. `request.headers.User-Agent` into `request_headers_User_Agent`, and skips arrays | [Loki › Log queries](https://grafana.com/docs/loki/latest/query/log_queries/) | 2026-11-30 |
| The `json` parser sets no label for a key whose value is `null` | [`parser.go`](https://github.com/grafana/loki/blob/main/pkg/logql/log/parser.go), `parseObject` | 2026-12-01 |
| `unwrap` skips, with no error, a line whose label is missing or empty, so it yields no sample; a value that is not a number sets `__error__="SampleExtractionErr"` instead. Since Loki 2.7.0 | [`metrics_extraction.go`](https://github.com/grafana/loki/blob/main/pkg/logql/log/metrics_extraction.go), `Process`; [issue #6713](https://github.com/grafana/loki/issues/6713) | 2026-12-01 |
| A range query's evaluations are moved to multiples of its step: one requested every 60 s from `12:00:20` returns samples at `:00` | A range query to the stack's Loki through Grafana's data source proxy | 2026-12-01 |
| Grafana Cloud documents no delay between an OTLP push and its logs being queryable in Loki | [Send logs with OpenTelemetry](https://grafana.com/docs/grafana-cloud/send-data/logs/collect-logs-with-otel/) | 2026-11-30 |

### Security

| Fact | Evidence | Confirmed |
|---|---|---|
| An access policy can hold the `logs:write` scope alone, realm limited to one stack, with several tokens that are revoked one by one | Grafana Cloud console, Access Policies | 2026-11-22 |
| The stack service account token that Terraform uses may query a data source through Grafana's data source proxy, `<grafana_url>/api/datasources/proxy/uid/<uid>/…` | Loki's `labels` endpoint, through the proxy, answered 200 to a request with the token | 2026-12-01 |

### Alerting

| Fact | Evidence | Confirmed |
|---|---|---|
| The root notification policy must name a contact point, the default for alerts no other policy matches | [`grafana_notification_policy`](https://registry.terraform.io/providers/grafana/grafana/latest/docs/resources/notification_policy) | 2026-11-22 |
| A Grafana-managed alert rule evaluates each series, or each row of a table with one numeric column, as its own alert instance | [Queries and conditions](https://grafana.com/docs/grafana/latest/alerting/fundamentals/alert-rules/queries-conditions/) | 2026-11-29 |
| Message templates have the functions `tz`, which converts a time to a time zone, and `date`, which formats it with a Go layout, e.g. `{{ .StartsAt \| tz "Europe/Madrid" \| date "2006-01-02 15:04 MST" }}` | [Template reference](https://grafana.com/docs/grafana/latest/alerting/configure-notifications/template-notifications/reference/) | 2026-11-22 |
| Grafana Alerting reaches IRM through a contact point of type Grafana IRM, on an IRM integration of type Grafana Alerting, with the built-in Alertmanager only; the alert's labels reach IRM's routes as `commonLabels` of the payload | [Connect Grafana Alerting](https://grafana.com/docs/grafana-cloud/observe-and-act/respond-to-incidents/integrations/grafana-alerting/connect/) | 2026-11-22 |
| `grafanacloud-usage` holds the stack's rule evaluations and failed evaluations, `grafanacloud_grafana_instance_alerting_rule_evaluations_total:rate5m` and `grafanacloud_grafana_instance_alerting_rule_evaluation_failures_total:rate5m`, with the stack's `id` as their only label, so they do not name the failing rule | [Meta-monitoring](https://grafana.com/docs/grafana-cloud/alerting-and-irm/alerting/set-up/meta-monitoring/) | 2026-11-30 |
| The failed evaluations metric counts recording rules too, though its documentation names alert rules only: a recording rule with a LogQL parse error, evaluated every minute, showed health Error, and the metric read 0.0167 per second, one failure a minute, a few minutes after `evaluations_total` showed its own evaluations | Explore over `grafanacloud-usage`, a recording rule broken on purpose in a throwaway folder ([d012 › D22](../designs/d012-metrics-based-monitoring.md#d22-alr22-warns-when-rule-evaluations-keep-failing)) | 2026-12-05 |
| A query that fails in an alert rule's evaluation raises a `DatasourceError` alert, with the labels `alertname`, `datasource_uid` and `rulename`, routed as any other alert; the documentation describes no notification for a recording rule's failed evaluation, nor a backfill of an interval it misses | [State and health](https://grafana.com/docs/grafana/latest/alerting/fundamentals/alert-rule-evaluation/state-and-health/); [Grafana-managed recording rules](https://grafana.com/docs/grafana/latest/alerting/alerting-rules/create-recording-rules/create-grafana-managed-recording-rules/) | 2026-11-30 |
| A rule's query takes a fixed relative time range, such as `now-24h` to `now`; absolute and semi-relative ranges, such as `now/d` to `now`, are not supported. The documentation does not state at which time of that range an instant query is evaluated, nor the timestamp of a recording rule's written sample | [Grafana-managed recording rules](https://grafana.com/docs/grafana/latest/alerting/alerting-rules/create-recording-rules/create-grafana-managed-recording-rules/) | 2026-11-30 |
| A Grafana-managed recording rule's status, in the `RecordingRule` API, holds its health, its last evaluation's time and duration, and its last error | [New AlertRule and RecordingRule APIs](https://grafana.com/whats-new/2026-10-22-new-alertrule-and-recordingrule-apis-for-grafana-managed-alerts/) | 2026-11-30 |
| Grafana Cloud writes the state of each Grafana-managed alert instance to the series `GRAFANA_ALERTS` in the stack's Prometheus data source, with no setting: labels `alertname`, `alertstate` (`firing` for Alerting, Recovering, Error and NoData; `pending`), `grafana_alertstate`, `grafana_rule_uid`, `grafana_folder` (the folder's title) and the rule's own labels, such as `alert_id` and `urgency`; an instance in Normal writes no sample | [Alerts page](https://grafana.com/docs/grafana-cloud/observe-and-act/alert-and-measure-reliability/alerting/monitor-status/alerts-page/); [Monitor alerting](https://grafana.com/docs/grafana/latest/alerting/monitor/); Explore over the Prometheus data source, ALR12's series with `alert_id`, `urgency` and `grafana_folder` | 2026-12-05 |
| An evaluation group sets only its interval, with no offset, alignment or schedule; the scheduler evaluates each group at a fixed point within its interval, taken from a hash of the group's name, folder and organization, so the minute of an evaluation cannot be chosen, and Grafana Cloud spreads the groups over the interval | [Alert rule evaluation](https://grafana.com/docs/grafana/latest/alerting/fundamentals/alert-rule-evaluation/); [`jitter.go`](https://github.com/grafana/grafana/blob/main/pkg/services/ngalert/schedule/jitter.go); [Rule evaluation spread over the interval](https://grafana.com/docs/grafana-cloud/whats-new/2024-03-05-rule-evaluation-spread-over-the-entire-evaluation-interval) | 2026-11-30 |

### Dashboards

| Fact | Evidence | Confirmed |
|---|---|---|
| The Alert list panel has a Stat view that shows the count of the alerts it selects, with no colour option: it filters Grafana-managed alert rules by folder, by an alert instance's labels, a negative matcher included (`{alert_id!="ALR12"}`), and by state; it reads the alerting API, so it adds no series and no logs | [Alert list](https://grafana.com/docs/grafana/latest/panels-visualizations/visualizations/alert-list/); a throwaway dashboard on Grafana 13.4, where ALR12's folder counted 1 and 0 with that matcher, in white | 2026-12-05 |
| A Stat with no data shows "No data", or the text of its `noValue`; a value mapping of type special that matches null, `null+nan`, sets that case's text and colour, as Grafana's source code shows and its documentation does not state. Grafana's palette has no grey hue, only `red`, `orange`, `yellow`, `green`, `blue` and `purple` with their shades, so a grey is set as a hex colour | [Stat](https://grafana.com/docs/grafana/latest/panels-visualizations/visualizations/stat/); [`fieldDisplay.ts`](https://github.com/grafana/grafana/blob/main/packages/grafana-data/src/field/fieldDisplay.ts), [`displayProcessor.ts`](https://github.com/grafana/grafana/blob/main/packages/grafana-data/src/field/displayProcessor.ts), [`createVisualizationColors.ts`](https://github.com/grafana/grafana/blob/main/packages/grafana-data/src/themes/createVisualizationColors.ts) | 2026-12-05 |
| A dashboard can be shared with anyone who has its link (externally shared dashboard), read-only and with no Grafana account; the whole dashboard becomes public, and the link can be paused or revoked | [Externally shared dashboards](https://grafana.com/docs/grafana/latest/dashboards/share-dashboards-panels/shared-dashboards/) | 2026-11-29 |
| A viewer of an externally shared dashboard runs only the queries saved on its panels, never a query of their own | [Externally shared dashboards](https://grafana.com/docs/grafana/latest/dashboards/share-dashboards-panels/shared-dashboards/) | 2026-11-29 |
| An externally shared dashboard supports no template variables and no library panels; its viewer changes the time range only when the share enables it | [Externally shared dashboards](https://grafana.com/docs/grafana/latest/dashboards/share-dashboards-panels/shared-dashboards/) | 2026-11-29 |
| An externally shared dashboard shows annotations only from the `-- Grafana --` data source's Annotations & Alerts query; one filtered by tag returns the matches of every dashboard in the organization, shared or not | [Externally shared dashboards](https://grafana.com/docs/grafana/latest/dashboards/share-dashboards-panels/shared-dashboards/) | 2026-11-29 |
| An externally shared dashboard works with data sources that have a backend, Prometheus and Infinity among them; query caching and rate limiting for its viewers are Enterprise features, so on the Free tier every view runs every panel's queries | [Externally shared dashboards](https://grafana.com/docs/grafana/latest/dashboards/share-dashboards-panels/shared-dashboards/) | 2026-11-29 |
| Grafana Cloud offers no embedding of a single panel and no anonymous access | [Share dashboards and panels](https://grafana.com/docs/grafana/latest/dashboards/share-dashboards-panels/) | 2026-11-29 |
| The Terraform provider manages an externally shared dashboard with `grafana_dashboard_public` | [`grafana_dashboard_public`](https://registry.terraform.io/providers/grafana/grafana/3.20.0/docs/resources/dashboard_public) | 2026-11-29 |

### Infinity

| Fact | Evidence | Confirmed |
|---|---|---|
| The stack has the Infinity plugin installed, version 4.1.7 while the catalog's latest is 4.1.8, with a default `Infinity` data source that cannot be deleted | `/api/plugins/yesoreyeram-infinity-datasource/settings` (`info.version`); Grafana Cloud console, plugin catalog and data sources | 2026-12-03 |
| With the backend parser and the format Time series, Explore turns each text column into a label of its series, e.g. `requests{action_type="GetObject", bucket="bikesharing-bronze"}` | Explore, a query to Cloudflare's GraphQL Analytics API | 2026-12-03 |
| In an alert rule's query, the backend parser with the format Table and no time column gives one series per row, with its text column as a label, e.g. `{action_type="GetObject"}` | Alert rule preview, a query to Cloudflare's GraphQL Analytics API | 2026-12-03 |
| Infinity 4.1.7's backend parser returns every value empty for a JSONata root selector that starts with `[`, e.g. `[{"body": $string($)}]`, with the format Table or Time series, and evaluates the same expression in parentheses, `([{"body": $string($)}])` | DSH3's panel Operations by action type, its Query inspector, a query to Cloudflare's GraphQL Analytics API that returned 176 rows | 2026-12-04 |
| Infinity 4.1.7 sends a query only if its URL starts with an allowed host's text and its host name is one of the allowed hosts' names, both case-sensitive; the name check ignores the port, so an allowed host that ends in `/`, such as `https://api.cloudflare.com/`, also rejects the same host on another port | [`client.go`](https://github.com/grafana/grafana-infinity-datasource/blob/v4.1.7/pkg/infinity/client.go), `CanAllowURL` and `GetAllowedHosts` | 2026-12-04 |
| Infinity 4.1.7 requires at least one allowed host when the data source has no base URL and has an authentication method other than none or Azure Blob, such as Bearer token, or a custom header other than `Accept` or `Content-Type`; Save & test and every query check it, saving the data source does not | [`settings.go`](https://github.com/grafana/grafana-infinity-datasource/blob/v4.1.7/pkg/models/settings.go), `DoesAllowedHostsRequired`; [`handler_checkhealth.go`](https://github.com/grafana/grafana-infinity-datasource/blob/v4.1.7/pkg/pluginhost/handler_checkhealth.go); [`handler_querydata.go`](https://github.com/grafana/grafana-infinity-datasource/blob/v4.1.7/pkg/pluginhost/handler_querydata.go) | 2026-12-04 |

### IRM

| Fact | Evidence | Confirmed |
|---|---|---|
| A "Repeat escalation" step repeats an IRM escalation chain at most 5 times; a longer repetition needs more repeat steps, each with its own counter, and no step repeats without limit | [Escalation chains](https://grafana.com/docs/grafana-cloud/alerting-and-irm/irm/configure/escalation-routing/escalation-chains/) | 2026-11-22 |
| An escalation step marked important notifies through the user's important notification rules, which are set apart from the default ones | [Personal notification rules](https://grafana.com/docs/grafana-cloud/alerting-and-irm/irm/notify-responders/personal-notification-rules/) | 2026-11-22 |
| In the mobile app, important notifications override Do Not Disturb once allowed: on iOS, "Override DND for important" with Critical Alerts allowed; on Android, the Important channel set to override Do Not Disturb | [Push notifications](https://grafana.com/docs/grafana-cloud/alerting-and-irm/irm/mobile-app/push-notifications/) | 2026-11-22 |
| The Terraform provider manages IRM's integrations, routes and escalation chains with the stack's service account token, which needs `plugins.app:access`; only personal notification rules need an IRM API token | [Provider](https://registry.terraform.io/providers/grafana/grafana/latest/docs) | 2026-11-22 |

## Open questions

Checked when the owner creates the account ([d009 › Prerequisites](../designs/d009-monitoring.md#31-prerequisites)); each answer becomes a fact above.

- Does an alert group routed to an escalation chain with no steps enter IRM's list of alert groups, in the browser and the app, with no notification?
- What does the Free tier do with logs or metrics query use above its allowance: throttle, reject queries or nothing? It measures the excess, as the stack's usage page showed on 2026-11-28 with $0.08 of billable logs query usage for 27.4 GiB queried, and never bills it. The pricing page links a query fair use policy for logs and one for metrics, whose text was not found; no action on queries is documented. Can a dashboard's queries throttle the stack's rule evaluations?
- Does the Alert list panel show alert states in an externally shared dashboard? Its documentation does not say.
