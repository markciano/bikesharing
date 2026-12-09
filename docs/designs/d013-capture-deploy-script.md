<!--
Design doc template. A design doc is the working document of one task: Spec (what and why), Plan (how), Steps (implementation), Close (what was delivered).
It is detailed enough that Code can implement it without making design decisions.
Sections marked Optional are kept only when they apply.
Kind: a build task builds code or configuration and has every block. A document-only task delivers documents only, written during the Spec and the Plan, and has no Steps block. A parent is a document-only task with children (`TNNN.M`): it holds what its children share, and its Children section.
-->

# Design: Capture deploy script

- **Task:** T065
- **Kind:** build
- **ADRs:** [ADR-0044](../decisions/0044-deployments-tagged-with-their-commit.md)
- **New ADRs from this doc:** none

## Status

<!-- State: Draft 📝 · Ready for implementation 🎬 · In progress 🔄 · Complete ✅. A document-only task goes from Draft to Complete.
Phase: the blocks and reviews completed. A document-only task shows only Spec · Plan · Plan review.
Current: where work resumes (the step being implemented, or the block and section of the design; — when complete), plus only what the next session cannot derive from the document, such as an instruction from the owner. Nothing it can re-derive: options, recommendations, files to read, later sections. A document-only task names the section. -->

- State: In progress 🔄
- Phase: [x] Spec · [x] Plan · [x] Plan review · [x] Steps · [x] Steps review
- Current: Review.

## 1. Spec — what and why

<!-- What the result does seen from outside, not how it is built. The test: if whoever uses the result would notice a change, it belongs here; if not, it belongs to the Plan. External systems and their data (feeds, fields) may be named. -->

### 1.1 Context

<!-- 2–4 sentences for a reader with no prior context: the problem or need and why it matters now; who or what uses the result; where things stand today, including any design or spike this builds on. No solution here: it starts in Decided at framing. For a correction: current vs expected behaviour and how to reproduce it. -->

Capture is deployed by hand with `npx wrangler deploy` from a local copy, so nothing ties a deployment to its commit or keeps uncommitted code out of production. [ADR-0044](../decisions/0044-deployments-tagged-with-their-commit.md) requires every component to deploy through a script of its own that tags each deployment with its commit; the pipeline already has one (T060.1), capture does not.

Capture's passes run from whichever Cloudflare location takes each cron invocation, spread worldwide and mostly outside the EU, while AMBici and Bicing serve from Barcelona. Passes from some of those locations, such as Hong Kong (HKG), named in the headers of `fetch_retried` events, are suspected to cause Bicing's 403s ([s014](../spikes/s014-bicing-403.md), T059), and distant locations add latency to every fetch. The task set out to give capture its deploy script and to move its execution to an EU location; D2 records why the location stays as it is.

### 1.2 Decided at framing

<!-- Optional. One heading per decision about what the result does. In this order, so the reader finds what matters first:
1. The decision and why, in one short paragraph. A decision with several parts (rules, cases, steps) follows it with them as a list, or a numbered list for steps in order, each with its reason.
2. What would change it, and what would not, each with the action to take. Only when a later event could reopen it.
3. The options rejected that a later reader could propose again, each with why it lost: it meets the requirements and the ADRs in force, and lost on a trade-off this project weighed. An option that breaks an ADR or a requirement, only varies a parameter of the chosen one, or merely shapes the choice is left out; with none such, this item is omitted.
4. The artefact that fixes it, in whatever form the decision needs (e.g. a mapping table, a page map, a weighted matrix). An artefact that does not fit here or must outlive the design goes in its own file: the Plan decides where it lives and its format, File layout lists it, and this decision links to it.

A security decision lists its threats in this table, with IDs `TH1`, `TH2`… per document:

| # | Threat (STRIDE) | Impact | Control | Requirement |
|---|---|---|---|---|
| `TH1` | | | | |
-->

#### D1. Deploy script verified by the first pass

Capture deploys only through its own script, which takes no arguments and asks for nothing, so the owner's machine and CI (T066) run it the same way. It applies [ADR-0044](../decisions/0044-deployments-tagged-with-their-commit.md) as the pipeline's script does, then checks the deployment on production itself. Capture has no URL and runs only on its cron, so unlike the pipeline's script it cannot start a run: it waits for the first pass of the new version.

