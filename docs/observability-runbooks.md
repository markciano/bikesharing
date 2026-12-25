# Observability runbooks

A runbook is the guide to follow when an alert fires: what has happened, where to look and what to do. There is one for each alert in force, and the alert's notification links to it.

The runbooks follow the order of the [alert catalog](observability.md#alert-catalog). Each one starts with what has happened and what it affects. Up to three parts follow:

- **Find the cause:** where the owner looks to learn why the alert fired.
- **What to do:** the action for each cause.
- **How the alert works:** its exact condition, how late it can fire and when it clears. It is not needed to act.

A name such as `DSH1 › Unknown feeds` is a dashboard and one of its panels. The events link is the last one in the notification, and opens the events that raised the alert.

## Source

### ALR10. Unknown feeds

A provider's index lists a feed that capture does not know. The provider has added a feed, or renamed one that capture fetches. Capture keeps fetching the feeds it knows, so no data is lost yet.

- **Find the cause:**
  - DSH1 › Unknown feeds: the system and the new feeds.
  - The events link: the `index_refreshed` events that list them.
- **What to do:**
  - Read the provider's index and the new feed.
  - If the feed replaces one that capture fetches, or has data the project needs, open a task to add it.
  - If it is not needed, open a task to record that capture leaves it out. Silence the alert for that system until then.

## Capture

### ALR6. Error budget burn

A system is missing minutes faster than its target allows, because of the provider or of capture. If it goes on, the month's [error budget](observability.md#error-budget-alerts) runs out. A page means that it would run out in days, and a ticket that it would run out before the month ends.

- **Find the cause:**
  - DSH2 › Burn rate: the system, the level and since when.
  - DSH2 › Captured and missed minutes: the feeds that fail.
  - DSH1 › Provider's minutes (DQM11): whether the provider is failing.
  - The events link: the cause, in `error_type` and `error`.
- **What to do:**
  - If the provider is failing, note it and wait. Its minutes also spend the budget.
  - If capture is failing, such as writes to R2 or passes cut short, open a task to fix it.
- **How the alert works:**
  - A minute is missed if its pass logged no `feed_captured` for `station_status`, the feed with the station counts.
  - The notification gives the error rate (`value`) and the level's limit (`threshold`).
  - A page can fire up to about 43 min after the minutes that raise it, and a ticket up to about 6 h 13 min.
  - It clears when the burn rate drops below the limit in either of the level's two periods.
  - The budget left in the month is calculated with SQL over the logs in R2.
  - If capture sends no events, ALR8 (Component sends no events) fires instead.

### ALR11. New causes of a missed minute

A feed or an index failed with an error type that [DQM11](data-quality.md#quality-indicators) does not classify, or with none. Until it is classified, the minute counts as capture's fault.

- **Find the cause:**
  - DSH2 › New causes of a missed minute: the system, the feed and the error type.
  - The events link: the cause, in `error`.
- **What to do:**
  - If capture's code is wrong, open a task to fix it.
  - If the provider caused it, open a task to add the error type to DQM11's causes and to the alert's classified types.

### ALR15. Capture's minutes over 7 days

Capture has missed too many minutes of a feed through its own fault in the last 7 days. They exceed the 7-day share of [DQM11](data-quality.md#quality-indicators)'s monthly target.

- **Find the cause:**
  - DSH2 › Capture's minutes over 7 days: the feed and since when.
  - DSH2 › Captured and missed minutes: the failures.
  - The events link: the cause, in `error_type`.
- **What to do:**
  - Look for failed writes to R2, passes cut short or a new error type, which also raises ALR11 (New causes of a missed minute).
  - Open a task to fix the cause.
- **How the alert works:**
  - It watches the feeds that change every minute.
  - It counts the failures that DQM11 does not give to the provider, and the passes that logged no event for the feed.
  - It is evaluated once a day, so it can fire up to about 24 h 12 min after the minute that raises it.
  - It clears as the missed minutes leave the 7-day period.
  - The month's exact figure is calculated with SQL over the logs in R2.

### ALR17. Capture nears its Workers limits

Capture's Worker is close to the limits of Cloudflare's Free plan, or has passed one. A pass that Cloudflare cuts off is lost, and its minute with it. The notification says which measure raised the alert:

| Measure, over the last 24 h | Fires at | Limit |
|---|---|---|
| Passes cut off for their CPU time | Any | — |
| CPU time per pass, median | Over 8 ms | 10 ms |
| Subrequests per pass, mean | Over 40 | 50 |

- **Find the cause:**
  - DSH2 › CPU time, Subrequests and Cut-off invocations: the measure by hour, and since when it rose.
  - DSH2's deployment marks: whether a new version of capture came just before.
  - Cloudflare's dashboard: the Worker's CPU time and errors.
- **What to do:**
  - If it rose after a new version, open a task to find the slower code or the added subrequests.
  - If it rose without one, open a task to measure it again. The task then reduces the work per pass, or moves capture to a plan with higher limits.
- **How the alert works:**
  - Cloudflare tolerates an occasional pass over the CPU limit, and cuts passes off when it happens consistently.
  - Passes that fetch a static feed take over 10 ms by design, so a high p90 or p99 is normal.
  - It clears when the last 24 h have no passes cut off and both measures are below their thresholds.

## Storage

### ALR18. R2's use exceeds its free tier

Over the last 30 days, the use of R2 has exceeded what its free tier gives for a month. At this pace, Cloudflare bills the excess. The notification says which measure raised the alert:

| Measure, over the last 30 days | Free tier |
|---|---|
| Mean storage | 10 GB-month |
| Class A operations | 1,000,000 |
| Class B operations | 10,000,000 |

- **Find the cause:**
  - DSH3's three figures over 30 days: each measure against its free tier.
  - DSH3 › Operations by action type and Stored data: the bucket and the action that grew, and since when.
  - DSH3 › Operations per run: whether the pipeline's runs read more.
  - Cloudflare's dashboard: the use and the month's bill.
- **What to do:**
  - If it rose after a new version of capture or the pipeline, open a task to reduce the added operations or data.
  - If the stored data grows steadily, open a task to review retention or compaction.
  - If the use is expected to stay, record its cost in a task.
- **How the alert works:**
  - It adds up all the account's buckets.
  - R2's free operations, such as `DeleteObject`, do not count. An action that R2's pricing does not list counts as Class A, so the alert never reads low.
  - It clears when the last 30 days fall back below the free tier.

### ALR20. Runs read more

Each run of the pipeline reads or writes many more objects in R2 than usual, over twice its baseline. No data is lost, but the use of R2 gets closer to its free tier, which ALR18 (R2's use exceeds its free tier) watches. The notification says which class of operations raised the alert:

| Operations per run, mean over 24 h | Baseline | Fires over |
|---|---|---|
| Class A | 80 | 160 |
| Class B | 770 | 1,540 |

- **Find the cause:**
  - DSH3 › Operations per run: since when it rose.
  - DSH3 › Operations by action type: the action that grew on the lakehouse.
  - The pipeline's deployment marks: whether a new version came just before.
  - DSH4 › Compaction and Vacuum: whether either of them stopped.
- **What to do:**
  - If the project has grown, with new models or tables, set a new baseline with the steps below.
  - Otherwise, open a task to find the added operations. A table may no longer be compacted, or a query may read more files.
- **How the alert works:**
  - It divides the operations on `bikesharing-lakehouse` by the number of runs. The classes count as in ALR18.
  - The baseline was read over the 24 h up to 2026-12-24, at 4 runs an hour.
  - It can fire up to about 1 h 16 min after the runs that raise it, plus Cloudflare's own delay, which is not documented.
  - Cloudflare samples these figures, and they do not arrive at the same time as the runs. Near a threshold, the alert can fire one evaluation early or late.
  - It clears when the 24 h mean falls back below its threshold.

**Re-baseline.** To set a new baseline:

1. Let some days of runs pass after the change's deployment.
2. Read the lakehouse's Class A and Class B operations per hour over those days, in Cloudflare's dashboard or on DSH3 › Operations per run.
3. Read the runs per hour in Modal's console, and calculate the operations per run.
4. In `monitoring/locals.tf`, set each class in `alr20_operations_per_run` to twice its figure. Write the new baseline and its dates in the comment.
5. Apply it with `bash monitoring/scripts/deploy.sh`.

## Pipeline

### ALR1. Failed rules and batches

The pipeline found incorrect data or could not finish part of its work. The notification names the event:

| Event | What happened | What it affects |
|---|---|---|
| `rule_checked` | A rule of severity error failed, or a rule of any severity could not be checked | The data it checks is not published |
| `batch_failed` | A batch of data failed | With `station_status`, no later data reaches silver until it is fixed. With `station_information`, only that feed is skipped for the run |
| `fixed_table_failed` | A fixed table could not be built or written | The run ends before its batches, and the next one tries again |
| `file_invalid` | The published file broke its schema | The page keeps the last valid file |
| `gold_day_failed` | A day of a daily table failed on its last attempt of the day | That table gets no new days for that system until an attempt on a later day succeeds. The batches and the page are not affected |

- **Find the cause:**
  - DSH4 › Failing rules and batches: the rule or event that failed, and since when.
  - DSH4 › Failing rows per rule: how many rows fail.
  - The events link: the cause, in `failures`, `reason`, `violations` or `error`.
- **What to do:**
  - If a rule failed, read what it checks in [data quality](data-quality.md#runtime-rules).
  - If the provider's data is wrong, open a task to handle it.
  - If the pipeline's code is wrong or a rule cannot run, open a task to fix it.
- **How the alert works:**
  - Each kind of event notifies on its own.
  - `gold_day_failed` counts only with `status` `given_up`. The earlier attempts of the day, marked `retrying`, do not.
  - It clears once REC4 (Pipeline events) has a window with no failures.

### ALR2. Rules failed at warn and schema drift

The provider's data has something unusual. The data is published anyway, and the run goes on. Two events raise this alert:

| Event | What happened |
|---|---|
| `rule_checked` | A rule of severity warn found failing rows |
| `schema_drift_field` | A field was added to a system's feed, or dropped from it |

- **Find the cause:**
  - DSH4 › Failing rules and batches: the rule and since when.
  - DSH1 › Schema drift: the system whose fields changed.
  - The events link: the detail, in `failures`, or in `field` and `change`.
- **What to do:**
  - If a rule failed, read what it checks in [data quality](data-quality.md#runtime-rules).
  - If the data is wrong at the source, note it.
  - If the rule or the model has to change, such as for a new field, open a task.
- **How the alert works:**
  - It clears once REC4 (Pipeline events) has a window with none of these events.

### ALR7. Run limits

A run has used more than 80% of its time limit or of its container's memory. If a run reaches either limit, Modal ends it and the data waits for the next one.

- **Find the cause:**
  - DSH4 › Run time and Peak memory: the run, with the thresholds as lines.
  - DSH4 › Discovery backlog: whether the run was catching up after a stop of some hours.
  - The events link: the `run_finished` events.
- **What to do:**
  - If the run was catching up, nothing.
  - If the runs keep growing, open a task to find the cause, such as more data or a slower query. The task fixes it or raises the limit in `run_settings.json`, which also moves the alert's threshold.

### ALR16. A table not vacuumed for two days

Vacuum deletes from R2 the files that a table no longer uses. This table has gone two maintenance days without it, because the vacuum failed or the maintenance did not run.

From the third day, the unused files of that gap stay in R2 and no later vacuum deletes them. That is why the alert is a page: there is one day left to act.

- **Find the cause:**
  - DSH4 › Vacuum: the table's vacuums, and since when they are missing.
  - DSH4 › Maintenance failures: whether its vacuum fails.
  - DSH4 › Runs by outcome: whether the runs end before their maintenance.
  - The events link: the cause, in `error_type` and `error`.
  - Modal's console: whether the maintenance ran.
- **What to do:**
  - If the code fails or the runs keep reaching their time limit, open a task and fix it before the third day.
  - If the table was retired, silence the alert for that table until it leaves the 7-day period.
- **How the alert works:**
  - It fires when a table has a vacuum in the last 7 days, successful or failed, but no successful one in the last 50 h.
  - One day without a vacuum does not raise it.
  - It can fire up to about 6 h 16 min after the 50 h pass.
  - It clears with the table's next successful vacuum.
  - The design explains [how long the unused files are kept](designs/d010-delta-maintenance-and-access.md#vacuum-and-tombstone-retention).

### ALR19. Runs grow slower

The pipeline's runs take longer than usual. Nothing has failed: the alert warns long before a run reaches its time limit, which ALR7 (Run limits) watches.

- **Find the cause:**
  - DSH4 › Run time: each run, and since when they are slower.
  - DSH4's deployment marks: whether a new version came just before.
  - DSH4 › Discovery backlog: whether the runs are catching up after a stop.
  - DSH4's panel of the dbt models' time: the model that grew.
  - The events link: the `run_finished` events.
- **What to do:**
  - If the runs are catching up, nothing.
  - If the project has grown, with new models or tables, set a new baseline with the steps below.
  - Otherwise, open a task to find the cause, such as a slower query or more data read.
- **How the alert works:**
  - It fires when the p90 of the runs' duration over 24 h is over 108 s. The p90 is the time that 90% of the runs do not exceed.
  - The threshold is 1.2 times the baseline, a p90 of 90 s read over the 24 h up to 2026-12-24.
  - One long run, such as the daily maintenance, does not raise it.
  - It can fire up to about 1 h 16 min after the run that raises it.
  - It clears when the p90 falls back below the threshold.

**Re-baseline.** To set a new baseline:

1. Let some days of runs pass after the change's deployment.
2. Read the p50 and p90 of the runs' time over those days, in Modal's console or on DSH4 › Run time.
3. In `monitoring/locals.tf`, set `alr19_duration_s` to 1.2 times the p90. Write the new baseline and its dates in the comment.
4. Apply it with `bash monitoring/scripts/deploy.sh`.

### ALR21. Memory near the request

A run or a page deployment has used more than 80% of the memory that the run requests from Modal. Above the request, Modal bills the extra memory and grants it only if the machine has some free. The run could then fall short before it reaches the hard limit, which ALR7 (Run limits) watches.

- **Find the cause:**
  - DSH4 › Peak memory: whether the peaks keep growing or one run stands out, such as one catching up after a stop.
  - The events link: the `run_finished` or `page_deployed` events of that peak.
- **What to do:**
  - If a single run was catching up, nothing.
  - If the peaks keep growing, open a task to find the cause. The task fixes it, or raises both the request in `pipeline/modal_image.py` and this alert's threshold.
- **How the alert works:**
  - It fires over 2,792 MB, 80% of the 3328 MiB requested.
  - The run and the page deployment are compared separately, because their peaks do not add up.
  - One-off runs can raise it too.

## Web

### ALR3. Failed page deployments

A run built the page's files, but could not deploy them to Cloudflare. The page keeps the files deployed last, so its data gets older until a later run deploys. If it gets too old, ALR4 (Stale or unreadable published files) fires.

- **Find the cause:**
  - DSH5 › Deployments: the failed deployments, and whether later ones succeed.
  - DSH4 › Runs by outcome: whether the later runs fail too.
  - The events link: the cause, in `exit_code` and `output`.
- **What to do:**
  - If the next run deploys the page, nothing.
  - If the failure repeats, open a task to fix it. The cause may be a rejected Cloudflare token or a change in the deployment tool.
- **How the alert works:**
  - It clears once REC4 (Pipeline events) has a window with no failed deployment.

### ALR4. Stale or unreadable published files

The page's visitors see data older than the page promises, or the page cannot read one of its files.

- **Find the cause:**
  - DSH5 › Published file read and fresh: the file and the probes that fail, and since when.
  - DSH5 › Deployments: whether the page's deployments fail.
  - DSH4 › Runs by outcome: whether the runs fail or have stopped.
  - The check's result in Grafana's Synthetic Monitoring: whether the file is old or cannot be read.
- **What to do:**
  - If the deployments or the runs fail, follow the runbook of their alert: ALR3 (Failed page deployments), ALR1 (Failed rules and batches), ALR7 (Run limits) or ALR8 (Component sends no events). The next run that deploys updates the file.
  - If the runs succeed, open the page in a browser and look at Cloudflare's dashboard. Then open a task to fix the publication.
- **How the alert works:**
  - Three probes, in different places, read each file. The alert fires when the latest result of at least two of them is a failure.
  - A single probe that fails points to its own network, so it does not raise the alert.
  - A file is too old when it exceeds the target of [DQM10](data-quality.md#quality-indicators): the time between two runs plus the time a run may take.
  - It clears once no more than one probe fails for each file.

## Monitoring

### ALR8. Component sends no events

No events from capture or from the pipeline are reaching Grafana. The notification names the component. It may have stopped, or it may be working while only its events are lost.

- **Find the cause:**
  - The events link: the component's last events, and whether they still reach Loki.
  - For capture, its [heartbeat check](observability.md#heartbeat-checks): if it has also warned, capture is storing nothing.
  - For capture, its logs in R2, which hold every event even if Grafana does not receive it.
  - For the pipeline, Modal's console: whether its runs ran and how they ended.
- **What to do:**
  - If the component is down, find the cause in its logs and open a task to fix it.
  - If the events reach Loki, the recording rule is failing: REC1 (Capture events) or REC4 (Pipeline events). Read its error in Grafana's alert rules, and open a task to fix it.
  - If the component works but its events do not reach Loki, the sending is failing. Find why in its logs, such as a rejected credential, and open a task to fix it.
- **How the alert works:**
  - For capture, it fires after 5 min with no data in REC1, which it reads 240 s behind.
  - For the pipeline, it fires after two missed runs, so one late or missed run does not raise it. It is evaluated every 30 min, so it can fire up to 30 min later.
  - The notification gives the shortest silence that raises the alert. The real one can be longer, by up to 30 min for the pipeline.
  - While capture is silent, ALR6 (Error budget burn) is not evaluated, so this alert stands for it.
  - It clears with the first new data in the recording rule.

### ALR12. Watchdog

Grafana has stopped evaluating rules or sending notifications. Until it is fixed, no other alert reaches the owner. This notice comes by email from the heartbeat service, never from Grafana.

- **Find the cause:**
  - Grafana Cloud's status page: whether there is an incident.
  - Grafana's alert rules: whether they are evaluated and ALR12 is firing, as it always should.
  - The watchdog's contact point and notification policy: whether a change removed them.
  - DSH6 › Rule evaluation failures, if Grafana can be opened.
- **What to do:**
  - If Grafana Cloud has an incident, wait for it to end. Meanwhile, look at DSH1 to DSH5 by hand.
  - If a rule, contact point or policy changed, restore it with `bash monitoring/scripts/deploy.sh`.
- **How the alert works:**
  - ALR12 always fires, and each notification is a signal to the [Watchdog check](observability.md#heartbeat-checks). The email is sent when the signals stop.
  - The check clears with the next signal.

### ALR13. Free tier use

Grafana's use has passed 80% of one of the Free tier's limits. The Free tier bills nothing: when a limit is reached, the service it measures stops, such as storing logs or metrics. The notification says which measure raised the alert:

| Measure | Limit |
|---|---|
| Logs written | 50 GB a month |
| Logs queried | 100 times the logs written in the month |
| Metrics queried | 20 billion MQU a month for every 1,000 billable series |
| Synthetic check executions | 100,000 a month |
| Active series | 10,000 |

- **Find the cause:**
  - DSH6 › The month's use of the Free tier: the measure and how far it is.
  - DSH6 › The Free tier's use over time: since when it grows, and how fast.
  - Grafana Cloud's Cost Management and Billing: the use of each product.
  - The Loki Query Fair Usage dashboard, in the GrafanaCloud folder: the logs queried by each rule.
- **What to do:**
  - For the logs queried, look for a recording rule that reads too much, or a query over several days in Explore.
  - For the metrics queried, look for a dashboard with long periods or many visits. The shared link of DSH8 (Showcase) can be paused.
  - For the active series, look for a label with many values in a recording rule.
  - Fix the cause, or open a task to do it. If the use only grows with the project, open a task to review the Free tier.
- **How the alert works:**
  - The limit of the logs queried grows with the logs written. A month that starts with heavy queries stays high until the logs written catch up.
  - It clears when the use drops below 80%, or when the next month starts.

### ALR22. Rule evaluations fail

Some of Grafana's rules have been failing for 30 min. If a recording rule fails, its metric has a gap that is not filled in later, and most of the alerts that read it cannot fire. If an alert rule fails, it cannot detect its problem.

- **Find the cause:**
  - DSH6 › Rule evaluation failures: since when, and how many per second.
  - Grafana's list of alert rules: the rule marked Error, with the query's error in its details. The notification cannot name it, because Grafana counts the failures of all the rules together.
- **What to do:**
  - If a recent deployment broke the rule, open a task to fix it, and deploy the fix with `bash monitoring/scripts/deploy.sh`.
  - If the query reaches a limit of Loki or Grafana Cloud, or something changed on their side, open a task to fix the query.
  - If REC1 (Capture events) or REC4 (Pipeline events) is failing, ALR8 (Component sends no events) fires too. Follow its runbook.
- **How the alert works:**
  - The 30 min are two runs of the pipeline, so a single failed evaluation does not raise it.
  - An alert rule that fails also sends its own notification, named DatasourceError, with that alert's urgency.
  - It clears once the failures stop.
