# Runbook: d016 production rollout

The operation that takes [d016](d016-station-stock-and-dimensions.md) to production, in the order of its Owner steps, from the first deployment to the run's sizing. The decisions behind it live in [d016 › Deployment](d016-station-stock-and-dimensions.md#deployment), [Counts already stored](d016-station-stock-and-dimensions.md#counts-already-stored) and [First load of gold](d016-station-stock-and-dimensions.md#first-load-of-gold); this document holds only what to run, what to check, what to do if it fails, and the result.

Every command runs from the project root. Commands that read `.env` take it with `uv run --env-file ../.env --directory pipeline`, since uv resolves the path from `pipeline/`; the one-day token of the link and the first load of gold is set in the shell only, never in `.env`.

## Order

| Section | d016 step | Production state |
|---|---|---|
| [First deployment](#first-deployment) | Step 14 | Pipeline in service with the dimensions |
| [Rehearsal of the link](#rehearsal-of-the-link) | Step 18 | Unchanged; works on a local copy |
| [Rehearsal of the first load](#rehearsal-of-the-first-load) | Step 35 | Unchanged; works on the linked copy |
| [Pause](#pause) | Step 36 | Scheduled runs stopped; capture goes on |
| [Link of the stored counts](#link) | Step 37 | `station_stock` linked, or restored and the schedule returned |
| [First load of gold](#first-load-of-gold) | Step 39 | Gold loaded; still paused |
| [Second deployment](#second-deployment) | Step 40 | Point of no return: the new code runs and catches up |
| [Acceptance and quality targets](#acceptance-and-quality-targets) | Step 41 | In service |
| [Sizing from production](#sizing-from-production) | Step 42 | In service, sized from measures |

## First deployment

PR A in production: the dimensions load the `station_information` captured since October 2026, with no table in use reading them.

1. Push A's branch, open the PR with `Refs` to the task's issue, and merge it by rebase once its checks pass.
2. Check that the image builds with the dbt packages and a run passes on it, with the one-off app from the updated `main`:

   ```bash
   uv run --directory pipeline --locked --group platform modal run modal_one_off.py
   ```

3. Deploy the pipeline; the script ends with its smoke test:

   ```bash
   bash pipeline/scripts/deploy.sh
   ```

4. Apply the monitoring (ALR1 by event, REC10 and DSH4's backlog by feed):

   ```bash
   bash monitoring/scripts/deploy.sh
   ```

5. Follow the scheduled runs on DSH4 until the Discovery backlog of `station_information` reaches 0 for both systems.

**Check:**

- The first run after the deployment emits `fixed_table_written` for the four fixed tables (`dim_date`, `dim_time_of_day`, `dim_system`, `plus_p_list`), and the next run emits none.
- No `batch_failed` or `fixed_table_failed` since the deployment, and ALR1 has not fired.
- DSH4's `station_information` lines reach 0; the `station_status` ones stay as before.

**If it fails:**

- The one-off run fails: do not deploy; the fault is fixed in a PR and step 2 repeated.
- A batch of `station_information` fails: the run skips that feed and goes on, so the counts keep flowing; the fault is fixed in a PR and deployed, and the backlog drains afterwards. No stored count is touched in this phase.
- A batch of `station_status` fails: follow [ALR1's runbook](../observability.md#alr1-a-runtime-rule-failed-at-level-error-or-a-batch-failed).

**Result:**

- Deployed: 2026-12-19 10:32 UTC.
- Tables of the first `fixed_table_written`: `dim_date`, `dim_time_of_day`, `dim_system`, `plus_p_list`.
- Backlog of `station_information` at 0: AMBici 2026-12-19, Bicing 2026-12-19.

## Rehearsal of the link

PR B on `main`, not deployed (no run calls its code), and the link rehearsed on a copy of the lakehouse on the owner's disk. It also measures the least time the link takes, since production adds the reads and writes over the network.

Everything is kept in one folder outside the repository, `$REHEARSAL`, with one subfolder per use:

| Subfolder | What it holds |
|---|---|
| `base` | The download, which no script touches; the others are copied from it |
| `link` | The link that passes, kept for the [rehearsal of the first load](#rehearsal-of-the-first-load) |
| `failure` | The link with a check made to fail |
| `cut` | The link cut halfway, restored and repeated |

1. Push B's branch, open the PR with `Refs` to the task's issue, and merge it by rebase once its checks pass.
2. Set the pair of the owner's R2 API token `bikesharing-owner-lakehouse-read`, Object Read only on `bikesharing-lakehouse` alone, as the credentials of the rclone remote `r2-prod` (provider Cloudflare) with `rclone config`. The rehearsal does not read it from `.env`: only the [acceptance queries](#acceptance-and-quality-targets) do.
3. Set the folder, an absolute path, in the terminal that runs the rest of the steps:

   ```bash
   export REHEARSAL="$HOME/Documents/projects/bikesharing-tmp/d016-station-stock-test"
   mkdir -p "$REHEARSAL"
   ```

4. Download the prefixes `silver/` and `control/`, right after a scheduled run ends. The scheduled runs go on writing, so the files are listed first and only those are copied, for every table to be at the same moment:

   ```bash
   rclone lsf -R --files-only --include "/silver/**" --include "/control/**" r2-prod:bikesharing-lakehouse > "$REHEARSAL/keys.txt"
   rclone copy -P --files-from "$REHEARSAL/keys.txt" r2-prod:bikesharing-lakehouse "$REHEARSAL/base"
   rclone check --files-from "$REHEARSAL/keys.txt" r2-prod:bikesharing-lakehouse "$REHEARSAL/base"
   ```

   `rclone check` must report 0 differences; otherwise, delete `base` and repeat this step after another run.

5. Link a copy, from the updated `main`, timing it:

   ```bash
   cp -R "$REHEARSAL/base" "$REHEARSAL/link"
   time uv run --directory pipeline python scripts/backfill/link_station_stock.py --local "$REHEARSAL/link"
   ```

6. On another copy, make one check fail:

   ```bash
   cp -R "$REHEARSAL/base" "$REHEARSAL/failure"
   uv run --directory pipeline python scripts/backfill/link_station_stock.py --local "$REHEARSAL/failure" --inject-failure linked
   ```

7. On another copy, cut a link halfway. The script links the counts of one calendar day after another and prints a line for each, `<date>: <n> counts linked`; note the version it prints first, and press Ctrl+C once three or four of those lines have appeared:

   ```bash
   cp -R "$REHEARSAL/base" "$REHEARSAL/cut"
   uv run --directory pipeline python scripts/backfill/link_station_stock.py --local "$REHEARSAL/cut"
   ```

   Then restore it to that version, and link it again to the end:

   ```bash
   uv run --directory pipeline python scripts/backfill/link_station_stock.py --local "$REHEARSAL/cut" --restore <version>
   uv run --directory pipeline python scripts/backfill/link_station_stock.py --local "$REHEARSAL/cut"
   ```

To repeat a step from a fresh copy, delete its subfolder first: `cp -R` into a folder that exists would put the copy inside it.

**Check:**

- Step 5 passes every check, and every count of the copy has its `station_key` and `is_from_archive`.
- Step 6 exits non-zero naming the injected check, and the copy is back at its noted version, without the two columns.
- Step 7's restore leaves the copy at its noted version without the two columns, and the second link passes.

**If it fails:** production is untouched, so nothing is urgent. Keep the script's whole output and the copy that failed, and find the cause on them:

- **`refusing to run`:** nothing was written; the message says what is missing, such as dbt's packages or a wrong folder. Correct it and run the command again.
- **Check `linked`:** look for stations with counts in `station_stock` and no version in `dim_station`, which the script does not name: those gone before the first deployment without ever appearing in `station_information`. How to give them a version is decided in d016 before any code changes.
- **Check `same_rows` or `version_in_force`, `is not back at version`, or a traceback:** a fault of the script or of the data it met. Do not go on to the next steps.

The fault is fixed in a PR to `main` and the rehearsal repeated on a fresh copy; `link` is kept only from a link that passed, since the first load's rehearsal starts from it.

**Result:**

- Date: 2026-12-21.
- Link: 69 days and 75,972,609 counts in 2 min 37 s.
- Checks: passed, 0 rows fail each.
- Injected failure `linked`: exit 1, restored to version 3341.
- Cut and restore: cut after 14 days, restored to version 3341, and the second link passed.

## Rehearsal of the first load

C's branch, with `load_gold.py --local`, on the subfolder `link` of the [link's rehearsal](#rehearsal-of-the-link), with `$REHEARSAL` set as there, in the stages of [d016 › First load of gold](d016-station-stock-and-dimensions.md#first-load-of-gold). Between stages, the gold tables are deleted:

```bash
uv run --directory pipeline python scripts/backfill/load_gold.py --local "$REHEARSAL/link" --delete
```

1. **One day:** load one local day, then check with Claude, over a few stations, each row against the counts it comes from:

   ```bash
   uv run --directory pipeline python scripts/backfill/load_gold.py --local "$REHEARSAL/link" --from <day> --to <day>
   ```

2. **One week:** delete the tables, load seven days, and check with Claude what goes on from one day to the next, such as an episode that crosses midnight:

   ```bash
   uv run --directory pipeline python scripts/backfill/load_gold.py --local "$REHEARSAL/link" --from <first day> --to <seventh day>
   ```

3. **The whole history:** delete the tables, load every day with counts, timing it, and run the automatic queries:

   ```bash
   time uv run --directory pipeline python scripts/backfill/load_gold.py --local "$REHEARSAL/link"
   uv run --directory pipeline python scripts/backfill/load_gold.py --local "$REHEARSAL/link" check
   ```

**Check:** each stage's check passes, and `check` exits 0.

**If it fails:** the fault is fixed in C's branch, the tables deleted, and the stage repeated.

**Result:**

- Date: 2026-12-22.
- One day (2026-10-21): 5 s, passed.
- One week (2026-10-20 to 2026-10-26, with the change of time): 17 s, passed.
- Whole history: 69 days in 2 min 34 s; `check` passed in 24 s.
- Least pause to expect: link 2 min 37 s + load 2 min 34 s, about 5 min, before the network's reads and writes.

## Pause

The scheduled runs stop, so that no run writes `station_stock` while it is linked. The capture goes on; until the second deployment, the published file keeps its last counts, with their capture time.

PR C is not merged until the link passes: its code needs the columns the link adds, and without them it would write counts with no `station_key` and no error.

1. Claude removes the schedule from `pipeline/modal_app.py`, on the branch `t060.8-pause-schedule`, created from `main`.
2. Push, open the PR with `Refs` to the task's issue, and merge it by rebase once its checks pass.
3. Deploy; the smoke test launches one last run:

   ```bash
   bash pipeline/scripts/deploy.sh
   ```

**Check:**

- The deployment ends with `smoke test passed`: a run that fails also writes `run_finished`, so that event alone is not enough.
- No `run_started` arrives at the next scheduled time, and Modal's dashboard shows no new call of `bikesharing-pipeline`.

**If it fails:** do not start the link.

- **The smoke test fails:** the app is already without its schedule, so the pipeline is stopped. Deploy again; if it fails again, return the schedule with steps 2 to 4 of the [contingency](#contingency-of-a-failed-link) and find the cause with the pipeline in service.
- **A run starts after the deployment:** the schedule is still there. Check the deployed tag against `main` and deploy again.

During the pause the heartbeat check, [ALR4](../observability.md#alr4-a-published-file-is-older-than-its-target) and [ALR8](../observability.md#alr8-a-component-sends-no-events-to-grafana) may notify the owner; this is expected.

**Result:**

- Pause started: 2026-12-22 19:17 UTC.
- Deployment: `smoke test passed`.
- Schedule: Modal shows the app without one.

## Link

The counts already stored linked in production, by the owner's machine, with a one-day token (d016 D11, `TH4`).

No file of the repository is edited until the link has passed or the table is restored: with uncommitted changes the script refuses to run, `--restore` included. The results are kept outside the repository and written here back on C's branch.

1. In Cloudflare's dashboard, create the R2 API token `bikesharing-lakehouse-backfill`, Object Read & Write, on `bikesharing-lakehouse` only, expiring after one day. Set its pair in the shell, not in `.env`:

   ```bash
   export BACKFILL_R2_ACCESS_KEY_ID=<access key ID>
   export BACKFILL_R2_SECRET_ACCESS_KEY=<secret access key>
   ```

2. From the updated `main`, with a clean working tree, run the link; note the version of `station_stock` it prints first. `caffeinate -i` keeps the Mac from sleeping while it runs; the lid stays open:

   ```bash
   time caffeinate -i uv run --directory pipeline python scripts/backfill/link_station_stock.py
   ```

**Check:** the script passes every check and exits 0.

**If it fails:**

- **A check fails:** the script has restored `station_stock` to the noted version, the two columns removed, and names the check. Go to the [contingency](#contingency-of-a-failed-link).
- **It is cut halfway** (a lost connection, a traceback): the script never reached its checks, so the table is restored to the version it printed, and the link repeated or the contingency followed:

  ```bash
  uv run --directory pipeline python scripts/backfill/link_station_stock.py --restore <version>
  ```

- **The restore itself fails:** do not deploy anything. Run the same `--restore <version>` again once the connection is back, since restoring twice to one version gives the same table. If it fails again, check the table's state with Claude before any other action; the noted version stays in Delta's history for 7 days ([ADR-0021](../decisions/0021-retention-per-layer.md)).

**Result:**

- Date: 2026-12-22.
- Version: 3453 noted before the link, 3524 after it.
- Link: 70 days (2026-10-14 to 2026-12-22) and 77,246,403 counts in 13 min 43 s, checks included.
- Checks: passed, 0 rows fail each.

### Contingency of a failed link

The pipeline goes back to its state after the first deployment until the link is repeated:

1. Confirm the table is at the noted version, without the two columns (the script's output, or `--restore` again).
2. Claude reverts the Pause's commit on a branch created from `main`; push, open the PR with `Refs` to the task's issue, and merge it by rebase once its checks pass.
3. Deploy:

   ```bash
   bash pipeline/scripts/deploy.sh
   ```

4. Check that the scheduled runs start again and drain the captures of the pause on DSH4.
5. Revoke the one-day token in Cloudflare's dashboard.

The cause is fixed in a PR, the link rehearsed again on a fresh copy, and the operation repeated from the [Pause](#pause).

## First load of gold

PR C on `main`, not deployed, and the four gold tables loaded from its code, still in the pause.

1. Claude restores the schedule on C's branch, rebased on `origin/main`. Push it, open the PR with `Refs` to the task's issue, and merge it by rebase once its checks pass. Do not deploy.
2. With the one-day token in the shell, or a new one like it if it has expired, load every day with counts from the updated `main`, timing it:

   ```bash
   time uv run --directory pipeline python scripts/backfill/load_gold.py
   ```

3. Run the automatic queries:

   ```bash
   uv run --directory pipeline python scripts/backfill/load_gold.py check
   ```

**Check:** every automatic query passes, and `check` exits 0.

**If it fails:** the gold tables are new and `station_stock` is only read, so nothing in use is at risk:

- **It is cut halfway** (a lost connection, an expired token): nothing is deleted, since a day loaded twice gives the same rows. If the token has expired, create another as [the link's step 1](#link) does, and set its pair in the shell. Then go on from the last day the script printed:

  ```bash
  uv run --directory pipeline python scripts/backfill/load_gold.py --from <last day printed>
  ```

- **A day fails to build, or `check` fails:** the fault is fixed in a PR and merged; then, from the updated `main`, the tables are emptied and step 2 repeated:

  ```bash
  uv run --directory pipeline python scripts/backfill/load_gold.py --delete
  ```

Do not go on to the second deployment until `check` passes.

**Result:**

- Date: 2026-12-22.
- Load: 70 days in 31 min 41 s.
- Rows: `latest_station_count` 789, `fct_system_capture` 198,366, `fct_daily_fleet` 138, `fct_episode` 481,587.
- Queries: passed, 0 rows fail each, in 2 min 35 s.

## Second deployment

The point of no return: from here on `station_stock` is not restored and the code is not rolled back; a fault is corrected forward ([Corrections after the second deployment](#corrections-after-the-second-deployment)). Done only once every check of the link and of the first load has passed.

1. Deploy C, which returns the schedule:

   ```bash
   bash pipeline/scripts/deploy.sh
   ```

2. Apply the monitoring (ALR21's threshold, ALR1 on `gold_day_failed`):

   ```bash
   bash monitoring/scripts/deploy.sh
   ```

3. Revoke the one-day token in Cloudflare's dashboard, and the second one if the first load created it.
4. Follow the runs on DSH4 until the discovery backlog is drained.
5. Check [ALR19](../observability.md#alr19-the-pipelines-runs-grow-slower) and [ALR20](../observability.md#alr20-the-pipelines-runs-read-more-from-r2); if either fires because each run now does more work, its baseline is set again in [Sizing from production](#sizing-from-production).

**Check:**

- The runs succeed (`run_finished`, no `batch_failed`).
- The published file holds the new fields and `stations_absent_from_latest_capture`.
- No one-day token is listed in R2's API tokens.

**If it fails:** see the next section.

**Result:**

- Deployed: 2026-12-22 21:46 UTC, smoke test passed.
- First two runs: no failure, backlog drained in the first.
- First daily update: 2026-12-23 04:01 UTC, no failure.
- ALR19 and ALR20: both fired, since each run does more work.
- One-day token: the only one, revoked 2026-12-22.

### Corrections after the second deployment

| Fault | Correction |
|---|---|
| A gold table is wrong | Its calculation is fixed in a PR and deployed, and the table loaded again as [below](#reload-of-a-gold-table); the counts are not touched |
| The pipeline does not start, or every run fails | Another PR fixes it and is deployed; the capture goes on, so the pipeline catches up afterwards |
| Some counts have a wrong link | A PR corrects only their `station_key`, the one column DQR2 lets change |
| Runs are cut for memory, or near their time limit | A PR raises the memory request or limit, or the CPU; a batch cut stays pending and is processed again with the same result |

### Reload of a gold table

With the fix deployed and the pipeline in service, outside 00:00 to 06:00 local time: until the runs do the daily update, from 05:00 to 06:00, `check` reports the day before as missing.

1. Create a one-day token as [the link's step 1](#link) does, since the earlier one is revoked, and set its pair in the shell.
2. From the updated `main`, empty the table and load it again. `fct_daily_fleet` is computed from `fct_system_capture`, so a reload of the second names both, separated by a space:

   ```bash
   uv run --directory pipeline python scripts/backfill/load_gold.py --tables <table> --delete
   uv run --directory pipeline python scripts/backfill/load_gold.py --tables <table>
   uv run --directory pipeline python scripts/backfill/load_gold.py check
   ```

3. Revoke the token in Cloudflare's dashboard.

While `latest_station_count` is reloaded, the published file may lack the absent stations.

**If it fails:**

- **The load is cut halfway:** go on from the last day it printed, with the same tables, or repeat the load if it printed none. If the token has expired, create another first:

  ```bash
  uv run --directory pipeline python scripts/backfill/load_gold.py --tables <table> --from <last day printed>
  ```

- **The load or `check` fails on the current day alone:** a scheduled run may have been writing that day at the same time. Once that run ends, go on with the load as above, or repeat `check`.

## Acceptance and quality targets

The two checks of [d016 › Done when](d016-station-stock-and-dimensions.md#14-done-when) on production data, with the read-only token of the [link's rehearsal](#rehearsal-of-the-link). Before the first run, set its pair in `.env`, copied from rclone's configuration, as `LAKEHOUSE_READ_R2_ACCESS_KEY_ID` and `LAKEHOUSE_READ_R2_SECRET_ACCESS_KEY`.

1. Answer Q1, Q2, Q3 and Q5 for the last whole local month:

   ```bash
   uv run --env-file ../.env --directory pipeline python scripts/run_question_acceptance.py
   ```

2. Answer them for each whole local month since October 2026:

   ```bash
   uv run --env-file ../.env --directory pipeline python scripts/run_question_acceptance.py --month <YYYY-MM>
   ```

3. Claude compares each month's DQM5, DQM7, DQM8 and DQM9 with its target in [data-quality](../data-quality.md) and updates the targets that change. October's DQM7 is not compared, since bronze holds October from the 14th on.

**Check:** every run exits 0, with rows for every query.

**If it fails:** a query with no rows is investigated with Claude on that month's tables before any target is changed.

**Result:** on 2026-12-23, both runs exited 0, with rows for every query.

| Measure | October 2026 | November 2026 | Target |
|---|---|---|---|
| DQM5, Bicing | 14 | 26, missed | 15, kept |
| DQM7, AMBici | 55.8%, not compared | 99.75% | 99.5%, kept |
| DQM7, Bicing | 55.8%, not compared | 98.30% | 97%, kept |
| DQM8, AMBici | 65 s | 64 s | Raised from 64 s to 65 s |
| DQM9, AMBici | 1.88% | 2.24% | 3%, kept |
| DQM9, Bicing | 3.95% | 2.49% | 4%, kept |

## Sizing from production

The run's CPU and memory set from what production measures ([d016 › Deployment](d016-station-stock-and-dimensions.md#deployment), **#6**).

1. From the end of the catch-up after the pause, for at least one whole day that includes a daily update and until they look consistent, read the runs' peak memory, `peak_memory_mb` of `run_finished` in Grafana, and their CPU in Modal's container metrics of `bikesharing-pipeline`. Leave out the catch-up's runs.
2. Over some days of that same window, read the new baselines of ALR19 and ALR20 as the Re-baseline of [their](../observability.md#alr19-the-pipelines-runs-grow-slower) [runbooks](../observability.md#alr20-the-pipelines-runs-read-more-from-r2) says: the runs' p50 and p90 of their time, and the lakehouse's Class A and Class B operations per run.
3. Claude sets, in a PR from `main`, the memory request to that peak plus 50%, rounded up to 256 MiB, the CPU request to the runs' usual use, 1 core, ALR21's threshold at 80% of the new request, ALR20's at twice their new baselines and ALR19's at 1.2 times its own; the limit stays at 8192 MiB.
4. The PR ships with the task's last one; once merged, deploy both components:

   ```bash
   bash pipeline/scripts/deploy.sh
   bash monitoring/scripts/deploy.sh
   ```

**Check:**

- The runs after the deployment succeed and their peak stays below ALR21's threshold.
- At least 24 h after the deployment, the runs' p90 on DSH4 › Run time is below 108 s and ALR19 has cleared. Its baseline was measured with a request of 2 cores, and a run with 1 core may be slower.

**If it fails:**

- A run cut for memory is processed again by the next one; a PR raises the request back towards the generous values.
- If the p90 stays above 108 s with no catch-up and no more work per run, 1 core is the new baseline: ALR19's threshold is set again as the Re-baseline of [its runbook](../observability.md#alr19-the-pipelines-runs-grow-slower) says.

**Result:**

- Window: from the end of the catch-up, on 2026-12-22 at about 23:00 local time, to 2026-12-24 at about 10:00.
- Peaks: memory 2.25 GB (about 2146 MiB) in the daily update, on both days, and 1.5 GB in the other runs; CPU about 3 cores in the daily update and 2.2 in another run, for a few seconds, with about 1 core while they compute.
- Requests set: memory 3328 MiB, CPU 1 core.
- New thresholds: ALR19 108 s, ALR20 160 Class A and 1,540 Class B operations per run, ALR21 2,792 MB.