1. It refuses to deploy unless the working tree is clean, untracked files included, its commit is the latest of `main`, and what it needs to deploy and check is set in the environment: the deployment token, the read-only bronze credential and the account's ID. It also refuses unless capture's active deployment is a single version serving all traffic, which it can roll back to. A guard it cannot evaluate, because a read of GitHub or Cloudflare fails or a tool it needs is missing, counts as failed: a guard that passed on stale or missing data would let through what it exists to stop. Only reviewed code that passed CI reaches production, and no deployment goes out that the script cannot then check or undo. **#1** **#2**
2. It deploys with the commit's SHA as the deployment's tag, so the platform's history names the commit.
3. It waits for the first pass run by the deployed version and runs on it the smoke test of [d004 › Deployment](d004-bronze-data-capture.md#deployment): each dynamic feed the pass's log records as captured has a new object under `raw/` that passes `gunzip -t`, and the pass's log records `recompressed: false` for each of those feeds and the deployed version in `version`. It ends with success only if every check passes, and otherwise names the check that failed. It waits for that pass at most over two cron invocations, since the deployment may land in the minute of the first one; with no pass of the new version by then, it fails, since a deployment that runs no pass is as broken as one whose passes fail. A deployment that loads but cannot run a pass is thus caught when it happens, with or without someone watching. A dynamic feed the log does not record as captured, because its fetch failed or its source fetched none, does not fail the deployment: the source is outside it, and one captured feed already covers what only production shows. The script then ends with success and a warning naming the feeds left unchecked, which the owner may check on a later pass. If the log records no feed as captured, the smoke test fails: nothing was checked, and a version whose fetches all fail looks the same as every source being down, which is far less likely. **DI1**
4. If the smoke test fails, or cannot read bronze because a read fails or exceeds its timeout, it rolls capture back to the version that was active before the deployment and ends with failure, saying it rolled back only once that version serves all traffic again. If the rollback fails or leaves anything else active, it says capture still runs the deployed version and how to roll back by hand, so the owner never reads a rollback that did not happen. A deployment that cannot be checked is treated as broken: rolling back a sound version loses no data, since both capture, while leaving a broken one running does. The fix then reaches production through a PR like any other. Capture's feeds are real-time, so every minute a broken version runs loses data that cannot be captured again, unlike the pipeline, whose missed runs are caught up later ([ADR-0045](../decisions/0045-catch-up-in-bounded-batches.md)). From the script's second deployment on, the previous version was deployed by the script too, so its tag still names its commit. It rolls back only while the active deployment is still the deployed version alone: if another deployment has changed it in the meantime, it leaves that in place, names its versions and ends with failure, so one deployment never undoes another. If it cannot read the active deployment, it does not roll back either: it ends with failure, saying it could not check and how to roll back by hand. **#3** **DI2**

The check reads the pass's objects in the bronze bucket with a read-only credential of its own, since the deployment token reaches Workers only. **refines [d004 › Deployment](d004-bronze-data-capture.md#deployment)**

Rejected:

- **Deploy and tag only, the smoke test staying manual.** No new credential, but a CI deployment would end green with a broken pass, found only when monitoring alerts.
- **Check a failed feed again on the next pass, within the same wait.** It checks more, but two failed fetches in a row from a source, such as Bicing's 403s, would fail a sound deployment.
- **Fix forward on a failed smoke test, as the pipeline's script does.** Simpler and consistent with the pipeline, but capture would lose data for as long as the owner takes to react, and longer when the fix goes through a PR and its CI.

#### D2. Capture's execution location stays unchanged

This task does not change where capture runs. Cloudflare runs cron invocations on underutilized machines in any location ([Cron Triggers](https://developers.cloudflare.com/workers/configuration/cron-triggers/)), and Workers placement applies only to fetch handlers ([Placement](https://developers.cloudflare.com/workers/configuration/placement/)), which capture does not have. A test on production confirmed it: with placement set to the AWS region `eu-south-2` for 30 minutes, passes kept running from the same spread of locations as on the two days before (Miami, Amsterdam, San Jose, Frankfurt, Seoul, Osaka, Singapore), two of them in the EU.

What would change it: a Cloudflare control that places scheduled invocations, or the owner accepting the Durable Object below; either reopens the move in its own task.

Rejected:

- **Run the pass in a Durable Object created in the `eu` jurisdiction.** The only documented guarantee of EU execution ([Data location](https://developers.cloudflare.com/durable-objects/reference/data-location/)): the cron would only call the object, which runs the unchanged pass. It lost on what it adds to capture: a new part with its own failure mode, duration billing that must stay within the Free plan's daily limit (past it, passes fail until 00:00 UTC), a CPU limit on the Free plan the documentation leaves unclear, and close follow-up after going live.

#### D3. A deployment changes only the code version

Deploying through the script changes which code runs and nothing else, as a release under Twelve-Factor's build, release, run does:

- **Capture's output is unchanged:** bronze keys, the pass log objects, the log events and their copy to Grafana Cloud keep their form; `version` stays Cloudflare's version ID, and the commit's SHA lives in the platform's deployment history, not in the data. Its readers, the pipeline and monitoring, need no change.
- **No pass is lost to a deployment:** a pass in progress ends on the version it started with and the next starts on the new one, so the one-minute cadence holds.
- **The Worker's configuration is kept:** its secrets are not touched, and every other setting still comes from `wrangler.jsonc`, so a deployment cannot drop the heartbeat or the copy to Grafana Cloud.
- **The smoke test only reads:** it writes nothing to bronze or anywhere else in production, so checking a deployment cannot alter the data it checks.
- **A refused deployment leaves production as it was:** every guard runs before anything is deployed.

#### D4. Deployment security

The script's two credentials are the only way into production it adds, and its guards are what keep unreviewed code out of it. Each credential reaches only the product the script needs it for, Workers or the bronze bucket, so a leaked one reaches no further, and the guards check against GitHub, not against the local copy, which may be out of date.

| # | Threat (STRIDE) | Impact | Control | Requirement |
|---|---|---|---|---|
| `TH1` | Tampering: the guard compares the commit with an out-of-date local copy of `main` and lets an older commit through | Production goes back to older code without anyone noticing, undoing fixes | The commit is compared with `main` as it stands on GitHub when the script runs; if GitHub cannot be read, the script refuses | R3, R23 |
| `TH2` | Elevation of privilege: a leaked deployment token reaches beyond Workers (R2, DNS, other products) | An attacker changes or deletes other parts of the account | The deployment token holds only the Workers Editor role on the project account's Workers: it reaches every Worker of the account, as [ADR-0038](../decisions/0038-account-wide-workers-editor-deploy-token.md) accepts, and no R2 bucket, DNS zone or other product | R18 |
| `TH3` | Elevation of privilege: a leaked bronze credential can write or reach other buckets | An attacker alters or deletes bronze, which cannot be captured again | The bronze credential reads objects of the bronze bucket only | R19 |
| `TH4` | Information disclosure: the script prints a credential in its output, which in CI is a public log | A credential is exposed to anyone who reads the log | The script never prints a credential's value, not even on failure | R20 |
| `TH5` | Repudiation: no record ties a production version to its commit | A faulty deployment cannot be traced to the change that caused it | Each deployment is tagged with its commit's SHA (D1) | R6 |

### 1.3 Requirements

<!-- Optional. The acceptance criteria, cited by number in the Test plan and the steps. They translate Decided at framing and cite the decision they come from; nothing is decided here.
One behaviour per requirement, verifiable, with a measurable threshold where one applies. Written in EARS:
- Ubiquitous: The <system> shall <response>.
- Event: When <trigger>, the <system> shall <response>.
- State: While <state>, the <system> shall <response>.
- Unwanted: If <condition>, then the <system> shall <response>.
- Optional: Where <feature is included>, the <system> shall <response>.
Only requirements specific to this task; project-wide rules (CLAUDE.md, ADRs) are not repeated. -->

- **R1** The deploy script shall run with no arguments and without asking for input. (D1)
- **R2** If the working tree has uncommitted changes or untracked files, then the deploy script shall refuse to deploy. (D1)
- **R3** If the checked-out commit is not the latest commit of `main` on GitHub when the script runs, then the deploy script shall refuse to deploy. (D1, D4)
- **R4** If the deployment token, the bronze read credential or the account's ID is unset or empty in the environment, then the deploy script shall refuse to deploy. (D1, #1)
- **R5** When the deploy script refuses to deploy, it shall name the guard that failed and end with failure before deploying anything. (D1, D3)
- **R6** When every guard passes, the deploy script shall deploy capture with the commit's full SHA as the deployment's tag. (D1, D4)
- **R7** When the deployment is done, the deploy script shall wait for the first pass run by the deployed version, for at most two cron invocations. (D1)
- **R8** When the first pass of the deployed version has run, the deploy script shall check that each dynamic feed the pass's log records as captured has a new object under `raw/` that passes `gunzip -t`. (D1)
- **R9** When the first pass of the deployed version has run, the deploy script shall check that the pass's log records `recompressed: false` for each dynamic feed it records as captured and, in `version`, the ID of the version the deployment created. (D1, DI1)
- **R10** If the checked pass's log does not record a dynamic feed as captured, then the deploy script shall leave that feed out of R8 and, when every other check passes, end with success and a warning naming the feeds left unchecked. (D1)
- **R11** If no pass of the deployed version runs within the wait of R7, or the checked pass's log records no dynamic feed as captured, or a check of R8 or R9 fails, or a read of bronze fails or exceeds its timeout, then the deploy script shall treat the smoke test as failed and name the check that failed. (D1)
- **R12** When the smoke test fails while the active deployment is the deployed version alone, the deploy script shall roll capture back to the version active before the deployment and, once the active deployment is that version at 100% of traffic, say it rolled back and end with failure. (D1)
- **R13** If the smoke test fails and the active deployment is not the deployed version alone, then the deploy script shall leave the active deployment in place, name its versions, and end with failure. (D1)
- **R14** The deploy script shall not change the Worker's secrets, and shall take every other Worker setting from `wrangler.jsonc`. (D3)
- **R15** The deploy script shall not write to the bronze bucket or to any other production resource, except to deploy and to roll back. (D3)
- **R16** The deploy script shall leave capture's output unchanged: bronze keys, pass log objects, log events and their copy to Grafana Cloud keep their form, and `version` stays Cloudflare's version ID. (D3)
- **R17** While a pass is in progress during a deployment, capture shall finish it on the version it started with, and start the next pass on the new version. (D3)
- **R18** The deployment token shall grant only the Workers Editor role on the Workers of the project's account, and no access to R2, DNS or any other Cloudflare product. (D4)
- **R19** The bronze read credential shall grant only reading objects of the bronze bucket. (D4)
- **R20** The deploy script shall not print the value of any credential, on success or on failure. (D4)
- **R21** If capture's active deployment is not a single version at 100% of traffic, then the deploy script shall refuse to deploy and name the active versions with their percentages. (D1, #2)
- **R22** If the rollback fails, or does not leave the version active before the deployment at 100% of traffic, then the deploy script shall say capture still runs the deployed version, print that previous version's ID and the command that rolls back to it by hand, and end with failure. (D1)
- **R23** If the deploy script cannot evaluate a guard, because a read of GitHub or Cloudflare fails or a tool it needs is missing, then it shall refuse to deploy as R5 sets, naming that guard. (D1, D4)
- **R24** When every check of R8 and R9 passes and the pass's log records every dynamic feed as captured, the deploy script shall end with success and print no warning. (D1)
- **R25** If the smoke test fails and the deploy script cannot read the active deployment, then it shall not roll back, say it could not check which version is active, print the ID of the version active before the deployment and the command that rolls back to it by hand, and end with failure. (D1, #3)
- **R26** If `wrangler deploy` fails, its output holds no version ID, or the deploy script is interrupted after the deployment starts and before the smoke test ends, then the deploy script shall print the ID of the version active before the deployment and the command that rolls back to it by hand, and end with failure. (D1, DI2)

### 1.4 Done when

<!-- Optional. Only what closes this task and Requirements cannot express: operational actions, checks on real data, understanding. The general closing rule is checked in `.claude/skills/implement/review.md`. -->

- Capture is deployed to production through the script from the merged `main`, the script ends with success, and the deployment shows in Cloudflare's deployment history tagged with its commit's SHA.
- Issue #61 no longer includes moving capture to an EU location (D2).

## 2. Plan — how

<!-- 2-3 sentences -->

### 2.1 Approach

<!-- Detailed plan organized by #### blocks.
Block `3. Steps` is written using this plan. In a document-only task, Approach lists the main and supporting deliverables instead, each already written.
A block may end with `Options considered`, with pros and cons, only for a decision asked of the owner, and listing only the alternatives that Decided at framing's item 3 keeps; a decision with none such has no Options considered.
-->

#### Structure

Capture's deployment is two scripts, as the pipeline's ([`deploy.sh`](../../pipeline/scripts/deploy.sh) and [`smoke_test.py`](../../pipeline/scripts/smoke_test.py)):

- `capture/scripts/deploy.sh`, in bash, orchestrates: it runs the guards, deploys, waits for the first pass of the new version, calls the smoke test and rolls back when it fails.
- `capture/scripts/smoke-test.js`, the smoke test, checks one pass of a given version in bronze and reports the result; it deploys and rolls back nothing, so it also runs on its own against any pass.

#### Smoke test

The smoke test is JavaScript, capture's language, and runs with the Node version capture pins in `.nvmrc`. It reads bronze through R2's S3-compatible API with the read-only credential, signing each request with `aws4fetch`, a devDependency locked in `capture/package-lock.json`; the Worker does not import it, so it is not deployed.

It needs only a few reads, so its S3 client stays minimal:

- **Listing:** ListObjectsV2 under `logs/date=<day>/` with `start-after` set to the key of a pass started at the deployment's time, so each listing returns only the few logs written after it, with no pagination ([Finding the pass](#finding-the-pass)); R2 returns exactly the keys after it ([d008 › Runtime and dependencies](d008-pipeline-platform-and-walking-skeleton.md#runtime-and-dependencies)). The keys are taken from the response's `<Key>` elements; bronze keys hold no character that XML escapes ([`bronze-keys.json`](../../contracts/bronze-keys.json)).
- **Reading:** a GET per object: the pass's log, and each feed's object under `raw/`, whose key is built from the pass's `run_id` by `rawKey` from `capture/src/storage.js`, the function capture writes it with. The gzip check, equivalent to `gunzip -t`, decompresses the body with `node:zlib`.

Options considered:

- **`@aws-sdk/client-s3`.** The provider's official SDK parses listings and pages through them, with no S3 code of the project's own; but it adds dozens of transitive packages to every `npm ci` of capture, each CI run of a capture PR included, and their updates to review, for a script that runs only when deploying.

#### Credentials

The script reads two credentials from the environment, each declared in `.env.example` with what it reaches:

| Credential | Variables | Token and scope |
|---|---|---|
| Deployment token | `CLOUDFLARE_API_TOKEN`, already used to deploy by hand | `bikesharing-capture-deploy`: account-owned, Workers Editor role on the account's Workers, one-year expiry ([ADR-0038](../decisions/0038-account-wide-workers-editor-deploy-token.md)). Cloudflare documents Editor as enough to deploy and roll back, a Worker with an R2 binding included, with no access to any bucket; its reading of deployments and versions is demonstrated on the first deployment |
| Bronze read credential | `CAPTURE_SMOKE_R2_ACCESS_KEY_ID`, `CAPTURE_SMOKE_R2_SECRET_ACCESS_KEY`: the access key pair of R2's S3 API | `bikesharing-capture-smoke-test` (named per [ADR-0035](../decisions/0035-cloud-resource-naming.md)): account-owned R2 token, Object Read only, scoped to `bikesharing-bronze`, so it lists and reads that bucket's objects and nothing else |

The bronze read credential is new, not the owner's `bikesharing-owner-bronze-read`: each component holds its own token with only the access it needs ([ADR-0023](../decisions/0023-storage-security-baseline.md)), and the one CI will hold (T066) is revoked without touching the owner's local reads.

Both also need the account's ID, which is not secret: wrangler reads it from `CLOUDFLARE_ACCOUNT_ID`, its documented variable, and the smoke test builds the R2 endpoint from it (`https://<account_id>.r2.cloudflarestorage.com`). Monitoring already reads the same ID from `TF_VAR_cloudflare_account_id`, which Terraform requires by name; in `.env` and `.env.example` it becomes `TF_VAR_cloudflare_account_id=${CLOUDFLARE_ACCOUNT_ID}`, declared after it, so the value is written once and bash expands it when monitoring's scripts source `.env`. **#1**

#### Guards

The script first moves to the project root, found with `git rev-parse --show-toplevel` from its own folder, so it runs the same from any working directory. It reads its configuration from the environment (Twelve-Factor, Config). When `.env` exists at the project root, it loads it first, as monitoring's scripts do; unlike them, a missing `.env` does not stop it, since in CI (T066) the variables come from the runner's secrets. It never turns on command tracing (bash's `xtrace`), which would print the credentials loaded. It reads its standard input from `/dev/null`, so no command it runs can wait for an answer and the owner's machine behaves as CI does (R1).

It then runs the guards in this order, as the pipeline's [`deploy.sh`](../../pipeline/scripts/deploy.sh) does, before anything is deployed:

1. `git fetch --quiet origin main`, so the next comparison is against `main` as it stands on GitHub.
2. The working tree is clean: `git status --porcelain --untracked-files=all` is empty. Uncommitted changes and untracked files are refused separately, each listing its files.
3. `HEAD` is `FETCH_HEAD`, the tip just fetched. The `origin/main` ref is not used: in a clone whose fetch refspec does not cover `main`, such as a single-branch checkout, it would be stale.
4. `CLOUDFLARE_API_TOKEN`, `CAPTURE_SMOKE_R2_ACCESS_KEY_ID`, `CAPTURE_SMOKE_R2_SECRET_ACCESS_KEY` and `CLOUDFLARE_ACCOUNT_ID` are set and not empty. A missing one is named by its variable, never by its value.
5. Capture's active deployment is a single version at 100% of traffic, as [Active version](#active-version) reads it. It runs after `npm ci` (see [Deployment](#deployment)), since it needs wrangler.

Before the guards, the script checks that `jq` is installed, as monitoring's scripts do; it parses wrangler's JSON output.

A guard that cannot be evaluated refuses (fail closed, R23):

- **Guard 1:** a `git fetch` that exits non-zero refuses; guard 3 never compares with a `FETCH_HEAD` left by an earlier fetch.
- **`jq`:** a missing `jq` refuses before guard 1.
- **Guard 5:** a `deployments status` that exits non-zero, or whose output `jq` cannot parse into at least one version ID with its percentage, refuses.

Each refusal prints `error: refusing to deploy:` followed by the guard that failed, to standard error, and exits with status 1.

#### Deployment

Once guards 1 to 4 pass, the script installs capture's locked dependencies with `npm ci --prefix capture`, as the pipeline's script runs only its locked versions through `uv run --locked`. It then runs guard 5 and deploys. Every wrangler command, `deployments status` and `rollback` included, runs from `capture/`: wrangler takes the Worker's name from `wrangler.jsonc` in the working directory, and without it each command fails. It deploys with:

```bash
npx --no wrangler deploy --tag "$sha" --message "capture/scripts/deploy.sh"
```

- `$sha` is the full SHA of the commit ([ADR-0044](../decisions/0044-deployments-tagged-with-their-commit.md)); `--no` keeps npx from fetching any version other than the installed one.
- No other flag is passed: every setting comes from `wrangler.jsonc`, and `wrangler deploy` leaves the Worker's secrets as they are.
- Cloudflare stores the tag and the message on the version the deployment creates, as its `workers/tag` and `workers/message` annotations. The deployment points to that version, so its history shows the tag, and `wrangler versions list --json` returns it.
- A failed `wrangler deploy` may still have activated the new version, since wrangler can fail after it, such as while updating the cron triggers; so may a run whose output file holds no version ID. In both cases, and when the script is interrupted (SIGINT or SIGTERM) after the deployment starts and before the smoke test ends, it prints `$previous` and the command of [Rollback](#rollback) to run by hand, and ends with failure. **DI2**

#### Active version

The script reads capture's active deployment with `npx --no wrangler deployments status --json`, which prints the deployment as Cloudflare's API returns it, its versions as `versions: [{ "version_id": …, "percentage": … }]`, and parses it with `jq` (wrangler 4.158.0, `wrangler-dist/cli.js`, the `deployments status` handler):

- **Before deploying**, as guard 5: the active deployment must be a single version at 100%; otherwise the script refuses, naming each version and its percentage. That version's ID is kept as the previous version, the rollback's target. **#2**
- **The deployed version's ID** comes from the deployment itself: `wrangler deploy` runs with `WRANGLER_OUTPUT_FILE_PATH` set to a temporary file, removed when the script exits, where wrangler writes its output as JSON lines; the ID is the `version_id` of the entry whose `type` is `deploy` (wrangler 4.158.0, `wrangler-dist/cli.js`, its `deploy` function). That entry's `worker_tag` is the Worker's internal ID, not the commit's tag. The human-readable output is not parsed, since its form is not a stable interface.
- **Before rolling back:** the script reads the active deployment again and rolls back only if it is still the deployed version alone; otherwise it leaves it in place and names it. If that read exits non-zero, or `jq` cannot parse it into at least one version ID with its percentage, it does not roll back: it says it could not check which version is active and prints `$previous` and the command of [Rollback](#rollback) to run by hand. **#3**

#### Finding the pass

Capture cannot be made to run a pass, so the smoke test waits for one. A pass writes its log at its end, in a `finally` block, under `logs/date=<YYYY-MM-DD>/<run_id>.jsonl`, where `run_id` is the pass's start to the second ([d004 › Pass logs](d004-bronze-data-capture.md#pass-logs)). A log found is therefore a pass finished, and its `run_id` gives the keys of everything the pass wrote.

- **Start:** `T0` is the UTC time taken just before `wrangler deploy` runs; no pass started earlier can run the new version. Listings start after the key of a pass started one second before `T0`, so a pass started in `T0`'s own second is included.
- **Polling:** every 10 s, the script lists the logs written after that key, under the day of `T0` and, if the wait crosses midnight UTC, the next day too. It reads each new log once, in key order, and the first whose `version` is the deployed version's ID is the pass checked. Logs of passes the previous version ran after `T0` are skipped.
- **Raw objects:** a dynamic feed is checked when the pass's log holds a `feed_captured` event for it; its object is read directly at `rawKey(system, feed, run_id)`. Any other feed is left out, as D1 sets: its fetch failed, or its source had no valid index and fetched none ([d004 › D8](d004-bronze-data-capture.md#d8-capture-failure-behaviour)).
- **Deadline:** the second cron minute after `T1`, the time `wrangler deploy` returns, plus 90 s. The new version may still be reaching Cloudflare's network during the first cron invocation, which may then run the previous version, so the second is the first certain to run the new one. Its log is written when it ends: its fetches run in parallel within 60 s, the 403 retry included ([d004 › D8](d004-bronze-data-capture.md#d8-capture-failure-behaviour)); the heartbeat follows within 10 s; the remaining 20 s cover writes with their retries and the seconds the cron starts late. The wait thus lasts at most about 210 s after `wrangler deploy` returns, and ends as soon as the log is found.
- **Read timeout:** each request to R2 is aborted after 10 s with `AbortSignal.timeout`, as capture's heartbeat request is; a read that exceeds it fails the smoke test (R11).

An example where `wrangler deploy` takes 80 s:

```text
10:15:40  T0        wrangler deploy starts; listings start after this second
10:16:00  cron      pass on the previous version: its log is skipped
10:17:00  cron, T1  wrangler deploy returns; this pass may run either version
10:18:00  cron      1st invocation after T1: may still run the previous version
10:19:00  cron      2nd invocation after T1: runs the new version
10:20:30  deadline  10:19:00 + 90 s; no log of the new version by now fails the smoke test
```

Counting the deadline from `T0` would end it at 10:18:30, before the 10:19:00 pass starts, and roll back a sound version. Starting the listings at `T0` lets the script end earlier when the new version is already active before `wrangler deploy` returns.

The poll interval, the deadline's 90 s and the read timeout are parameters, so tests pass small values.

#### Rollback

When the smoke test fails and the active deployment is still the deployed version alone ([Active version](#active-version)), the script rolls back with:

```bash
npx --no wrangler rollback "$previous" --yes --message "capture/scripts/deploy.sh: smoke test failed for $sha" </dev/null
```

- `$previous` is the version active before the deployment, kept by guard 5.
- `--yes` accepts the defaults of every prompt, the confirmation included. Standard input from `/dev/null` adds that no prompt can wait for an answer, so the owner's machine behaves as CI does.
- The script then reads the active deployment again. If it is `$previous` at 100%, the script says it rolled back to that version and ends with failure. Otherwise, or if the command failed, it says capture still runs the deployed version, prints `$previous` and the command that rolls back to it by hand, to run from `capture/`, and ends with failure.

Two limits of `wrangler rollback` do not arise here:

- **It reaches only the last 100 versions:** `$previous` was active minutes earlier.
- **A secrets change between the two versions asks for a second confirmation,** which `--yes` would accept without warning: `wrangler deploy` carries the Worker's secrets over unchanged, so both versions hold the same ones. A secret changed during the wait would create and activate a version of its own, and the script would then leave it in place instead of rolling back.

#### Tests

The scripts are tested at the lowest level that can verify each requirement, as the [testing strategy](../testing-strategy.md) sets, and with no network:

- **Unit:** the smoke test's decisions are pure functions, tested on values: the listing's start key, the deadline from `T1`, the pass checked among the logs found, and the checks that pass or fail for a log and its objects.
- **Integration, smoke test:** the smoke test receives `fetch` as a parameter; the test passes one that answers with recorded R2 responses, listings as XML and objects as bytes, so the S3 client, the gzip check and the read timeout run as in production.
- **Integration, `deploy.sh`:** the script runs for real in a temporary Git repository with a bare repository as its `origin`, both created and removed by the test, as the pipeline's [`test_deploy_script.py`](../../pipeline/tests/integration/test_deploy_script.py) does. Stand-ins for `npm`, `npx` and `node` come first on the `PATH`, so no test installs packages or reaches the network: each records how it was called, `npx` returns the JSON a test sets for `deployments status` and for wrangler's output file, and each exits as the test says. The tests check every refusal, the calls made and their arguments, the rollback and when it is not made, and that no credential value appears in the output.
- **Demonstration on the first deployment:** what the installed wrangler's source cannot show: the tag in the deployment history, and each token's access. Its flags and its JSON output were checked in that source: `deploy`'s `--tag` and `--message`, the `deploy` entry's `version_id` in the output file, `deployments status --json` and `rollback --yes`. The rollback is demonstrated right after it, without a broken deployment: the owner runs the script's rollback command by hand to the previous version, checks that it asks for nothing and that the active deployment is that version at 100%, then runs the script again to deploy the commit back. Rolling back to a sound version loses no data (D1).

These tests need Node, not the Workers runtime: `vitest.config.js` declares two Vitest projects, `worker`, the existing tests in `workerd`, and `scripts`, the tests under `test/scripts/` in Node, so `npm test --prefix capture` still runs every test.

### 2.2 Decision summary

<!-- It logs decisions about the plan, including changes. Oldest first.
Entries follow .claude/rules/docs/decision-log.md (log only, change links).
- Applies to: anchor link(s) to the section where the decision is applied, named in one or two words.
- Decided at: the Status phase where it was decided (Plan, Steps), or `<phase> review` when decided while reviewing that phase.
- R: Requirement affected.
-->

| # | Applies to | Decision | Reason | R | Decided at |
|---|---|---|---|---|---|
| 1 | [Credentials](#credentials), [D1](#d1-deploy-script-verified-by-the-first-pass), R4 | The script also refuses to deploy without the account's ID in `CLOUDFLARE_ACCOUNT_ID`, wrangler's documented variable, which monitoring's `TF_VAR_cloudflare_account_id` takes its value from. **refines D1** | The smoke test builds the R2 endpoint from it, so without it a deployment would go out unchecked; one variable keeps a single value for wrangler, the smoke test and monitoring | R4 | Plan |
| 2 | [Active version](#active-version), [D1](#d1-deploy-script-verified-by-the-first-pass), R21 | The script refuses to deploy unless capture's active deployment is a single version at 100% of traffic (fail fast on a precondition). **refines D1** | A gradual deployment left by hand leaves no single version to roll back to; the check costs one read of the active deployment, which the rollback needs anyway | R21 | Plan |
| 3 | [Active version](#active-version), [D1](#d1-deploy-script-verified-by-the-first-pass), R25 | If the active deployment cannot be read before rolling back, the script does not roll back: it ends with failure and prints the previous version and the command to roll back by hand (fail closed). **refines D1** | Rolling back without that read could undo another deployment, which D1 forbids; the owner rolls back by hand with one command | R25 | Plan |

### 2.3 File layout

<!-- Every file and folder the task creates or modifies, documents included, as a tree: (new) or (modified), and its purpose or change in one line. A task that adds a component also lists its CI job in `.github/workflows/ci.yml` (recipe in `.claude/rules/code/ci.md`), and its version files, manifest and lockfile (`.claude/rules/code/dependencies.md`). -->

```text
.
├── .env.example                          (modified) CLOUDFLARE_ACCOUNT_ID, CAPTURE_SMOKE_R2_ACCESS_KEY_ID and CAPTURE_SMOKE_R2_SECRET_ACCESS_KEY, each with what it reaches; TF_VAR_cloudflare_account_id takes its value from CLOUDFLARE_ACCOUNT_ID (Credentials)
├── .claude/rules/code/
│   └── cloudflare-worker.md              (modified) the scripts' tests: the `scripts` Vitest project in Node, their folders, and the smoke test run by deploy.sh
├── capture/
│   ├── package.json                      (modified) aws4fetch as a devDependency
│   ├── package-lock.json                 (modified) aws4fetch locked
│   ├── vitest.config.js                  (modified) two projects: `worker`, the existing tests in workerd; `scripts`, test/scripts/ in Node
│   ├── scripts/
│   │   ├── deploy.sh                     (new) guards, deployment tagged with the commit, wait for the first pass, smoke test, rollback
│   │   └── smoke-test.js                 (new) checks one pass of a given version in bronze through R2's S3 API and reports the result
│   └── test/
│       ├── fixtures/r2/                  (new) R2 S3 API responses the smoke test's integration tests answer with
│       └── scripts/
│           ├── unit/smoke-test.test.js         (new) start key, deadline, pass chosen, checks per log and objects
│           └── integration/
│               ├── smoke-test.test.js          (new) the smoke test against recorded R2 responses through an injected fetch
│               └── deploy.test.js              (new) deploy.sh in a temporary Git repository, with stand-ins for npm, npx and node
└── docs/
    ├── architecture.md                   (modified) §8 Deployments: capture's script checks the first pass of the new version and rolls back when it fails
    ├── testing-strategy.md               (modified) Cloudflare Worker: the smoke test run by deploy.sh (Type, Runs); test/scripts/ and the `scripts` project (Where)
    └── designs/
        └── d004-bronze-data-capture.md   (modified) Deployment ends with a link to D1, which refines it
```

### 2.4 Components

<!-- Optional. One subsection per component. The contract is exact, in the component's own language, never pseudocode. -->

#### `smoke-test.js`

- **Responsibility:** finds the first pass of a given version in bronze and checks it, reporting the result; it deploys and rolls back nothing.
- **Location:** `capture/scripts/smoke-test.js`
- **Contract:** the pure functions are exported for the unit tests; `runSmokeTest` holds the I/O and receives `fetch`, the clock and the wait, so the integration tests run it with no network. It imports `SOURCES` from `src/sources.js` and `runIdOf`, `rawKey` and `logKey` from `src/storage.js`, the functions capture writes with. Its `isGzip` is not the private one of `src/fetch.js`, which checks only the gzip header: the smoke test must decompress the whole stream, as `gunzip -t` does.

```js
/** @typedef {{ system: string, feed: string }} FeedRef */
/** @typedef {{ pollMs: number, graceMs: number, readTimeoutMs: number }} Limits */
/** @typedef {{ ok: true, runId: string, unchecked: FeedRef[] } | { ok: false, check: string }} SmokeResult */

/** Production limits: poll every 10 s, deadline 90 s after the second cron minute, 10 s per read. */
export const LIMITS = Object.freeze({ pollMs: 10_000, graceMs: 90_000, readTimeoutMs: 10_000 });

/**
 * Key the listings start after: the log key of a pass started one second before `t0`.
 * @param {Date} t0 UTC time taken just before `wrangler deploy` ran
 * @returns {string}
 */
export function startAfter(t0) {}

/**
 * Prefixes to list: the day of `t0`, and the next day once `now` has crossed midnight UTC.
 * @param {Date} t0
 * @param {Date} now
 * @returns {string[]} e.g. `["logs/date=2026-12-09/"]`
 */
export function logPrefixes(t0, now) {}

/**
 * End of the wait: the second cron minute after `t1`, plus `graceMs`.
 * @param {Date} t1 UTC time `wrangler deploy` returned
 * @param {number} graceMs
 * @returns {Date}
 */
export function deadline(t1, graceMs) {}

/**
 * Keys from a ListObjectsV2 response body, in the order listed.
 * @param {string} xml
 * @returns {string[]}
 */
export function listedKeys(xml) {}

/**
 * Events of a pass log, one per JSON line.
 * @param {string} text
 * @returns {object[]}
 */
export function parseLog(text) {}

/**
 * Whether a log's events were written by `version`.
 * @param {object[]} events
 * @param {string} version
 * @returns {boolean}
 */
export function isPassOf(events, version) {}

/**
 * Splits the dynamic feeds of `SOURCES` by the pass's events: a feed with a `feed_captured`
 * event is checked; any other is unchecked. A checked feed with `recompressed` not `false`
 * fails the log's check.
 * @param {object[]} events
 * @returns {{ checked: FeedRef[], unchecked: FeedRef[], failed: string | null }}
 */
export function checkLog(events) {}

/**
 * Whether the bytes are a complete gzip stream, as `gunzip -t` checks.
 * @param {Uint8Array} bytes
 * @returns {boolean}
 */
export function isGzip(bytes) {}

/**
 * Waits for the first pass of `version` started after `t0` and checks it: every checked feed's
 * object exists under `raw/` and passes `isGzip`, and at least one feed is checked.
 * A read that fails or exceeds `readTimeoutMs` fails the result, naming the key.
 * @param {{ version: string, t0: Date, t1: Date, accountId: string,
 *           accessKeyId: string, secretAccessKey: string }} input
 * @param {{ fetch: typeof fetch, now: () => Date, sleep: (ms: number) => Promise<void>,
 *           limits: Limits }} deps
 * @returns {Promise<SmokeResult>}
 */
export async function runSmokeTest(input, deps) {}
```

Its command line is `main`, exported so the integration tests run it with an injected `fetch`, with no network; the module calls it with the process's values only when run directly:

```js
/**
 * The command line: parses `argv`, reads the credentials and the account's ID from `env`,
 * runs `runSmokeTest` and writes its result as the table below sets.
 * @param {{ argv: string[], env: Record<string, string | undefined>,
 *           stdout: (line: string) => void, stderr: (line: string) => void }} io
 * @param {{ fetch: typeof fetch, now: () => Date, sleep: (ms: number) => Promise<void>,
 *           limits: Limits }} deps
 * @returns {Promise<0 | 1 | 2>} the exit status
 */
export async function main(io, deps) {}
```

Run on its own, the module reads the credentials and the account's ID from the environment, as [Credentials](#credentials) sets, and runs with production `LIMITS`:

```bash
node capture/scripts/smoke-test.js --version <version_id> --t0 <ISO 8601 UTC> --t1 <ISO 8601 UTC>
```

| Result | Standard output / error | Exit |
|---|---|---|
| Every check passes | `ok: pass <run_id> of version <version_id> checked` | 0 |
| Some feeds unchecked | the line above, and `warning: feeds not checked: <system>/<feed>, …` on standard error | 0 |
| A check fails or bronze cannot be read | `error: smoke test failed: <check>` on standard error | 1 |
| A missing argument or variable, or a `--t0` or `--t1` that is not an ISO 8601 UTC time ending in `Z` | `error: <what is wrong>` on standard error | 2 |

The failed `<check>` names one of: no pass of the version by the deadline, no feed captured, `recompressed` not `false` on a feed, an object missing, an object that fails the gzip check, a read that failed or timed out with its key.

#### `deploy.sh`

- **Responsibility:** deploys capture's committed `main` tagged with its commit, checks the first pass of the new version and rolls back when the check fails.
- **Location:** `capture/scripts/deploy.sh`
- **Contract:** no arguments and no prompts; configuration from the environment, after `.env` when it exists ([Guards](#guards)).

```bash
bash capture/scripts/deploy.sh
```

1. Moves to the project root; checks `jq`; loads `.env`; runs guards 1 to 4; `npm ci --prefix capture`; guard 5, keeping `$previous` ([Guards](#guards), [Active version](#active-version)).
2. Takes `T0` with `date -u +%Y-%m-%dT%H:%M:%SZ`, deploys with the tag ([Deployment](#deployment)), takes `T1` the same way, and reads the deployed version's ID from wrangler's output file.
3. Runs `node capture/scripts/smoke-test.js --version "$version" --t0 "$t0" --t1 "$t1"`, passing its output through.
4. On a non-zero exit of the smoke test, rolls back as [Rollback](#rollback) sets.

| Result | Exit |
|---|---|
| Deployed, and the smoke test passed, with or without unchecked feeds | 0 |
| Refused by a guard, or `npm ci` failed | 1 |
| `wrangler deploy` failed or its output held no version ID, or the script was interrupted before the smoke test ended: the manual rollback command printed **DI2** | 1 |
| Smoke test failed: rolled back, left in place and named, or, when the rollback failed or the active deployment could not be read, the manual rollback command printed | 1 |

### 2.5 Test plan

<!-- Optional. Every requirement has at least one verification method (IADT: Inspection, Analysis, Demonstration, Test). Test is the default, at the lowest level that can verify the requirement. Another method only when no test can: Inspection for configuration or documents, Analysis for production data or measurements, Demonstration for behaviour observed end to end, such as a third-party service. -->

| R | Method | What is verified | Level |
|---|---|---|---|
| R1 | Test | `deploy.sh` runs to its end with no arguments and standard input closed, on success and on rollback | integration |
| R2 | Test | Uncommitted changes and untracked files are each refused, listing their files | integration |
| R3 | Test | A `HEAD` behind the `main` of the bare `origin` is refused | integration |
| R4 | Test | Each of the four variables, missing or empty, is refused by its name | integration |
| R5 | Test | Each refusal prints `error: refusing to deploy:` with its guard, exits with 1, and the `npx` stand-in records no `deploy`; a refusal by guards 1 to 4 also leaves the `npm` stand-in uncalled, and once they pass it records `ci --prefix capture` | integration |
| R6 | Test, Demonstration | The `npx` stand-in records `wrangler deploy --tag <full SHA> --message capture/scripts/deploy.sh`, and `capture/` as the working directory of every wrangler call, with the script started from another directory; on the first deployment, the deployment history shows the tag | integration; — |
| R7 | Test | `deadline` for `T1` on and off a minute boundary; with no log of the version, `runSmokeTest` fails at the deadline on a fake clock | unit, integration |
| R8 | Test, Demonstration | `isGzip` on complete, truncated and plain bytes; `runSmokeTest` fails on a missing object and on one that fails the gzip check; on the first deployment, the real pass passes | unit, integration; — |
| R9 | Test, Demonstration | `isPassOf` and `checkLog` on a log of another version and with `recompressed: true`; on the first deployment, the real pass passes | unit; — |
| R10 | Test | `checkLog` leaves out a `feed_failed` feed and a feed with no event; `runSmokeTest` then succeeds and the CLI warns naming them, exiting with 0 | unit, integration |
| R11 | Test | `runSmokeTest` names each failed check: no pass by the deadline, no feed captured, R8 and R9 failures, a failed read and a read that exceeds `readTimeoutMs` | integration |
| R12 | Test, Demonstration | On a failing smoke test with the deployed version still active, the stand-in records `wrangler rollback <previous> --yes`, its next `deployments status` returns `<previous>` at 100%, and only then the script says it rolled back and exits with 1; on the first deployment, the owner's manual rollback asks for nothing and leaves `<previous>` at 100% | integration; — |
| R13 | Test | On a failing smoke test with another version active, and with the deployed version sharing traffic with another, no `rollback` is recorded, the active versions are named, and the script exits with 1 | integration |
| R14 | Test | The `npx` stand-in records no `secret` command, and `deploy` with no flag but `--tag` and `--message` | integration |
| R15 | Test | Every request `runSmokeTest` sends is a `GET` | integration |
| R16 | Inspection | The task's diff changes no file under `capture/src/` nor `capture/wrangler.jsonc` | — |
| R17 | Demonstration | On the first deployment, every pass log around `T1` is complete and carries a single version | — |
| R18 | Inspection, Demonstration | The token's only permission in the dashboard is the Workers Editor role on the account's Workers, with no other product; on the first deployment, it deploys, reads deployments and versions, and rolls back | — |
| R19 | Inspection, Demonstration | The R2 token in the dashboard is Object Read on `bikesharing-bronze` only; on the first deployment, the smoke test lists and reads with it | — |
| R20 | Test | No credential value set in the test's environment appears in the output, on success, refusal or rollback | integration |
| R21 | Test | A `deployments status` with two versions is refused, naming each with its percentage | integration |
| R22 | Test | With `rollback` exiting non-zero, and with it exiting 0 but the next `deployments status` not `<previous>` at 100%, the script says capture still runs the deployed version, prints `<previous>` and the rollback command, and exits with 1 | integration |
| R23 | Test | A `git fetch` that fails against an unreachable `origin`, `jq` missing from the `PATH`, and a `deployments status` that exits non-zero or returns JSON with no version are each refused naming their guard, and the `npx` stand-in records no `deploy` | integration |
| R24 | Test | With every dynamic feed captured and every check passing, `runSmokeTest` returns no unchecked feed, nothing is written to standard error, and `deploy.sh` exits with 0 | integration |
| R25 | Test | On a failing smoke test with the second `deployments status` exiting non-zero, and with it returning JSON with no version, no `rollback` is recorded, the script says it could not check, prints `<previous>` and the rollback command, and exits with 1 | integration |
| R26 | Test | With `wrangler deploy` exiting non-zero and with its output holding no `deploy` entry, no smoke test and no `rollback` are recorded; in both, and with SIGINT or SIGTERM during the smoke test, the script prints `<previous>` and the rollback command, and exits with 1 | integration |

### 2.6 What does not change

<!-- Optional. Code or documents that must not be modified. Out of scope limits the what; this section limits the how. -->

- `capture/src/` and `capture/wrangler.jsonc`: the scripts import from `src/` what it already exports, and the Worker deploys as it is (R16).
- `.github/workflows/ci.yml`: `npx vitest run` already runs both Vitest projects.
- `monitoring/`: its scripts keep reading `TF_VAR_cloudflare_account_id` from `.env`.

## 3. Steps

<!-- Build tasks only; a document-only task removes this block.
Each step is one reviewable result and one commit, touching at most 2–3 files.
- Status: where the step is: 💤 todo · 🎬 ready · 🔄 in progress · ⛔ blocked · ✅ done
- Who: Owner (manual actions: dashboards, accounts, deploys, runs, checks) or Claude (code and documents).
- R: the requirements the step implements or tests, or —.
- Commit: the proposed message, following the Git conventions in CLAUDE.md.
- Model: the model and effort the step's session runs with, fitted to the step: the lightest that does it well, never more than it needs nor less (e.g. sonnet · medium). For an Owner step, those of the session that guides the owner, or — when the owner works alone.
- Review: `code`, `security`, `code and security`, or `no`. A review goes on the step that completes a reviewable unit (a flow or action, usually built over several steps); the last code step has at least `code`.
- Records: only for a step whose result cannot be obtained again later, such as a measure on production over its window, the output of an owner's run, or logs that expire: what it writes in 4.1 Implemented (each measure with its result, threshold, window and source). Omitted otherwise; a test run is not recorded, since it can run again. -->

### 3.1 Prerequisites

<!-- Owner actions outside the repo, each with its exact version or value and how to verify it. Write "None" when empty. -->

- **Node 26.12.1**, the pin of `capture/.nvmrc`, installed through fnm. Verify: `node --version` inside `capture/` prints `v26.12.1`.
- **jq 1.7.1**, as macOS ships it; no install. Verify: `jq --version` prints `jq-1.7.1` or a later 1.7 release.
- **bash 3.2.57**, macOS's `/bin/bash`; no install. `deploy.sh` runs on it as well as on CI's bash 5, so it uses no feature newer than bash 3.2 (no associative arrays, `mapfile` or `${var,,}`). Verify: `bash --version`.
- **curl 8.7.1**, as macOS ships it; no install. Step 3 records R2's responses with its `--aws-sigv4` option. Verify: `curl --version`.
- **Deployment token** `bikesharing-capture-deploy`, already used to deploy by hand ([Credentials](#credentials)): its only permission is the Workers Editor role on the account's Workers, and it has not expired. Verify in the dashboard under Manage account › Account API tokens (R18).
- **Bronze read token** `bikesharing-capture-smoke-test`, new: account-owned R2 token, Object Read only, scoped to `bikesharing-bronze` ([Credentials](#credentials)). Verify in the dashboard under R2 › Manage API tokens that it lists that bucket only, with Object Read (R19).
- **`.env`** at the project root sets `CLOUDFLARE_API_TOKEN` (the deployment token), `CLOUDFLARE_ACCOUNT_ID`, `CAPTURE_SMOKE_R2_ACCESS_KEY_ID` and `CAPTURE_SMOKE_R2_SECRET_ACCESS_KEY` (the bronze read token's S3 key pair), and `TF_VAR_cloudflare_account_id=${CLOUDFLARE_ACCOUNT_ID}` after it. Verify, from the project root: `bash -c 'set -a; source .env; test -n "$CLOUDFLARE_ACCOUNT_ID" && test "$TF_VAR_cloudflare_account_id" = "$CLOUDFLARE_ACCOUNT_ID" && echo ok'` prints `ok`, so monitoring's scripts, which source `.env`, still read the account's ID.

### Step 1 — Vitest projects and aws4fetch

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `build: d013.s1 split capture's tests into worker and scripts projects and add aws4fetch`
- **R:** —
- **Model:** sonnet · medium
- **Review:** no

#### Scope

<!-- The result of the step. List the components, the files created or changed (code, tests, docs), and the tests from the Test plan that cover it. A reviewer should know what the diff will contain from this section alone. -->

The scripts' tests get a Vitest project of their own in Node, and the smoke test's S3 signing library is locked.

- `capture/vitest.config.js` (modified): `test.projects` with two inline projects. `worker` holds the existing `cloudflareTest(...)` plugin, unchanged, and includes `test/unit/`, `test/integration/` and `test/contract/`; `scripts` runs in Node and includes `test/scripts/**/*.test.js`. The plugin no longer sits at the top level, so it does not reach the `scripts` project.
- `capture/package.json`, `capture/package-lock.json` (modified): `aws4fetch` as a devDependency.
- Tests: none new; the existing ones run unchanged in `worker`.

#### Reads

<!-- List of reads containing what to read (be specific with paragraph or line), what contains the read, and why it is interesting here.  -->

- [Smoke test](#smoke-test) and [Tests](#tests), in this design: why `aws4fetch` and the two projects.
- `capture/vitest.config.js`, the `defineConfig` call at its end: what moves into `worker`.
- `.claude/rules/code/dependencies.md` › Dependencies: how a devDependency is added.

#### Do

<!-- Numbered actions in execution order, one verb each (write, implement, update, run). Every file named here must appear in Scope; add nothing Scope does not list. -->

1. Run `npm install --save-dev aws4fetch --prefix capture`, which writes its range to `package.json` and locks it.
2. Update `capture/vitest.config.js`: move the plugin into the `worker` project, add the `scripts` project, and extend the module's top comment to name both.
3. Run `npm test --prefix capture`.

#### Check

<!-- command/s or verification with a yes/no result. -->

- `npm test --prefix capture` passes, with the same number of tests as before this step, all under `worker`: yes/no.
- `npm ls aws4fetch --prefix capture` shows it as a devDependency, and its entry in `capture/package-lock.json` has no `hasInstallScript`: yes/no.

### Step 2 — Smoke test: pure functions

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d013.s2 add the smoke test's pure functions`
- **R:** R7, R8, R9, R10
- **Model:** sonnet · medium
- **Review:** no

#### Scope

The smoke test's functional core, each function tested on values, with no I/O.

- `capture/scripts/smoke-test.js` (new): the module's top comment, the typedefs, `LIMITS`, `startAfter`, `logPrefixes`, `deadline`, `listedKeys`, `parseLog`, `isPassOf`, `checkLog` and `isGzip`, as [`smoke-test.js`](#smoke-testjs) sets. It imports `SOURCES` from `src/sources.js` and `runIdOf`, `logKey` from `src/storage.js`.
- `capture/test/scripts/unit/smoke-test.test.js` (new): the unit rows of R7, R8, R9 and R10 of the [Test plan](#25-test-plan).

#### Reads

- [`smoke-test.js`](#smoke-testjs), in this design: the contract to implement.
- [Finding the pass](#finding-the-pass), in this design: the start key, the prefixes across midnight, the deadline and its worked example.
- `capture/src/storage.js`, `runIdOf` and `logKey`: the key format the listing compares against.
- `capture/src/sources.js`, `SOURCES` and its `dynamic` lists: the feeds `checkLog` walks.
- `contracts/log-events.registry.json`, the `feed_captured` and `feed_failed` entries: the fields `checkLog` reads.

#### Do

1. Write the unit tests first, each tagged `// Verifies d013 R<n>`; those of `startAfter`, `logPrefixes` and `listedKeys`, which find the pass waited for, with R7:
   - `startAfter` returns the log key of the second before `t0`, across a minute and a day boundary;
   - `logPrefixes` returns one day before midnight UTC and two after it;
   - `deadline` for a `t1` on a minute boundary (10:17:00 → 10:19:00 plus `graceMs`) and off it (10:17:20 → the same);
   - `listedKeys` on a ListObjectsV2 body with keys and with none;
   - `isPassOf` true for a log of `version` and false for another version's;
   - `checkLog`: every dynamic feed captured; one with `feed_failed`; one with no event; a captured feed with `recompressed: true`;
   - `isGzip` on a complete stream, a truncated one and plain bytes.
2. Implement the functions until they pass: `deadline` is the start of `t1`'s minute plus 2 min plus `graceMs`; `isPassOf` requires every event to carry `version`; `checkLog` walks the `dynamic` feeds of each source in `SOURCES`; `isGzip` runs `gunzipSync` from `node:zlib` and returns false when it throws.
3. Run the unit tests.

#### Check

- `npm test --prefix capture -- test/scripts/unit/smoke-test.test.js` passes: yes/no.
- `npm test --prefix capture` passes: yes/no.

### Step 3 — Record R2's responses

- **Status:** ✅ done
- **Who:** Owner
- **Commit:** `test: d013.s3 record R2 responses for the smoke test`
- **R:** —
- **Model:** sonnet · low
- **Review:** no

#### Scope

The recorded R2 responses the smoke test's integration tests answer with (ADR-0037, fixtures recorded from the real service), taken with the bronze read token, from the same requests the smoke test sends. The raw objects are not recorded: the tests build them in memory by gzipping the feed fixtures of `capture/test/fixtures/`.

- `capture/test/fixtures/r2/list-logs.xml` (new): a ListObjectsV2 response for the last minutes of 2026-12-08.
- `capture/test/fixtures/r2/pass-log.jsonl` (new): the log of the first pass in that listing.
- `capture/test/fixtures/r2/not-found.xml` (new): R2's answer to a GET of a key that does not exist.

#### Reads

- [Prerequisites](#31-prerequisites), in this design: the bronze read token and `.env`.
- [Smoke test](#smoke-test), in this design: the listing request recorded.

#### Do

1. From the project root, in a shell with `.env` loaded (`set -a; source .env; set +a`), record the listing. `=` and `/` in the query are percent-encoded, so the signed query is the one sent:

   ```bash
   curl -sS --fail --aws-sigv4 "aws:amz:auto:s3" --user "$CAPTURE_SMOKE_R2_ACCESS_KEY_ID:$CAPTURE_SMOKE_R2_SECRET_ACCESS_KEY" "https://$CLOUDFLARE_ACCOUNT_ID.r2.cloudflarestorage.com/bikesharing-bronze?list-type=2&prefix=logs%2Fdate%3D2026-12-08%2F&start-after=logs%2Fdate%3D2026-12-08%2F20261208T235659Z.jsonl" -o capture/test/fixtures/r2/list-logs.xml
   ```

2. Record the log of the first `<Key>` in `list-logs.xml`, with `=` encoded as `%3D` in the path:

   ```bash
   curl -sS --fail --aws-sigv4 "aws:amz:auto:s3" --user "$CAPTURE_SMOKE_R2_ACCESS_KEY_ID:$CAPTURE_SMOKE_R2_SECRET_ACCESS_KEY" "https://$CLOUDFLARE_ACCOUNT_ID.r2.cloudflarestorage.com/bikesharing-bronze/logs/date%3D2026-12-08/<run_id>.jsonl" -o capture/test/fixtures/r2/pass-log.jsonl
   ```

3. Record the answer to a missing key, without `--fail`, so the error body is kept:

   ```bash
   curl -sS --aws-sigv4 "aws:amz:auto:s3" --user "$CAPTURE_SMOKE_R2_ACCESS_KEY_ID:$CAPTURE_SMOKE_R2_SECRET_ACCESS_KEY" "https://$CLOUDFLARE_ACCOUNT_ID.r2.cloudflarestorage.com/bikesharing-bronze/logs/date%3D2026-12-08/missing.jsonl" -o capture/test/fixtures/r2/not-found.xml
   ```

4. If R2 answers `SignatureDoesNotMatch`, repeat that command with `=` unencoded in the path.
5. If the recorded log lacks a `feed_captured` for a dynamic feed, record Do 1 and 2 again with the `start-after` key a few minutes earlier, until one does.

#### Check

- `list-logs.xml` is a `ListBucketResult` with at least one `<Key>` element, all under `logs/date=2026-12-08/` and after the `start-after` key: yes/no.
- `pass-log.jsonl` holds one JSON event per line, all with the same `version`, and a `feed_captured` for each dynamic feed: AMBici's `station_status` and `free_bike_status`, Bicing's `station_status`: yes/no.
- `not-found.xml` is an `Error` with `<Code>NoSuchKey</Code>`: yes/no.
- None of the three files holds the account's ID, an access key or a signature: yes/no.

### Step 4 — Smoke test: `runSmokeTest` and its command line

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d013.s4 check the first pass of a version in bronze`
- **R:** R7, R8, R10, R11, R15, R24
- **Model:** sonnet · high
- **Review:** code

#### Scope

The smoke test's I/O and its command line, run against the recorded responses with no network. It completes the smoke test, so its code review goes here.

- `capture/scripts/smoke-test.js` (modified): `runSmokeTest` and `main`, as [`smoke-test.js`](#smoke-testjs) sets, and the call to `main` with the process's values when the module runs directly.
- `capture/test/scripts/integration/smoke-test.test.js` (new): the integration rows of R7, R8, R10, R11, R15 and R24 of the [Test plan](#25-test-plan), through a `fetch` stand-in that answers each request from `test/fixtures/r2/`, and raw objects gzipped in memory from the feed fixtures.

#### Reads

- [`smoke-test.js`](#smoke-testjs), in this design: `runSmokeTest`, `main`, the result table and the failed checks.
- [Smoke test](#smoke-test) and [Finding the pass](#finding-the-pass), in this design: the requests, the polling and the read timeout.
- `capture/src/storage.js`, `rawKey`: the key of each feed's object.
- `capture/src/heartbeat.js`: how capture applies `AbortSignal.timeout`, to follow the same form.
- `capture/test/fixtures/r2/`: the recorded responses.

#### Do

1. Write the integration tests first, each tagged `// Verifies d013 R<n>`; the `fetch` stand-in records every request and answers:
   - a listing with a ListObjectsV2 body holding the keys of `list-logs.xml` under the request's `prefix` and after its `start-after`, none for the next day's prefix, since the wait crosses midnight;
   - the first listed key with `pass-log.jsonl`, and every other listed key with the same events with `version` set to another ID, a pass of the previous version; in the deadline case, every listed key with that other version;
   - each checked raw key with its feed fixture gzipped, and any other key with `not-found.xml` and status 404.

   The tests use the `version` of `pass-log.jsonl` as the deployed version and a `t0` one second after the `start-after` key of Step 3. Cases:
   - every dynamic feed captured and its object sound: `ok`, no unchecked feed (R24);
   - a log with one dynamic feed failed, derived from `pass-log.jsonl`: `ok` with that feed unchecked; through `main`, the warning on standard error and status 0 (R10);
   - no log of the version until the fake clock passes the deadline (R7, R11);
   - a log with no feed captured; one with `recompressed: true`; a missing object; an object with plain bytes (R8, R11);
   - a `fetch` that throws, and one that never answers until `readTimeoutMs` aborts it, each naming the key (R11);
   - every recorded request is a `GET` (R15);
   - `main` with an argument or a variable missing returns 2 and names it.
2. Implement `runSmokeTest`: an `AwsClient` from `aws4fetch` with `service: "s3"` and `region: "auto"` signs each request, which `deps.fetch` sends with `AbortSignal.timeout(limits.readTimeoutMs)`; the polling of [Finding the pass](#finding-the-pass), listing each prefix of `logPrefixes` after `startAfter(t0)` on every poll and skipping the keys already read, since a log's key is its pass's start and a slow pass may write its log after a later one; then `checkLog` and one GET per checked feed's `rawKey`.
3. Implement `main` with `parseArgs` from `node:util`, and run it from the module only when `process.argv[1]` is this file.
4. Run the tests.

#### Check

- `npm test --prefix capture -- test/scripts/integration/smoke-test.test.js` passes: yes/no.
- `npm test --prefix capture` passes: yes/no.

### Step 5 — `deploy.sh`: guards

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d013.s5 add capture's deploy script with its guards`
- **R:** R2, R3, R4, R5, R20, R21, R23
- **Model:** sonnet · high
- **Review:** no

#### Scope

Everything the script does before deploying: it refuses whatever the guards stop, installs the locked dependencies, and keeps the version to roll back to. The script ends after guard 5 until Step 6.

- `capture/scripts/deploy.sh` (new): the top comment; the move to the project root, the `jq` check and the loading of `.env` ([Guards](#guards)); guards 1 to 4, `npm ci --prefix capture` and guard 5, keeping `$previous` ([Deployment](#deployment), [Active version](#active-version)). Bash 3.2 compatible ([Prerequisites](#31-prerequisites)), never with `xtrace`.
- `capture/test/scripts/integration/deploy.test.js` (new): the harness of [Tests](#tests), a temporary repository with a bare `origin` holding a copy of the script at `capture/scripts/deploy.sh`, and stand-ins for `npm`, `npx` and `node` first on the `PATH`; the rows of R2, R3, R4, R5, R21, R23, and R20 for refusals.
- `.env.example` (modified): `CLOUDFLARE_ACCOUNT_ID`, then `TF_VAR_cloudflare_account_id=${CLOUDFLARE_ACCOUNT_ID}`, and `CAPTURE_SMOKE_R2_ACCESS_KEY_ID`, `CAPTURE_SMOKE_R2_SECRET_ACCESS_KEY`, each with a comment saying what it reaches ([Credentials](#credentials)).

#### Reads

- [Guards](#guards), [Deployment](#deployment) and [Active version](#active-version), in this design: the order, the messages and the fail-closed cases.
- [`deploy.sh`](#deploysh), in this design: the contract and its exits.
- `pipeline/scripts/deploy.sh`: the guards to mirror, in the same order and wording.
- `pipeline/tests/integration/test_deploy_script.py`: the harness to mirror, a temporary repository with a bare `origin`.
- `.env.example`: where the new variables go, next to `CLOUDFLARE_API_TOKEN`.

#### Do

1. Write the harness: each test creates and removes its repository, its bare `origin` and a `bin/` of stand-ins. Each stand-in appends its arguments and working directory to a log file; `npx` answers `deployments status` with the JSON the test queues, one per call, and exits with the status the test sets. The `jq` test runs with a `PATH` of symlinks to the tools the script uses, without `jq`.
2. Write the tests of R2, R3, R4, R5, R21 and R23, tagged `// Verifies d013 R<n>`, and one per refusal that checks no credential value set in the test's environment appears in the output (R20).
3. Write `deploy.sh` up to guard 5, until the tests pass: `set -euo pipefail`; `.env` loaded with `set -a` when it exists; every refusal through one function that prints `error: refusing to deploy: <guard>` to standard error and exits 1.
4. Update `.env.example`.
5. Run the tests.

#### Check

- `npm test --prefix capture -- test/scripts/integration/deploy.test.js` passes: yes/no.
- `npm test --prefix capture` passes: yes/no.
- `grep -n -E "set -x|xtrace|declare -A|mapfile|readarray" capture/scripts/deploy.sh` finds nothing: yes/no.

### Step 6 — `deploy.sh`: deployment, smoke test and rollback

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d013.s6 deploy capture tagged with its commit and roll back on a failed smoke test`
- **R:** R1, R6, R12, R13, R14, R20, R22, R25
- **Model:** opus · high
- **Review:** code and security

#### Scope

What the script does once the guards pass: it deploys tagged with the commit, runs the smoke test on the new version and rolls back when it fails. It completes the script, so the code and security review of the whole deployment goes here: two credentials, the guards and the rollback.

- `capture/scripts/deploy.sh` (modified): `T0`, `wrangler deploy` with the tag and `WRANGLER_OUTPUT_FILE_PATH`, `T1`, the deployed version's ID, the smoke test, and the rollback with its three outcomes ([Deployment](#deployment), [Active version](#active-version), [Rollback](#rollback)).
- `capture/test/scripts/integration/deploy.test.js` (modified): the rows of R1, R6, R12, R13, R14, R22, R25, and R20 on success and rollback; the `npx` stand-in writes the queued `deploy` entry to `WRANGLER_OUTPUT_FILE_PATH`, and the `node` stand-in exits with the status the test sets.

#### Reads

- [Deployment](#deployment), [Active version](#active-version) and [Rollback](#rollback), in this design: the commands, their flags and each outcome's message.
- [`deploy.sh`](#deploysh), in this design: the steps and the exit table.
- [D1](#d1-deploy-script-verified-by-the-first-pass) item 4, in this design: what the owner must never read, a rollback that did not happen.

#### Do

1. Write the tests first, tagged `// Verifies d013 R<n>`:
   - success: the `deploy` call with `--tag <full SHA> --message capture/scripts/deploy.sh` and nothing else, from `capture/`, with the script started from another directory; `node` called with the deployed version, `T0` and `T1`; exit 0; no `rollback` and no `secret` call (R6, R14);
   - smoke test failed with the deployed version alone: `rollback <previous> --yes`, then `<previous>` at 100%, the rolled-back message and exit 1 (R12);
   - another version active, and the deployed version sharing traffic: no `rollback`, the versions named, exit 1 (R13);
   - `rollback` exiting non-zero, and exiting 0 with the next status not `<previous>` at 100%: capture still runs the deployed version, `<previous>` and the command printed, exit 1 (R22);
   - the status before rolling back exiting non-zero, and returning no version: no `rollback`, could not check, `<previous>` and the command printed, exit 1 (R25);
   - every run with standard input closed (R1), and no credential value in the output (R20).
2. Implement the rest of `deploy.sh` until they pass: the output file from `mktemp`, removed by a `trap` on `EXIT`; the ID read with `jq` from the `deploy` entry's `version_id`; a missing ID ends with failure as a failed `wrangler deploy` does.
3. Run the tests.

#### Check

- `npm test --prefix capture -- test/scripts/integration/deploy.test.js` passes: yes/no.
- `npm test --prefix capture` passes: yes/no.
- `git diff main --stat -- capture/src capture/wrangler.jsonc` is empty (R16): yes/no.

### Step 7 — Documents that describe the system

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `docs: d013.s7 describe capture's deploy script and its smoke test`
- **R:** —
- **Model:** sonnet · medium
- **Review:** no

#### Scope

The documents that describe the system as it is, updated to the deploy script.

- `docs/architecture.md` (modified): §8 Deployments, capture's script: the guards, the tag, the check of the first pass of the new version and the rollback when it fails.
- `docs/testing-strategy.md` (modified): Cloudflare Worker, the smoke test run by `deploy.sh` (Type, Runs), and `test/scripts/` with the `scripts` project (Where).
- `docs/designs/d004-bronze-data-capture.md` (modified): Deployment ends with a link to D1, which refines it, as `.claude/rules/docs/decision-log.md` › Change links across documents sets for d004's State.

#### Reads

- `docs/architecture.md` §8, found with `grep -n`: the pipeline's deploy script, as the model.
- `docs/testing-strategy.md`, the Cloudflare Worker section, found with `grep -n`.
- [d004 › Deployment](d004-bronze-data-capture.md#deployment) and d004's Status: the section refined and whether d004 is open or closed.

#### Do

1. Update `docs/architecture.md`.
2. Update `docs/testing-strategy.md`.
3. Update d004's Deployment.

#### Check

- The lint hook reports nothing on the three files: yes/no.
- `grep -rn "wrangler deploy" docs/architecture.md docs/testing-strategy.md` shows no instruction to deploy capture by hand: yes/no.

### Step 8 — First deployment and demonstrations

- **Status:** ✅ done
- **Who:** Owner
- **Commit:** `docs: d013.s8 record capture's first deployment through its script`
- **R:** R6, R8, R9, R12, R17, R18, R19
- **Model:** sonnet · medium
- **Review:** no
- **Records:** in 4.1 Implemented: the script's output on each run (SHA, deployed version, `run_id` checked, feeds left unchecked); the deployment history's tag; the logs read for R17 and their versions; the manual rollback's output and the active deployment after it; the date and UTC times of each run.

#### Scope

Capture deployed to production through the script, from the merged `main`, and what only production shows: the tag in the history, each token's access, a pass checked for real, and the rollback. Runs after the PR of Steps 1–7 is merged, which carries `Refs #61`; this step's record goes in the PR that carries `Closes #61`, from the branch recreated from `main`.

- `docs/designs/d013-capture-deploy-script.md` (modified): 4.1 Implemented, with the records above.

#### Reads

- [Tests](#tests) › Demonstration on the first deployment, in this design: what is demonstrated and why the rollback is safe.
- [Rollback](#rollback), in this design: the command run by hand.
- [Done when](#14-done-when), in this design.

#### Do

1. From an up-to-date `main`, run `bash capture/scripts/deploy.sh`; keep its output.
2. Read the versions, from `capture/`: `npx --no wrangler versions list --json`. The deployed version, named in the script's output, carries the commit's full SHA in `annotations["workers/tag"]`.
3. With the commands of Step 3, their date and `start-after` key replaced by `T0`'s day and the log key of the second before `T0`, list the logs after `T0` up to the end of the smoke test and read each: every event of a log carries one `version`, and each dynamic feed has a `feed_captured` or `feed_failed` event (R17).
4. From `capture/`, roll back by hand to the version active before the deployment, with the command of [Rollback](#rollback) and that version's ID: it asks for nothing. Then `npx --no wrangler deployments status --json` shows that version at 100%.
5. Run `bash capture/scripts/deploy.sh` again, which redeploys the commit; keep its output.
6. Check that issue #61 no longer includes moving capture to an EU location.

#### Check

- Both runs of the script end with exit 0, the second with the commit's SHA as its tag: yes/no.
- The deployment history shows the tag (R6): yes/no.
- Every log read in Do 3 meets R17: yes/no.
- The manual rollback asked for nothing and left the previous version at 100% (R12): yes/no.
- The first run's smoke test passed on a real pass, which it listed and read with the bronze read token (R8, R9, R19): yes/no.
- The deployment token deployed, read the active deployment and the versions, and rolled back (R18): yes/no.
- Issue #61 meets Done when: yes/no.

## 4. Close

<!-- The record of what the task delivered, for whoever opens this design later. -->

### 4.1 Implemented

<!-- Component — what was delivered; tests passing. In a document-only task: Deliverable — what it holds. A parent also names the children's issues created at its close; this block is not updated as they progress, since their state lives in their issues and their own working documents. The results of steps with Records are written here by those steps, when they run. -->

- **Capture — deploy script** (`capture/scripts/deploy.sh`): refuses to deploy unless the working tree is clean, the commit is the latest of `main` on GitHub, the credentials and the account's ID are set and a single version serves all traffic; deploys tagged with the commit's full SHA, runs the smoke test on the first pass of the deployed version and rolls back to the previous version when it fails, printing the manual rollback whenever the outcome cannot be checked.
- **Capture — smoke test** (`capture/scripts/smoke-test.js`): finds the first pass of a version in bronze through R2's S3 API with the read-only credential, and checks its log and the objects of the dynamic feeds it records as captured.
- **Tests:** the `scripts` Vitest project in Node, with unit and integration tests of the smoke test against recorded R2 responses, and integration tests of `deploy.sh` in a temporary repository with stand-ins; `npm test --prefix capture`: 18 files, 292 tests passing.
- **Documents:** `docs/architecture.md` §8, `docs/testing-strategy.md`, the Cloudflare Worker rules and `.env.example` describe the script, its smoke test and its credentials.
- **Inspection (R16):** `git diff --stat ff48909~1 HEAD -- capture/src capture/wrangler.jsonc` is empty.
- **Inspection (R18, R19):** in the dashboard, the deployment token `bikesharing-capture-deploy` holds only the Workers Editor role on the account's Workers, and the bronze read token `bikesharing-capture-smoke-test` is Object Read on `bikesharing-bronze` only.

#### First deployment (Step 8)

Run on 2026-12-09 from `main` at `e63082b3394232134393b67889b98898f960bba0`; times in UTC. Before it, version `839e1410-81e0-47c1-acfc-2adce45a5f74` was active.

| Time | Action | Result |
|---|---|---|
| 22:15:46–22:16:42 | `deploy.sh` | Exit 0: `e63082b3…` deployed as version `6b56a2c5-be52-4414-82a6-e8ca088be9fa`; pass `20261209T221638Z` checked, no feed left unchecked |
| 22:20:31–22:20:34 | Manual rollback to `839e1410…` | Exit 0: waited for no answer, `--yes` taking each prompt's default; `deployments status` showed `839e1410…` at 100% |
| 22:22:18–22:22:42 | `deploy.sh` | Exit 0: `e63082b3…` deployed as version `48cd42c4-e05c-46bc-9089-a198302b1d26`; pass `20261209T222238Z` checked, no feed left unchecked |

- **Tag (R6):** both deployed versions carry the commit's full SHA in `annotations["workers/tag"]`.
- **Passes around the first deployment (R17):** each log carries a single version and a `feed_captured` for each dynamic feed:

  | Pass log | Version |
  |---|---|
  | `20261209T221539Z` | `839e1410…` (previous) |
  | `20261209T221638Z` | `6b56a2c5…` |
  | `20261209T221738Z` | `6b56a2c5…` |
  | `20261209T221839Z` | `6b56a2c5…` |

- **Tokens (R18, R19):** the deployment token deployed, read the active deployment and the versions, and rolled back; the bronze read token listed and read the pass logs and the smoke test's objects.
- **Issue #61:** no longer includes moving capture to an EU location (D2).

### 4.2 Known gaps at close

<!-- What the task leaves undone or imperfect, each with its `TODO(TNNN)` marker, which names the task that covers it (CLAUDE.md › Pending items): requirements not fully met, File layout items not delivered, TODOs citing this task. "None" is valid. -->

- `<gap>` — TNNN

### 4.3 Decisions taken during implementation

<!-- Decisions made after the Plan was approved, including deviations from Scope approved by the owner. Oldest first; "None" is valid.
- #: `DI1`, `DI2`… (decision during implementation).
- Applies to: anchor link(s) to the design section the decision changes, or the path of a file outside the design.
- Decision and Reason: one line each; the content goes where it applies.
- Decided at: the step where it was decided (`Step N`).
-->

| # | Applies to | Decision | Reason | Decided at |
|---|---|---|---|---|
| DI1 | [D1](#d1-deploy-script-verified-by-the-first-pass), R9 | The smoke test checks `recompressed: false` on the captured dynamic feeds only, as it does their objects. **refines D1** | They already show whether the runtime keeps the source's gzip; checking hourly and daily feeds could roll back a sound version because a source serves one uncompressed | Step 4 |
| DI2 | [Deployment](#deployment), [`deploy.sh`](#deploysh), R26 | A failed `wrangler deploy`, an output with no version ID, or an interrupt before the smoke test ends prints the manual rollback to `$previous` and ends with failure. **extends D1** | Each may leave a version active that the script did not check, and D1 lets out no deployment the script cannot then check or undo | Step 6 |
