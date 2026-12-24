<!--
Design doc template. A design doc is the working document of one task: Spec (what and why), Plan (how), Steps (implementation), Close (what was delivered).
It is detailed enough that Code can implement it without making design decisions.
Sections marked Optional are kept only when they apply.
Kind: a build task builds code or configuration and has every block. A document-only task delivers documents only, written during the Spec and the Plan, and has no Steps block. A parent is a document-only task with children (`TNNN.M`): it holds what its children share, and its Children section.
-->

# Design: Station stock and its dimensions

- **Task:** T060.8
- **Kind:** build
- **ADRs:** [ADR-0021](../decisions/0021-retention-per-layer.md), [ADR-0027](../decisions/0027-modal-as-execution-platform.md), [ADR-0037](../decisions/0037-test-fixtures-per-component.md), [ADR-0041](../decisions/0041-utc-timestamps-local-calendar-keys.md), [ADR-0043](../decisions/0043-lineage-at-four-levels.md), [ADR-0045](../decisions/0045-catch-up-in-bounded-batches.md), [ADR-0052](../decisions/0052-delta-maintenance-and-access-pattern.md)
- **New ADRs from this doc:** none

## Status

<!-- State: Draft 📝 · Ready for implementation 🎬 · In progress 🔄 · Complete ✅. A document-only task goes from Draft to Complete.
Phase: the blocks and reviews completed. A document-only task shows only Spec · Plan · Plan review.
Current: where work resumes (the step being implemented, or the block and section of the design; — when complete), plus only what the next session cannot derive from the document, such as an instruction from the owner. Nothing it can re-derive: options, recommendations, files to read, later sections. A document-only task names the section. -->

- State: In progress 🔄
- Phase: [x] Spec · [x] Plan · [x] Plan review · [x] Steps · [x] Steps review
- Current: Step 43's review point, then the final review. ALR19 and ALR20 stay firing until the task's last PR is merged and both components are deployed; after it, the owner checks the run time on DSH4 with the CPU request at 1 core.
- From the owner:
  - **A new function needs its reason:** the owner approves one only when no existing function covers the case; each proposal names the functions it reuses.
  - **Before each decision:** say where the Plan stands and which question the table answers, and explain the implications until the owner understands them. Nothing counts as approved until the owner says so explicitly; a general criterion from the owner is not the approval of a concrete proposal.
  - **When the owner asks something:** answer it and say in which concern it is handled; a question does not open that decision before its turn.
  - **How to ask:** start by recalling which guiding question it answers, for whom, and how the answer could look on the page, as orientation only. Then explain the problem in plain words, with an example, before the options.
  - **Each proposal** weighs its risk (how likely, what it does, whether it would be regretted and what undoing it costs) before recommending, and shows how it fits T060's later children, as the design skill sets.
  - **When the owner proposes an idea:** give an honest judgement, with its cost and its reservations, not only agreement; and look first at how an earlier design solved the same problem.
  - **How to write a decision:** in the form that reads best (paragraph, list or table).
  - **What the owner prefers:** not to estimate what was not observed, nor to add rules for cases no capture has shown; an alert may be added or changed if it uses few logs and metrics, so that consumption is never a worry; retries always have a limit.
  - **Data model:** nothing is decided until the owner has understood and approved it. In the Plan, each table is presented on its own, with its columns and example rows.

## 1. Spec — what and why

<!-- What the result does seen from outside, not how it is built. The test: if whoever uses the result would notice a change, it belongs here; if not, it belongs to the Plan. External systems and their data (feeds, fields) may be named. -->

### 1.1 Context

<!-- 2–4 sentences for a reader with no prior context: the problem or need and why it matters now; who or what uses the result; where things stand today, including any design or spike this builds on. No solution here: it starts in Decided at framing. For a correction: current vs expected behaviour and how to reproduce it. -->

`station_stock`, the count of vehicles and free docks at every AMBici and Bicing station in each capture, is the base fact of the model, but today it exists only in the first version that the walking skeleton of T060.1 built, so the project captures data around the clock and cannot yet answer its [guiding questions](d002-requirements.md#guiding-questions). This task is the first slice after the skeleton to answer them: Q1 without the split by type, Q2, Q3 without the occupancy by hour, and Q5, as [d007 › Children](d007-pipeline-design.md#16-children) sets. T060.3, T060.4 and T060.6 build on its result, and so will the public page of T041.

Since the skeleton, the project has gained its catalogs, among them the [data model](../data-model.md) and the [quality catalog](../data-quality.md), a published dbt docs site ([d015](d015-dbt-docs-site.md)) and monitoring in Grafana ([d012](d012-metrics-based-monitoring.md)). This is the first slice built with all of them in place, so it must fit them and fill in what they expect of it. The project is also a portfolio piece, whose readers will reach the answers through the public page.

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

#### D1. Current count of a station

A station's current count is its row in the latest capture of its system, as the published file of [d008 › D2](d008-pipeline-platform-and-walking-skeleton.md#d2-published-file-the-latest-count-of-each-station) already takes it. It answers Q1:

- **A station missing from that capture** has no current count: showing an earlier one would present old data as current, against [d002 › R7](d002-requirements.md#requirements). It is still shown, without a count and with the time it was last seen, since its absence affects whoever wants to use it, but only for 30 days: after a month out of the feed it is closed for a long time or removed, and the answer leaves it out. The 30 days are a fixed length, not a calendar month, and run up to the latest capture of its system, not to the current time, so a pause in capture hides no station. It comes back, with its count, with the first capture that lists it, as 2 of the 5 stations that left Bicing's feed between March and June 2026 did after a month or more ([summary › 6a](../../spikes/bicing-spike/historical-data/analysis/summary.md)). **#5**
- **A station whose attributes have not arrived yet** has its current count, with its name, position and capacity unknown: `station_status` is captured every minute and `station_information` every hour, and the first can list a station before the second does ([s002](../spikes/s002-bicing-realtime-capture.md)). Its attributes are completed when they arrive, and its earlier counts belong to the same station, following Kimball's late-arriving dimension.
- **A station out of service** keeps its current count, with `is_renting` and `is_returning` telling why it rents or accepts nothing; a Bicing one has no vehicle count ([station-stock › TR9](../data-model/station-stock.md#mapping)).
- **A system with no recent capture** keeps its latest one, whose capture time tells the age of the data.

#### D2. Frozen count

A Bicing count is frozen when its station's `last_reported` is more than 1 h older than the capture. A station sends that sign of life about every 3 min, even with no movement ([s002 › 3b](../spikes/s002-bicing-realtime-capture.md#3-freshness)), so 1 h is about 20 missed in a row, a wide multiple of the expected interval, as heartbeat checks usually set. It is judged count by count:

- **The mark says that the station has not reported since that time,** not that its number is wrong: the evidence is indirect, since counts whose `last_reported` is 1 h old or more change in 0.4% of cases, against 16.1% under 10 min ([last_reported_by_age.csv](../../spikes/d005-data-model/last-reported/last_reported_by_age.csv)).
- **The count is kept as published.** When the station reports again, its next counts are not frozen, and the earlier ones stay so.
- **AMBici has no frozen counts,** since its `last_reported` is the feed time ([data-model › TR54](../data-model.md#drill-across-service-and-timeliness)).

The threshold is DQM5's and that of the mark in the published file ([d007 › R8](d007-pipeline-design.md#13-requirements)).

What would change it: Bicing's stations reporting at another interval; the threshold is set again from a new measure of the change rate by age.

Rejected: 24 h, with almost no false positives, since a count up to a day old would be shown as current.

#### D3. Empty and full episodes

A station is empty in a count with no vehicles available, and full in one with no docks available. An episode is a run of consecutive counts of a station in that state, and it measures only what was observed: it ends at the first count that shows a vehicle, or a free dock, and is cut where the counts stop telling the station's state. It answers Q3, except the occupancy by hour (Out of scope, **#1**). Three things cut it:

- **Lack of service:** an empty episode needs `is_renting` true and a full one `is_returning` true, since a closed station has not run out of vehicles or docks, and its closed time is already measured as service ([data-model › TR52](../data-model.md#drill-across-service-and-timeliness)). The flags are read apart because Bicing can suspend rentals and still accept returns ([Bicing › `station_status`](../sources/bicing.md#station_status)).
- **A gap of more than 10 min** between two consecutive counts of the station, whether the whole capture is missing or only the station. A shorter one is bridged, since Bicing misses about 2% of the minutes ([d004 › Known gaps at close](d004-bronze-data-capture.md#42-known-gaps-at-close)) and each would split an episode. The threshold is twice the 5-minute interval of Bicing's archive, as [s004 › 5b](../spikes/s004-bicing-historical-data.md) takes its gaps, so one rule serves both real-time capture and the archive.
- **A frozen count** (D2), whose number is published but no longer known to hold.

A cut episode lasts until its last valid count, and its duration is a minimum, marked as such; so is that of an episode whose start was not seen, such as one that begins right after a cut, and that of one still running at the latest count, until its end is seen. This is how duration analysis treats censored observations. The time between a cut and the next valid count is neither empty nor full, and if the station is still in that state then, a new episode starts.

What would change it: counts captured or archived at an interval longer than 5 min; the gap threshold is set again to twice that interval.

Rejected:

- Joining the episodes on both sides of a closing or a gap, closer to how long a visitor goes without a vehicle, since it takes as empty a time nobody observed, and one outage of capture would create episodes of hours.
- Keeping frozen counts in the episode with a mark, since a few disconnected stations would lead the longest episodes unless every query filtered them.

#### D4. Estimated fleet and its share in use

Q5 is answered per system and complete local day, up to yesterday, and no longer for the current moment. The feeds count only the vehicles at stations, so the fleet is estimated from them, with three measures per system and day:

| Measure | Definition |
|---|---|
| Estimated fleet | The most vehicles at stations in one capture of the day, usually in the early hours, when almost none is in use |
| Vehicles in use at a capture | The day's estimated fleet minus the vehicles at stations in that capture; their share is over the same fleet |
| Moment of most use | The capture of the day with the fewest vehicles at stations, the earliest one if several tie |

Taking them all from the same day has three advantages: the share never goes below zero, nothing is assumed about today's fleet, and every past day has its value, so the fleet and its use can be followed over time.

What counts in them:

- **Vehicles at stations** are the available ones plus the disabled ones, which are not in use. AMBici does not publish its disabled vehicles ([d005 › D15](d005-data-model.md#d15-disabled-vehicles-and-docks)), so one that breaks down during the day looks in use.
- **A Bicing station out of service** gives no count of its available vehicles ([station-stock › TR9](../data-model/station-stock.md#mapping)), which look in use while it is closed. This is not corrected: about 5 stations are closed at a time, with about 10 vehicles each, under 1% of those at stations.
- **A frozen count** (D2) enters as published, since it is the last one known.
- **A capture with a volume drop,** which lists fewer than 95% of its system's usual stations as [DQR12](../data-quality.md#runs-and-published-files) defines it, is left out of the three measures, since the vehicles at the missing stations would look in use. Bicing's feed lost 5.5% of its stations for about 20 h and 7.5% for about 38 h in its first weeks of capture ([d009 › D6](d009-monitoring.md#d6-volume-drop-at-95-of-a-7-day-median)). A smaller drop is not corrected, and raises the share slightly.
- **A day is complete** for a system when each of its local hours has at least one capture that is not left out. Lost minutes barely move the result, but an outage in the early hours or at the peak would. An incomplete day has no estimated fleet and no share in use: the series shows a gap, and the latest complete day stands in for yesterday, with its date.

The share is an estimate: the vehicles in use or in the workshop at the fullest capture are not seen, which lowers it, while the first two cases above raise it.

What would change it: a source that publishes the size of its fleet; the estimate is checked against it, then replaced.

Rejected:

- The share in use right now, over the fleet of yesterday or of the last 7 days, since it divides today's count by another day's fleet: one night with few counts could give a negative use, and a withdrawal of vehicles would count as use for days.
- The fleet size each operator announces, kept by hand, since it goes out of date with no sign and may include vehicles in storage, which would count as in use.
- Carrying over the last count of a station that closes, since only 63 of 157 closings reopened within 2 vehicles of it ([Bicing › `station_status`](../sources/bicing.md#station_status)).
- Showing an incomplete day with a mark, since its series would still show a drop in the fleet that did not happen.
- Keeping the captures with a volume drop and documenting the error, with no gaps in the series, since a peak of use or a drop in the fleet that did not happen would look like a real one.

**refines [d002 › Q5](d002-requirements.md#guiding-questions)**

#### D5. Measures of the feeds' quality

Q2 is answered by four indicators that the [quality catalog](../data-quality.md) already defines, one per measure it asks for, with no new rule or indicator:

| Measure of Q2 | Indicator | What it tells |
|---|---|---|
| Age of the latest data | DQM8 | How late each capture is against the time of the feed's data |
| Minutes without capture | DQM7 | The share of minutes with at least one capture |
| Frozen stations | DQM5 | The counts that D2 takes as frozen |
| Records that break invariants | DQM9 | The share of counts whose vehicles and docks exceed the station's capacity |

The only invariant measured is the one that real captures break. Impossible values, such as a negative count, have not been seen in Bicing's captures ([s002 › 8. Quality](../spikes/s002-bicing-realtime-capture.md#8-quality)), and the published file already rejects a negative current count through its schema (DQR14).

What would change it: an impossible value seen in silver or gold, or stopped by DQR14; a runtime rule is then added for it.

Rejected: a runtime rule for impossible values from the start, since it guards against a case no capture has shown.

#### D7. Upkeep of the +P list

The list of AMBici's +P stations is rebuilt by hand with the script of [d005 › D18](d005-data-model.md#d18-ambicis-p-stations) every 3 months. It needs a fixed interval because a station that already exists can gain +P with no change in the GBFS feed: the operator counted 14 +P stations in July 2024 and 57 later ([AMBici › `station_status`](../sources/ambici.md#station_status)). Until the next rebuild, such a station shows as full with no mention of its +P spaces, and DQM9 counts the bikes in them as errors.

- **An added station** has no +P until the list is rebuilt.
- **A station that disappears** keeps its row until then, with no effect, since no current count matches it.

What would change it: rebuilds that often find changes; the interval is then shortened, or the rebuild automated.

Rejected: a scheduled job that rebuilds the list and opens a pull request, since it adds a workflow to maintain, with permission to open pull requests, and automatic reads of a feed with no stated licence, for a list that rarely changes.

**extends [d005 › D18](d005-data-model.md#d18-ambicis-p-stations)**

#### D8. Published answers

Only the answer to Q1 is published as a file; those to Q2, Q3 and Q5 are kept in gold, where one acceptance query per question checks them on real data ([d007 › D2](d007-pipeline-design.md#d2-visualization-after-all-slices)). A published file has a contract to maintain, and its shape depends on the screen that reads it: Q3 alone could need the list of episodes, a summary per station and hour, or a ranking of stations. Following consumer-driven contracts, T041 defines each of those files when it designs its screen. Nothing is lost by waiting, since gold keeps the history from now on.

Q1's file already has its shape, set by [d008 › D2](d008-pipeline-platform-and-walking-skeleton.md#d2-published-file-the-latest-count-of-each-station). This task adds to it:

- five attributes of the station: its name, latitude, longitude, capacity and whether it has +P, which explains why a full AMBici station may still take bikes (D7). The first four are unknown until they arrive (D1); +P always has a value, since it comes from the project's own list. The places, such as the neighbourhood, are added by T060.6, which builds them;
- the mark of a frozen count (D2);
- the stations missing from the latest capture, without a count and with the same five attributes and the time they were last seen (D1).

Rejected: publishing Q5 too, small and with a fairly predictable shape, since it adds a contract that nobody reads until T041, and its daily data would need its own limit in the alert on the age of published files (DQM10).

#### D9. Indicators that alert the owner

This task adds no alert. Following Google's SRE practice, an alert must call for an action, and of the four indicators of D5 only one always does:

| Indicator | What the owner can do when it misses its target | Alert |
|---|---|---|
| DQM7, minutes with a capture | Review capture | [ALR6](../observability.md#alerts), already in production |
| DQM5, frozen counts | Nothing: the stations are the provider's, and each frozen count is already marked (D2) | None |
| DQM8, lateness of each capture | Nothing: the delay is the provider's | None |
| DQM9, counts above capacity | In Bicing, nothing; in AMBici, check whether `plus_p_list` is out of date | None: it is looked at when the list is rebuilt (D7) |

The three without an alert are followed in gold.

What would change it: an indicator whose miss calls for an action that cannot wait for the next rebuild of the list; it then gets an alert.

Rejected: a ticket when AMBici misses DQM9's target, to rebuild `plus_p_list` sooner, since one station that gains +P barely moves the share of the whole network, so the ticket could miss the very case it is for, and it would need a new event from the pipeline, because Grafana does not read gold.

**refines [d007 › Children](d007-pipeline-design.md#16-children)**

#### D10. What already runs in production keeps working

The pipeline has run in production since November 2026, and this task builds on what it wrote without breaking it:

- **The stored counts,** which go back to October 2026, keep every value as written, as [d008 › D1](d008-pipeline-platform-and-walking-skeleton.md#d1-first-version-of-the-station-stock) sets, and are linked to the new dimensions like any new count. Without that link, a question such as a station's capacity in October would have no answer.
- **The published file** keeps its fields with their name and meaning, and only gains new ones. The stations of D1 that the latest capture does not list go in a list of their own, `stations_absent_from_latest_capture`, with their attributes and the time they were last seen, next to `stations`, which holds the rest.
- **The alerts** all stay in force. Each run does more work, so ALR19 (slower runs) and ALR20 (more operations on R2) may fire after the deployment; their [runbooks](../observability.md#runbooks) already provide for a new baseline.

Rejected: the absent stations in the same list as the rest, with unknown values allowed, since the file would no longer guarantee fields that always have a value today, such as `is_renting`, and the page would have to tell an absent station from one out of service.

#### D11. Security threats

This task adds no service, and no credential but the one-day token that links the stored counts and loads gold for the first time (`TH4`), so the controls of [d008 › D10](d008-pipeline-platform-and-walking-skeleton.md#d10-security-of-the-skeleton) and [d007 › D8](d007-pipeline-design.md#d8-pipeline-security-threats) apply as they stand and are not repeated. One STRIDE pass over D1–D10 leaves the threats below, which come from what is new: text written by the provider in the published file, a file that also reads the dimensions, and stored counts that are linked to them.

| # | Threat (STRIDE) | Impact | Control | Requirement |
|---|---|---|---|---|
| `TH1` | Tampering: a text of the feed, such as a station's name, holds markup or SQL | A script runs in the visitor's browser, or a query changes the tables | The text is stored and published as it comes, always as data and never as part of a query; following OWASP's output encoding, the page escapes it when it shows it (Out of scope) | R36, [d008 › R25](d008-pipeline-platform-and-walking-skeleton.md#13-requirements) |
| `TH2` | Information disclosure: the published file shows internal columns of the dimensions, such as their keys or lineage | The internal structure is revealed | The file is built only from an explicit list of fields, in `stations` and in `stations_absent_from_latest_capture` (D10) | R35 |
| `TH3` | Tampering: linking the stored counts to the dimensions (D10) changes, loses or duplicates some of them | The history in production is wrong, with no sign of it | The stored counts are compared before and after the link: the same rows with the same values, and only the link is new; otherwise, the previous state is restored | R38 |
| `TH4` | Tampering, Elevation of privilege: the link and the first load of gold write to the production lakehouse from outside the scheduled function | Tables written by unreviewed code, or a lasting write credential outside Modal | As in [d010 › D5](d010-delta-maintenance-and-access.md#d5-security-of-the-migration-and-of-retention): both are run from the merged `main`, with a token that writes only to `bikesharing-lakehouse`, expires after one day and is revoked after the load | [Done when](#14-done-when) |

A false value from the provider, such as a wrong position, is a matter of data quality, not of security (D5). **#3** **#4**

### 1.3 Requirements

<!-- Optional. The acceptance criteria, cited by number in the Test plan and the steps. They translate Decided at framing and cite the decision they come from; nothing is decided here.
One behaviour per requirement, verifiable, with a measurable threshold where one applies. Written in EARS:
- Ubiquitous: The <system> shall <response>.
- Event: When <trigger>, the <system> shall <response>.
- State: While <state>, the <system> shall <response>.
- Unwanted: If <condition>, then the <system> shall <response>.
- Optional: Where <feature is included>, the <system> shall <response>.
Only requirements specific to this task; project-wide rules (CLAUDE.md, ADRs) are not repeated. -->

#### Counts of a station

- **R1** The pipeline shall take as a station's current count its row in the latest capture of its system, however old that capture is and whether or not the station is in service, and publish it with its capture time, `is_renting` and `is_returning`. (D1)
- **R2** Only while a station is missing from the latest capture of its system and was last seen less than 30 days before that capture, the pipeline shall publish it without a count and with the time it was last seen. (D1)
- **R3** While a station's attributes have not arrived, the pipeline shall store its counts and publish its current one, with its name, latitude, longitude and capacity as unknown. (D1)
- **R4** When the attributes of a station that lacked them arrive, the pipeline shall complete them for that same station, so that its earlier counts have them too. (D1)
- **R5** The pipeline shall mark a count as frozen when, and only when, it is a Bicing one and its `last_reported` is more than 1 h older than its capture time, judging each count on its own. (D2)
- **R6** The pipeline shall not change the values of a count because it is frozen. (D2)

#### Empty and full episodes

- **R7** The pipeline shall record as an empty episode each run of consecutive counts of a station with no vehicles available, `is_renting` true and not frozen. (D3)
- **R8** The pipeline shall record as a full episode each run of consecutive counts of a station with no docks available, `is_returning` true and not frozen. (D3)
- **R9** When the count that follows an episode's last one shows a vehicle available, for an empty episode, or a dock available, for a full one, and does not cut it (R10), the pipeline shall end the episode at that count. (D3)
- **R10** If the count that follows an episode's last one comes more than 10 min after it, lacks the service flag the episode needs or is frozen, or no count of the station follows within 10 min while later counts of its system have been computed, then the pipeline shall cut the episode at its last count, whatever the following one shows; a gap of 10 min or less, even with captures missing in between, is not by itself a cut. (D3)
- **R11** When a station is still empty or full at the first valid count after a cut, one with the service flag the episode needs and not frozen, the pipeline shall start a new episode at that count. (D3)
- **R12** The pipeline shall measure an episode's duration from its first count to the count that ends it (R9) or, if it was cut or is still running, to its last count. (D3)
- **R13** The pipeline shall mark an episode's duration as a minimum unless both its end and its start were seen: its end, when a count ends it (R9); its start, when the station's previous count came 10 min or less before the episode's first one, had the service flag the episode needs, was not frozen and showed a vehicle available, for an empty episode, or a dock available, for a full one. (D3)

#### Estimated fleet and its use

- **R14** The pipeline shall take as the vehicles at stations of a capture the sum, over the stations it lists, of the vehicles available and, where the source publishes them, the disabled ones, frozen counts included and an unknown number adding nothing. (D4)
- **R15** The pipeline shall estimate the fleet of each system and complete local day as the most vehicles at stations in one capture of that day. (D4)
- **R16** The pipeline shall measure the vehicles in use at each capture of a complete local day as that day's estimated fleet minus the vehicles at stations in the capture, and their share over the same fleet. (D4)
- **R17** The pipeline shall take as a complete local day's moment of most use its capture with the fewest vehicles at stations, the earliest one if several tie. (D4)
- **R18** If a capture has a volume drop, as [DQR12](../data-quality.md#runs-and-published-files) defines it, then the pipeline shall leave it out of R15–R17. (D4)
- **R19** The pipeline shall take a local day as complete for a system only when the day has ended and each of the hours it contains, 23 or 25 on the days of a clock change and 24 on the rest, has at least one capture of that system not left out by R18. (D4)
- **R20** If a local day is not complete for a system, then the pipeline shall give it no estimated fleet, no vehicles in use, no share in use and no moment of most use. (D4)
- **R21** While yesterday is not complete for a system, the answer to Q5 shall give that system's latest complete day in its place, with its date. (D4)

#### `plus_p_list`

- **R27** While a station is not in `plus_p_list`, the pipeline shall mark it as without +P, an added station included. (D7)
- **R28** If `plus_p_list` holds a station that the feed no longer lists, then the pipeline shall keep running with no effect on the other stations. (D7)

#### Quality of the feeds and alerts

- **R29** The pipeline shall measure DQM5, DQM7, DQM8 and DQM9 for the systems and with the definitions the [quality catalog](../data-quality.md#quality-indicators) sets, DQM5 over the counts R5 marks as frozen. (D5)
- **R30** The observability shall gain no alert with this task: DQM5, DQM8 and DQM9 are followed in gold. (D9)
- **R31** The observability shall keep in force every alert it had before this task, ALR6 on DQM7 included. (D9, D10)

#### Published answers and stored counts

- **R32** The pipeline shall publish only the answer to Q1 as a file, and keep those to Q2, Q3 and Q5 in gold. (D8)
- **R33** The pipeline shall add to each station of the published file's `stations` its name, latitude, longitude, capacity, whether it has +P and whether its count is frozen, keeping the fields it already had with their name and meaning. (D2, D8, D10)
- **R34** The pipeline shall publish the stations of R2 in a list of their own, `stations_absent_from_latest_capture`, each with its system, `station_id`, name, latitude, longitude, capacity, whether it has +P and the time it was last seen, with the attributes that have not arrived as unknown, as in R3. (D1, D8, D10)
- **R35** The pipeline shall build `stations` and `stations_absent_from_latest_capture` only from an explicit list of fields, with none of the dimensions' surrogate keys, validity dates or lineage. (D8, D11, TH2)
- **R36** The pipeline shall store and publish the feeds' texts as data, neither interpreting nor escaping them. (D11, TH1)
- **R37** The pipeline shall link the counts stored before this task to the new dimensions like any new count. (D10)
- **R38** If, after that link, the stored counts are not the same rows with the same values as before, then the previous state shall be restored. (D10, D11, TH3)

### 1.4 Done when

<!-- Optional. Only what closes this task and Requirements cannot express: operational actions, checks on real data, understanding. The general closing rule is checked in `.claude/skills/implement/review.md`. -->

- The targets of DQM5, DQM7, DQM8 and DQM9 are reviewed right after the deployment, with no waiting period, against the counts already stored since October 2026. DQM5's was measured with 24 h instead of the 1 h of D2, and DQM9's for AMBici with its +P stations included.
- The acceptance queries of Q1, Q2, Q3 and Q5, one per question, give their answer on production data (D8).
- The upkeep of `plus_p_list` is documented for the owner: rebuilt by hand every 3 months (D7).
- The stored counts are linked and gold is loaded for the first time from the merged `main`, with the token of D11, revoked once both have passed their checks (D10, D11, TH4). **#3** **#4**
- ALR19 and ALR20 are checked after the deployment, and if either fires because each run does more work, its baseline is set again as its runbook says (D10).
- The run's CPU and memory requests are set from at least one whole day of production after the catch-up, as [Deployment](#deployment) sets. **#6**

### 1.5 Out of scope

<!-- Optional. What someone could expect and will not be done, each item pointing to the task that covers it. -->

- Use by neighbourhood or post code — T060.3, which measures it with movements ([d002 › Q4, Q7](d002-requirements.md#guiding-questions)). The share of the fleet in use holds only for a whole system: a bike that leaves a zone may be parked in another, not in use.
  - TODO(T060.3): decide which measures of Q4, Q6 and Q7 are also given relative to size, so that zones and stations of different size compare: per dock, as Q4's trips per dock already are, or per vehicle usually at the zone's stations (departures over the mean stock, the inventory turnover).
- TODO(T060.3): answer the part of [d002 › Q3](d002-requirements.md#guiding-questions) that the episodes of D3 leave out, the occupancy of each station by hour over 12 months, with the formula of [data-model › TR12](../data-model.md#station_stock). It can be built later with no loss of history, from `station_stock` or from bronze. **#1**
- TODO(T060.5): when a batch set aside returns with captures of a day already computed, compute `fct_daily_fleet` and `fct_episode` again from that day to the last closed one, since an episode may go on in the days after ([When gold is updated](#when-gold-is-updated)). Delete first the episodes that the new captures make start earlier: `started_at` is part of the key, so the MERGE inserts the new row and leaves the old one, and the two overlap.
- TODO(T060.4): compute the same two tables again after loading Bicing's archive, whose days come before those already computed, with the recomputation of T060.5 if it exists by then, and with the same deletion of the episodes that now start earlier.
- TODO(T060.4): give a version to the archive's counts of a station that is still in service, which come up to ten months before its first version; 290 stations changed `capacity` in that time ([Bicing › History](../sources/bicing.md#history)), so decide whether that version starts at the first count, as the link does ([Counts already stored](#counts-already-stored)), or an inferred one precedes it.
- TODO(T060.6): add the station's places, such as its neighbourhood, to the published file, once it builds them (D8).
- TODO(T041): define and publish the files that answer Q2, Q3 and Q5, with the screens that read them (D8).
- TODO(T041): give the reader a guided path from each question to its answer, since the page is what shows the answers.
- TODO(T041): escape the feeds' texts, such as station names, when the page shows them (D11, `TH1`).

## 2. Plan — how

<!-- 2-3 sentences -->

### 2.1 Approach

<!-- Detailed plan organized by #### blocks.
Block `3. Steps` is written using this plan. In a document-only task, Approach lists the main and supporting deliverables instead, each already written.
A block may end with `Options considered`, with pros and cons, only for a decision asked of the owner, and listing only the alternatives that Decided at framing's item 3 keeps; a decision with none such has no Options considered.
-->

#### Table map

Silver gains the conformed dimensions of [d005 › D5](d005-data-model.md#d5-conformed-dimensions) that `station_stock` needs, and gold the tables that answer the questions. A table that neither answers a question nor feeds one that does is not built.

In the lakehouse, a new fact table takes the prefix `fct_` and a dimension `dim_`, as is usual in dbt projects; a table that is neither has no prefix. `station_stock`, already in production, keeps its name.

| Layer | Table | One row is | Answers |
|---|---|---|---|
| Silver | `station_stock` (exists, extended) | A station in a capture | Feeds every table of gold |
| Silver | `dim_date`, `dim_time_of_day`, `dim_system`, `dim_station` (new) | A day, a minute of the day, a system, a version of a station | Describe each count |
| Silver | `plus_p_list` (new) | An AMBici station with +P | Feeds `dim_station` |
| Gold | `latest_station_count` (exists, extended) | A station | Q1 |
| Gold | `published_station_count` (new, a view) | A station, with its latest count and the attributes of its version in force | Q1, read by the published file |
| Gold | `fct_system_capture` (new) | A capture of a system | Q2; feeds `fct_daily_fleet` |
| Gold | `fct_daily_fleet` (new) | A system and local day | Feeds `latest_fleet_use` |
| Gold | `latest_fleet_use` (new, a view) | A capture of its system's latest complete day, with that day's estimated fleet and the vehicles in use | Q5, read by its acceptance query |
| Gold | `fct_episode` (new) | An empty or full episode of a station | Q3 |
| Control | `computed_days` (new) | A closed local day a daily table of gold holds | Which days the daily update still computes ([When gold is updated](#when-gold-is-updated)) |

`fct_system_capture` is an aggregate fact table, as Kimball names it: `station_stock` summed once to the grain that Q2 and Q5 share.

Options considered for Q2 and Q5:

| Option | Pros | Cons |
|---|---|---|
| `fct_system_capture`, read by both (chosen) | The counts are summed once; each result can be traced to its minute; the detail per minute outlives silver's 12 months ([ADR-0021](../decisions/0021-retention-per-layer.md)) | One table is an intermediate step for Q5; Q2's monthly shares are computed when queried |
| One table per result, each read from `station_stock` | Each table is read with no further calculation | The same sums are repeated in several tables and must agree; a new period or threshold means computing again from silver |

#### `dim_date`, `dim_time_of_day` and `dim_system`

Three fixed dimensions, filled once and with no upkeep. Their keys are the local day, the local minute and the system that every count already holds ([ADR-0041](../decisions/0041-utc-timestamps-local-calendar-keys.md)), so the counts already stored link to them with no change.

| Dimension | Rows | Columns |
|---|---|---|
| `dim_date` | One per day, from 2025-12-01, where the status archive starts (TR2), to 2035-12-31 | `local_date` (key), `year`, `month`, `day`, `iso_weekday` (1 is Monday), `is_weekend`, `is_holiday`, `hours_in_day` |
| `dim_time_of_day` | One per minute of the day, 1,440 | `local_minute` (key, 0 to 1439), `hour`, `minute` |
| `dim_system` | One per system, 2 | `system` (key, `ambici` or `bicing`), `name` (AMBici or Bicing) |

- **`hours_in_day`** is 23 or 25 on the days of a clock change and 24 on the rest, so that R19 can tell a complete day.
- **Months and weekdays** are numbers, since the page translates its labels ([d005 › D13](d005-data-model.md#d13-model-labels)).
- **`is_holiday`** is true on the holidays of Spain and Catalonia, which two rules give for any year:
  - fixed dates: 1 and 6 January, 1 May, 24 June, 15 August, 11 September, 12 October, 1 November, and 6, 8, 25 and 26 December, except when one falls on a Sunday, since Catalonia neither keeps it nor moves it to the Monday;
  - from the date of Easter: Good Friday and Easter Monday.
- **Local holidays are not marked,** Barcelona's included, and a year's official calendar may differ from the rules on some day.
- **Time bands** are left to T060.3, whose Q7 is the only question that groups by them.

Options considered for the holidays:

| Option | Pros | Cons |
|---|---|---|
| Holidays of Spain and Catalonia, from rules (chosen) | Known for every year; no upkeep; valid for every station of both systems | No local holidays; may differ from the official calendar on some day |
| Official calendar of each year, with Barcelona's local holidays | Exact for Barcelona | A list to extend by hand every year; the local holidays do not hold for AMBici's other municipalities |

#### `dim_station`

`dim_station` holds one row per version of a station, with its validity period (TR28). Each version has a surrogate key, `station_key`, and each count stores the key of the version in force at its capture, following Kimball. A count thus reads the station as it was then, such as the capacity that DQM9 compares it with, through the same simple join in every table of gold.

- **The validity period** serves the load: the capture time of a count picks the version in force, whose key the count stores. Queries join by the key alone. Each run checks that every station has exactly one version in force at each instant from its first one on, with no overlap or gap, so that no count finds two versions or none.
- **The key** is a hash of the system, the `station_id` and the start of validity, computed when the version is created and never again, so a batch processed twice ([ADR-0045](../decisions/0045-catch-up-in-bounded-batches.md)) gives the same version the same key.
  - It is computed with `dbt_utils.generate_surrogate_key`: the MD5, in 32 hexadecimal characters, of the three values joined by `-`.
  - The start of validity enters as text formatted in UTC, ISO 8601 with microseconds (`2026-10-01T06:00:00.000000Z`), never cast: DuckDB casts a `timestamptz` to text in the session's time zone ([DuckDB › Timestamp types](https://duckdb.org/docs/2.0/sql/data_types/timestamp.html)), so the same version would get one key on Modal and another on a machine in Madrid.
  - For example, the version of Bicing's station `1` valid from 1 October 2026 at 06:00 UTC hashes `bicing-1-2026-10-01T06:00:00.000000Z` into `31a29e683a18ba8e07ab60b756aa9121`.
- **The first version** is valid from the first time the station is seen, in `station_status` or `station_information`, so no count is left without a version.
- **A station whose attributes have not arrived** (R3) gets a first version with them unknown, Kimball's inferred member. When they arrive, that same row is completed, with its key and its start of validity (R4): the station has not changed, so no version is added, and its earlier counts gain the attributes. Any later change adds a version.
- **A change processed late,** such as one in a capture that was set aside and returned, takes its place in the history: the validity periods around it are corrected, with the keys of the existing versions kept, and the counts it affects get the key of their right version. Only that link is rewritten, within the capture dates affected ([ADR-0052](../decisions/0052-delta-maintenance-and-access-pattern.md)).

Its columns, besides the lineage ones of [ADR-0043](../decisions/0043-lineage-at-four-levels.md):

| Column | Content |
|---|---|
| `station_key` | The key of the version |
| `system`, `station_id` | The station, as its source identifies it |
| `name` | As published, trimmed, in Catalan for Bicing (TR32); `Unknown` until it arrives (TR31) |
| `latitude`, `longitude`, `capacity` | As published; null until they arrive (TR31) |
| `has_plus_p` | Whether the station is in `plus_p_list`, never null (TR44) |
| `is_inferred` | True while the attributes have not arrived; it tells the load whether to complete the row or add a version |
| `valid_from`, `valid_to` | The validity period, in UTC; `valid_to` is null in the version in force, and the instant of a change belongs to the new version |

- **The attributes are the five of D8,** which both systems publish or the project's list gives. A field that answers no question, such as Bicing's address, would add versions with no use; the places are added by T060.6.
- **A station that leaves the feed** keeps its last version in force, since its attributes have not changed; its absence shows in `latest_station_count` (R2).

Options considered for computing the key:

| Option | Pros | Cons |
|---|---|---|
| `dbt_utils.generate_surrogate_key` (chosen) | The usual pattern in dbt projects, which a reader recognizes; the package also serves the tests | The project's first dbt package, locked and installed with `dbt deps` in CI and in the Modal image |
| A macro of the project | Same result, with no new dependency | One more macro to keep and test, for what a standard package already does |

#### `plus_p_list`

The CSV of [d005 › D18](d005-data-model.md#d18-ambicis-p-stations), loaded as a table with two columns: `station_id`, and `name`, which only lets a reader check the list (TR46). `station_id` is set to `varchar` in the seed's `column_types`, as in the feeds, since dbt infers a column's type from its values and the CSV's IDs are numeric ([dbt › column_types](https://docs.getdbt.com/reference/resource-configs/column_types)).

A change of the list adds a version to each station it affects, and the earlier counts keep the +P they had ([d005 › D5](d005-data-model.md#d5-conformed-dimensions)). Two limits follow from the source, which publishes no date for +P:

- The new version is valid from the first capture processed with the new list, not from the day the station gained or lost its +P.
- The first load applies the current list to the whole history since October 2026, as no earlier list exists.

#### Reading `station_information`

`station_information`, captured every hour, is discovered and recorded as processed like `station_status`, by system and feed. Each run takes its pending objects first, in batches of their own, and then those of `station_status`, since a count looks up its version in `dim_station` when it is loaded (Kimball loads dimensions before facts).

If a batch of `station_information` fails, the run reports the failure, takes no more batches of that feed and goes on with the counts, which keep the latest attributes known. The failed objects stay pending, and once they are processed, the history is corrected as a change processed late ([`dim_station`](#dim_station)). A failed batch of `station_status` still halts the pipeline until T060.5 ([d008 › D9](d008-pipeline-platform-and-walking-skeleton.md#d9-a-failed-batch-halts-the-pipeline-until-t0605)).

Options considered:

| Option | Pros | Cons |
|---|---|---|
| Batches of its own, before the counts (chosen) | A fault in the attributes, which rarely change, does not stop the counts or the page, following the bulkhead pattern | One more batch in up to half of the runs; a failure of this feed is handled apart |
| Both feeds in the same batch | One batch per run; the simplest code | A faulty hourly object holds back every count until it is fixed |

#### `station_stock`

`station_stock` gains two columns, both never null:

| Column | Content |
|---|---|
| `station_key` | The version of the station in force at the capture, in `dim_station` |
| `is_from_archive` | Whether the count comes from Bicing's archive or from real-time capture (TR3); false in every row until T060.4 loads the archive. It is a boolean, since TR50 closes the texts the model defines |

In Delta, both columns are declared nullable, since the files written before a column is added lack it and readers return it as null ([Delta protocol](https://github.com/delta-io/delta/blob/master/PROTOCOL.md)), so it cannot be mandatory in a table with rows. That they are never null is enforced by the model's dbt contract in each batch, as for the columns the table already has, and by the check of the link in the counts already stored ([Counts already stored](#counts-already-stored)).

Its links to the other dimensions are columns it already has: `local_date`, `local_minute` and `system`. A frozen count has no column (RDM1): it follows from `last_reported` and `captured_at` (R5).

[DQR2](../data-quality.md), by which a row of `station_stock` is never updated or deleted once written, gains one exception, `station_key`: it is a link the pipeline computes, not an observed value, and it is corrected when a change is processed late ([`dim_station`](#dim_station)) and filled in the counts already stored (R37). An update of any other column still breaks the rule.

#### Counts already stored

The counts stored before this task are linked once, in the same table, after all the `station_information` captured so far has been loaded, so that each one finds the version of its station in force at its capture (R37). Delta rewrites whole files to fill a column, so the link rewrites the whole history, and it is checked against the state before it (R38):

1. **The scheduled runs are paused** until the end ([Deployment](#deployment)), since restoring the table would also undo the counts that a run wrote meanwhile, and fails if a run writes at the same time. The capture goes on, and the pipeline catches up afterwards ([ADR-0045](../decisions/0045-catch-up-in-bounded-batches.md)); until then, the published file keeps its last counts, with their capture time.
2. **The table's version is noted.** Delta keeps the earlier versions for 7 days ([ADR-0021](../decisions/0021-retention-per-layer.md)), so no separate copy is made.
3. **The two columns are added,** in a commit of metadata alone that rewrites no file. The script adds them, not `ensure_tables`, which only creates missing tables. The new code is deployed only after the link ([Deployment](#deployment)): before it, the MERGE would drop the two columns the table lacks with no error, and write counts with no `station_key`.
4. **The counts are linked one local day at a time,** the table's partition, oldest first, so that the memory needed does not depend on the length of the history.
   - **Counts taken before their station's first version:** they were processed when `dim_station` did not exist, so that version starts at the station's first `station_information`, captured every hour, while `station_status` is captured every minute. Before a day is linked, the script moves the start of each such version back to the station's first count, as TR67 sets for a first version ([`dim_station`](#dim_station)), with its key, attributes and end kept.
5. **Every row is compared with the noted version,** not a summary, in which two errors could cancel out: each earlier row is there exactly once, with the same value in every column it had, `run_id` and `code_version` included, and there is no other row.
6. **The link is checked:** no count lacks a `station_key` or an `is_from_archive`, and each key is that of the version of its station in force at the capture.
7. **If any check fails, the whole table is restored** to the noted version, not only the day that failed, so it is never left half linked and the link can be repeated from the start. The restore also takes away the columns added since that version. `dim_station` is not restored: a first version that starts at its station's first count is right with or without the link.

The owner runs the link from their own machine, with a script of a single use, following the migration of [d010](d010-delta-maintenance-and-access.md#migration):

- **The script** runs only from the merged `main`, records its code version in each commit it writes to the table, checks and restores by itself, and names the check that failed. It is removed from the repository once the link has passed.
- **Its token** writes only to `bikesharing-lakehouse`, expires after one day and is revoked after the link (D11, `TH4`).
- **If it is cut halfway,** such as by a lost connection, each day is linked whole or not at all. The script shows the noted version when it starts, so the table is restored to it with the script's `--restore` and the link repeated.

It is rehearsed first, the restore included, on a copy of the table on the owner's disk, downloaded with the lakehouse's read-only token. The rehearsal also measures the least time the link takes, since production adds the reads and writes over the network.

Options considered for where the link runs:

| Option | Pros | Cons |
|---|---|---|
| The owner's machine, with a one-day token (chosen) | The permission to write to production ends with the link; the method has already been used in production | It depends on the owner's connection; the history is downloaded and uploaded again |
| A Modal function of its own | It does not depend on the owner's machine | One more app with production's lasting credential, for a single use |

Options considered for adding the columns:

| Option | Pros | Cons |
|---|---|---|
| A step of the link's script (chosen) | The change of schema is a named step of the operation, as in versioned migrations, and the restore undoes it | Each later task that adds columns to a table with rows adds a step of its own, through the same function of `bikesharing.shell.delta` |
| `ensure_tables` adds the missing columns in every run | No manual step, now or in later tasks | A deployment that comes before the link writes counts with no `station_key` and no warning, and so does the first run after a restore |

#### `fct_system_capture`

`fct_system_capture` holds one row per system and capture, `station_stock` summed to the response of the system. It answers Q2 with the four indicators of D5, and gives Q5 the vehicles at stations of each capture. Its columns, besides the lineage ones of [ADR-0043](../decisions/0043-lineage-at-four-levels.md):

| Column | Content |
|---|---|
| `system`, `captured_at` | The capture (key) |
| `local_date`, `local_minute` | Its local day and minute, which link to `dim_date` and `dim_time_of_day` |
| `num_stations` | The stations the capture lists |
| `num_stations_frozen` | Those whose count is frozen (R5, DQM5); null for AMBici, whose feed cannot tell (TR54) |
| `num_stations_compared` | Those whose count can be compared with their capacity (DQM9): without +P, with a known capacity and a known number of vehicles |
| `num_stations_over_capacity` | Of those compared, the ones whose vehicles and docks, available and disabled, exceed the capacity (DQM9) |
| `lateness_seconds` | `captured_at` minus `last_updated` (DQM8); close to 0 for Bicing, whose `last_updated` is the request time |
| `num_vehicles_at_stations` | The vehicles at stations (R14) |
| `has_volume_drop` | Whether the capture has a volume drop ([Captures with a volume drop](#captures-with-a-volume-drop)) |
| `is_from_archive` | As in `station_stock`, since DQM7 counts only real-time captures |

- **It stores counts, not shares,** following Kimball's rule for ratios: the share of a month is the sum of one count over the sum of the other, while the mean of each capture's share would give another result.
- **A Bicing station out of service is not compared,** since its number of vehicles is null (TR9). DQM9's target for Bicing was also measured on in-service stations only ([Bicing › `station_status`](../sources/bicing.md#station_status)).
- **A minute with no capture has no row.** DQM7 is computed when queried, as the distinct UTC minutes of `captured_at` over the minutes of the period.

#### Captures with a volume drop

`fct_system_capture` marks each capture with a volume drop in a column of its own, `has_volume_drop`, never null. The capture stays in the table, and only the measures of Q5 leave it out (R18).

- **The mark is the verdict of [DQR12](../data-quality.md#runs-and-published-files),** computed in one place for the alert and for Q5, so the two never disagree.
- **The captures already stored** are marked by the same rule with no new read of bronze: `processed_objects` holds the number of stations of every capture, and has no retention ([d010 › D4](d010-delta-maintenance-and-access.md#d4-silver-keeps-the-current-local-month-and-the-12-whole-months-before-it)).
- **A capture that DQR12 does not evaluate,** with fewer than 60 captures in the 7 days before it, is not marked, since no drop was seen in it.
- **A mark is not computed again** when an earlier capture arrives late: one more among thousands barely moves the median.

#### `fct_daily_fleet`

`fct_daily_fleet` holds one row per system and closed local day, computed from `fct_system_capture` without those that have a volume drop (R18). It answers Q5. Its columns, besides the lineage ones of [ADR-0043](../decisions/0043-lineage-at-four-levels.md):

| Column | Content |
|---|---|
| `system`, `local_date` | The system and the day (key); the day links to `dim_date` |
| `is_complete` | Whether the day is complete (R19) |
| `estimated_fleet` | The estimated fleet (R15) |
| `peak_use_captured_at` | The capture of the moment of most use (R17), in UTC |
| `peak_num_vehicles_in_use` | The vehicles in use at that capture (R16) |

- **An incomplete day has its row,** with the three measures null (R20): it records that the day was computed, so the daily update does not take it as missing and try it again every day.
- **The share in use is not stored,** as in [`fct_system_capture`](#fct_system_capture), since its two terms are in the row.
- **The latest complete day and the use at each capture** are not stored either: [`latest_fleet_use`](#latest_fleet_use) computes them from this table and `fct_system_capture`.

#### `latest_fleet_use`

`latest_fleet_use` is a dbt view that answers Q5: one row per capture of each system's latest complete day, the day that stands in for yesterday when yesterday is not complete (R21). Its columns:

| Column | Content |
|---|---|
| `system`, `captured_at` | The capture (key) |
| `local_date` | Its local day, the system's last with `is_complete` true in `fct_daily_fleet`, so the answer gives its date (R21) |
| `estimated_fleet` | That day's estimated fleet (R15) |
| `num_vehicles_in_use` | The estimated fleet minus the capture's `num_vehicles_at_stations` (R16) |
| `share_in_use` | `num_vehicles_in_use` over `estimated_fleet` (R16) |

- **A capture with a volume drop has no row,** as it has no part in the measures of Q5 (R18).
- **It is a view, not a Delta table:** it repeats one subtraction per capture, so storing it would add a row per minute for nothing. Its logic lives in a model, not in the acceptance query, so that dbt's unit tests cover R16 and R21, a yesterday not complete included.
- **No step of the run builds it.** Only the [acceptance script](#tests) does, from the production tables, and it has a model contract, since that script reads it.

#### `fct_episode`

`fct_episode` holds one row per empty or full episode of a station (D3). It answers Q3. Its columns, besides the lineage ones of [ADR-0043](../decisions/0043-lineage-at-four-levels.md):

| Column | Content |
|---|---|
| `system`, `station_id`, `episode_type`, `started_at` | The episode (key); `episode_type` is `Empty` or `Full`, and `started_at` its first count, in UTC |
| `station_key` | The version of the station in force at the start, in `dim_station` |
| `local_date`, `local_minute` | The local day and minute of the start, which link to `dim_date` and `dim_time_of_day` |
| `ended_at` | The count that ends the episode or, if it was cut or is still running, its last count (R12), in UTC |
| `duration_minutes` | `ended_at` minus `started_at` (R12) |
| `is_start_seen` | Whether the start was seen (R13); set when the episode starts and never changed, so that the day that ends an episode begun on an earlier one can tell whether its duration is a minimum |
| `is_duration_minimum` | Whether the duration is a minimum (R13) |
| `is_running` | Whether the episode was still running at the last count computed |

- **An episode that goes on the next day keeps its row,** which the daily update extends until the episode ends or is cut, as Kimball's accumulating snapshot. The update goes on with the rows that were running when its day began: those that started before it and are still running (`is_running`) or ended in it or later, as when a day is computed again.
- **A station can be empty and full at once,** with no vehicles and every dock disabled. They are two episodes, so the type is part of the key.

#### `latest_station_count`

`latest_station_count` holds one row per station, with the last count seen of it. It answers Q1. It is now kept in the lakehouse instead of being built again in each run from the latest capture alone, so that a station missing from that capture keeps its row, which tells when it was last seen (R2). Its columns, besides the lineage ones of [ADR-0043](../decisions/0043-lineage-at-four-levels.md):

| Column | Content |
|---|---|
| `system`, `station_id` | The station (key) |
| `num_vehicles_available`, `num_docks_available`, `is_renting`, `is_returning`, `last_reported` | Its last count, as in `station_stock` |
| `captured_at` | The capture of that count, in UTC |

- **Each batch updates the stations it brings,** and an earlier count never replaces a later one, so a batch processed twice gives the same result. The update comes before the batch is recorded as processed, so one interrupted halfway is repeated whole.
- **A station is absent** when its `captured_at` is earlier than the latest capture of its system. It has no mark of its own, since it follows from the two times.
- **The attributes and the frozen mark are not stored:** the view `published_station_count` adds to each row the attributes of its station's version in force in `dim_station`, and the mark computed from `last_reported` and `captured_at` (R5), with TR69 defined once in a dbt macro shared with the facts.
- **The count of an absent station is not published,** only the time it was last seen (D1).
- **A station absent for 30 days or more** before the latest capture of its system is no longer published (R2), but keeps its row, which is updated if it comes back.
- **The first load** comes from the whole of `station_stock`, once; the table can be built again in the same way if it is ever lost.

Options considered for the time a station was last seen:

| Option | Pros | Cons |
|---|---|---|
| Keep the table, updated with each batch (chosen) | Its cost does not depend on how long an absence lasts; one row per station; it follows the usual upsert of a current-state table | One more table to maintain in the lakehouse, with a write per batch and a first load |
| Look for it in `station_stock` in each run | Nothing new is stored | One station absent for 80 days means reading about 80 days of history, 96 times a day |
| A column in `dim_station` | No new table | A value that changes every minute in a dimension that rarely changes, which would be rewritten with each batch |

Options considered for adding the attributes and the frozen mark:

| Option | Pros | Cons |
|---|---|---|
| A view in dbt, `published_station_count` (chosen) | TR69 has one definition, shared with the facts; the join is tested with dbt's unit tests like the rest of gold | One more model and a macro |
| In Python, from two reads | No new model | TR69 written twice, in SQL and in Python, which can drift apart unnoticed |

#### Published file

`latest-station-count.json` answers Q1 (D8). It keeps the fields it has, with their name and meaning, and gains the ones below, a backward-compatible change of its contract. Each station of `stations` gains:

| Field | Content |
|---|---|
| `name` | As in `dim_station`: `Unknown` until it arrives, never null |
| `latitude`, `longitude`, `capacity` | As in `dim_station`: null until they arrive |
| `has_plus_p` | Whether the station has +P, never null |
| `is_frozen` | Whether the count is frozen (R5), never null; always false for AMBici |

`stations_absent_from_latest_capture` is a new list with the stations of R2. Each one has its `system` and `station_id`, the same five attributes, and `last_seen_at`, the capture time of its last count, in UTC.

- **`Unknown` is published as it is,** since the page translates the values the model defines ([d005 › D13](d005-data-model.md#d13-model-labels)).
- **The list of absent stations is always present,** empty when none is absent, so the page does not have to check whether it exists.
- **`data_instant` still comes from `stations` alone,** since an absent station brings no recent data.
- **The coordinates are checked as numbers, with no range.** A file that breaks its schema is not published at all, and a wrong position of one station must not hold back the counts of the rest.

#### When gold is updated

Each table of gold is updated as often as its answer needs:

| Table | When | Why |
|---|---|---|
| `latest_station_count`, `fct_system_capture` | Every run | Each row comes from a single capture, and Q1 and Q2 have the freshness of the pipeline's cadence |
| `fct_daily_fleet`, `fct_episode` | Once a day, with the local day closed | Their rows span many runs, and Q3 and Q5 look at whole days |

**#2** **#5**

The daily update runs inside a scheduled run, after its batches, with no schedule of its own:

- **At 05:00 local time,** one hour after the [daily maintenance](d010-delta-maintenance-and-access.md#daily-maintenance), which leaves 5 h for the captures of the day before that arrive late or wait in a backlog. No clock change falls on that hour.
- **It computes every closed day still missing in each table and system,** the oldest first, so that a day left pending is completed later. An episode still open at the end of a day goes on in the next one. Each table and system keeps its own days in `computed_days`, so a failure in one table, or a system behind in its captures, does not hold back the others.
- **A day is closed for a system** once its latest processed capture, less the 15 min that discovery looks back, falls on a later local day: from then on no batch can add a capture of that day. It is read from `processed_objects` for the system's `station_status` feed, the source of the counts, as discovery reads it.
- **At most four attempts a day:** only the runs that start from 05:00 to 05:45 try it, and only while a closed day is missing. The limit follows from the run's start time, as in the daily maintenance, so no counter is stored. After the fourth, it waits for the next day: a failure that does not pass on its own is not repeated in every run.
- **A failure touches nothing else:** the run logs it and goes on to publish the page, following the bulkhead pattern. Each table is written in one commit or not at all, and the next attempt computes only what is missing.

The owner learns of it through [ALR1](../observability.md#alerts), extended rather than joined by a new alert (R30), since the action is the one it already asks for: read the error and open a task.

- **What it reads:** a new event of the pipeline, whose entry in the event registry lists ALR1. REC4 already counts every event of the pipeline, so neither it nor the number of queries changes.
- **When it fires:** only after the fourth failed attempt of the day, when nothing is left to fix it on its own. The first three failures are logged so that ALR1 does not count them. A pipeline that does not run at all is reported by its heartbeat check.
- **What it says:** ALR1 also groups by event, and its summary names the event that raised it, for all its causes. Two causes at once thus give one notice each.

`computed_days` is a control table, as `processed_objects` is ([lakehouse › `processed_objects`](../lakehouse.md#processed_objects)): one row per daily table of gold, system and closed local day it holds, written with a MERGE on its key, so writing a day again adds no row.

| Column | Content |
|---|---|
| `table_name`, `system`, `local_date` | The table of gold, the system and the local day (key) |
| `computed_at` | When the day was written, in UTC |
| `run_id`, `code_version` | The run and the code version that computed it ([ADR-0043](../decisions/0043-lineage-at-four-levels.md)) |

- **A day is missing** from a table and system when it is closed for that system and has no row for both. Removing a day's row is all it takes to compute it again in `fct_daily_fleet`; in `fct_episode`, the rows of every later day are removed too, since an episode may go on in the days after.
- **Data first, then its row:** a table's day is written in its own commit, and its row in `computed_days` after it. A run that stops between the two leaves the day missing, and computing it again gives the same result.
- **It can be rebuilt** from the `system` and `local_date` of each daily table, as [ADR-0045](../decisions/0045-catch-up-in-bounded-batches.md) asks of the pipeline's processing state.

A day already computed is not computed again: today no capture can reach silver after its day, since discovery looks back only 15 min, a failed batch halts the pipeline and a day counts as closed only once all its system's captures are processed. T060.5 and T060.4 will bring such captures, and recompute the days they affect ([Out of scope](#15-out-of-scope)).

Options considered for the last two tables:

| Option | Pros | Cons |
|---|---|---|
| Once a day, with the day closed (chosen) | A day is computed whole, and gives the same result if repeated; one write per table and day; no answer needs them sooner | An episode of today is not in gold until the next day |
| In every batch | In gold within about 15 min | Each run corrects the rows of the one before, up to 96 writes per table and day; a late capture means amending episodes already written |

Options considered for how the daily update knows which days are missing:

| Option | Pros | Cons |
|---|---|---|
| A control table with one row per table and day (chosen) | Each table moves on by itself, so a failure in one does not hold back the others; computing days again, as T060.4 and T060.5 will, is removing their rows; a record of when and by which code each day was computed | One more table in the lakehouse |
| A control table with one row per table, the last day computed | Smaller | Computing days again means moving the mark back, and the record of what was computed is lost |
| The last day of `fct_daily_fleet` as the mark of both, with `fct_episode` written first | No new table | A failure in one table holds back all of them, and the 2 to 4 daily tables that T060.3 is likely to add would join the chain; a change in the order of writing loses days without notice |
| State kept in Modal (`modal.Dict` or a Volume) | One line of code | A source of truth outside the lakehouse, which can disagree with gold; ties state to the platform ([ADR-0027](../decisions/0027-modal-as-execution-platform.md)); against ADR-0045's processing state rebuilt from the data |

#### Storage of the new tables

Every table of the [Table map](#table-map) but the view `published_station_count` is a Delta table of the lakehouse, the fixed dimensions and `plus_p_list` included, so that whoever queries the lakehouse joins the facts to their dimensions there. Each one is added as [lakehouse › Adding a table](../lakehouse.md#adding-a-table) sets, and is read and written only through `bikesharing.shell.delta` ([ADR-0052](../decisions/0052-delta-maintenance-and-access-pattern.md)).

Its path is `<layer>/<name>`, as for the tables already in production:

| Layer | Tables |
|---|---|
| `silver/` | `dim_date`, `dim_time_of_day`, `dim_system`, `dim_station`, `plus_p_list` |
| `gold/` | `latest_station_count`, `fct_system_capture`, `fct_daily_fleet`, `fct_episode` |
| `control/` | `computed_days` |

Each table that holds state is written with a MERGE on its key, so that a batch or a day processed twice gives the same result ([ADR-0045](../decisions/0045-catch-up-in-bounded-batches.md)):

| Table | Key | When the key exists | When it does not |
|---|---|---|---|
| `dim_station` | `station_key` | The version that stops being in force gets its `valid_to`; an inferred one is completed, keeping its key and `valid_from` ([`dim_station`](#dim_station)) | The new version is inserted |
| `latest_station_count` | `system`, `station_id` | Updated only when the incoming `captured_at` is later | Inserted |
| `fct_system_capture` | `system`, `captured_at` | Left as it is: insert only, as `station_stock` | Inserted |
| `fct_daily_fleet` | `system`, `local_date` | Replaced, so that a day computed again overwrites its row | Inserted |
| `fct_episode` | `system`, `station_id`, `episode_type`, `started_at` | Replaced, which extends a running episode | Inserted |
| `computed_days` | `table_name`, `system`, `local_date` | Left as it is | Inserted |

A change of a station processed late also rewrites `station_stock.station_key` within the capture dates it affects, the exception of DQR2 ([`station_stock`](#station_stock)), through a writer of its own in `bikesharing.shell.delta`.

The fixed dimensions and `plus_p_list` change only with the code that is deployed, never with the data that arrives: `plus_p_list` with each rebuild of the list (D7), `dim_time_of_day` with the time bands of T060.3. They are therefore written once per deployed version:

- **The version that last wrote a table is that of its rows:** their lineage column `code_version`, whose minimum and maximum the Delta log holds for each file. The run reads them from the log it already loads when it opens the table, so the check adds no read. Delta's custom table properties are not used: `deltalake` rejects any key it does not know, or drops it with `raise_if_not_exists=False` ([delta-rs › `apply_properties_to_protocol`](https://github.com/delta-io/delta-rs/blob/main/crates/core/src/kernel/models/actions.rs)).
- **When every file's minimum and maximum equal the run's version,** nothing else happens, as in nearly every run.
- **Otherwise,** in the first run after a deployment, dbt builds the table and the run overwrites it whole, in one commit, with the run's lineage. If the write fails, the rows keep the old version and the next run tries again.
- **A file with no statistics for `code_version`** counts as a different version, so the table is written again rather than left behind.
- **A rollback** to an earlier version also differs from the rows, so the tables follow the code deployed.

Options considered for writing the fixed dimensions and `plus_p_list`:

| Option | Pros | Cons |
|---|---|---|
| Once per deployed version, read from the rows' lineage in the log's statistics (chosen) | A change reaches the lakehouse with its deployment, with no manual step; no read in the runs between deployments; it follows the repeatable migrations of Flyway, applied again only when their version changes | One commit per table after each deployment, even when its rows are unchanged; more code than a manual load |
| Once per deployed version, read from the commit's custom metadata | The same result, with no dependence on the log's statistics | One more read of the log's commits per table and run; it must skip the maintenance commits, and the log's cleanup after 30 days drops the marker |
| Compared in every run | A change arrives with the next run | 96 builds and reads a day of tables that change only when the code does |
| Written only by a script of the owner, at the first load and after each change | No code in the run | A step to remember every three months and in T060.3; if it is forgotten, the lakehouse falls behind with no warning |

A table is partitioned only by a range its readers filter by ([lakehouse › Adding a table](../lakehouse.md#adding-a-table)); a small table read whole is not, since partitions would only split it into tiny files:

| Table | How it is read | Partitions |
|---|---|---|
| `dim_date`, `dim_time_of_day`, `dim_system`, `plus_p_list` | Whole; fixed between deployments | None |
| `dim_station` | Whole, in each batch; one row per version of a station | None |
| `latest_station_count` | The rows of the batch's stations, and the whole table for the published file; one row per station | None |
| `fct_daily_fleet` | One row per system and day | None |
| `computed_days` | Every day of a table and system; one row per table, system and day | None |
| `fct_system_capture` | One closed day of a system, by the daily update | `local_date`, as `station_stock` |
| `fct_episode` | The running episodes of a system, which may have started days before, and the episodes of the day, by the daily update; a period of starts, by Q3 | `local_date`, the local day of `started_at` |

- **An episode's partition is its start day,** the one value of its key that never changes: `ended_at` moves while it runs, and a partition column that changes would move the row between partitions.
- **A running episode is extended in its start day's partition.** Delta rewrites whole every file that holds a changed row, so the daily update rewrites the files of the days on which the running episodes started, found by the statistics of `is_running` in the log, and writes the day's episodes into the day's partition. Its cost follows the episodes of the day and the start days of those still running, not the length of the history.

Options considered for the partitions of `fct_episode`:

| Option | Pros | Cons |
|---|---|---|
| `local_date` of the start (chosen) | Each daily update rewrites only the days of the running episodes; Q3 reads only the days of its period; bounded reads, as ADR-0052 asks | Many small files, one or more a day |
| None | Fewest files | Once compacted, extending one running episode rewrites a file that holds most of the history, so each update's cost grows with the table; a query by period reads every file not skipped by statistics |

dbt builds each step in a DuckDB database that starts empty, with the batch's bronze files alone. What a model needs from the stored tables is read from Delta first, in one query per table that covers the whole step, and handed to dbt as a Parquet file of the run's work folder, as `station_stock_latest` is today:

| Step of the run | What dbt computes | What it reads from the lakehouse | Filter of the read |
|---|---|---|---|
| A batch of `station_information` | The new or completed versions of `dim_station` | `dim_station` | Whole, every version of every station: a small table with no partitions |
| A batch of `station_information` | The counts to relink, for `station_stock` | `station_stock` | Only the systems whose latest processed count is at or after the batch's first capture: their counts from that capture on ([`run.py`](#runpy)) |
| A batch of `station_status` | `station_stock`, with `station_key`, and `fct_system_capture` | `dim_station` | Whole, every version of every station, as for a batch of `station_information` **DI3** |
| A batch of `station_status` | Each station's latest count, for `latest_station_count` | Nothing | — (the MERGE compares `captured_at` with the stored row) |
| The first load of gold, per day | `latest_station_count` and `fct_system_capture` | `station_stock`, `processed_objects`, `dim_station` | That day's counts, with no lookback; that day's `station_status` captures, and those of the 7 days before; every version of every station ([First load of gold](#first-load-of-gold)) |
| Publishing the file | `published_station_count` | `latest_station_count`, `dim_station` | The first whole; the versions in force of the second |
| The daily update, per system and day | `fct_daily_fleet` | `fct_system_capture`, `dim_date` | That system and day |
| The daily update, per system and day | `fct_episode` | `station_stock`, `fct_episode` | That system and day of the first, with the counts of the `EPISODE_MAX_GAP` before the day; the system's episodes running when the day began of the second |

- **The episodes of a day also read the 10 min before it,** `EPISODE_MAX_GAP` of D3: R13 judges an episode's start by the station's previous count, which for the first counts of a day lies in the day before. Those counts give only that context: the episodes of their day were computed with it, and the model writes none of them.
- **A batch of `station_status` also writes `dim_station`** when it brings a station whose attributes have not arrived, the inferred member of [`dim_station`](#dim_station).
- **What is written does not depend on what was read:** each MERGE rewrites only the files that hold a row it changes and adds files for the rows it inserts. A table for which dbt returns no row is not merged, so it gets no commit.

Each new table is maintained as [lakehouse › Adding a table](../lakehouse.md#adding-a-table) sets, with its values in `settings.py`:

| Table | `CHECKPOINT_INTERVAL` | `COMPACTION_THRESHOLD` | Closed partitions | `RETENTION_MONTHS` |
|---|---|---|---|---|
| `dim_date`, `dim_time_of_day`, `dim_system`, `plus_p_list` | 1 | None | — | None |
| `dim_station` | 1 | 10 | — | None |
| `latest_station_count` | 8 | 10 | — | None |
| `fct_system_capture` | 8 | None | Compacted into one file each, as for `station_stock` | None |
| `fct_daily_fleet`, `computed_days` | 8 | 10 | — | None |
| `fct_episode` | 8 | None | Every partition the daily update leaves with more than one file is compacted into one | None |

- **Checkpoint interval:** the formula of [d010 › Checkpoint interval](d010-delta-maintenance-and-access.md#checkpoint-interval) depends on each table only through its commits per open, c/o.
  - **About 1, N = 8:** `latest_station_count` and `fct_system_capture` take one MERGE per batch, as `station_stock` does. `fct_daily_fleet`, `fct_episode` and `computed_days` are opened only by the runs of the daily update and by the daily maintenance, and each update writes its day.
  - **Far below 1, N = 1:** the fixed dimensions, `plus_p_list` and `dim_station` are opened in every run but written only by a deployment or a change of a station. The formula rounds to 1 below about 3.6 commits a day, so the value does not depend on how often stations change.
  - These ratios assume one MERGE per table per batch and per day of the daily update. If `run.py` writes in another way, it computes N again.
- **Compaction:**
  - The fixed dimensions and `plus_p_list` are written whole, so they keep one file.
  - The tables read whole take the threshold of `processed_objects`, for the same reason: each extra file is one more GetObject per read.
  - `fct_system_capture` follows `station_stock`: no reader reads its active partitions.
  - `fct_episode` is written only by the daily update, which compacts the partitions it wrote. A compacted file mixes running and finished episodes. The update then reads the whole file, but it would rewrite that file anyway, since it extends the running episode in it.
- **Retention:** no new table has a retention entry.
  - **Gold** is kept indefinitely ([ADR-0021](../decisions/0021-retention-per-layer.md)).
  - **`computed_days`:** `missing_days` starts from the earliest computed day, so deleting rows would move that start.
  - **The silver dimensions** do not grow with the captures, and gold, kept indefinitely, joins its old episodes to the old versions of `dim_station`.
- **Vacuum and log cleanup:** every new table, in the daily maintenance, with the `VACUUM_RETENTION`, `TOMBSTONE_RETENTION` and log cleanup of the existing tables.

#### Deployment

The task reaches production in two deployments with a pause between them, following expand and contract: what is new is added and checked before anything in use depends on it.

1. **First deployment: the dimensions.** They load the `station_information` captured since October 2026 in scheduled runs, with the pipeline in service and no table in use reading them, and are checked on production data. A fault in them is fixed with no pause and before any stored count is touched.
2. **Pause.** A PR removes the schedule from the Modal app and is deployed, since Modal cannot pause a schedule and gives this as the way to stop it ([Modal › Scheduling](https://modal.com/docs/guide/cron)). A run in progress ends normally. The pause starts once the run that the deployment script launches has ended and no other starts at the next scheduled time.
3. **Link.** The counts already stored are linked and checked ([Counts already stored](#counts-already-stored)).
4. **First load of gold.** The PR with the new columns of `station_stock`, gold and the published file, which also returns the schedule, is merged but not deployed yet, and the tables of gold are loaded from that code and checked ([First load of gold](#first-load-of-gold)).
5. **Second deployment: what reads the dimensions,** that is, that same code, with which the scheduled runs start again.

If the link fails, the table is restored and a PR that returns the schedule is deployed, so the pipeline goes on as after the first deployment until the link is repeated. During the pause, the heartbeat check, ALR4 and ALR8 may notify the owner, which is expected.

The second deployment is the point of no return, so it is done only once every check of the link and of the first load of gold has passed. From then on `station_stock` is not restored, since that would take away the counts written since, and a fault is corrected with a fix forward:

| Fault | Correction |
|---|---|
| A table of gold is wrong | Its calculation is fixed and the table is loaded again with `load_gold.py`; the counts are not touched |
| The pipeline does not start, or every run fails | Another PR fixes it; the capture goes on, so the pipeline catches up afterwards |
| Some counts have a wrong link | Only their `station_key` is corrected, the one column DQR2 lets change |
| Runs are cut for memory, or near their time limit | A PR raises the memory request or limit, or the CPU; a batch cut stays pending and is processed again with the same result |

Nor is the code rolled back past the second deployment: the earlier code does not know `station_key` or `is_from_archive`, so it would write counts without them, against the contract that keeps them never null.

The operation has a document of its own, `docs/designs/d016-production-rollout.md`, following the separation of a design from its runbook. It covers the rehearsal and what goes from the first deployment to the adjustment of the run's CPU and memory, when the slice runs steadily in production: each step's command, what to check, what to do if it fails, and the result. The decisions and the steps that build the code stay here, and Close keeps only the final result. It is written with the Steps, once the commands are known.

The scripts of the operation live in `pipeline/scripts/backfill/`, with a README that says what each one does, when to use it, its credentials, its commands and its checks:

| Script | What it does | After this task |
|---|---|---|
| `link_station_stock.py` | The link of the [counts already stored](#counts-already-stored) | Removed, since new counts arrive linked and the pipeline corrects late changes |
| `load_gold.py` | The [first load of gold](#first-load-of-gold), for the tables and days chosen, on a local copy or in production | Kept with its tests: T060.5 and T060.4 compute gold again from a given day, and a lost table can be rebuilt |

The run's CPU and memory start generous and are set from what production measures: **#6**

1. **Second deployment:** the memory request goes from 2048 to 4096 MiB and the limit from 4096 to 8192 MiB, and the CPU from 1 to 2 cores. The request stays at half the limit, so DuckDB, whose memory limit is set from the request ([d011 › D2](d011-modal-run-cost.md#d2-memory-request-of-2-gib-under-the-4-gib-limit)), spills to disk within it, and the limit absorbs the peaks that cannot spill. ALR21's threshold, 80% of the request, follows in the same change; ALR7's follows the limit by itself, as 80% of it. Modal bills the limit only when it is used. The one-off function, which requests its limit, reserves 8192 MiB when it is launched and keeps 1 core.
2. **Measure:** from the end of the catch-up after the pause, when DSH4's discovery backlog is drained, the owner follows the runs' peak memory (`peak_memory_mb` of `run_finished`) and CPU (Modal's container metrics) for at least one whole day, so that at least one daily update is included, and until they look consistent. The catch-up is left out, since its runs drain the captures of the pause and would inflate the peak.
3. **Adjust:** a later PR sets the memory request to that peak plus 50%, rounded up to 256 MiB, and ALR21's threshold with it, so the peak sits at 67% of the request, below the alert. The limit stays at 8192 MiB. The CPU request is set to the run's usual use while it computes, 1 core, not to its peaks: they last a few seconds and use the worker's free CPU above the request, and a run short of CPU is slower but not cut.

Options considered for the number of deployments:

| Option | Pros | Cons |
|---|---|---|
| Two, the dimensions first (chosen) | `dim_station` is proven on production data before the link depends on it; the pause holds only the link and what follows from it | Two deployments; the dimensions are not used between them |
| One | A single deployment | Code that has never run in production loads every table during the pause, and a fault in `dim_station` is found with the pipeline stopped |

Options considered for the pause:

| Option | Pros | Cons |
|---|---|---|
| Deploy the app with no schedule (chosen) | The way Modal documents; no run is cut; the app keeps its statistics in Modal, so the runs before and after can be compared | One more PR, and another if the link fails |
| Stop the app with `modal app stop`, as in [d010 › D2](d010-delta-maintenance-and-access.md#d2-existing-data-moves-to-the-new-layout-in-a-one-off-migration) | One command, with no PR | The next deployment creates another app, whose statistics start from zero; a run in progress is cut unless it is waited for |

Options considered for sizing the run:

| Option | Pros | Cons |
|---|---|---|
| Generous, then set from production (chosen) | Measures the real runs, the daily update included; no environment of its own; a run short of memory is cut and repeated, with no data lost | The generous request is paid until the adjustment |
| Measured before the second deployment, by a one-off run on a throwaway lakehouse | Sized from the start | A bucket and a token of their own, only to save the generous request for some days; it cannot measure the daily update, since it starts from empty tables |

#### First load of gold

The four tables of gold are loaded whole during the pause, from the first capture of October 2026, following Kimball's historic load, done and checked apart from the incremental one. `latest_station_count` and `fct_system_capture` never go back to earlier captures by themselves, and the other two would have to compute every day since October in one run, which Modal cuts at 10 min. **#5**

- **Who runs it:** the owner, from their own machine and with the token of the link, or another like it if that one has expired (D11, `TH4`). It calls the same calculation as the scheduled runs, so a table does not depend on which of the two filled it.
- **How the models read the stored counts:** each one reads its counts as the union of the batch's, built from bronze, and a lakehouse extract's, one of the two always the empty file. `fct_system_capture` and `latest_station_count` read `station_stock` and `station_stock_day`; `capture_volume` takes as its captures those listed in bronze and those of `processed_objects_day`, the day's `station_status` captures with their number of stations, and compares them with the 7 days before in `processed_objects_recent`. A run fills only the first of each pair and `load_gold.py` only the second, so both use one SQL and one set of unit tests, and T060.4 and T060.5 compute gold from stored counts in the same way.
- **Order:** `fct_system_capture` goes before `fct_daily_fleet`, since a day computed without its captures would stay as incomplete.
- **Which days:** `latest_station_count` and `fct_system_capture` take every day with counts, the day the pause began included, whose later captures the runs add. `fct_daily_fleet` and `fct_episode` take only the days closed for each system, by the rule of the daily update ([When gold is updated](#when-gold-is-updated)): a day recorded in `computed_days` is not computed again, so the day the pause began, still without its last captures, is left to the first daily update after the second deployment.
- **A reload of `fct_episode` runs to its last computed day:** each day goes on from the episodes running at the end of the one before, so a day computed again without those after it would leave the episodes that cross its midnight cut there. For the same reason it starts at most one day after its last computed day, with no day skipped. `load_gold.py` refuses any other range before it writes; the other tables take any range, since each of their rows comes from its own day.
- **The totals are checked against `station_stock`,** the source, so that rows that are missing are found and not only rows that are wrong: **DI7**
  - `fct_system_capture`: each capture's stations and vehicles at stations are those of its counts.
  - `latest_station_count`: each station's row is its last count.
  - `fct_daily_fleet`: the estimated fleet and the peak use of each complete day are those of its captures' counts, those with a volume drop left out.
  - `fct_episode`: every valid count of a closed day with no vehicles, or no free docks, falls in one episode of its type, and no episode holds, before its end, a valid count with some.
- **If a check fails,** the tables loaded are emptied with `load_gold.py --delete` and loaded again: they are new, and `station_stock` is only read. Loading over them would not be enough, since `fct_system_capture` only inserts and `latest_station_count` only takes a later count, so their wrong rows would stay. A daily table loses its rows of `computed_days` too, so that no day is recorded without its rows.

It is rehearsed in stages on the copy of the [link's rehearsal](#counts-already-stored), once linked, as [d008 › D8](d008-pipeline-platform-and-walking-skeleton.md#d8-first-load-in-chronological-stages) did with the first load:

| Stage | What is checked |
|---|---|
| One day | By hand with the owner, over a few stations: each row against the counts it comes from |
| One week | What goes on from one day to the next, such as an episode that crosses midnight |
| The whole history | Automatic queries over every table: days with no row, duplicates, negative durations, overlapping episodes and totals that differ from `station_stock`; also how long the load takes |

In production the whole history is loaded at once, with the code already rehearsed, and the automatic queries are run again over every table.

Options considered:

| Option | Pros | Cons |
|---|---|---|
| The four tables in the pause (chosen) | Every answer is complete and checked before the scheduled runs start again | A longer pause |
| Only `latest_station_count` and `fct_system_capture`; the rest, in the first daily update | Less to run by hand | The first update computes more than 60 days within the time of a run; if it is cut, the page is not published either |

#### Tests

The tables are checked at three levels, as the [testing strategy](../testing-strategy.md#sql-in-dbt-pipelinedbt) and [d007 › D2](d007-pipeline-design.md#d2-visualization-after-all-slices) set:

| What is checked | Data | When |
|---|---|---|
| The logic of each table | Rows written by hand in dbt unit tests, for the cases no capture may show soon, such as a gap that cuts an episode (R10) or the 25 h day of a clock change (R19) | Every PR |
| That the pipeline reads the feeds and runs from end to end | The pipeline's fixtures ([ADR-0037](../decisions/0037-test-fixtures-per-component.md)): those of `station_status` it already has, and new ones of `station_information` for both systems, trimmed by `pipeline/scripts/trim_fixtures.py` | Every PR |
| That each question has its answer | Production data, read with the lakehouse's read-only token, through one acceptance query per question (Q1, Q2, Q3, Q5), run by `pipeline/scripts/run_question_acceptance.py` | Once, after the second deployment ([Done when](#14-done-when)) |

The acceptance queries live in `pipeline/dbt/analyses/`, dbt's folder for versioned queries that build no table. They differ from the automatic queries of the [first load of gold](#first-load-of-gold): those look for faults in the tables, these show the answer to a question. Each one only shows its answer: the cases no production day may show, such as a yesterday not complete, are covered by the unit tests of the model the query reads.

dbt reads the lakehouse only through the Parquet files the shell hands it, so an acceptance query cannot be run alone. `run_question_acceptance.py` runs them the way the run builds a step, with the pipeline's own code:

1. It reads from the lakehouse, with the read-only token and the readers of `bikesharing.shell.delta`, only what each answer needs (table below), into Parquet files of its work folder.
2. It runs `dbt build` through `bikesharing.shell.dbt_runner`, with those files as variables, on the two views the queries read: `published_station_count` and `latest_fleet_use`. dbt's database is a DuckDB file of the work folder (`pipeline/dbt/profiles.yml`), so the views stay in it once dbt ends.
3. It compiles the four queries with `dbt compile`, runs each compiled query on that database and prints its answer.

| Question | Query | What it reads from the lakehouse |
|---|---|---|
| Q1 | `q1_latest_station_count.sql`, on `published_station_count` | `latest_station_count` whole and the versions in force of `dim_station`, as the publishing step |
| Q2 | `q2_feed_quality.sql` | `fct_system_capture` of the last whole local month, per system |
| Q3 | `q3_empty_and_full_episodes.sql` | `fct_episode` that started in the last whole local month, per system, and the versions in force of `dim_station` |
| Q5 | `q5_fleet_in_use.sql`, on `latest_fleet_use` | `fct_daily_fleet` whole, two rows a day, so that the view chooses the day; and `fct_system_capture` of each system's latest complete day, which bounds that read |

Its integration test runs it on local Delta tables written by the test, as `load_gold.py`'s does, and checks that each query returns its answer.

#### Model documents

Each table of the [Table map](#table-map) but `computed_days`, a control table, gets its worksheet in `docs/data-model/`, as [d005 › D28](d005-data-model.md#d28-source-field-dictionary-and-detailed-design-per-table) sets. The worksheets are written in this Plan, since they state rules, and the code is built and verified against them. A size that cannot be measured yet is given as an estimate, and an example that cannot be real yet as `—`; both are corrected from production once the table's first load is done.

- **The rules on one column** move to the worksheet of their table with their ID ([Carried-over inputs](#carried-over-inputs)), and the links that cite them are corrected. The rules of the new columns take new IDs, from TR55 on.
- **The values the model defines** stay listed in one place, [TR50](../data-model.md#dimensions), since they are the ones the page translates. TR50 becomes a table with the table, column and meaning of each value, and gains these:

| Value | Table | Column | Meaning |
|---|---|---|---|
| `Empty`, `Full` | `fct_episode` | `episode_type` | The station had no vehicles, or no free docks (D3) |
| `Unknown` | `dim_station` | `name` | The station's attributes have not arrived (R3) |

The catalogs are corrected to what this design decides:

| Document | Change |
|---|---|
| [data-quality › DQR2](../data-quality.md#facts) | Gains the exception of `station_key` ([`station_stock`](#station_stock)) |
| [data-quality › Dimensions](../data-quality.md#dimensions) | Gains DQR15, one version in force per station at each instant ([`dim_station`](#dim_station)) |
| [data-quality › Reference data](../data-quality.md#reference-data) | New section, with DQR21 to DQR23, the data tests of [`plus_p_list`](#plus_p_list) |
| [data-quality › Facts](../data-quality.md#facts), [Runs and published files](../data-quality.md#runs-and-published-files) | Gain the grain of each gold table: DQR16 to DQR18 for the facts, DQR20 for `latest_station_count` |
| [data-quality › DQM5, DQM7, DQM8, DQM9](../data-quality.md#quality-indicators) | Built in names `fct_system_capture` and the query that gives the value, `pipeline/dbt/analyses/q2_feed_quality.sql`; DQM4 is left to T060.3. DQM5 takes the frozen count from TR69 |
| [data-model › Drill-across, service and timeliness](../data-model.md#drill-across-service-and-timeliness) | Gains TR69, the frozen count (D2), shared by `fct_system_capture`, `latest_station_count` and `fct_episode` |
| [data-model › Business processes](../data-model.md#business-processes) | Q5 uses complete days (D4) |

#### Carried-over inputs

Rules of the data model that move to the worksheet of the table they describe, keeping their IDs:

| Worksheet | Rules | Origin |
|---|---|---|
| `station_stock` | TR3, TR5, TR6, TR7, TR8, TR9, TR10 | [data-model › `station_stock`](../data-model.md#station_stock) |
| `station_stock` | TR53 | [data-model › Drill-across, service and timeliness](../data-model.md#drill-across-service-and-timeliness) |
| `dim_station` | TR31, TR32, TR44 | [data-model › Dimensions](../data-model.md#dimensions); TR31 keeps only `Unknown` and null for the attributes this task builds, its municipality goes to TR56, marked for T060.6, and its +P is TR44's |
| `plus_p_list` | TR46 | [data-model › Dimensions](../data-model.md#dimensions) |

### 2.2 Decision summary

<!-- It logs decisions about the plan, including changes. Oldest first.
Entries follow .claude/rules/docs/decision-log.md (log only, change links).
- Applies to: anchor link(s) to the section where the decision is applied, named in one or two words.
- Decided at: the Status phase where it was decided (Plan, Steps), or `<phase> review` when decided while reviewing that phase.
- R: Requirement affected.
-->

| # | Applies to | Decision | Reason | R | Decided at |
|---|---|---|---|---|---|
| 1 | [Out of scope](#15-out-of-scope), [D3](#d3-empty-and-full-episodes) | The occupancy by hour of Q3 moves to T060.3; this task answers Q3 with the episodes only; following story splitting, **refines [d007 › Children](d007-pipeline-design.md#16-children)** | It adds a table to a task that already builds several, and waiting loses no history | — | Plan |
| 2 | [When gold is updated](#when-gold-is-updated) | `fct_daily_fleet`, `fct_episode` and Network changes are updated once a day, with the local day closed, instead of with each batch; following the recomputation of whole partitions in incremental models, **refines [d007 › D7, R16](d007-pipeline-design.md#d7-catch-up-in-bounded-batches)** **→ #5** | Their rows span many runs, and no answer needs them sooner | — | Plan |
| 3 | [D11](#d11-security-threats), [Done when](#14-done-when), [Counts already stored](#counts-already-stored) | The owner links the stored counts from their own machine, with a token that writes only to the lakehouse and expires after one day; following least privilege with a short-lived credential **→ #4** | The permission to write to production ends with the link, and the method has already been used in d010 | — | Plan |
| 4 | [D11](#d11-security-threats), [Done when](#14-done-when), [First load of gold](#first-load-of-gold) | The owner also loads the five tables of gold during the pause, from their own machine and with the same kind of token; following Kimball's historic load apart from the incremental one, **extends #3** **→ #5** | Every answer is complete and checked before the scheduled runs start again | — | Plan |
| 5 | [Context](#11-context), [D1](#d1-current-count-of-a-station), [When gold is updated](#when-gold-is-updated), [First load of gold](#first-load-of-gold) | Q8 leaves this task, with no task planned for it; a station missing from the feed is handled by Q1 alone; following YAGNI in vertical slicing, **refines [d002 › Q8](d002-requirements.md#guiding-questions)**, **refines [d007 › Children](d007-pipeline-design.md#16-children)**, **refines #2**, **refines #4** | Its model is the hardest of this task, it would show few changes before 2027, and bronze, kept indefinitely ([ADR-0021](../decisions/0021-retention-per-layer.md)), holds what a later answer would need | R2, R22–R26 | Plan |
| 6 | [Deployment](#deployment), [Done when](#14-done-when) | The second deployment raises the memory request to 4096 MiB, the limit to 8192 MiB and the CPU to 2 cores; after at least one whole day of production, the memory request is set to the measured peak plus 50% and the CPU request to the usual use; following right-sizing from measured use, **refines [d011 › D2](d011-modal-run-cost.md#d2-memory-request-of-2-gib-under-the-4-gib-limit)** | The run does more work, unmeasured until now; a generous request for some days costs less than an environment to measure it before, production measures the daily update too, and the request at half the limit keeps d011's margin for what DuckDB cannot spill | — | Plan review |

### 2.3 Architecture

<!-- Optional. One diagram and 2–3 sentences. -->

The tables of the [Table map](#table-map) by their names in the lakehouse, what each one is computed from and the question it answers. Every table of gold derives from `station_stock`; `fct_system_capture` also reads `capture_volume`, which marks the captures with a volume drop (DQR12), and `dim_station` gives the published file its attributes. The links of the facts to `dim_date` and `dim_time_of_day` are left out. Colours: blue for dimensions, amber for facts, grey for other tables, green for the published file.

```mermaid
flowchart LR
    subgraph silver["Silver"]
        plusp["plus_p_list"]
        calendar["dim_date<br/>dim_time_of_day<br/>dim_system"]
        station["dim_station"]
        stock["station_stock"]
        volume["capture_volume<br/>(DQR12)"]
    end
    subgraph gold["Gold"]
        latest["latest_station_count"]
        captures["fct_system_capture"]
        fleet["fct_daily_fleet"]
        episodes["fct_episode"]
    end
    file[/"latest-station-count.json"/]

    plusp --> station
    calendar --> stock
    station --> stock
    stock --> latest
    stock --> captures
    stock --> episodes
    volume --> captures
    captures --> fleet
    latest --> file
    station --> file
    file --> q1(["Q1"])
    captures --> q2(["Q2"])
    episodes --> q3(["Q3"])
    fleet --> q5(["Q5"])

    classDef dim fill:#dbeafe,stroke:#1d4ed8,color:#000
    classDef fact fill:#fef3c7,stroke:#b45309,color:#000
    classDef other fill:#e5e7eb,stroke:#4b5563,color:#000
    classDef published fill:#dcfce7,stroke:#15803d,color:#000
    class calendar,station dim
    class stock,captures,fleet,episodes fact
    class plusp,volume,latest other
    class file published
```

### 2.4 File layout

<!-- Every file and folder the task creates or modifies, documents included, as a tree: (new) or (modified), and its purpose or change in one line. A task that adds a component also lists its CI job in `.github/workflows/ci.yml` (recipe in `.claude/rules/code/ci.md`), and its version files, manifest and lockfile (`.claude/rules/code/dependencies.md`). -->

Files marked *written* were written and approved in this Plan; the build verifies the code against them ([Model documents](#model-documents)).

```text
.
├── .claude/rules/
│   ├── code/dependencies.md                          (modified, written)  Gains the row of dbt packages and their paths
│   ├── code/sql.md                                   (modified)           Unit tests' upstream relations: the seeds loaded before `dbt run --empty` **DI2**
│   └── docs/data-model.md                            (modified, written)  Type gains reference data (a dbt seed) and current state
├── .gitignore                                        (modified)           Ignores `pipeline/dbt/dbt_packages/`, where `dbt deps` installs the packages
├── contracts/
│   ├── latest-station-count.schema.json              (modified)           The new fields of each station and `stations_absent_from_latest_capture` (Published file)
│   ├── latest-station-count.json                     (modified)           Example file with the new fields
│   └── log-events.registry.json                      (modified)           The daily update's events; the failure event lists ALR1 (When gold is updated); the fixed tables' events, whose failure lists ALR1; `batch_started`, `batch_failed` and `objects_discovered` gain `feed`, with their new descriptions; `run_finished` loses `rows_inserted`
├── docs/
│   ├── architecture.md                               (modified)           `station_information` read by the pipeline, the dimensions, the four gold tables and the daily update
│   ├── data-model.md                                 (modified, written)  Q5 in Business processes (D4), Gold tables, TR50 as a table, TR69, the entity-to-worksheet table
│   ├── data-quality.md                               (modified, written)  DQR2's exception, DQR15 to DQR18, DQR20 to DQR23, Built in of DQM5, DQM7, DQM8, DQM9
│   ├── lakehouse.md                                  (modified)           A row and an entry for each new Delta table: its partitions, compaction, retention and log (Storage of the new tables)
│   ├── observability.md                              (modified)           ALR1 also fires on the fourth failed daily update and on a failed fixed table, and groups by event (R30), and its Means tells a failed batch by feed; the new events; `run_finished` without `rows_inserted`; the `feed` of `batch_started`, `batch_failed` and `objects_discovered`; REC10 by system and feed; ALR7's and ALR21's memory thresholds with the new limit and request (Deployment); ALR19's and ALR20's new baselines
│   ├── testing-strategy.md                           (modified)           The SQL checks' runs load the seeds before `dbt run --empty` **DI2**
│   ├── data-model/                                   (modified, written)  The 12 worksheets of the Table map
│   │   ├── station-stock.md                          (modified, written)
│   │   ├── dim-date.md, dim-time-of-day.md, dim-system.md, dim-station.md, plus-p-list.md   (new, written)
│   │   └── latest-station-count.md, published-station-count.md, fct-system-capture.md, fct-daily-fleet.md, latest-fleet-use.md, fct-episode.md   (new, written)
│   └── designs/d016-production-rollout.md            (new)                The runbook of the rollout, written with the Steps (Deployment)
├── monitoring/
│   ├── locals.tf                                     (modified)           `discovered_systems` without `feed`, and REC10 by system and feed; ALR21's threshold, 80% of the memory request of 4096 MiB (Deployment); ALR19's and ALR20's, twice their new baselines
│   ├── pipeline.tf                                   (modified)           ALR1 groups by event and names it in its summary (R30); DSH4's Discovery backlog panel by system and feed
│   └── tests/
│       ├── alerting_pipeline.tftest.hcl              (modified)           ALR1 fires once per event, and on the daily update's failure event; ALR19's and ALR21's new thresholds
│       ├── alerting_storage.tftest.hcl               (modified)           ALR20's new thresholds
│       ├── dsh4_pipeline.tftest.hcl                  (modified)           Peak memory draws ALR21's and ALR7's new thresholds
│       └── recording_rules.tftest.hcl                (modified)           REC10 groups by system and feed, and reads no `feed_pending`
└── pipeline/
    ├── modal_app.py                                  (modified)           The CPU at 2 cores (Deployment)
    ├── modal_image.py                                (modified)           Installs the dbt packages (`dbt deps`) when the image is built; the memory request at 4096 MiB (Deployment)
    ├── pyproject.toml                                (modified)           SQLFluff's value of each new dbt variable **DI1**
    ├── src/bikesharing/
    │   ├── core/
    │   │   ├── batching.py                           (modified)           Batches of `station_information` before those of `station_status` (Reading `station_information`)
    │   │   ├── closed_day_gold.py                    (new)                Whether a run tries the daily update of `fct_daily_fleet` and `fct_episode` (05:00 to 05:45 local) and which closed days are missing
    │   │   ├── delta_maintenance.py                  (modified)           `table_due`, whether a table with no partitions is over its threshold (`run.py`)
    │   │   ├── events.py                             (modified)           The daily update's events; `batch_started` and `batch_failed` with their feed; `objects_discovered` once per feed
    │   │   ├── published_file.py                     (modified)           The new fields and the list of absent stations, from the rows of `published_station_count` (Published file)
    │   │   ├── read_schema.py                        (modified)           `STATION_INFORMATION_COLUMNS`, the columns read from each system's `station_information` (`run.py`)
    │   │   ├── run_settings.json                     (modified)           `container_memory_mib`, the memory limit, at 8192 (Deployment)
    │   │   └── settings.py                           (modified)           The daily update's local time and attempts, read by the pipeline alone; `DIMENSION_FEEDS`, `FACT_FEEDS` and `FEEDS`, which replace `FEED`; the name and path of each new table in `TABLE_PATHS`, and its `CHECKPOINT_INTERVAL` and `COMPACTION_THRESHOLD`; `ABSENCE_LIMIT`, the 30 days of R2; `EPISODE_MAX_GAP`, the 10 min of D3
    │   ├── shell/delta.py                            (modified)           The schema, partitions, readers and MERGE of each new table; the write of the fixed dimensions and `plus_p_list` once per deployed version, checked on the log's statistics of `code_version`; the writer that relinks `station_stock.station_key`; the version, the read by time travel and the restore of the link's script
    │   ├── shell/dbt_runner.py                       (modified)           `dbt_build` on any node selection; `dbt_compile`, the compiled SQL of the acceptance queries (`dbt_runner`)
    │   ├── shell/duckdb_session.py                   (modified)           Reads the published file's rows from `published_station_count`; the extracts are written by `run.py` with its `write_parquet`
    │   └── shell/run.py                              (modified)           Runs the `station_information` batches, then the counts, then the daily update; a failed `station_information` batch or daily update does not stop the run
    ├── dbt/
    │   ├── packages.yml, package-lock.yml            (new)                `dbt_utils`, locked
    │   ├── seeds/plus_p_list.csv                     (new)                The +P list of d005 › D18, from `spikes/d005-data-model/plus-p/plus_p.csv`
    │   ├── seeds/seeds.yml                           (new)                The seed's description, tests named DQR21 to DQR23, and `column_types`, with `station_id` as `varchar` (`plus_p_list`); `fast: false` **DI2**
    │   ├── models/sources.yml                        (modified)           `station_information` of both systems; `bronze_files` and `read_columns` keyed by feed and then system; in `lakehouse_extracts`, one per field of `_Inputs` but `empty` (`run.py`) and `fct_system_capture_month`, `fct_episode_month` and `fct_daily_fleet_all` (`run_question_acceptance.py`), without `station_stock_latest`
    │   ├── models/silver/
    │   │   ├── stg_ambici__station_information.sql   (new)                AMBici's station attributes
    │   │   ├── stg_bicing__station_information.sql   (new)                Bicing's station attributes, with the `ca` name
    │   │   ├── dim_date.sql, dim_time_of_day.sql, dim_system.sql   (new)  The fixed dimensions
    │   │   ├── dim_station.sql                       (new)                Versions of each station, with `station_key`
    │   │   ├── station_stock.sql                     (modified)           `station_key` and `is_from_archive`
    │   │   ├── station_stock_relink.sql              (new)                The stored counts whose `station_key` is not that of their version in force, after a change processed late
    │   │   ├── quality/capture_volume.sql, quality.yml   (modified)       Also takes the captures of `processed_objects_day` as its own, for the first load of gold, with its unit test (First load of gold)
    │   │   └── silver.yml                            (modified)           Contracts, tests and unit tests of the new and changed models
    │   ├── models/gold/
    │   │   ├── latest_station_count.sql              (modified)           Kept in the lakehouse with an upsert (`latest_station_count`)
    │   │   ├── published_station_count.sql           (new)                A view: each station's latest count with the attributes of its version in force in `dim_station` and `is_frozen`, only the fields of R33 and R34
    │   │   ├── fct_system_capture.sql, fct_daily_fleet.sql, fct_episode.sql   (new)
    │   │   ├── latest_fleet_use.sql                  (new)                A view: each capture of each system's latest complete day, with the estimated fleet and the vehicles in use (`latest_fleet_use`); built only by the acceptance script
    │   │   └── gold.yml                              (modified)           Contracts, tests and unit tests of the gold tables
    │   ├── macros/is_frozen_count.sql                (new)                TR69, shared by `fct_system_capture`, `fct_episode` and `published_station_count`
    │   ├── tests/generic/has_exactly_values.sql, unique_with_row_count.sql   (new)  The generic tests of DQR7 and DQR9
    │   ├── tests/generic/has_one_version_in_force.sql   (new)             The generic test of DQR15 **DI2**
    │   └── analyses/                                 (new)                The acceptance queries, run by `run_question_acceptance.py` after the second deployment (Tests)
    │       └── q1_latest_station_count.sql, q2_feed_quality.sql, q3_empty_and_full_episodes.sql, q5_fleet_in_use.sql
    ├── scripts/
    │   ├── check-pipeline.sh                         (modified)           Runs `dbt deps` before dbt, for CI and local checks; `dbt seed` before `dbt run --empty` **DI2**
    │   ├── dbt_check_vars.py                         (modified)           An empty Parquet file for each new extract, with its columns **DI1**
    │   ├── generate_docs_site.py                     (modified)           Runs `dbt deps` before dbt, for the docs site; `dbt seed` before `dbt run --empty` **DI2**
    │   ├── run_question_acceptance.py                (new)                Runs the acceptance queries on production data, read with the read-only token (Tests)
    │   └── trim_fixtures.py                          (modified)           Trims the fixtures of `station_information` too
    ├── scripts/backfill/                             (new)
    │   ├── README.md                                                      What each script does, its credentials, commands and checks
    │   ├── link_station_stock.py                                          The link of the counts already stored; removed once it passes
    │   └── load_gold.py                                                   The first load of gold, and later reloads
    └── tests/
        ├── fixtures/bronze/                          (modified)           `station_information` of both systems, trimmed by `trim_fixtures.py`, and the manifest
        ├── unit/core/test_closed_day_gold.py         (new)
        ├── unit/core/                                (modified)           Tests of batching, settings, events, Delta maintenance and the published file
        ├── unit/shell/                               (modified)           `test_dbt_runner.py`: a node selection passed as given; `test_run_settings.py`: the run's CPU and memory requests
        ├── unit/scripts/test_run_question_acceptance.py  (new)            `last_whole_month`, a 31-day month and the turn of the year included
        └── integration/                              (modified)           The run with both feeds and the daily update; the readers, MERGEs and writes of the new tables, the relink of `station_stock.station_key` and the restore of the link's script (`test_delta.py`) and their hand-off to dbt (`test_duckdb_session.py`); the catalog's entry of each new table (`test_lakehouse_catalog.py`); the published file's contract; new tests of `load_gold.py`; the acceptance script on local Delta tables (`test_run_question_acceptance.py`); each new source, model and seed in the expected nodes of `test_dbt_docs_site.py`, changed by the step that adds it
```

### 2.5 Components

<!-- Optional. One subsection per component. The contract is exact, in the component's own language, never pseudocode. -->

#### `closed_day_gold`

- **Responsibility:** decides whether a run tries the daily update of `fct_daily_fleet` and `fct_episode`, whether it is the day's last attempt, and which closed days each table and system still misses ([When gold is updated](#when-gold-is-updated)).
- **Location:** `pipeline/src/bikesharing/core/closed_day_gold.py`, a pure module of the core; its settings in `pipeline/src/bikesharing/core/settings.py`.
- **Contract:**

```python
# settings.py
DAILY_UPDATE_LOCAL_TIME: Final = time(5, 0)
DAILY_UPDATE_ATTEMPTS: Final = 4
# The longest gap between two counts of a station that does not cut an episode
# (d016 D3); the daily update also reads the counts of this gap before each day
# (d016, Storage of the new tables).
EPISODE_MAX_GAP: Final = timedelta(minutes=10)


# closed_day_gold.py
def is_daily_update_run(
    started_at: datetime,
    *,
    local_time: time,
    attempts: int,
    cadence: timedelta,
    timezone: tzinfo,
) -> bool:
    """Return whether started_at, in timezone, falls within
    [local_time, local_time + attempts * cadence) of its day."""


def is_last_attempt(
    started_at: datetime,
    *,
    local_time: time,
    attempts: int,
    cadence: timedelta,
    timezone: tzinfo,
) -> bool:
    """Return whether started_at, in timezone, falls within the window's last slot,
    [local_time + (attempts - 1) * cadence, local_time + attempts * cadence):
    the attempt whose failure ALR1 counts."""


def missing_days(computed: Collection[date], *, first_open_day: date) -> list[date]:
    """Return, for one table and system, every day from the earliest in computed
    up to the day before first_open_day that is not in computed, oldest first;
    empty when computed is empty, since the first load of gold sets each
    table's first day."""
```

- **How the shell uses it:** per system, `first_open_day` comes from `delta_maintenance.first_open_day`, with the system's latest processed `station_status` capture and `LISTING_LOOKBACK`; per table and system, `computed` comes from `computed_days`.
- **The window follows the cadence:** its length is `attempts` times the cadence, so a change of cadence keeps four attempts.

#### `batching`

- **Responsibility:** splits the pending objects into batches of one feed each, those of the dimension feeds before those of the fact feeds ([Reading `station_information`](#reading-station_information)).
- **Location:** `pipeline/src/bikesharing/core/batching.py`; the feeds in `pipeline/src/bikesharing/core/settings.py`, which replace `FEED`.
- **Contract:**

```python
# settings.py
# A failed batch of a dimension feed skips that feed and the run goes on; one of
# a fact feed halts the pipeline (d016, Reading station_information).
DIMENSION_FEEDS: Final = ("station_information",)
FACT_FEEDS: Final = ("station_status",)
FEEDS: Final = DIMENSION_FEEDS + FACT_FEEDS  # processing order: dimensions before facts


# batching.py
@dataclass(frozen=True, slots=True)
class Batch:
    number: int
    feed: str  # every object of the batch is of this feed
    objects: tuple[BronzeObject, ...]


def plan_batches(
    objects: Sequence[BronzeObject], *, feeds: Sequence[str], max_objects: int
) -> list[Batch]:
    """Split the objects into batches of one feed each: every batch of feeds[0]
    first, then those of feeds[1], and so on; within a feed, oldest first and at
    most max_objects per batch; numbered from 1 across the run."""
```

- **A batch is the group of objects it lists,** of both systems, read, processed and committed together, as today; only feeds are no longer mixed. Order matters between batches, not within one.
- **`plan_batches` changes in place** rather than gaining a sibling: `run.py` is its only caller, so there is one way to plan batches.
- **A new feed** is added to `DIMENSION_FEEDS` or `FACT_FEEDS`, with no change to `batching.py` or to how `run.py` handles a failed batch.

#### `events`

- **Responsibility:** builds the events of the daily update, one per table, system and day ([When gold is updated](#when-gold-is-updated)), those of the write of a fixed table, one per table ([`run.py`](#runpy)), `objects_discovered` once per feed, and `batch_started` and `batch_failed` with the feed of their batch, since a failed batch halts the pipeline or skips its feed depending on that feed ([Reading `station_information`](#reading-station_information)).
- **Location:** `pipeline/src/bikesharing/core/events.py`; their entries in `contracts/log-events.registry.json`.
- **Contract:**

```python
def gold_day_computed(
    ts: datetime,
    *,
    table: TableName,
    system: System,
    local_date: date,
    rows: int,
    duration_s: float,
) -> Event:
    """Build ``gold_day_computed``, at info: a daily table of gold holds one more
    closed day of a system."""


def gold_day_failed(
    ts: datetime,
    *,
    table: TableName,
    system: System,
    local_date: date,
    status: Literal["retrying", "given_up"],
    error_type: str,
    error: str,
) -> Event:
    """Build ``gold_day_failed``, at warn when ``status`` is ``retrying`` (attempts
    1 to 3 of the day) and at error when it is ``given_up`` (the last attempt)."""


def fixed_table_written(
    ts: datetime, *, table: TableName, rows: int, duration_s: float
) -> Event:
    """Build ``fixed_table_written``, at info: a fixed table holds the rows of the
    deployed version."""


def fixed_table_failed(
    ts: datetime, *, table: TableName, error_type: str, error: str
) -> Event:
    """Build ``fixed_table_failed``, at error: the build or write of a fixed table
    failed, and the run ends before its batches."""


def run_finished(
    ts: datetime,
    *,
    outcome: Literal["succeeded", "failed"],
    batches: int,
    duration_s: float,
    peak_memory_mb: float,
    error_type: str | None,
    error: str | None,
) -> Event:
    """Build ``run_finished``, at info, or at error when ``outcome`` is
    ``failed``: the run's last event. The rows each table gained are in its
    ``table_merged``."""


def batch_started(ts: datetime, *, batch: Batch) -> Event:
    """Build ``batch_started``, at info, with the batch's number, feed, objects
    and first and last capture."""


def batch_failed(
    ts: datetime,
    *,
    batch: int,
    feed: str,
    reason: Literal["nodes_failed", "not_insert_only", "exception"],
    error_type: str | None,
    error: str | None,
) -> Event:
    """Build ``batch_failed``, at error: a batch of a fact feed halts the pipeline
    at it; one of a dimension feed skips that feed for the run."""


def objects_discovered(
    ts: datetime, *, feed: str, systems: Mapping[System, SystemDiscovery]
) -> Event:
    """Build ``objects_discovered``, at info, one per feed: its own fields are
    ``feed`` and the system names, each holding ``listed``, ``pending`` and
    ``full_sweep``."""
```

| Event | Level | Fields | Needs action | Alerts |
|---|---|---|---|---|
| `gold_day_computed` | `info` | `table`, `system`, `local_date`, `rows`, `duration_s` | no | — |
| `gold_day_failed` | `warn`, `error` | `table`, `system`, `local_date`, `status`, `error_type`, `error` | yes | ALR1, which selects `status` `given_up` |
| `fixed_table_written` | `info` | `table`, `rows`, `duration_s` | no | — |
| `fixed_table_failed` | `error` | `table`, `error_type`, `error` | yes | ALR1 |
| `run_finished` (modified) | `info`, `error` | `outcome`, `batches`, `duration_s`, `peak_memory_mb`, `error_type`, `error` | no | ALR7, ALR19, ALR20, ALR21, unchanged |
| `batch_started` (modified) | `info` | `batch`, `feed`, `objects`, `first_capture`, `last_capture` | no | — |
| `batch_failed` (modified) | `error` | `batch`, `feed`, `reason`, `error_type`, `error` | yes | ALR1 |
| `objects_discovered` (modified) | `info` | `feed`, `ambici`, `bicing` | no | — |

- **Labels of REC4:** `table`, `system` and `status` are already among them, so REC4 does not change (R30). `local_date` and `feed` are fields, never labels: `local_date` would grow the series with each day, and ALR1 fires and asks the same for a failed batch of either feed.
- **`batch_failed` stays at error and in ALR1** for a dimension feed too: its objects stay pending and Station's history falls behind until the cause is fixed. ALR1's Means in `docs/observability.md` states what each feed's failure stops.
- **`objects_discovered` is emitted once per feed,** each system keeping its fields, so the flattened names that REC10 reads (`ambici_pending`, `bicing_pending`) do not change: REC10 only groups by `feed` as well, from 2 series to 4, and DSH4's Discovery backlog panel draws one line per system and feed, labelled `{{system}} · {{feed}}`. A failed `station_information` batch shows as its own lines rising while the counts' stay flat. A new feed adds one event and two series, with no change to REC10.
- **A new daily table,** such as those T060.3 is likely to add, emits the same two events with its `table`; a day computed again, as T060.4 and T060.5 will do, too.
- **T060.5,** which sets failed batches aside rather than halting, changes what `batch_failed` says happens next, and keeps `feed`.

#### `published_file`

- **Responsibility:** builds `latest-station-count.json` from the rows of `published_station_count`: it splits them into the stations of their system's latest capture and the absent ones, leaves out those absent for the limit or more (R2), and writes only the fields of R33 and R34 (R35) ([Published file](#published-file)).
- **Location:** `pipeline/src/bikesharing/core/published_file.py`; the limit in `pipeline/src/bikesharing/core/settings.py`.
- **Contract:**

```python
# settings.py
# A station out of its system's feed for a month is closed for a long time or
# removed, so the published file stops listing it (d016 D1, Current count of a
# station).
ABSENCE_LIMIT: Final = timedelta(days=30)


# published_file.py
STATION_FIELDS: Final = (
    "system", "station_id",
    "num_vehicles_available", "num_docks_available", "is_renting", "is_returning",
    "last_reported", "captured_at",
    "name", "latitude", "longitude", "capacity", "has_plus_p", "is_frozen",
)
ABSENT_STATION_FIELDS: Final = (
    "system", "station_id",
    "name", "latitude", "longitude", "capacity", "has_plus_p",
    "last_seen_at",
)


def build_published_file(
    stations: Sequence[Mapping[str, object]], *, absence_limit: timedelta
) -> dict[str, object]:
    """Build the published document from the rows of ``published_station_count``.

    A station is in ``stations`` when its ``captured_at`` is its system's latest,
    the greatest ``captured_at`` among that system's rows; otherwise it is absent,
    and goes in ``stations_absent_from_latest_capture``, with ``captured_at`` as
    ``last_seen_at``, only while that latest capture minus its ``captured_at`` is
    below absence_limit. Each list holds only its fields, sorted by system and
    ``station_id``; the absent list is always present, empty when none is absent.
    ``data_instant`` is the latest ``captured_at`` of ``stations``. Every instant
    is written in RFC 3339, in UTC with ``Z``.

    Raises ValueError if there are no rows, or an instant has no time zone."""
```

- **The latest capture of each system is read from the rows themselves:** that capture lists at least one station, whose row holds it, so no other input is needed.
- **The fields are listed, not taken from the rows,** so a column the view gains reaches the file only when it is added here and to the schema (R35, TH2).
- **`validate_published_file` does not change:** the schema in `contracts/` gains the new fields and list.
- **T060.6 and T060.3,** which add the station's places and the counts by vehicle type, add their columns to the view, the field lists and the schema; the split does not change.

#### `delta`

- **Responsibility:** declares each new table, so that `ensure_tables` creates it, and adds columns to a table that already holds rows, as one step of a migration ([Storage of the new tables](#storage-of-the-new-tables), [Counts already stored](#counts-already-stored)).
- **Location:** `pipeline/src/bikesharing/shell/delta.py`; the table names and paths in `pipeline/src/bikesharing/core/settings.py`.
- **Contract:**

```python
# settings.py
type TableName = Literal[
    "station_stock",
    "processed_objects",
    "dim_date",
    "dim_time_of_day",
    "dim_system",
    "dim_station",
    "plus_p_list",
    "latest_station_count",
    "fct_system_capture",
    "fct_daily_fleet",
    "fct_episode",
    "computed_days",
]

TABLE_PATHS: Final[Mapping[TableName, str]] = {
    "station_stock": "silver/station_stock",
    "processed_objects": "control/processed_objects",
    "dim_date": "silver/dim_date",
    "dim_time_of_day": "silver/dim_time_of_day",
    "dim_system": "silver/dim_system",
    "dim_station": "silver/dim_station",
    "plus_p_list": "silver/plus_p_list",
    "latest_station_count": "gold/latest_station_count",
    "fct_system_capture": "gold/fct_system_capture",
    "fct_daily_fleet": "gold/fct_daily_fleet",
    "fct_episode": "gold/fct_episode",
    "computed_days": "control/computed_days",
}


# delta.py
# Every row of silver and gold names the run and the code version that wrote it
# (ADR-0043, Lineage at four levels).
_LINEAGE: Final = (_field("run_id", "string"), _field("code_version", "string"))

# The columns the link of the counts already stored adds to station_stock, with
# add_columns: nullable since Delta cannot add a mandatory column to a table
# with rows; the dbt contract keeps them never null (d016, station_stock).
STATION_KEY_FIELDS: Final = (
    _field("station_key", "string", nullable=True),
    _field("is_from_archive", "boolean", nullable=True),
)

# The columns of station_stock's dbt contract, in its order, with Delta's type
# for DuckDB's (d008, dbt model contracts), ending with STATION_KEY_FIELDS.
STATION_STOCK_SCHEMA: Final = Schema(
    [
        _field("system", "string"),
        _field("station_id", "string"),
        _field("captured_at", "timestamp"),
        _field("local_date", "date"),
        _field("local_minute", "short"),
        _field("num_vehicles_available", "integer", nullable=True),
        _field("num_docks_available", "integer", nullable=True),
        _field("num_vehicles_disabled", "integer", nullable=True),
        _field("num_docks_disabled", "integer", nullable=True),
        _field("is_installed", "boolean"),
        _field("is_renting", "boolean"),
        _field("is_returning", "boolean"),
        _field("last_reported", "timestamp"),
        _field("last_updated", "timestamp"),
        *_LINEAGE,
        *STATION_KEY_FIELDS,
    ]
)

DIM_DATE_SCHEMA: Final = Schema(
    [
        _field("local_date", "date"),
        _field("year", "short"),
        _field("month", "short"),
        _field("day", "short"),
        _field("iso_weekday", "short"),
        _field("is_weekend", "boolean"),
        _field("is_holiday", "boolean"),
        _field("hours_in_day", "short"),
        *_LINEAGE,
    ]
)

DIM_TIME_OF_DAY_SCHEMA: Final = Schema(
    [
        _field("local_minute", "short"),
        _field("hour", "short"),
        _field("minute", "short"),
        *_LINEAGE,
    ]
)

DIM_SYSTEM_SCHEMA: Final = Schema(
    [
        _field("system", "string"),
        _field("name", "string"),
        *_LINEAGE,
    ]
)

DIM_STATION_SCHEMA: Final = Schema(
    [
        _field("station_key", "string"),
        _field("system", "string"),
        _field("station_id", "string"),
        _field("name", "string"),
        _field("latitude", "double", nullable=True),
        _field("longitude", "double", nullable=True),
        _field("capacity", "integer", nullable=True),
        _field("has_plus_p", "boolean"),
        _field("is_inferred", "boolean"),
        _field("valid_from", "timestamp"),
        _field("valid_to", "timestamp", nullable=True),
        *_LINEAGE,
    ]
)

PLUS_P_LIST_SCHEMA: Final = Schema(
    [
        _field("station_id", "string"),
        _field("name", "string"),
        *_LINEAGE,
    ]
)

LATEST_STATION_COUNT_SCHEMA: Final = Schema(
    [
        _field("system", "string"),
        _field("station_id", "string"),
        _field("num_vehicles_available", "integer", nullable=True),
        _field("num_docks_available", "integer", nullable=True),
        _field("is_renting", "boolean"),
        _field("is_returning", "boolean"),
        _field("last_reported", "timestamp"),
        _field("captured_at", "timestamp"),
        *_LINEAGE,
    ]
)

FCT_SYSTEM_CAPTURE_SCHEMA: Final = Schema(
    [
        _field("system", "string"),
        _field("captured_at", "timestamp"),
        _field("local_date", "date"),
        _field("local_minute", "short"),
        _field("num_stations", "integer"),
        _field("num_stations_frozen", "integer", nullable=True),
        _field("num_stations_compared", "integer"),
        _field("num_stations_over_capacity", "integer"),
        _field("lateness_seconds", "double"),
        _field("num_vehicles_at_stations", "integer"),
        _field("has_volume_drop", "boolean"),
        _field("is_from_archive", "boolean"),
        *_LINEAGE,
    ]
)

FCT_DAILY_FLEET_SCHEMA: Final = Schema(
    [
        _field("system", "string"),
        _field("local_date", "date"),
        _field("is_complete", "boolean"),
        _field("estimated_fleet", "integer", nullable=True),
        _field("peak_use_captured_at", "timestamp", nullable=True),
        _field("peak_num_vehicles_in_use", "integer", nullable=True),
        *_LINEAGE,
    ]
)

FCT_EPISODE_SCHEMA: Final = Schema(
    [
        _field("system", "string"),
        _field("station_id", "string"),
        _field("episode_type", "string"),
        _field("started_at", "timestamp"),
        _field("station_key", "string"),
        _field("local_date", "date"),
        _field("local_minute", "short"),
        _field("ended_at", "timestamp"),
        _field("duration_minutes", "double"),
        _field("is_start_seen", "boolean"),
        _field("is_duration_minimum", "boolean"),
        _field("is_running", "boolean"),
        *_LINEAGE,
    ]
)

COMPUTED_DAYS_SCHEMA: Final = Schema(
    [
        _field("table_name", "string"),
        _field("system", "string"),
        _field("local_date", "date"),
        _field("computed_at", "timestamp"),
        *_LINEAGE,
    ]
)

TABLE_SCHEMAS: Final[Mapping[TableName, Schema]] = {
    "station_stock": STATION_STOCK_SCHEMA,
    "processed_objects": PROCESSED_OBJECTS_SCHEMA,
    "dim_date": DIM_DATE_SCHEMA,
    "dim_time_of_day": DIM_TIME_OF_DAY_SCHEMA,
    "dim_system": DIM_SYSTEM_SCHEMA,
    "dim_station": DIM_STATION_SCHEMA,
    "plus_p_list": PLUS_P_LIST_SCHEMA,
    "latest_station_count": LATEST_STATION_COUNT_SCHEMA,
    "fct_system_capture": FCT_SYSTEM_CAPTURE_SCHEMA,
    "fct_daily_fleet": FCT_DAILY_FLEET_SCHEMA,
    "fct_episode": FCT_EPISODE_SCHEMA,
    "computed_days": COMPUTED_DAYS_SCHEMA,
}

# Each table is partitioned by the range its readers filter by; a small table
# read whole is not (d016, Storage of the new tables).
PARTITION_COLUMNS: Final[Mapping[TableName, tuple[str, ...]]] = {
    "station_stock": ("local_date",),
    "processed_objects": ("system", "feed", "utc_date"),
    "dim_date": (),
    "dim_time_of_day": (),
    "dim_system": (),
    "dim_station": (),
    "plus_p_list": (),
    "latest_station_count": (),
    "fct_system_capture": ("local_date",),
    "fct_daily_fleet": (),
    "fct_episode": ("local_date",),
    "computed_days": (),
}

# Each date-partitioned table's date partition, and the time zone its dates are in.
DATE_PARTITION: Final[Mapping[TableName, tuple[str, tzinfo]]] = {
    "station_stock": ("local_date", LOCAL_TIMEZONE),
    "processed_objects": ("utc_date", UTC),
    "fct_system_capture": ("local_date", LOCAL_TIMEZONE),
    "fct_episode": ("local_date", LOCAL_TIMEZONE),
}


def add_columns(
    tables: Tables, table: TableName, fields: Sequence[Field], *, code_version: str
) -> None:
    """Add fields at the end of an existing table, in one commit of metadata alone.

    ``ensure_tables`` creates missing tables only, so a column added to a table
    that holds rows is a step of a migration, run once by its script before any
    writer that needs it (d016, Counts already stored). The commit's custom
    metadata names code_version.

    Raises ValueError if a field is not nullable or the table already has a
    column of its name, before any commit."""


# The columns each reader returns, those dbt's models read: never the lineage,
# which the run that writes a row sets, and never a column the table gains
# until it is added here (d010, Common table access).
_STATION_VERSION_COLUMNS: Final = (
    "station_key", "system", "station_id",
    "name", "latitude", "longitude", "capacity", "has_plus_p",
    "is_inferred", "valid_from", "valid_to",
)
_LATEST_STATION_COUNT_COLUMNS: Final = (
    "system", "station_id",
    "num_vehicles_available", "num_docks_available", "is_renting", "is_returning",
    "last_reported", "captured_at",
)
_SYSTEM_CAPTURE_COLUMNS: Final = (
    "system", "captured_at", "local_date", "local_minute",
    "num_stations", "num_stations_frozen", "num_stations_compared",
    "num_stations_over_capacity", "lateness_seconds", "num_vehicles_at_stations",
    "has_volume_drop", "is_from_archive",
)
_DAILY_FLEET_COLUMNS: Final = (
    "system", "local_date", "is_complete", "estimated_fleet",
    "peak_use_captured_at", "peak_num_vehicles_in_use",
)
_DATE_COLUMNS: Final = (
    "local_date", "year", "month", "day", "iso_weekday",
    "is_weekend", "is_holiday", "hours_in_day",
)
_STATION_STOCK_DAY_COLUMNS: Final = (
    "system", "station_id", "captured_at", "local_date", "local_minute",
    "num_vehicles_available", "num_docks_available",
    "num_vehicles_disabled", "num_docks_disabled",
    "is_installed", "is_renting", "is_returning", "last_reported", "last_updated",
    "station_key", "is_from_archive",
)
_STATION_KEY_COLUMNS: Final = (
    "system", "station_id", "captured_at", "local_date",
    "station_key", "is_from_archive",
)
_EPISODE_COLUMNS: Final = (
    "system", "station_id", "episode_type", "started_at", "station_key",
    "local_date", "local_minute", "ended_at", "duration_minutes",
    "is_start_seen", "is_duration_minimum", "is_running",
)


def station_versions(tables: Tables) -> ArrowStream:
    """Return every version of every station in dim_station, in
    _STATION_VERSION_COLUMNS: a small table with no partitions, read whole by a
    batch of either feed and by the link of the counts already stored."""


def current_station_versions(tables: Tables) -> ArrowStream:
    """Return the version in force of every station in dim_station, the one with
    no valid_to, in _STATION_VERSION_COLUMNS."""


def latest_station_counts(tables: Tables) -> ArrowStream:
    """Return every row of latest_station_count, one per station, in
    _LATEST_STATION_COUNT_COLUMNS."""


def system_captures(
    tables: Tables, system: System, local_dates: Collection[date]
) -> ArrowStream:
    """Return the rows of fct_system_capture of one system and the given local
    days, pruned by the days' partitions, in _SYSTEM_CAPTURE_COLUMNS; the daily
    update passes one day, the acceptance script a month or the latest complete
    day."""


def daily_fleet(tables: Tables) -> ArrowStream:
    """Return every row of fct_daily_fleet, two a day, in _DAILY_FLEET_COLUMNS."""


def latest_complete_day(tables: Tables, system: System) -> date | None:
    """Return the latest local_date of one system with is_complete true in
    fct_daily_fleet, or None when it has none."""


def episodes_started(
    tables: Tables, system: System, local_dates: Collection[date]
) -> ArrowStream:
    """Return the episodes of fct_episode of one system that started on the given
    local days, pruned by the days' partitions, in _EPISODE_COLUMNS."""


def dates(tables: Tables, local_dates: Collection[date]) -> ArrowStream:
    """Return the rows of dim_date of the given days, in _DATE_COLUMNS."""


def station_stock_day(
    tables: Tables,
    local_date: date,
    *,
    systems: Collection[System],
    lookback: timedelta = timedelta(0),
) -> ArrowStream:
    """Return the counts of station_stock of one local day and the given systems,
    and those captured within lookback before the day's start, pruned by the
    day's partition and, with a lookback, the day before's, in
    _STATION_STOCK_DAY_COLUMNS."""


def station_keys_since(
    tables: Tables, since: Mapping[System, datetime]
) -> ArrowStream:
    """Return the counts of station_stock of each system in since captured at or
    after its instant, in _STATION_KEY_COLUMNS; pruned by the partitions from the
    local date of the earliest instant on."""


def computed_local_dates(
    tables: Tables, table: TableName, system: System
) -> list[date]:
    """Return the local days computed_days holds for one table and system."""


def running_episodes(
    tables: Tables, system: System, local_date: date
) -> ArrowStream:
    """Return the episodes of fct_episode of one system that were running when
    local_date began, in _EPISODE_COLUMNS: those that started before it and are
    still running or ended in it or later, so that a day computed again goes on
    with the same episodes; pruned by the start days before it whose files may
    hold one, found from the log's statistics of is_running and ended_at, since
    the query engine skips no file by a boolean's statistics."""


# Each MERGE below takes rows in its table's schema order, at least one: the
# caller merges only when the model returned rows, so a table with none gets no
# commit (d016, Storage of the new tables). Each one is retried by _merge.


def _merge(
    tables: Tables,
    table: TableName,
    rows: ArrowStream | Table,
    *,
    predicate: str,
    when_matched: Literal["update_all", "ignore"] | Mapping[str, str],
    matched_condition: str | None = None,
    insert_unmatched: bool = True,
    commit_metadata: Mapping[str, str] | None = None,
    attempts: int = 3,
) -> MergeMetrics:
    """Merge rows into table on predicate: insert those with no match unless
    insert_unmatched is false; update the matched ones with every column when
    when_matched is update_all, or only the columns a mapping names, each to its
    SQL expression; and only where matched_condition holds when it is given.
    commit_metadata goes into the commit's custom metadata. A commit that
    conflicts with another writer's is retried on the run's handle refreshed
    (d008, Delta writes); merge_station_stock uses it too.

    Raises CommitFailedError if the commit still conflicts on the last attempt."""


def merge_station_versions(tables: Tables, rows: ArrowStream) -> MergeMetrics:
    """Merge the new or completed versions of dim_station on station_key: a
    matched version is replaced, which sets the valid_to of the version that
    stops being in force or completes an inferred one; a new one is inserted."""


def merge_latest_station_counts(tables: Tables, rows: ArrowStream) -> MergeMetrics:
    """Merge each station's latest count of the batch into latest_station_count on
    system and station_id: a matched row is replaced only when the incoming
    captured_at is later, so an earlier count never replaces a later one."""


def merge_system_captures(
    tables: Tables,
    rows: ArrowStream,
    *,
    first_capture: datetime,
    last_capture: datetime,
    local_dates: Collection[date],
) -> MergeMetrics:
    """Insert the batch's rows that fct_system_capture lacks, on system and
    captured_at, bounded by the batch's capture range and local dates as
    merge_station_stock is."""


def merge_daily_fleet(
    tables: Tables, rows: ArrowStream, *, system: System, local_date: date
) -> MergeMetrics:
    """Merge one system and day of fct_daily_fleet on system and local_date: a day
    computed again replaces its row."""


def merge_episodes(
    tables: Tables, rows: ArrowStream, *, system: System, start_dates: Collection[date]
) -> MergeMetrics:
    """Merge one system's episodes into fct_episode on system, station_id,
    episode_type and started_at, bounded by the local days the rows started on,
    their partitions: a matched episode is replaced, which extends a running
    one; a new one is inserted."""


def record_computed_day(
    tables: Tables,
    *,
    table: TableName,
    system: System,
    local_date: date,
    computed_at: datetime,
    run_id: str,
    code_version: str,
) -> None:
    """Record in computed_days that table holds the system's local day, with an
    insert-only MERGE on table_name, system and local_date, so writing a day
    again adds no row."""


# The tables that change only with the code deployed, written whole once per
# deployed version (d016, Storage of the new tables).
FIXED_TABLES: Final[tuple[TableName, ...]] = (
    "dim_date", "dim_time_of_day", "dim_system", "plus_p_list",
)


def stale_fixed_tables(tables: Tables, code_version: str) -> tuple[TableName, ...]:
    """Return the fixed tables that code_version did not write: those with no
    data file, or with a file whose minimum or maximum of code_version in the
    log's statistics is missing or differs from it. Reads only the log already
    loaded."""


def overwrite_fixed_table(
    tables: Tables, table: TableName, rows: ArrowStream | Table, *, attempts: int = 3
) -> None:
    """Replace every row of a fixed table with rows, in its schema order and with
    the run's lineage, in one commit; a commit that conflicts with another
    writer's is retried on the run's handle refreshed, as _merge does.

    Raises ValueError if table is not in FIXED_TABLES, before any commit.
    Raises CommitFailedError if the commit still conflicts on the last attempt."""


def relink_station_stock(
    tables: Tables,
    rows: ArrowStream,
    *,
    first_capture: datetime,
    last_capture: datetime,
    local_dates: Collection[date],
    run_id: str,
    code_version: str,
) -> MergeMetrics:
    """Set the station_key of counts already in station_stock, from rows of
    system, station_id, captured_at, local_date, station_key and
    is_from_archive, with a MERGE on system, station_id and captured_at bounded
    as merge_station_stock is. A matched count takes the incoming station_key,
    and is_from_archive only where it is null; no other column changes, its
    lineage included, and no row is inserted. The commit's custom metadata
    names run_id and code_version (d016, station_stock)."""


def table_files(tables: Tables, table: TableName) -> int:
    """Return the data files of a table with no partitions, from the log the
    run's handle holds, reading no data file."""


def compact_table(tables: Tables, table: TableName) -> CompactionMetrics:
    """Compact a table with no partitions whole, in one commit, with the table
    counted as one partition."""


def table_version(tables: Tables, table: TableName) -> int:
    """Return the table's current version, as the run's handle loaded it."""


def table_columns(tables: Tables, table: TableName) -> tuple[str, ...]:
    """Return the names of the table's columns, in order, as the run's handle
    loaded them."""


def station_stock_day_rows(
    tables: Tables, local_date: date, *, version: int | None = None
) -> ArrowStream:
    """Return every row of station_stock of one local day with every column of
    STATION_STOCK_SCHEMA that the version read has, its lineage included, pruned
    by the day's partition; of the table's version when it is given, by time
    travel, or of the current one otherwise. A version before the link lacks
    STATION_KEY_FIELDS."""


def restore_table(
    tables: Tables, table: TableName, version: int, *, code_version: str
) -> None:
    """Restore the table to version in one commit that copies no data, whose
    custom metadata names code_version; it takes away the columns added since."""


def clear_gold_table(tables: Tables, table: TableName) -> None:
    """Delete every row of a table of gold, after its rows of computed_days, so
    that a delete cut between the two never leaves a day recorded without its
    rows.

    Raises ValueError if table is not one of gold's, before any commit."""
```

- **The Delta schema follows the model's dbt contract,** column by column and in its order, as `STATION_STOCK_SCHEMA` does: DuckDB's `varchar`, `smallint`, `integer`, `double`, `timestamptz`, `date` and `boolean` are Delta's `string`, `short`, `integer`, `double`, `timestamp`, `date` and `boolean`. A column is nullable where its section says it can be null.
- **`lateness_seconds` and `duration_minutes` are `double`:** the instants they subtract hold microseconds, and an integer would need a rounding rule that no section asks for.
- **`station_key`, the first column of `dim_station`,** is the key of one version of a station, not of the station ([`dim_station`](#dim_station)).
- **`PARTITION_COLUMNS` lists every table,** with an empty tuple for one with no partitions, since `ensure_tables` reads it for each; `DATE_PARTITION` lists only the date-partitioned ones.
- **`add_columns` stays after the link,** for the later tasks that add columns to a table with rows: T060.6 the places to `dim_station`, T060.3 the counts by vehicle type. Each adds the fields to the table's schema and a step of its own that calls `add_columns`. T060.4 only fills `is_from_archive`.
- **One reader per read of [Storage of the new tables](#storage-of-the-new-tables),** each stating its range, as [lakehouse › Adding a table](../lakehouse.md#adding-a-table) asks. The shell hands each result to dbt as a Parquet file of the run's work folder, as it does today.
- **`station_stock_latest` and `_STATION_STOCK_LATEST_COLUMNS` are removed:** the published file comes from `latest_station_count`, so there is one way to read a station's latest count.
- **`dim_station` is read with no filter by station:** it has no partitions, so a filter by station would read the same file and only drop rows in memory, and the run cannot know a batch's stations before dbt reads its bronze files. A batch of either feed reads `station_versions`, every version: a version ends where the next one starts, so `dim_station` and DQR15 need each station's whole history, and a change processed late takes its place in it. **DI3**
- **`station_versions`** also serves the link of the [counts already stored](#counts-already-stored), one day at a time, and `station_stock_day` gives it the day's counts, with no lookback. The first load of `latest_station_count` in `load_gold.py` also reads `station_stock_day`, one day at a time and with no lookback, through the same MERGE as the runs; the daily update of `fct_episode` reads it with `EPISODE_MAX_GAP`.
- **Later tasks reuse the readers by day:** T060.4 and T060.5, which compute gold again from a given day, and T060.3's daily tables. T060.6 adds the places to `_STATION_VERSION_COLUMNS`.
- **One MERGE per table, with the key and the rule of [Storage of the new tables](#storage-of-the-new-tables),** and its predicate bounded by the range it writes, as `merge_station_stock` is. Their retry loop lives once, in `_merge`.
- **`merge_station_versions` serves both feeds:** a batch of `station_information` merges new and completed versions, and one of `station_status` the inferred members it brings.
- **Later tasks reuse the MERGEs:** T060.4 and T060.5 replace the days they compute again; each daily table of T060.3 adds a MERGE of its own on `_merge` and records its days with `record_computed_day`.
- **The fixed tables are checked before dbt builds them:** the run builds and overwrites only those `stale_fixed_tables` returns, so a run between deployments builds none. Delta collects statistics for the first 32 columns by default ([Delta › `delta.dataSkippingNumIndexedCols`](https://docs.delta.io/table-properties/)), and every fixed table has fewer; an integration test fixes that the check finds the version of a table just written.
- **`overwrite_fixed_table` writes even rows equal to those stored,** so the rows' lineage names the version deployed and the next run's check passes; there is no comparison of rows.
- **`table_files` and `compact_table` serve the tables with no partitions,** as `table_partitions` and `compact` serve those partitioned by date: `_compact_table` compacts such a table whole when `table_due` holds, `dim_station` in A and the gold tables with no partitions in C. **DI4**
- **T060.3 changes the rows of `dim_time_of_day`, not this mechanism:** its deployment rewrites the table. A new fixed table joins `FIXED_TABLES`.
- **`relink_station_stock` serves both links,** a change of a station processed late in a run and the [counts already stored](#counts-already-stored) one day at a time; it can change `station_key` alone of the observed row, the one exception of DQR2, and fills `is_from_archive` only in the link of the stored counts, the one time it is null.
- **A relinked count keeps the lineage of the run that observed it,** as step 5 of the link checks; who relinked it is in the commit's custom metadata.
- **`table_version`, `table_columns`, `station_stock_day_rows` and `restore_table` serve the link's script,** which reaches Delta only through this module ([ADR-0052](../decisions/0052-delta-maintenance-and-access-pattern.md)): the noted version, the check that a restore took the added columns away, the comparison of every row with the noted version, and the restore. `station_stock_day_rows` is the one reader that returns the lineage, since it feeds the check, not dbt.
- **`clear_gold_table` serves only `load_gold.py --delete`,** which the owner runs; no run calls it. `delete_partitions` deletes by date, and two tables of gold have no partitions; `restore_table` returns a whole table to a version, which in `computed_days` would take away the days of the other daily table.
- **Later tasks:** T060.4 writes `is_from_archive` true when it inserts the archive's counts, through `merge_station_stock`; a new version of a station that T060.6 adds relinks its counts through `relink_station_stock`.

#### `dbt_runner`

- **Responsibility:** runs dbt in process and returns its results as values; it now also compiles nodes that build nothing, such as the acceptance queries.
- **Location:** `pipeline/src/bikesharing/shell/dbt_runner.py`.
- **Contract:** `DbtPaths` and `DbtInvocationError` do not change; `dbt_build` takes any node selection, since each step of the run builds its own models and their parents (`run.py`).

```python
def dbt_build(
    paths: DbtPaths,
    *,
    select: str,
    variables: Mapping[str, object],
    on_node: Callable[[NodeResult], None],
) -> list[NodeResult]:
    """As today, with select any node selection of dbt, passed to --select."""


def dbt_compile(
    paths: DbtPaths, *, select: str, variables: Mapping[str, object]
) -> dict[str, str]:
    """Compile the selected nodes, such as analyses, and return each one's
    compiled SQL by node name, with every ref, source and variable resolved.

    Raises DbtInvocationError if dbt fails, such as on a parse error."""
```

- **`dbt_compile` sets the same environment as `dbt_build`,** through `_dbt_environment`, so the compiled SQL names the relations of the work folder's DuckDB file.
- **`dbt_build` runs only the data tests whose parents are all selected,** dbt's cautious indirect selection: a phase builds only part of the graph, so a test that also reads a model the phase does not build, such as DQR13 in a batch of `station_information`, is left out instead of failing on a missing table. **DI5**

#### `run.py`

- **Responsibility:** orchestrates one run: it brings the fixed tables up to the deployed version, processes the batches of each feed, keeps the tables, computes the closed days of gold and publishes the file, calling the core for every decision and `bikesharing.shell.delta` for every read and write.
- **Location:** `pipeline/src/bikesharing/shell/run.py`; the read columns of `station_information` in `pipeline/src/bikesharing/core/read_schema.py`.
- **Contract:** `run` and `RunConfig` do not change; the private functions below are new or change their signature, and those not listed keep theirs.

```python
# read_schema.py
STATION_INFORMATION_COLUMNS: Final[Mapping[System, Mapping[str, str]]]
"""The columns DuckDB reads from each system's station_information, with their
types, as STATION_STATUS_COLUMNS does for station_status."""


# run.py
# The tables each feed's batch writes, compacted after it commits (d016, run.py).
_BATCH_TABLES: Final[Mapping[str, tuple[TableName, ...]]] = {
    "station_information": ("dim_station", "station_stock", "processed_objects"),
    "station_status": (
        "dim_station", "station_stock", "fct_system_capture",
        "latest_station_count", "processed_objects",
    ),
}
# The daily tables of gold, computed in this order for each system and day.
_DAILY_TABLES: Final[tuple[TableName, ...]] = ("fct_daily_fleet", "fct_episode")


@dataclass(frozen=True, slots=True)
class _Inputs:
    """The files of the run's work folder that dbt reads, one per read of the
    lakehouse, fixed at the run's start; each step writes those it reads before
    its build. Each field is named after its lakehouse extract in
    models/sources.yml: its table, then the part it holds."""

    empty: Path
    processed_objects_recent: Path
    processed_objects_day: Path  # for the first load of gold
    dim_station_batch: Path  # for a batch of either feed
    station_stock_since: Path  # for the relink
    latest_station_count_all: Path  # for publishing
    dim_station_current: Path  # for publishing
    fct_system_capture_day: Path  # for fct_daily_fleet
    dim_date_days: Path  # for fct_daily_fleet
    station_stock_day: Path  # for fct_episode
    fct_episode_running: Path  # for fct_episode


@dataclass
class _Run:
    # ... the fields of today, but rows_added keyed by the new MERGED_TABLES
    latest_status: dict[System, datetime] = field(default_factory=dict)
    """Each system's latest processed station_status capture: that of discovery,
    moved forward by the last capture of each station_status batch committed."""


def _new_run(config: RunConfig, run_id: str, work: Path) -> _Run:
    """Return the state of a run on its work folder: its log, dbt's paths and
    the files of _Inputs. It writes nothing."""


def _execute(state: _Run, started_at: datetime) -> None:
    """Run the phases in order: the stale fixed tables, discovery, the batches
    with their compaction, the daily maintenance, the daily update and
    publishing. A failed fixed table ends it before the batches; a failed batch
    of a dimension feed skips that feed; one of a fact feed ends the batches and
    skips publishing."""


def _write_fixed_tables(state: _Run, tables: Tables) -> bool:
    """Build with dbt and overwrite each table stale_fixed_tables returns, emitting
    fixed_table_written for each; at the first that fails, fail the run with
    fixed_table_failed and return False."""


def _discover(
    state: _Run, tables: Tables, excluded: frozenset[str]
) -> list[BronzeObject]:
    """List each system and feed, emit objects_discovered once per feed, set
    state.latest_status from latest_processed and return the pending objects."""


def _commit_batch(state: _Run, tables: Tables, batch: Batch, folder: Path) -> bool:
    """Download the batch, write the dbt inputs its feed reads, build its models
    and judge them, then make its feed's writes and record processed_objects
    last; on commit, move state.latest_status forward for a station_status
    batch. Return whether it committed; a batch that fails emits batch_failed
    with its feed and fails the run."""


def _write_station_information(state: _Run, tables: Tables, batch: Batch) -> None:
    """Merge the new or completed versions dbt built into dim_station; then, when
    the build returned counts to relink, write them with relink_station_stock,
    bounded by their captures and local dates."""


def _relink_since(state: _Run, batch: Batch) -> dict[System, datetime]:
    """Return, for each system of the batch whose state.latest_status is at or
    after the batch's first capture of that system, that first capture: the
    systems whose stored counts may carry a version the batch closes. Empty when
    station_information is up to date, so station_keys_since is not called."""


def _write_station_status(state: _Run, tables: Tables, batch: Batch) -> bool:
    """Merge the inferred members into dim_station, the counts into station_stock
    and check DQR2, then fct_system_capture and latest_station_count. Return
    False, with batch_failed, when DQR2 fails, before fct_system_capture is
    written."""


def _compact(
    state: _Run,
    tables: Tables,
    written: Sequence[TableName],
    *,
    last_capture: datetime,
) -> None:
    """Compact, in each written table, what its rule leaves due; last_capture sets
    the first open day of a table in DATE_PARTITION."""


def _compact_table(
    state: _Run, tables: Tables, table: TableName, *, last_capture: datetime
) -> Event | None:
    """Compact one table's due partitions: partitions_to_compact for a table in
    DATE_PARTITION, table_due for one with no partitions. Return its event, or
    None with none due."""


def _daily_update(state: _Run, tables: Tables, started_at: datetime) -> None:
    """In a run where is_daily_update_run holds, compute each daily table's missing
    days per system, oldest first, while may_start_batch allows; emit
    gold_day_computed for each, and at the first that fails, gold_day_failed:
    given_up on is_last_attempt, which fails the run, retrying otherwise. Then
    compact the daily tables and computed_days."""


def _compute_day(
    state: _Run, tables: Tables, table: TableName, system: System, local_date: date
) -> int:
    """Write the dbt inputs of one daily table, system and day, build that table's
    model alone, merge its rows and record the day with record_computed_day;
    return the rows merged. Raises GoldBuildFailed if the build fails."""


def _build(
    state: _Run,
    select: str,
    bronze_files: Mapping[System, Sequence[str]] | None = None,
    *,
    feed: str | None = None,
) -> list[NodeResult]:
    """Run dbt build on select, a node selection of the step's models and their
    parents, logging each node and each rule it checks. The variables hand dbt
    one <field>_file per field of _Inputs, and the empty file for the extracts
    that only the acceptance script fills; bronze_files and read_columns are keyed
    by feed and then system, the batch's feed holding its files and every other
    list the empty file."""
```

- **The run's outcome is `failed` on every failure at error level,** a job's exit status stating whether it completed its work: a failed batch of either feed, a fixed table, a day `given_up`, the file or the deployment. A day `retrying` does not fail the run, as a failed maintenance task does not: the next attempt is expected to take it.
- **`_new_run` holds the lines of `run` that prepare a run,** moved with no change, so that `load_gold.py` prepares its own in the same way and calls the same `_build` and `_compute_day`: a new extract is added to `_Inputs` in one place, and a day has one calculation. The script takes its configuration from `_config`, with an empty in-memory store as bronze, which it never reads, its token's pair as secrets, and no log object, page, heartbeat, copy to Grafana or maintenance.
- **`_publish` keeps its signature:** it reads `latest_station_counts` and `current_station_versions` into their inputs, returns with no rows, and calls `build_published_file` with `settings.ABSENCE_LIMIT`.
- **Phases of a run,** in this order:
  1. **Fixed tables:** those `stale_fixed_tables` returns are built by dbt and overwritten, before any batch, since the model of `dim_station` reads `plus_p_list` ([Storage of the new tables](#storage-of-the-new-tables)). Each one written emits `fixed_table_written`. A failed build or write emits `fixed_table_failed` and ends the run there, as a failed batch of a fact feed does: no batch, maintenance, daily update or publishing runs, so no row is built on a stale dimension, and the next run tries again, since the table is still stale. It can only happen in the first run after a deployment, when the owner is watching and acts on ALR1, rolling back a faulty version.
  2. **Batches,** as `plan_batches` orders them: those of `station_information`, then those of `station_status`. A failed batch of a dimension feed skips the rest of that feed and the run goes on; one of a fact feed ends the batches and the run does not publish ([`batching`](#batching)).
  3. **Compaction** after each committed batch, of the partitions it left over their rule.
  4. **Daily maintenance,** in its run only, as today ([d010 › Daily maintenance](d010-delta-maintenance-and-access.md#daily-maintenance)).
  5. **Daily update** of gold, in the runs of its window only, whether or not a batch failed: a closed day already has all its captures processed ([When gold is updated](#when-gold-is-updated)).
  6. **Publishing,** unless a batch of a fact feed failed, so that the next run retries it first, as today.
- **Writes of a `station_status` batch,** each in its own commit, in this order: dimensions before the facts that reference them, silver before gold, data before control:
  1. `dim_station`, the inferred members the batch brings, since `station_stock` carries their `station_key`;
  2. `station_stock`, then the check of DQR2, so that a batch that breaks it fails before gold is written;
  3. `fct_system_capture` and `latest_station_count`, in either order;
  4. `processed_objects`, last, as today.
- **A batch cut between two commits** leaves its objects pending, and the next run processes them again with the same result, since each write repeated changes nothing:

  | Write | Repeated |
  |---|---|
  | `dim_station` | The inferred member already exists, so dbt returns no new version |
  | `station_stock`, `fct_system_capture` | The rows already written match and are left as they are: insert only, so DQR2 holds |
  | `latest_station_count` | A row is replaced only by a later `captured_at`, so the same count changes nothing |
  | `processed_objects` | Not yet written, so the objects are still pending |

  A cut batch publishes nothing, so the page never shows its partial state.
- **Writes of a `station_information` batch,** each in its own commit, in this order: `dim_station`, the new or completed versions; `station_stock`, the relink of the counts a change processed late affects, when there are any; `processed_objects`, last.
- **The relink is derived from the data, not from what the batch changed,** so that a batch cut after its `dim_station` commit is relinked when processed again, even though dbt then returns no new version:
  - **When it reads:** for each system of the batch whose latest processed `station_status` capture, from `latest_processed`, is at or after the batch's first capture of that system. Only then can a stored count carry the key of a version the batch closes; otherwise every stored count precedes the change, so nothing is read, as in every run where `station_information` is up to date.
  - **What it reads:** `station_keys_since`, the counts of those systems from the batch's first capture on, handed to dbt before the build.
  - **What it writes:** `station_stock_relink` returns the counts whose `station_key` is not that of their station's version in force at their `captured_at`, after the batch's versions are applied to those stored; `relink_station_stock` writes them, bounded by their range of captures and local dates. No row, no commit, so a repeated batch whose counts are already right writes nothing.
- **Compaction, after each phase that writes, of the tables it wrote** ([Storage of the new tables](#storage-of-the-new-tables)):

  | After | Tables | Rule |
  |---|---|---|
  | Each committed batch, as today | `station_stock`, `processed_objects`, `fct_system_capture` | Their closed partitions into one file each; the open ones at their threshold, if any |
  | Each committed batch | `dim_station`, `latest_station_count` | The whole table into one file once it holds more files than its threshold |
  | The daily update | `fct_daily_fleet`, `computed_days` | The same |
  | The daily update | `fct_episode` | Each partition it left with more than one file |

  - **A table with no partitions is one partition always open,** since any batch may write it: `_compact_table` takes `partitions_to_compact` for a table in `DATE_PARTITION`, and `table_due` otherwise, with the table's data files from the log already loaded, so the check reads nothing from R2.
  - **The fixed tables are never compacted:** they are written whole, in one file.

```python
# delta_maintenance.py
def table_due(files: int, *, threshold: int | None) -> bool:
    """Return whether a table with no partitions, holding files data files, is due
    for compaction: at least threshold files, as for an open partition; never
    when threshold is None."""
```

- **The daily update,** when `is_daily_update_run` holds for the run's start ([When gold is updated](#when-gold-is-updated)):
  1. **Per table and system,** each on its own: `computed` from `computed_local_dates`, the closed days from `first_open_day`, and `missing_days`, oldest first.
  2. **Per missing day,** if `may_start_batch` still allows it: the reads of [Storage of the new tables](#storage-of-the-new-tables), a dbt build of that table's model alone, its MERGE, `record_computed_day` and `gold_day_computed`. The build of `fct_episode` gets `EPISODE_MAX_GAP` as the dbt variable `episode_max_gap_minutes`, so the model's cut and the read before the day share one value.
  - **A failed day stops its table and system there,** with `gold_day_failed`, `given_up` on `is_last_attempt` and `retrying` otherwise: a day's episodes go on from the running ones of the day before, so no later day is computed past a missing one; `fct_daily_fleet` follows the same rule, so there is one.
  - **A day not started for lack of time stays missing,** and the next attempt takes it, so a catch-up of many days stays within the run's time budget ([ADR-0045](../decisions/0045-catch-up-in-bounded-batches.md)).
  - **The latest processed `station_status` capture of each system** is that of discovery, moved forward by the last capture of each `station_status` batch the run committed, so a day whose last captures arrive in the same run counts as closed.
- **Publishing** reads `latest_station_counts` and `current_station_versions`, dbt builds `published_station_count` and `build_published_file` builds the file ([`published_file`](#published_file)).
- **`MERGED_TABLES` gains `fct_system_capture` alone,** the one new table that grows with each batch, as `station_stock` does: each emits its `table_merged` at the run's end, one more line in DSH4's Rows added per run. `latest_station_count` and `dim_station` are updated rather than grown, the daily tables are counted by `gold_day_computed` and the fixed tables by `fixed_table_written`.
- **`run_finished` loses `rows_inserted`,** the sum of the merged tables, which would add counts of stations to captures of systems; no alert or recording rule reads it, and `table_merged` gives each table's rows.
- **Later tasks:** T060.5, which sets failed batches aside and returns them later, relinks through this same rule with no change to it: a batch returned late is one more case of a change processed late.

#### `run_question_acceptance.py`

- **Responsibility:** answers Q1, Q2, Q3 and Q5 on the lakehouse's data with the acceptance queries and prints each answer ([Tests](#tests)); it writes nothing to the lakehouse.
- **Location:** `pipeline/scripts/run_question_acceptance.py`; the queries in `pipeline/dbt/analyses/`.
- **Contract:**

```python
"""Run the acceptance queries of Q1, Q2, Q3 and Q5 on the lakehouse and print
each answer (d016, Tests)."""


def last_whole_month(today: date) -> list[date]:
    """Return the local days of the last whole local month before today."""


def answer_questions(
    lakehouse: Lakehouse, work_folder: Path, *, today: date
) -> dict[str, list[tuple[object, ...]]]:
    """Answer each question in work_folder: read what its query needs into
    Parquet files, build the views it reads, compile it and run it. Q1 is
    answered once and Q2, Q3 and Q5 once per system. Return each answer's rows,
    keyed by query and then system, e.g. "q5_fleet_in_use[bicing]"."""


def main() -> int:
    """Read the account ID and the lakehouse's read-only key pair from the
    environment, answer the questions in a temporary work folder and print each
    answer. With --month YYYY-MM, answer for that whole local month, passing
    the first day of the month after as today; without it, for the last whole
    month. Return 0 if every query returned rows, 1 otherwise."""
```

- **It reuses the run's own access:** `r2_lakehouse` with the read-only key pair (`LAKEHOUSE_READ_R2_ACCESS_KEY_ID`, `LAKEHOUSE_READ_R2_SECRET_ACCESS_KEY`), or `local_lakehouse` in its integration test, then `ensure_tables`, which writes nothing when every table exists, as after a deployment; the readers of `delta`; `connect` and `write_parquet` of `duckdb_session`; `dbt_build` and `dbt_compile` ([`dbt_runner`](#dbt_runner)); and `connect` again to run each compiled query on the work folder's DuckDB file.
- **Q2, Q3 and Q5 are answered one system at a time,** as the daily update computes each system on its own: each reader of `fct_system_capture` and `fct_episode` reads one system, and each extract is one file. Q1 is answered once, since its extracts are whole tables.
- **Its extracts hold the reads of [Tests](#tests):** `latest_station_count_all` and `dim_station_current` for Q1; `fct_system_capture_month` for Q2; `fct_episode_month` and `dim_station_current` for Q3; `fct_daily_fleet_all` and `fct_system_capture_day`, filled with the system's `latest_complete_day`, for Q5. Every other variable of dbt holds the empty file, as in the run.
- **`today` is a parameter,** so its tests fix the month and the latest complete day; `main` passes the current local date, or the first day after `--month`, so that the targets of the [quality catalog](../data-quality.md#quality-indicators), monthly for DQM7 and DQM9, are reviewed month by month ([Done when](#14-done-when)).
- **Later tasks:** T060.3, T060.4 and T060.5 add their queries to `analyses/` and their reads to `answer_questions`, with no change to its shape.

### 2.6 Test plan

<!-- Optional. Every requirement has at least one verification method (IADT: Inspection, Analysis, Demonstration, Test). Test is the default, at the lowest level that can verify the requirement. Another method only when no test can: Inspection for configuration or documents, Analysis for production data or measurements, Demonstration for behaviour observed end to end, such as a third-party service. -->

#### Counts of a station

| R | Method | What is verified | Level |
|---|---|---|---|
| R1 | Test | `latest_station_count` takes each station's row of its system's latest capture, a capture days old and a station out of service included, with its capture time, `is_renting` and `is_returning` | unit (dbt) |
| R1 | Test | `merge_latest_station_counts` replaces a station's row with a later count and keeps it against an earlier one, on a local Delta table | integration |
| R2 | Test | In `build_published_file`, a station missing from its system's latest capture, last seen 29 days before it, is published with no count and its last-seen time; one last seen 30 days before is not published | unit |
| R3 | Test | A count of a station with no attributes yet is stored, linked to an inferred version of `dim_station` named `Unknown`, with latitude, longitude and capacity null | unit (dbt) |
| R4 | Test | When the attributes arrive, `dim_station` completes the inferred version with the same `station_key`, and `merge_station_versions` replaces it on a local Delta table, so the earlier counts read the attributes | unit (dbt), integration |
| R5 | Test | `fct_system_capture` counts in `num_stations_frozen` a Bicing count with `last_reported` 1 h and 1 s before its capture, not one at exactly 1 h, and never an AMBici one, each count judged on its own | unit (dbt) |
| R5 | Test | `published_station_count` sets `is_frozen` on the same cases with the same outcome | unit (dbt) |
| R6 | Test | `published_station_count` publishes a frozen count with every value as stored in `latest_station_count` | unit (dbt) |

#### Empty and full episodes

| R | Method | What is verified | Level |
|---|---|---|---|
| R7 | Test | `fct_episode` records consecutive counts with no vehicles available, `is_renting` true and not frozen as one empty episode; a count with `is_renting` false or frozen starts none | unit (dbt) |
| R8 | Test | The same for a full episode: no docks available, `is_returning` true and not frozen | unit (dbt) |
| R9 | Test | An episode ends at the next count when it comes 10 min or less later, has the service flag the episode needs, is not frozen and shows a vehicle available (empty) or a dock available (full) | unit (dbt) |
| R10 | Test | One case per cut, each cutting the episode at its last count: the next count 10 min and 1 s later; the next count without the service flag; the next count frozen; no count of the station within 10 min while later counts of its system are computed. And one case that does not cut: the next count exactly 10 min later with captures of the system missing in between | unit (dbt) |
| R11 | Test | After a cut, a station still empty or full starts a new episode at its first count with the service flag and not frozen, and not at an earlier one that lacks them | unit (dbt) |
| R12 | Test | The duration runs from the first count to the count that ends the episode, or to its last count when it was cut or is still running | unit (dbt) |
| R12 | Test | A running episode that the next batch extends is replaced in `fct_episode` by `merge_episodes` with its new last count and duration, with no second row, on a local Delta table | integration |
| R13 | Test | The duration is a minimum for an episode at the start of a station's history, after a previous count 10 min and 1 s earlier, after one without the service flag, frozen, or showing none available, and for one cut or still running; it is not a minimum when both its end and its start were seen | unit (dbt) |
| R13 | Test | An episode that starts at a station's first count of a day has its start seen from a count of the day before within `episode_max_gap_minutes`, and the counts of the day before give no episode | unit (dbt) |
| R13 | Test | An episode that runs from the day before and ends in the day is not a minimum when its start was seen, and is one when it was not | unit (dbt) |
| R13 | Test | `station_stock_day` with a lookback of 10 min returns the day's counts and those of the 10 min before it, from the day before's partition, and no earlier one | integration |

#### Estimated fleet and its use

| R | Method | What is verified | Level |
|---|---|---|---|
| R14 | Test | `fct_system_capture` sums the vehicles available and, for a system whose source publishes them, the disabled ones over the stations of a capture, a frozen count included and an unknown number adding nothing | unit (dbt) |
| R15 | Test | `fct_daily_fleet` takes as a complete day's estimated fleet the most vehicles at stations in one of its captures | unit (dbt) |
| R16 | Test | `peak_num_vehicles_in_use` is the estimated fleet minus the vehicles at stations of the moment of most use | unit (dbt) |
| R16 | Test | `latest_fleet_use` gives, for each capture of the day it answers, the estimated fleet minus its vehicles at stations and their share over the estimated fleet | unit (dbt) |
| R17 | Test | The moment of most use is the capture with the fewest vehicles at stations, the earliest of two that tie | unit (dbt) |
| R18 | Test | `fct_system_capture` marks `has_volume_drop` with DQR12's verdict, and leaves unmarked a capture with fewer than 60 captures in the 7 days before it; `fct_daily_fleet` takes neither its fleet nor its moment of most use from a marked capture, the one with the most or the fewest vehicles included; `latest_fleet_use` gives it no row | unit (dbt) |
| R19 | Test | A day is complete with one capture in each of its hours, on a 24 h day and on the 23 h and 25 h days of the clock changes; it is not with one hour empty, or with an hour whose only capture has a volume drop | unit (dbt) |
| R19 | Test | `closed_day_gold` gives no local day that has not ended in the system's time zone | unit |
| R20 | Test | An incomplete day has its row in `fct_daily_fleet`, with the estimated fleet, the moment of most use and the vehicles in use null | unit (dbt) |
| R21 | Test | `latest_fleet_use` answers with yesterday when it is complete, and with the system's last complete day and its date when yesterday is not, each system on its own | unit (dbt) |

#### `plus_p_list`

| R | Method | What is verified | Level |
|---|---|---|---|
| R27 | Test | `dim_station` sets `has_plus_p` false, never null, for a station not in `plus_p_list`, one first seen after the list was built included, and true for one in it | unit (dbt) |
| R28 | Test | A row of `plus_p_list` whose station is not in the feed adds no version to `dim_station` and leaves the other stations' `has_plus_p` as they were | unit (dbt) |

#### Quality of the feeds and alerts

| R | Method | What is verified | Level |
|---|---|---|---|
| R29 | Test | `fct_system_capture` gives per capture `num_stations_frozen` from the frozen counts of R5, null for AMBici (DQM5); `lateness_seconds` as `captured_at` minus `last_updated` (DQM8); `num_stations_compared` without the +P stations, those with an unknown capacity and the Bicing ones out of service, and `num_stations_over_capacity` with the vehicles and docks, available and disabled, above the capacity (DQM9) | unit (dbt) |
| R29 | Test | `q2_feed_quality.sql` gives DQM7 as the share of minutes of the month with a real-time capture, an archive capture not counting | integration |
| R30 | Inspection | The change to `monitoring/` adds no alert rule | — |
| R31 | Inspection | The change to `monitoring/` removes no alert rule and leaves ALR6 as it was | — |
| R31 | Test | The Terraform tests of the alerts pass, ALR6's unchanged | unit (Terraform) |

#### Published answers and stored counts

| R | Method | What is verified | Level |
|---|---|---|---|
| R32 | Inspection | `run.py` publishes only `latest-station-count.json`; the gold tables are written only to the lakehouse | — |
| R33 | Test | `build_published_file` gives each station of `stations` its earlier fields with the same name and value, and its name, latitude, longitude, capacity, `has_plus_p` and `is_frozen` | unit |
| R33, R34 | Test | The published file validates against `latest-station-count.schema.json`, with both lists | integration |
| R34 | Test | An absent station of R2 goes in `stations_absent_from_latest_capture` with its system, `station_id`, attributes, `has_plus_p` and `last_seen_at`, its attributes unknown when they have not arrived | unit |
| R35 | Test | A row of `published_station_count` with extra columns, `station_key`, the validity dates and `run_id` among them, gives a file without them, in both lists | unit |
| R36 | Test | A name with markup, quotes and SQL is stored by `dim_station` only trimmed, and published by `build_published_file` with the same text | unit (dbt), unit |
| R37 | Test | The writer that relinks `station_stock.station_key` fills each count with the key of the version of its station in force at its capture, on a local Delta table | integration |
| R37 | Test | `link_station_stock.py` links a count taken before its station's first version to that version, which then starts at the count with its key, attributes and end kept | integration |
| R37 | Demonstration | `link_station_stock.py` links the copy of the rehearsal, then production, and passes its check of the link | — |
| R38 | Test | `restore_table` returns a local Delta table to a noted version, its rows and the columns added since included | integration |
| R38 | Demonstration | In the rehearsal, a check made to fail restores the whole copy to the noted version, and the script names the check | — |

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

| # | Prerequisite | Version or value | Verification |
|---|---|---|---|
| P1 | The sample of bronze objects that `trim_fixtures.py` reads ([Tests](#tests)): `spikes/cloudflare-capture-spike/data/V4/raw/`, outside Git, which holds every feed of the spike's capture | AMBici's 2026-10-19 and Bicing's 2026-10-22, the days of the fixtures in the repository | ✅ both days hold `station_status` and 24 objects of `station_information` each, one per hour |
| P2 | Room in Modal's usage limit for the generous sizing of the run until its adjustment ([Deployment](#deployment), #6) | the usage limit on Modal's billing page, unchanged | ✅ since 2026-12-01 the run spends $0.07 a day of CPU and $0.02 of memory, about $2.70 a month, so twice that stays far below the limit |

The lakehouse's read-only token is the owner's `bikesharing-owner-lakehouse-read`, which already exists and outlives the task; the one-day token that writes to the lakehouse (D11, `TH4`) is created at the link, since it expires after a day. No tool is installed on the local machine: `dbt_utils` is installed by `dbt deps` from the repository's lock.

### 3.2 Pull requests

The steps reach production in the order of [Deployment](#deployment), through five pull requests, each with `Refs` to the task's issue but the last:

| PR | Steps | What it ships | Reaches production |
|---|---|---|---|
| A | 1–13 | The dimensions | Deployed at Step 14 |
| B | 14.1, 15–17 | The data tests of `plus_p_list` named by their DQR; what the link needs; no run calls it | Merged at Step 18, with no deployment |
| Pause | 36 | The app without its schedule | Deployed at Step 36 |
| C | 19–34, 38 | What reads the dimensions | Merged at Step 39, deployed at Step 40 |
| Last | 41–43 | The targets reviewed; the run's sizing set from production; the link script removed; `Closes` the issue | Deployed after Step 43 |

`main` stays deployable as after A until the link passes, so that a failed link is followed by a deployment that returns the schedule. The rehearsals run on a local copy before the pause, the link's from `main` and the load's from C's branch, so that they measure how long the pause lasts.

### Step 1 — Fixtures of `station_information`

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `test: d016.s1 add the station_information fixtures`
- **R:** —
- **Model:** sonnet · medium
- **Review:** no

#### Scope

<!-- The result of the step. List the components, the files created or changed (code, tests, docs), and the tests from the Test plan that cover it. A reviewer should know what the diff will contain from this section alone. -->

The pipeline's fixtures gain one `station_information` object per system, so the integration tests of later steps run both feeds ([Tests](#tests)).

- `pipeline/scripts/trim_fixtures.py` (modified): also writes, for each system, the `station_information` object of the fixtures' day captured last before its first `station_status` fixture (AMBici `20261019T081745Z`, Bicing `20261022T071719Z`), trimmed to the stations of that system's `station_status` fixtures but one, so that a count with no attributes yet (R3) reaches the run; and records them in the manifest.
- `pipeline/tests/fixtures/bronze/` (modified): the two new objects, at their bronze keys, and `manifest.json`, written by the script; the `station_status` fixtures come out unchanged.

#### Reads

<!-- List of reads containing what to read (be specific with paragraph or line), what contains the read, and why it is interesting here.  -->

- `pipeline/scripts/trim_fixtures.py`, whole: how a fixture is sampled, trimmed and recorded, to extend it with a second feed.
- [ADR-0037](../decisions/0037-test-fixtures-per-component.md), Decision: what a fixture and its manifest must hold.

#### Do

<!-- Numbered actions in execution order, one verb each (write, implement, update, run). Every file named here must appear in Scope; add nothing Scope does not list. -->

1. Update `trim_fixtures.py` to read `station_information` from the sample and write its two fixtures and their manifest entries, with `FEED` replaced by the two feeds.
2. Run `uv run --directory pipeline python scripts/trim_fixtures.py <sample folder>` with P1's folder (owner, in their shell).

#### Check

<!-- command/s or verification with a yes/no result. -->

- `git status` shows the two new objects and `manifest.json` changed, and no `station_status` fixture changed.
- `uv run --directory pipeline pytest` passes.

### Step 2 — The feeds in settings and batching

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d016.s2 plan batches of one feed each, dimensions first`
- **R:** —
- **Model:** sonnet · medium
- **Review:** no

#### Scope

- `pipeline/src/bikesharing/core/settings.py` (modified): `DIMENSION_FEEDS`, `FACT_FEEDS` and `FEEDS` replace `FEED` ([`batching`](#batching)); each caller of `FEED` reads `FEEDS` or `FACT_FEEDS`, keeping today's behaviour for `station_status`.
- `pipeline/src/bikesharing/core/batching.py` (modified): `Batch.feed` and `plan_batches` with `feeds`.
- `pipeline/src/bikesharing/shell/run.py` (modified): its call to `plan_batches` passes `settings.FACT_FEEDS`, keeping today's behaviour; Step 11 passes `settings.FEEDS`.
- `pipeline/tests/unit/core/test_batching.py`, `test_settings.py` (modified): batches never mix feeds, those of `station_information` come first, numbering runs across feeds, and the feeds' constants.

#### Reads

- [`batching`](#batching): the contract.
- [Reading `station_information`](#reading-station_information): why dimensions go first.
- `grep -rn "FEED\b" pipeline/src pipeline/tests`: the callers of `FEED`.

#### Do

1. Write the tests of `plan_batches` and the settings.
2. Implement the settings and `plan_batches`, and update the callers of `FEED` and of `plan_batches`.

#### Check

- `uv run --directory pipeline pytest` passes, `test_run.py` included.

### Step 3 — Events by feed and of the fixed tables

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d016.s3 add the feed to the batch events and the fixed tables' events`
- **R:** —
- **Model:** sonnet · medium
- **Review:** no

#### Scope

- `pipeline/src/bikesharing/core/events.py` (modified): `batch_started` and `batch_failed` with `feed`, `objects_discovered` per feed, `run_finished` without `rows_inserted`, and the new `fixed_table_written` and `fixed_table_failed` ([`events`](#events)). The daily update's events come in Step 29.
- `contracts/log-events.registry.json` (modified): the same events, levels, fields and descriptions, `fixed_table_failed` listing ALR1.
- `docs/observability.md` (modified): the event catalog's rows of these events.
- `pipeline/tests/unit/core/test_events.py` (modified); `test_log_events_registry_contract.py` checks the registry unchanged in code.
- `pipeline/src/bikesharing/shell/run.py` (modified): the callers of these events, with `feed` from the batch, and `run_finished` without `rows_inserted`.
- `pipeline/tests/integration/test_run.py` (modified): its checks of `run_finished`'s `rows_inserted` removed; those of `batch_committed` stay.

#### Reads

- [`events`](#events): the contract and the table of events.
- `docs/observability.md`: `grep -n "batch_failed\|objects_discovered\|run_finished"` and the rows found, for the catalog's form.

#### Do

1. Write the tests of the changed and new events.
2. Implement them in `events.py`, and update their callers in `run.py` only as far as their signature asks, with `feed` from the batch.
3. Update the registry and the catalog in `observability.md`.

#### Check

- `uv run --directory pipeline pytest` passes, the registry's contract test included.

### Step 4 — `dbt_utils` locked and installed in checks

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `build: d016.s4 add dbt_utils, locked and installed in checks and in the Modal image`
- **R:** —
- **Model:** sonnet · low
- **Review:** no

#### Scope

- `pipeline/dbt/packages.yml` (new) and `package-lock.yml` (new, written by `dbt deps`): `dbt_utils`, at its latest release that supports the project's dbt version, as `.claude/rules/code/dependencies.md` › dbt packages sets.
- `.gitignore` (modified): ignores `pipeline/dbt/dbt_packages/`.
- `pipeline/scripts/check-pipeline.sh`, `pipeline/scripts/generate_docs_site.py` (modified): `dbt deps` before dbt.
- `pipeline/modal_image.py` (modified): runs `dbt deps` when the image is built, after the dbt project is copied, so the image holds the locked packages and a run reaches no network for them; that the image builds is checked at Step 14.

#### Reads

- `.claude/rules/code/dependencies.md`: the row of dbt packages, how they are pinned and locked.
- `pipeline/scripts/check-pipeline.sh` and `generate_docs_site.py`: where dbt is first invoked.
- `pipeline/modal_image.py`: how the dbt project enters the image.

#### Do

1. Write `packages.yml` with the version the rule gives.
2. Run `dbt deps` to write `package-lock.yml` (owner, if it is not allowed to Claude).
3. Update `.gitignore`, `check-pipeline.sh`, `generate_docs_site.py` and `modal_image.py`.

#### Check

- `bash pipeline/scripts/check-pipeline.sh` passes from a clean `dbt_packages/`, `test_platform_separation.py` included.
- `git status` does not list `pipeline/dbt/dbt_packages/`.

### Step 5 — Each phase's own dbt selection

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `refactor: d016.s5 give each run phase its own dbt node selection`
- **R:** —
- **Model:** sonnet · medium
- **Review:** no

#### Scope

Today each batch builds `--select silver` and publishing `--select gold`, every model of the folder. From Step 6 on, those folders gain models that read inputs a phase does not hand them, so each phase names what it builds, with no change of behaviour ([`dbt_runner`](#dbt_runner)):

- `pipeline/src/bikesharing/shell/dbt_runner.py` (modified): `dbt_build` passes any node selection.
- `pipeline/src/bikesharing/shell/run.py` (modified): `_build` takes the selection; a batch selects `+station_stock capture_volume schema_drift`, today's models of `silver/`, and publishing `latest_station_count`, today's one model of `gold/`. Later steps add their models to these selections.
- `pipeline/tests/unit/shell/test_dbt_runner.py` (modified): `dbt_build` passes a node selection as given.

#### Reads

- [`dbt_runner`](#dbt_runner).
- `pipeline/src/bikesharing/shell/dbt_runner.py`: `dbt_build`, with `grep -n` first; `pipeline/src/bikesharing/shell/run.py`: `_build` and its callers, with `grep -n` first.

#### Do

1. Update the test.
2. Implement the selection in `dbt_build` and `_build`.

#### Check

- `bash pipeline/scripts/check-pipeline.sh` passes, the integration tests of the run unchanged.

### Step 6 — Staging of `station_information`

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d016.s6 stage station_information of both systems`
- **R:** R36
- **Model:** sonnet · high
- **Review:** no

#### Scope

- `pipeline/src/bikesharing/core/read_schema.py` (modified): `STATION_INFORMATION_COLUMNS` ([`run.py`](#runpy)).
- `pipeline/dbt/models/sources.yml` (modified): `station_information` of both systems; `bronze_files` and `read_columns` keyed by feed and then system.
- `pipeline/src/bikesharing/shell/run.py` (modified): `_build` passes `bronze_files` and `read_columns` keyed by feed, the batch's feed holding its files and every other list the empty file.
- `pipeline/dbt/models/silver/stg_ambici__station_information.sql`, `stg_bicing__station_information.sql` (new): the attributes of D8 and TR32's Catalan name for Bicing.
- `pipeline/dbt/models/silver/silver.yml` (modified): the two models' contracts and tests, and a unit test that a name with markup, quotes and SQL is kept as text (R36).
- `pipeline/tests/unit/core/test_read_schema.py` (modified).

#### Reads

- [Reading `station_information`](#reading-station_information), [`dim_station`](#dim_station) › its columns: what is read.
- `docs/data-model/dim-station.md`: the worksheet's sources and TR rules.
- `stg_bicing__station_status.sql` and its `silver.yml` entry: the staging pattern to follow.

#### Do

1. Write the unit tests of the read columns and of the models.
2. Implement `STATION_INFORMATION_COLUMNS`, the sources, `_build`'s variables and the two models.

#### Check

- `bash pipeline/scripts/check-pipeline.sh` passes.

### Step 7 — Fixed dimensions and `plus_p_list`

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d016.s7 add dim_date, dim_time_of_day, dim_system and the +P seed`
- **R:** —
- **Model:** sonnet · high
- **Review:** no

#### Scope

- `pipeline/dbt/models/silver/dim_date.sql`, `dim_time_of_day.sql`, `dim_system.sql` (new): the rows and columns of [`dim_date`, `dim_time_of_day` and `dim_system`](#dim_date-dim_time_of_day-and-dim_system), the holidays from their two rules.
- `pipeline/dbt/seeds/plus_p_list.csv` (new), derived from `spikes/d005-data-model/plus-p/plus_p.csv`: the 57 stations of `place_type` 27 or 33, with `station_id` from `uid` and `name` from `gbfs_name`, sorted by `station_id`; `pipeline/dbt/seeds/seeds.yml` (new): description, tests and `column_types` with `station_id` as `varchar` ([`plus_p_list`](#plus_p_list)).
- `pipeline/dbt/models/silver/silver.yml` (modified): contracts and unit tests: `hours_in_day` 23 and 25 on the clock changes, a holiday on a Sunday not marked, Good Friday and Easter Monday of two years; the data tests of DQR7, DQR8 and DQR9.
- `pipeline/dbt/tests/generic/has_exactly_values.sql`, `unique_with_row_count.sql` (new): the generic tests of DQR7 and DQR9; DQR8 uses `dbt_utils.sequential_values`.

#### Reads

- [`dim_date`, `dim_time_of_day` and `dim_system`](#dim_date-dim_time_of_day-and-dim_system), [`plus_p_list`](#plus_p_list).
- `docs/data-model/dim-date.md`, `dim-time-of-day.md`, `dim-system.md`, `plus-p-list.md`: the worksheets, verified against the models.

#### Do

1. Write the unit tests.
2. Implement the three models and the seed.

#### Check

- `bash pipeline/scripts/check-pipeline.sh` passes.

### Step 8 — `dim_station`

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d016.s8 add dim_station with its versions and inferred members`
- **R:** R3, R4, R27, R28, R36
- **Model:** opus · high
- **Review:** no

#### Scope

- `pipeline/dbt/models/silver/dim_station.sql` (new): from a batch of either feed, the new or completed versions of its stations against those stored in `dim_station_batch`: inferred members for stations first seen in `station_status`, their completion when attributes arrive, a new version when an attribute or `has_plus_p` changes, the `valid_to` of the version it closes, and a change processed late placed in its history, with `station_key` from `dbt_utils.generate_surrogate_key` ([`dim_station`](#dim_station)).
- `pipeline/dbt/models/sources.yml` (modified): the `dim_station_batch` extract.
- Its variable, `dim_station_batch_file`, in every invocation of dbt, since dbt renders a source's location when it parses the project **DI1**: `pipeline/src/bikesharing/shell/run.py` (modified), `_Inputs.dim_station_batch`, a path in the work folder that `_build` passes, not yet written, as no phase selects `dim_station` until Step 11; `pipeline/scripts/dbt_check_vars.py` and `pipeline/tests/integration/test_dbt_runner.py` (modified), an empty Parquet file with its columns; `pipeline/pyproject.toml` (modified), its value for SQLFluff.
- `plus_p_list` loaded with `dbt seed` before `dbt run --empty`, since `dim_station` is the first model that reads a seed **DI2**: `pipeline/dbt/seeds/seeds.yml` (modified), `fast: false`, so that dbt inserts the rows and DuckDB, which reads only inside the work folder, does not read the file; `pipeline/scripts/check-pipeline.sh` and `generate_docs_site.py` (modified); `pipeline/tests/integration/test_dbt_runner.py` (modified), the seed in its selection; `docs/testing-strategy.md` and `.claude/rules/code/sql.md` (modified), the checks' runs.
- `pipeline/dbt/tests/generic/has_one_version_in_force.sql` (new): the generic test of DQR15, over the model's rows applied to the stored versions **DI2**.
- `pipeline/dbt/models/silver/silver.yml` (modified): contract; the data test of DQR15, one version in force per station and instant, with no gap or overlap, over the versions of `dim_station_batch` with the model's rows applied (those with the same `station_key` replaced, the new ones added), since the model alone holds only the batch's new and completed versions and a late change could overlap a stored one; unit tests of R3, R4 (the dbt half), R27, R28, R36 and the key of the example in [`dim_station`](#dim_station).

#### Reads

- [`dim_station`](#dim_station), [`plus_p_list`](#plus_p_list), [Reading `station_information`](#reading-station_information).
- `docs/data-model/dim-station.md`: the worksheet, verified against the model.
- [Test plan](#26-test-plan): the rows of R3, R4, R27, R28 and R36.

#### Do

1. Write the unit tests.
2. Implement the model and its extract.

#### Check

- `bash pipeline/scripts/check-pipeline.sh` passes.

### Step 9 — Delta tables of the dimensions

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d016.s9 store the dimensions in the lakehouse`
- **R:** R4
- **Model:** opus · medium
- **Review:** no

#### Scope

- `pipeline/src/bikesharing/core/settings.py` (modified): `TableName` and `TABLE_PATHS` with the five tables of silver, and their `CHECKPOINT_INTERVAL` and `COMPACTION_THRESHOLD` ([Storage of the new tables](#storage-of-the-new-tables)).
- `pipeline/src/bikesharing/shell/delta.py` (modified): the schemas and partitions of `dim_date`, `dim_time_of_day`, `dim_system`, `dim_station` and `plus_p_list`; `station_versions`; `_merge`, with `merge_station_stock` moved onto it; `merge_station_versions`; `FIXED_TABLES`, `stale_fixed_tables` and `overwrite_fixed_table` ([`delta`](#delta)).
- `pipeline/src/bikesharing/core/delta_maintenance.py` (modified): `table_due`.
- `pipeline/src/bikesharing/shell/run.py` (modified): `_compact_table` with `table_due`, `table_files` and `compact_table` for a table with no partitions, since the run's maintenance reaches every key of `TABLE_PATHS` **DI4**.
- `docs/lakehouse.md` (modified): a row and an entry per table.
- Tests: `tests/integration/test_delta.py` (`merge_station_versions` completes an inferred version in place, R4; `stale_fixed_tables` finds a table just written; the retry of `_merge`; `table_files` and `compact_table`, **DI4**), `test_lakehouse_catalog.py`, `tests/unit/core/test_delta_maintenance.py`; `tests/integration/test_run.py`, the daily maintenance's vacuum and log cleanup of every table **DI4**.

#### Reads

- [`delta`](#delta): the contract and its notes; [Storage of the new tables](#storage-of-the-new-tables).
- [lakehouse › Adding a table](../lakehouse.md#adding-a-table): what each new table needs.
- `pipeline/src/bikesharing/shell/delta.py`: `merge_station_stock` and `ensure_tables`, with `grep -n` first.

#### Do

1. Write the tests.
2. Implement the settings, `table_due` and the Delta access.
3. Update `lakehouse.md`.

#### Check

- `uv run --directory pipeline pytest` passes.

### Step 10 — Hand-off of the dimensions to dbt

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d016.s10 hand dbt the stored versions of the batch's stations`
- **R:** —
- **Model:** sonnet · medium
- **Review:** no

#### Scope

- `pipeline/src/bikesharing/shell/run.py` (modified): `_commit_batch` writes to `_Inputs.dim_station_batch` with `write_parquet`, as `_publish` writes its extract today, `station_versions` for a batch of either feed **DI3** (the field and its variable come from Step 8, **DI1**).
- `pipeline/tests/integration/test_run.py` (modified): after a batch of each feed, its `dim_station_batch` file holds the stored versions its feed reads.

#### Reads

- [`run.py`](#runpy): `_Inputs`.
- `pipeline/src/bikesharing/shell/run.py`: `_Inputs`, `_commit_batch`, `_publish` and `_build`, with `grep -n` first.

#### Do

1. Write the test.
2. Implement the hand-off.

#### Check

- `bash pipeline/scripts/check-pipeline.sh` passes.

### Step 11 — The run reads `station_information` and writes the dimensions

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d016.s11 process station_information and write the dimensions in each run`
- **R:** —
- **Model:** opus · high
- **Review:** code

#### Scope

- `pipeline/src/bikesharing/shell/run.py` (modified), of [`run.py`](#runpy) only what A needs:
  - the fixed tables phase, `_write_fixed_tables`;
  - `_discover` per feed; batches of both feeds, `plan_batches` called with `settings.FEEDS`; a failed `station_information` batch skips its feed and the run goes on;
  - `_write_station_information`, which merges `dim_station` and then records `processed_objects`; the relink comes in Step 20;
  - `_write_station_status`, which merges the inferred members into `dim_station` before `station_stock`;
  - `_BATCH_TABLES`, with `dim_station` (its `_compact_table` with `table_due` comes from Step 9, **DI4**);
  - the selections of Step 5 extended: the fixed tables select `dim_date dim_time_of_day dim_system plus_p_list`; a `station_information` batch `+dim_station`; a `station_status` batch adds `+dim_station`, for its inferred members.
- `docs/architecture.md` (modified): `station_information` read by the pipeline, the dimensions, and a run's phases.
- `pipeline/tests/integration/test_run.py` (modified): a run on the fixtures writes the fixed tables once and not again in a second run of the same version, processes both feeds, gives the trimmed-out station an inferred version, and goes on with the counts when a `station_information` batch fails.

#### Reads

- [`run.py`](#runpy): phases, writes of each batch and their order.
- [Reading `station_information`](#reading-station_information).
- `pipeline/src/bikesharing/shell/run.py`: `_execute`, `_commit_batch` and `_discover`, with `grep -n` first.
- `docs/architecture.md`: the pipeline's section, with `grep -n` first.

#### Do

1. Write the integration tests.
2. Implement the run's changes.
3. Update `architecture.md`.

#### Check

- `bash pipeline/scripts/check-pipeline.sh` passes.

### Step 12 — Monitoring by feed and by event

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d016.s12 group the pipeline's alert by event and the backlog by feed`
- **R:** R30, R31
- **Model:** sonnet · medium
- **Review:** code

#### Scope

- `monitoring/locals.tf` (modified): `discovered_systems` takes the registry fields of `objects_discovered` except `feed`, which names the event's feed and not a system; REC10 adds `feed` to its `labels`, so it groups by system and feed ([`events`](#events)).
- `monitoring/pipeline.tf` (modified): ALR1 groups by event and names it in its summary; DSH4's Discovery backlog panel draws one line per system and feed, labelled `{{system}} · {{feed}}` ([`events`](#events)). No alert rule added or removed.
- `docs/observability.md` (modified): ALR1's Means tells what a failed batch of each feed stops, and that it also fires on `fixed_table_failed`; REC10 by system and feed.
- `monitoring/tests/alerting_pipeline.tftest.hcl` (ALR1 fires once per event, on `fixed_table_failed` too), `recording_rules.tftest.hcl` (REC10 by system and feed, and its expression reads `ambici_pending` and `bicing_pending` and no `feed_pending`), `dsh4_pipeline.tftest.hcl` (the panel's legend) (modified).

#### Reads

- [`events`](#events): Labels of REC4 and `objects_discovered`.
- `monitoring/locals.tf`: `discovered_systems` and REC10, with `grep -n` first.
- `monitoring/pipeline.tf`: ALR1 and the panel, with `grep -n` first.
- `docs/observability.md`: ALR1 and REC10, with `grep -n` first.

#### Do

1. Write the Terraform tests.
2. Update `locals.tf`, `pipeline.tf` and `observability.md`.

#### Check

- `bash monitoring/scripts/check-monitoring.sh` passes.
- Inspection (R30, R31): the diff of `monitoring/` adds and removes no alert rule, and leaves ALR6 as it was.

### Step 13 — Runbook of the rollout

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `docs: d016.s13 write the runbook of the production rollout`
- **R:** —
- **Model:** opus · medium
- **Review:** no

#### Scope

- `docs/designs/d016-production-rollout.md` (new): one section per Owner step of this design, from Step 14 to Step 42, in order: its command, what to check, what to do if it fails, and a Result line filled during the rollout ([Deployment](#deployment)). It also holds the contingency of a failed link and the corrections of a fault after the second deployment.

#### Reads

- [Deployment](#deployment), [Counts already stored](#counts-already-stored), [First load of gold](#first-load-of-gold).
- The Do and Check of Steps 14 to 42.
- `pipeline/scripts/deploy.sh`: the deployment command.

#### Do

1. Write the runbook.

#### Check

- Each Owner step of this design has its section, and each command in it exists in the repository, is specified in a later step's Scope (`link_station_stock.py` in Step 17, `load_gold.py` in Step 32, `run_question_acceptance.py` in Step 34), or is in Modal's or R2's documented CLI.

### Step 14 — A merged and deployed; the dimensions checked

- **Status:** ✅ done
- **Who:** Owner
- **Commit:** `docs: d016.s14 record the first deployment of the dimensions`
- **R:** —
- **Model:** sonnet · medium
- **Review:** no
- **Records:** the deployment's date, the tables the first run's `fixed_table_written` names, and when DSH4's Discovery backlog of `station_information` reached 0 for each system.

#### Scope

A in production, following `d016-production-rollout.md` › First deployment: the PR merged, the pipeline deployed, `terraform apply` of `monitoring/`, and the dimensions loaded from the `station_information` captured since October 2026 by the scheduled runs.

#### Reads

- `d016-production-rollout.md` › First deployment.

#### Do

1. Push the branch, open the PR with `Refs` to the task's issue, and merge it by rebase once its checks pass.
2. Run the one-off app from the updated `main`, with the runbook's command, to check that the image builds with the dbt packages and a run passes on it.
3. Deploy with `pipeline/scripts/deploy.sh`.
4. Run `terraform apply` in `monitoring/`.
5. Follow the runs until DSH4's Discovery backlog of `station_information` reaches 0 for both systems.

#### Check

- The first run emits `fixed_table_written` for the four fixed tables, and the next one none.
- No `batch_failed` or `fixed_table_failed` since the deployment, and ALR1 has not fired.
- DSH4's `station_information` lines reach 0 and the `station_status` ones stay as before.

### Step 14.1 — Data tests of `plus_p_list` named by their DQR

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `fix: d016.s14.1 name the data tests of plus_p_list by their DQR`
- **R:** —
- **Model:** sonnet · low
- **Review:** no

#### Scope

- `docs/data-quality.md` (modified): a new section, Reference data, after Dimensions, holds DQR21, `plus_p_list` shall list each station once (uniqueness, error); DQR22, every row of `plus_p_list` shall name its station (completeness, error); DQR23, every row of `plus_p_list` shall have a name (completeness, error).
- `pipeline/dbt/seeds/seeds.yml` (modified): the `name` of each data test of `plus_p_list` is its DQR: `unique` of `station_id` DQR21, `not_null` of `station_id` DQR22, `not_null` of `name` DQR23.
- `pipeline/tests/integration/test_dbt_runner.py` and `pipeline/tests/integration/test_run.py` (modified): the nodes and rules they expect name the three tests by their DQR.

#### Reads

- `.claude/rules/code/sql.md` › Testing: a data test's `name` is its rule's ID.
- `docs/data-quality.md` › Dimensions: the form of a row, which the new section repeats.
- `pipeline/dbt/seeds/seeds.yml`: the three tests, which Step 7 wrote with no name.

#### Do

1. Add the Reference data section with the three rows, citing this design's [`plus_p_list`](#plus_p_list) like DQR15 does.
2. Name the three tests.

#### Check

- `bash pipeline/scripts/check-pipeline.sh` passes, and its `dbt build` names the three tests DQR21, DQR22 and DQR23.
- `grep -rn "DQR2[123]" docs pipeline` finds each ID in the catalog and in `seeds.yml`.

### Step 15 — Delta access of the link

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d016.s15 add the table access that links the stored counts`
- **R:** R37, R38
- **Model:** opus · medium
- **Review:** no

#### Scope

`main` stays deployable as after A: nothing here is called by a run, and `STATION_STOCK_SCHEMA` gains its two columns only in Step 19.

- `pipeline/src/bikesharing/shell/delta.py` (modified), from [`delta`](#delta): `add_columns`; `station_stock_day`, with its lookback, and `_STATION_STOCK_DAY_COLUMNS`, `station_key` and `is_from_archive` included, which the link reads null after `add_columns`; `relink_station_stock`; `table_version`, `station_stock_day_rows` and `restore_table`; and `STATION_KEY_FIELDS`, the fields of `station_key` and `is_from_archive`, which the link adds and Step 19 appends to `STATION_STOCK_SCHEMA`.
- `pipeline/tests/integration/test_delta.py` (modified): `add_columns` adds nullable fields in one commit and refuses a mandatory or existing one before any commit; `relink_station_stock` fills each count with the key of its station's version in force at its capture, `is_from_archive` only where null, and changes no other column or lineage (R37); `restore_table` returns a table to a noted version, its rows and the columns added since included (R38); `station_stock_day` with a lookback of 10 min returns the day's counts and those of the 10 min before it, and no earlier one (R13); `station_stock_day_rows` reads a noted version by time travel.

#### Reads

- [`delta`](#delta): the contracts of these functions and their notes.
- [Counts already stored](#counts-already-stored): the link's steps they serve.

#### Do

1. Write the integration tests.
2. Implement the functions.

#### Check

- `uv run --directory pipeline pytest tests/integration/test_delta.py` passes.

### Step 16 — `station_stock_relink`

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d016.s16 find the counts whose station key is not that of their version`
- **R:** R37
- **Model:** opus · medium
- **Review:** no

#### Scope

- `pipeline/dbt/models/silver/station_stock_relink.sql` (new): from the counts of `station_stock_since` and the versions of `dim_station_batch` with those `dim_station` builds applied, the counts whose `station_key` is not that of their station's version in force at `captured_at`, with that key and `is_from_archive` false where it is null ([`run.py`](#runpy)). A count with no key yet is one of them, so the link of the counts already stored is this same model with no batch: every count of the day comes out with its key.
- `pipeline/dbt/models/sources.yml` (modified): the `station_stock_since` extract, in `_STATION_KEY_COLUMNS`.
- Its variable, `station_stock_since_file`, in every invocation of dbt, since dbt renders a source's location when it parses the project **DI1**: `pipeline/src/bikesharing/shell/run.py` (modified), `_Inputs.station_stock_since`, a path in the work folder that `_build` passes, not yet written, as no phase selects `station_stock_relink` until Step 20; `pipeline/scripts/dbt_check_vars.py` and `pipeline/tests/integration/test_dbt_runner.py` (modified), an empty Parquet file with its columns; `pipeline/tests/integration/test_run.py` and `test_parallel_run.py` (modified), the path in their inputs; `pipeline/tests/integration/test_dbt_docs_site.py` (modified), the extract and the model among the page's nodes; `pipeline/pyproject.toml` (modified), its value for SQLFluff.
- `pipeline/dbt/models/silver/silver.yml` (modified): contract; unit tests: a count before and after a change processed late, a count already right gives no row, a count with no key gets its key and `is_from_archive` false.

#### Reads

- [`run.py`](#runpy): The relink is derived from the data.
- [`dim_station`](#dim_station): A change processed late.

#### Do

1. Write the unit tests.
2. Implement the model and its extract.

#### Check

- `bash pipeline/scripts/check-pipeline.sh` passes.

### Step 17 — Link script

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d016.s17 add the script that links the stored counts`
- **R:** R37, R38
- **Model:** opus · high
- **Review:** code and security

#### Scope

- `pipeline/scripts/backfill/link_station_stock.py` (new), the steps of [Counts already stored](#counts-already-stored) after the pause:
  - `main()`: on R2, it refuses unless the working tree is clean, untracked files included, and HEAD is `origin/main`, and takes HEAD's full SHA as its code version, as d010's migration did; it reads `BACKFILL_R2_ACCESS_KEY_ID` and `BACKFILL_R2_SECRET_ACCESS_KEY` and builds the lakehouse with `r2_lakehouse`. With `--local <folder>` it works on a local copy with `local_lakehouse`, from any commit. `--inject-failure <check>`, accepted only with `--local`, makes that check fail, for the rehearsal's demonstration of R38. It exits non-zero naming each failed check.
  - `link`: prints the noted version of `station_stock` first; adds `STATION_KEY_FIELDS` with `add_columns`; for each local day with counts, oldest first, reads `station_versions` and `station_stock_day` with no lookback, moves the start of each first version that is later than its station's first count back to that count, with `merge_station_versions`, its lineage naming the script's run and code version, builds `station_stock_relink` with dbt through `duckdb_session` and `dbt_runner`, and writes its rows with `relink_station_stock`; then checks every row against the noted version with `station_stock_day_rows`, and the link (step 6 of [Counts already stored](#counts-already-stored)): no count has `station_key` or `is_from_archive` null, and `station_stock_relink` built again for each day returns no row; on any failed check, restores the noted version with `restore_table`.
  - `--restore <version>`: for a link cut halfway, which never reached its checks, restores `station_stock` to the noted version with `restore_table`, and checks that the table is at it, without the two columns; it links nothing.
  - every commit to `station_stock` carries the code version in its custom metadata; the rows it writes to `dim_station` carry it in their lineage.
- `pipeline/src/bikesharing/shell/delta.py` and `pipeline/tests/integration/test_delta.py` (modified), from [`delta`](#delta): `add_columns` takes `code_version` and its commit names it; `table_columns` returns a table's columns.
- `pipeline/scripts/check-pipeline.sh` (modified): mypy also checks the script, as it did d010's migration.
- `pipeline/scripts/backfill/README.md` (new): what each script of the folder does and when, its credentials, commands and checks; `load_gold.py` joins it in Step 32.
- `pipeline/tests/integration/test_link_station_stock.py` (new), on local Delta tables: a link that passes leaves every count linked and every other value unchanged (R37); a count taken before its station's first version is linked to that version, which then starts at the count with its key, attributes and end kept (R37); one case per check made to fail, a count left with no key and a count left with another version's key included, each naming its check and restoring the noted version, the added columns removed (R38); a link cut after some days, restored with `--restore` to its noted version, is back at it without the two columns, and run again passes.

#### Reads

- [Counts already stored](#counts-already-stored), [D11](#d11-security-threats) › `TH3` and `TH4`.
- [`delta`](#delta): the functions the script calls, `add_columns` and `table_columns` among them.
- [d010 › Migration](d010-delta-maintenance-and-access.md#migration): the code check, credentials and restore to follow.
- [`run_question_acceptance.py`](#run_question_acceptancepy): how a script reuses `duckdb_session` and `dbt_runner`.

#### Do

1. Write the integration tests.
2. Implement the script.
3. Write the README.

#### Check

- `bash pipeline/scripts/check-pipeline.sh` passes.

### Step 18 — B merged; rehearsal of the link on a local copy

- **Status:** ✅ done
- **Who:** Owner, guided by Claude
- **Commit:** —
- **R:** R37, R38
- **Model:** sonnet · medium
- **Review:** no
- **Records:** how long the link of the copy took, its number of days and counts, and the result of each check, of the injected failure and of the cut and restore.

#### Scope

B merged, the lakehouse's read-only token set in rclone, and the link rehearsed on a copy, following `d016-production-rollout.md` › Rehearsal of the link.

#### Reads

- `d016-production-rollout.md` › Rehearsal of the link.
- `pipeline/scripts/backfill/README.md`.

#### Do

1. Push B's branch, open the PR with `Refs` to the task's issue, and merge it by rebase once its checks pass. No deployment: no run calls B's code.
2. Set the owner's R2 API token `bikesharing-owner-lakehouse-read`, Object Read only on `bikesharing-lakehouse` alone, as the credentials of the rclone remote `r2-prod`.
3. Download the prefixes `silver/` and `control/` of `bikesharing-lakehouse` with rclone, from a listed snapshot, to a local folder outside the repository.
4. Run `link_station_stock.py --local <folder>` from the updated `main`, on a copy of that folder.
5. Run it again on a fresh copy with `--inject-failure`, for one check.
6. On another fresh copy, cut a link halfway, restore it with `--restore`, and link it again.

#### Check

- The first run passes every check and every count of the copy has its `station_key` and `is_from_archive`.
- The second names the injected check, and the copy is back at its noted version, without the two columns.
- The restore of the cut link leaves the copy at its noted version, without the two columns, and the link repeated on it passes.

### Step 19 — `station_stock` linked

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d016.s19 link each new count to its station's version`
- **R:** R3, R37
- **Model:** opus · medium
- **Review:** no

#### Scope

From here on, C's branch, created from `main` after B: its code needs the link done before it is deployed.

- `pipeline/dbt/models/silver/station_stock.sql` (modified): `station_key`, of the station's version in force at `captured_at` among those of `dim_station_batch` and the inferred members `dim_station` builds for the batch, and `is_from_archive` false ([`station_stock`](#station_stock)).
- `pipeline/dbt/models/silver/silver.yml` (modified): both columns in the contract, never null; unit tests: a count of a station with no attributes yet is linked to its inferred version (R3), and a count after a change to the new version.
- `pipeline/src/bikesharing/shell/delta.py` (modified): `STATION_STOCK_SCHEMA` ends with `STATION_KEY_FIELDS`; the existing readers of `station_stock` as [`delta`](#delta) lists them (`_STATION_STOCK_DAY_COLUMNS` is Step 15's); `station_stock_day_rows` reads the columns of `STATION_STOCK_SCHEMA` that the version read has, since a version before the link lacks `STATION_KEY_FIELDS`.
- `pipeline/scripts/backfill/link_station_stock.py` (modified): the check of every row compares the columns the noted version has, since the current one now returns `STATION_KEY_FIELDS` too.
- `pipeline/tests/integration/test_delta.py` and `pipeline/tests/integration/test_link_station_stock.py` (modified): the tests of the link, those of `add_columns`, `restore_table` and `station_stock_day_rows` included, start from `station_stock` with the schema before the link, `STATION_STOCK_SCHEMA` without `STATION_KEY_FIELDS`, as production has until the link; `ensure_tables` now creates the table with both columns.

#### Reads

- [`station_stock`](#station_stock), [`dim_station`](#dim_station).
- `docs/data-model/station-stock.md`: the worksheet, verified against the model.

#### Do

1. Write the unit tests.
2. Implement the model's columns and the schema.

#### Check

- `bash pipeline/scripts/check-pipeline.sh` passes.

### Step 20 — The relink in the run

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d016.s20 relink the counts a late station change affects`
- **R:** R37
- **Model:** opus · high
- **Review:** no

#### Scope

- `pipeline/src/bikesharing/shell/delta.py` (modified): `station_keys_since`.
- `pipeline/src/bikesharing/shell/run.py` (modified): `_Run.latest_status`; `_relink_since`; `station_keys_since` written as the `station_stock_since` Parquet file with `write_parquet`; `_write_station_information` relinks with `relink_station_stock` when `station_stock_relink` returns rows, and the `station_information` batch's selection gains `station_stock_relink`; `_BATCH_TABLES` with `station_stock` for `station_information` ([`run.py`](#runpy)).
- Tests: `tests/integration/test_delta.py` (`station_keys_since` reads from the earliest instant's partition on), `test_run.py` (a `station_information` batch processed after counts it changes relinks them, R37; repeated, it writes nothing; with `station_information` up to date, `station_keys_since` is not called).

#### Reads

- [`run.py`](#runpy): The relink is derived from the data.
- `pipeline/src/bikesharing/shell/run.py`: what Step 11 wrote of `_write_station_information`.

#### Do

1. Write the integration tests.
2. Implement the reader, the hand-off and the relink in the run.

#### Check

- `bash pipeline/scripts/check-pipeline.sh` passes.

### Step 21 — `is_frozen_count` and `fct_system_capture`

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d016.s21 add fct_system_capture and the frozen count rule`
- **R:** R5, R14, R18, R29
- **Model:** opus · medium
- **Review:** no

#### Scope

- `pipeline/dbt/macros/is_frozen_count.sql` (new): TR69 ([D2](#d2-frozen-count)).
- `pipeline/dbt/models/gold/fct_system_capture.sql` (new): one row per capture, from the counts of `station_stock` and of the `station_stock_day` extract, one of the two empty, with its columns ([`fct_system_capture`](#fct_system_capture), [Captures with a volume drop](#captures-with-a-volume-drop), [First load of gold](#first-load-of-gold)).
- `pipeline/dbt/models/gold/gold.yml` (modified): contract, the data test of DQR16, and the unit tests of R5's first row, R14, R18 and R29's first row of the [Test plan](#26-test-plan), and one with its counts from `station_stock_day` alone.
- `pipeline/dbt/models/silver/quality/capture_volume.sql`, `quality.yml` (modified): the captures of the `processed_objects_day` extract count as the batch's; a unit test that one of them is marked against the 7 days before it with no bronze file.
- `pipeline/dbt/models/sources.yml` (modified): the `station_stock_day` and `processed_objects_day` extracts.
- Their variables, `station_stock_day_file` and `processed_objects_day_file`, in every invocation of dbt **DI1**: `pipeline/src/bikesharing/shell/run.py` (modified), both in `_Inputs`, `processed_objects_day` written with no rows before each batch's build, since `capture_volume` reads it, and `station_stock_day` a path not yet written, as no phase selects `fct_system_capture` until Step 25; `pipeline/scripts/backfill/link_station_stock.py` (modified), two paths not written; `pipeline/scripts/dbt_check_vars.py` and `pipeline/tests/integration/test_dbt_runner.py` (modified), an empty Parquet file each with its columns; `pipeline/tests/integration/test_run.py` and `test_parallel_run.py` (modified), the paths in their inputs; `pipeline/tests/integration/test_dbt_docs_site.py` (modified), the extracts and the model among the page's nodes; `pipeline/pyproject.toml` (modified), their values for SQLFluff.

#### Reads

- [`fct_system_capture`](#fct_system_capture), [Captures with a volume drop](#captures-with-a-volume-drop), [D2](#d2-frozen-count), [D5](#d5-measures-of-the-feeds-quality).
- `docs/data-model/fct-system-capture.md`; `docs/data-quality.md`: the rules and measures it names, with `grep -n` first.

#### Do

1. Write the unit tests.
2. Implement the macro and the model.

#### Check

- `bash pipeline/scripts/check-pipeline.sh` passes.

### Step 22 — `fct_daily_fleet`

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d016.s22 add fct_daily_fleet`
- **R:** R15–R20
- **Model:** opus · medium
- **Review:** no

#### Scope

- `pipeline/dbt/models/gold/fct_daily_fleet.sql` (new): one row per system and local day, from that day's `fct_system_capture_day` and `dim_date_days` ([`fct_daily_fleet`](#fct_daily_fleet)).
- `pipeline/dbt/models/sources.yml` (modified): the `fct_system_capture_day` and `dim_date_days` extracts.
- `pipeline/dbt/models/gold/gold.yml` (modified): contract, the data test of DQR17 and the unit tests of R15–R20.
- Their variables, `fct_system_capture_day_file` and `dim_date_days_file`, in every invocation of dbt **DI1**: `pipeline/src/bikesharing/shell/run.py` (modified), both in `_Inputs`, two paths not yet written, as no phase selects `fct_daily_fleet` until Step 30; `pipeline/scripts/backfill/link_station_stock.py` (modified), two paths not written; `pipeline/scripts/dbt_check_vars.py` and `pipeline/tests/integration/test_dbt_runner.py` (modified), an empty Parquet file each with its columns; `pipeline/tests/integration/test_run.py` and `test_parallel_run.py` (modified), the paths in their inputs; `pipeline/tests/integration/test_dbt_docs_site.py` (modified), the extracts and the model among the page's nodes; `pipeline/pyproject.toml` (modified), their values for SQLFluff.

#### Reads

- [`fct_daily_fleet`](#fct_daily_fleet), [D4](#d4-estimated-fleet-and-its-share-in-use).
- `docs/data-model/fct-daily-fleet.md`.

#### Do

1. Write the unit tests.
2. Implement the model and its extracts.

#### Check

- `bash pipeline/scripts/check-pipeline.sh` passes.

### Step 23 — `fct_episode`

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d016.s23 add fct_episode`
- **R:** R7–R13
- **Model:** opus · high
- **Review:** no

#### Scope

- `pipeline/dbt/models/gold/fct_episode.sql` (new): the episodes of one system and local day, from `station_stock_day`, with the counts of `episode_max_gap_minutes` before the day, and `fct_episode_running` ([`fct_episode`](#fct_episode)).
- `pipeline/dbt/models/sources.yml` (modified): the `fct_episode_running` extract.
- `pipeline/dbt/models/gold/gold.yml` (modified): contract, the data test of DQR18 and the unit tests of R7–R13.
- The extract's variable, `fct_episode_running_file`, in the same files and form as those of [Step 22](#step-22--fct_daily_fleet) **DI1**; and `episode_max_gap_minutes` in `dbt_check_vars.py`, `test_dbt_runner.py` and `pyproject.toml`, since the run passes it from Step 30.

#### Reads

- [`fct_episode`](#fct_episode), [D3](#d3-empty-and-full-episodes).
- `docs/data-model/fct-episode.md`.

#### Do

1. Write the unit tests.
2. Implement the model and its extracts.

#### Check

- `bash pipeline/scripts/check-pipeline.sh` passes.

### Step 24 — Delta tables of gold

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d016.s24 store the gold tables in the lakehouse`
- **R:** R1, R12
- **Model:** opus · medium
- **Review:** no

#### Scope

- `pipeline/src/bikesharing/core/settings.py` (modified): the four gold tables and `computed_days` in `TableName` and `TABLE_PATHS`, with their `CHECKPOINT_INTERVAL` and `COMPACTION_THRESHOLD`.
- `pipeline/src/bikesharing/shell/delta.py` (modified), from [`delta`](#delta): their schemas, partitions and `DATE_PARTITION`; the readers `current_station_versions`, `latest_station_counts`, `system_captures`, `daily_fleet`, `latest_complete_day`, `episodes_started`, `dates`, `computed_local_dates` and `running_episodes`; the MERGEs `merge_latest_station_counts`, `merge_system_captures`, `merge_daily_fleet`, `merge_episodes` and `record_computed_day`. `station_stock_latest` stays until Step 26, since today's publishing reads it.
- `docs/lakehouse.md` (modified): a row and an entry per table.
- Tests: `tests/integration/test_delta.py` (`merge_latest_station_counts` keeps a later count against an earlier one, R1; `merge_episodes` replaces a running episode with no second row, R12; `running_episodes` returns the episodes running when the day began, those that the day already ended included, R12; `record_computed_day` twice adds one row), `test_lakehouse_catalog.py`.

#### Reads

- [`delta`](#delta), [Storage of the new tables](#storage-of-the-new-tables).
- [lakehouse › Adding a table](../lakehouse.md#adding-a-table).

#### Do

1. Write the tests.
2. Implement the settings and the Delta access.
3. Update `lakehouse.md`.

#### Check

- `uv run --directory pipeline pytest` passes.

### Step 25 — `fct_system_capture` in the batches

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d016.s25 write fct_system_capture in each batch`
- **R:** —
- **Model:** opus · medium
- **Review:** no

#### Scope

- `pipeline/src/bikesharing/shell/run.py` (modified): `_write_station_status` writes `fct_system_capture` with `merge_system_captures` after the check of DQR2; `MERGED_TABLES` gains `fct_system_capture`; the `station_status` batch's selection gains `fct_system_capture`, with `station_stock_day` written with no rows before its build; `_BATCH_TABLES` and its compaction as [`run.py`](#runpy) sets.
- `pipeline/tests/integration/test_run.py` (modified): a run on the fixtures writes one `fct_system_capture` row per capture; a batch cut after `station_stock` and run again gives the same rows.

#### Reads

- [`run.py`](#runpy): Writes of a `station_status` batch, A batch cut between two commits, Compaction.
- `pipeline/src/bikesharing/shell/run.py`: `_write_station_status`, with `grep -n` first.

#### Do

1. Write the integration tests.
2. Implement the write.

#### Check

- `bash pipeline/scripts/check-pipeline.sh` passes.

### Step 26 — Q1 from the lakehouse, with today's fields

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d016.s26 keep the latest count per station in the lakehouse and publish from it`
- **R:** R1
- **Model:** opus · high
- **Review:** no

#### Scope

The model of `latest_station_count` and the publishing change together: today's `_publish` builds that model from the latest capture, so changing one without the other leaves the file with no rows. The file keeps today's fields; Step 27 adds the new ones.

- `pipeline/dbt/models/gold/latest_station_count.sql` (modified): each station's latest count, from those of `station_stock` and of the `station_stock_day` extract, one of the two empty, for its upsert ([`latest_station_count`](#latest_station_count), [First load of gold](#first-load-of-gold)).
- `pipeline/dbt/models/gold/published_station_count.sql` (new): a view of each row of `latest_station_count_all` with today's fields of the file alone.
- `pipeline/dbt/models/sources.yml`, `gold.yml` (modified): the `latest_station_count_all` extract, `station_stock_latest` removed; both models' contracts, the data test of DQR20 on `latest_station_count` and the unit test of R1.
- `pipeline/src/bikesharing/shell/run.py` (modified): `_write_station_status` writes `latest_station_count` with `merge_latest_station_counts` after `fct_system_capture`, and the `station_status` batch's selection gains `latest_station_count`; `_publish` writes `latest_station_counts` as the `latest_station_count_all` Parquet file with `write_parquet` and builds `published_station_count` alone; `_Inputs` with `latest_station_count_all` instead of `station_stock_latest`; `_BATCH_TABLES` and compaction.
- `pipeline/src/bikesharing/shell/delta.py` (modified): `station_stock_latest` and `_STATION_STOCK_LATEST_COLUMNS` removed.
- `pipeline/src/bikesharing/shell/duckdb_session.py` (modified): `latest_station_count` reads the rows of `published_station_count`.
- The variable `latest_station_count_all_file` in place of `station_stock_latest_file`, in the same files and form as those of [Step 22](#step-22--fct_daily_fleet) **DI1**; in `run.py`, `_publish` writes its file. `pipeline/tests/integration/test_delta.py` (modified): the tests of `station_stock_latest` removed.
- `docs/lakehouse.md` (modified): the reader `station_stock_latest` removed from `station_stock`'s entry.
- Tests: `tests/integration/test_run.py` (one `latest_station_count` row per station; a batch cut after `station_stock` and run again gives the same rows), `test_duckdb_session.py`, `test_publishing.py` (the file of a run on the fixtures validates against the current schema).

#### Reads

- [`latest_station_count`](#latest_station_count), [D1](#d1-current-count-of-a-station).
- `docs/data-model/latest-station-count.md`, `published-station-count.md`.
- `pipeline/src/bikesharing/shell/run.py`: `_publish` and `_Inputs`, with `grep -n` first.

#### Do

1. Write the unit and integration tests.
2. Implement both models, the write, the publishing and the removals.

#### Check

- `bash pipeline/scripts/check-pipeline.sh` passes.
- `grep -rn "station_stock_latest" pipeline` finds nothing.

### Step 27 — Published file: the attributes and the absent stations

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d016.s27 publish each station's attributes and the absent stations`
- **R:** R2, R3, R5, R6, R32–R36
- **Model:** opus · high
- **Review:** code and security

#### Scope

- `pipeline/dbt/models/gold/published_station_count.sql`, `gold.yml`, `sources.yml` (modified): the view adds the attributes of each station's version in force, from the `dim_station_current` extract, and `is_frozen` from `is_frozen_count`, only the fields of R33 and R34 ([Published file](#published-file)); the unit tests of R3, a station with no attributes yet published with them unknown, of R5's second row and of R6.
- `pipeline/src/bikesharing/core/settings.py`, `published_file.py` (modified): `ABSENCE_LIMIT`; `STATION_FIELDS`, `ABSENT_STATION_FIELDS` and `build_published_file` ([`published_file`](#published_file)).
- `pipeline/src/bikesharing/shell/run.py` (modified): `_publish` also writes `current_station_versions` as the `dim_station_current` Parquet file, and calls `build_published_file` with `settings.ABSENCE_LIMIT`.
- The extract's variable, `dim_station_current_file`, in the same files and form as those of [Step 22](#step-22--fct_daily_fleet) **DI1**.
- `contracts/latest-station-count.schema.json`, `latest-station-count.json` (modified): the new fields and `stations_absent_from_latest_capture`.
- Tests: `tests/unit/core/test_published_file.py` (R2, R33, R34, R35, R36), `tests/integration/test_latest_station_count_contract.py` and `test_publishing.py` (the file validates with both lists, R33, R34), `tests/integration/test_run.py` (`stations` holds only counts of each system's latest capture, which Step 26 stops checking since the file still lists the absent stations with their last count).

#### Reads

- [`published_file`](#published_file), [Published file](#published-file), [D11](#d11-security-threats) › `TH1` and `TH2`.

#### Do

1. Update the schema and the example, and write the tests.
2. Implement the view, the settings, the builder and `_publish`.

#### Check

- `bash pipeline/scripts/check-pipeline.sh` passes.
- Inspection (R32): `run.py` publishes only `latest-station-count.json`.

### Step 28 — `closed_day_gold`

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d016.s28 decide when the daily update runs and which days it misses`
- **R:** R19
- **Model:** sonnet · high
- **Review:** no

#### Scope

- `pipeline/src/bikesharing/core/settings.py` (modified): `DAILY_UPDATE_LOCAL_TIME`, `DAILY_UPDATE_ATTEMPTS`, `EPISODE_MAX_GAP`.
- `pipeline/src/bikesharing/core/closed_day_gold.py` (new): [`closed_day_gold`](#closed_day_gold).
- `pipeline/tests/unit/core/test_closed_day_gold.py` (new): the window and its last slot, on the days of a clock change too; `missing_days` empty with nothing computed, with gaps, and never a day not ended in the system's time zone (R19).

#### Reads

- [`closed_day_gold`](#closed_day_gold), [When gold is updated](#when-gold-is-updated).

#### Do

1. Write the unit tests.
2. Implement the settings and the module.

#### Check

- `uv run --directory pipeline pytest tests/unit` passes.

### Step 29 — Events and alert of the daily update

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d016.s29 add the daily update's events and alert on its last failed attempt`
- **R:** R30, R31
- **Model:** sonnet · medium
- **Review:** no

#### Scope

- `pipeline/src/bikesharing/core/events.py` (modified): `gold_day_computed` and `gold_day_failed` ([`events`](#events)).
- `contracts/log-events.registry.json` (modified): both events, `gold_day_failed` listing ALR1.
- `docs/observability.md` (modified): both events in the catalog; ALR1 also fires on `gold_day_failed` with `status` `given_up`.
- `monitoring/pipeline.tf` (modified): ALR1's query selects `gold_day_failed` only with `status` `given_up`; no alert rule added.
- Tests: `tests/unit/core/test_events.py`; `monitoring/tests/alerting_pipeline.tftest.hcl` (ALR1 fires on `given_up` and not on `retrying`).

#### Reads

- [`events`](#events), [When gold is updated](#when-gold-is-updated).
- `monitoring/pipeline.tf`: ALR1, as Step 12 left it.

#### Do

1. Write the tests.
2. Implement the events and update the registry, `observability.md` and `pipeline.tf`.

#### Check

- `uv run --directory pipeline pytest` passes.
- `bash monitoring/scripts/check-monitoring.sh` passes.
- Inspection (R30, R31): the diff of `monitoring/` adds and removes no alert rule.

### Step 30 — The daily update in the run

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d016.s30 compute the closed days of fct_daily_fleet and fct_episode`
- **R:** R19
- **Model:** opus · high
- **Review:** code

#### Scope

- `pipeline/src/bikesharing/shell/run.py` (modified): `_daily_update` and `_compute_day`, the phase after the daily maintenance; `_DAILY_TABLES`; each daily table built alone, with its model as the selection; the run fails on a day `given_up`; `_new_run`, the lines of `run` that prepare a run moved with no change, which Step 32 also calls ([`run.py`](#runpy)).
- The compaction after the daily update, in `run.py` too, with the functions that exist: `partitions_to_compact` already returns every closed partition with more than one file, and each day the daily update writes is closed.
- `docs/architecture.md` (modified): the gold tables and the daily update.
- Tests: `tests/integration/test_run.py` (a run in the window computes each missing closed day of both tables, oldest first, records it and emits `gold_day_computed`; outside the window none; a failed day stops its table and system, `retrying` before the last slot and `given_up` in it; a partition of `fct_episode` left with two files is compacted into one).

#### Reads

- [`run.py`](#runpy): The daily update, Phases of a run; [When gold is updated](#when-gold-is-updated).
- `docs/architecture.md`: the pipeline's section, with `grep -n` first.

#### Do

1. Write the tests.
2. Implement the daily update and the compaction of `fct_episode`.
3. Update `architecture.md`.

#### Check

- `bash pipeline/scripts/check-pipeline.sh` passes.

### Step 31 — Sizing of the run

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d016.s31 size the run generously until production measures it`
- **R:** R31
- **Model:** sonnet · low
- **Review:** no

#### Scope

The first point of [Deployment](#deployment)'s sizing, **#6**:

- `pipeline/modal_app.py` (modified): 2 CPU cores.
- `pipeline/modal_image.py` (modified): memory request 4096 MiB.
- `pipeline/src/bikesharing/core/run_settings.json` (modified): `container_memory_mib` 8192.
- `monitoring/locals.tf` (modified): ALR21's threshold at 80% of 4096 MiB.
- `docs/observability.md` (modified): ALR7's and ALR21's thresholds.
- Tests: `monitoring/tests/alerting_pipeline.tftest.hcl` (ALR21's threshold), `dsh4_pipeline.tftest.hcl` (Peak memory draws both thresholds); `tests/unit/shell/test_run_settings.py`.

#### Reads

- [Deployment](#deployment): the sizing.
- [d011 › D2](d011-modal-run-cost.md#d2-memory-request-of-2-gib-under-the-4-gib-limit): why the request stays at half the limit.

#### Do

1. Update the tests.
2. Update the values and `observability.md`.

#### Check

- `uv run --directory pipeline pytest` passes.
- `bash monitoring/scripts/check-monitoring.sh` passes.
- Inspection (R31): the diff of `monitoring/` removes no alert rule.

### Step 32 — First load of gold script

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d016.s32 add the script that loads gold from the stored counts`
- **R:** —
- **Model:** opus · high
- **Review:** code and security

#### Scope

- `pipeline/scripts/backfill/load_gold.py` (new), [First load of gold](#first-load-of-gold):
  - `main()`: the same code check, credentials and `--local <folder>` as `link_station_stock.py`; `--tables` and `--from`/`--to` local days choose what to load, all four tables and every day with counts by default. With `fct_episode` among the tables and days of it in `computed_days`, from `computed_local_dates`, it refuses to run, before any write and naming the last computed day, when for any system `--to` is before that day or `--from` is more than one day after it. It also refuses a range that holds no day with counts, which would end well with nothing loaded.
  - The run it calculates with: `_new_run` on a temporary folder, with the configuration that [`run.py`](#runpy) sets and a memory request of 4096 MiB, that of Step 31; it creates the folder and the empty file of `_Inputs`, as `run` and `_execute` do. The run's events are not printed, since the several of each build would bury the line of each day.
  - `load`: one local day at a time, oldest first: `latest_station_count` and `fct_system_capture` through their models and MERGEs, with the bronze files empty and the extracts of [First load of gold](#first-load-of-gold) filled: `station_stock_day` with no lookback, `processed_objects_day` and `processed_objects_recent` from `processed_objects_recent`, for the day and for the 7 days before it, and `dim_station_batch` from `station_versions`; then `fct_daily_fleet` and `fct_episode` through the same `_compute_day` the runs call, each day recorded in `computed_days`, only for the systems for which the day is closed: before the `first_open_day` that `delta_maintenance` gives for the system's latest processed `station_status` capture, from `latest_processed`, and `LISTING_LOOKBACK`, as in the daily update. `fct_system_capture` goes before `fct_daily_fleet`. It prints a line for each day once all its tables are written, so that a load cut halfway goes on with `--from` the last day printed; a day that fails to build ends the load, naming the day and the table, and exits non-zero.
  - `check`: the automatic queries of the whole history over every table: days with no row, which for `fct_daily_fleet` and `computed_days` are looked for only up to each system's last closed day, duplicates, negative durations, overlapping episodes and totals that differ from `station_stock`, as [First load of gold](#first-load-of-gold) defines them for each table; it exits non-zero naming each failed query. The script writes the rule of the frozen count (TR69) in its own SQL **DI7**.
  - `--delete`: empties with `clear_gold_table` the four tables, or those of `--tables`, and loads nothing, for a load that failed its check; refused with `--from` or `--to`, since it deletes whole tables. `--tables` accepts only the four tables of gold, never `station_stock`.
- `pipeline/src/bikesharing/shell/delta.py` (modified): `clear_gold_table` ([`delta`](#delta)); `pipeline/tests/integration/test_delta.py` (modified): it empties a table with partitions and one without, takes away the table's days of `computed_days` and keeps the other's, and refuses `station_stock` with nothing written.
- `pipeline/scripts/check-pipeline.sh` (modified): mypy also checks the script.
- `pipeline/scripts/backfill/README.md` (modified): the script.
- `pipeline/tests/integration/test_load_gold.py` (new), on local Delta tables from the fixtures: a load gives the same rows as the runs; loaded twice, the same rows; a last day not closed for a system gets its rows in `latest_station_count` and `fct_system_capture`, and none in `fct_daily_fleet`, `fct_episode` and `computed_days`, and `check` passes; a range of `fct_episode` that ends before its last computed day, or that skips a day after it, is refused with nothing written, and so is a range with no counts; a table emptied with `--delete` and loaded again gives the same rows; a load cut between two tables of a day and gone on with from the last day printed gives the same rows as one not cut; each automatic query fails on a table altered for it.

#### Reads

- [First load of gold](#first-load-of-gold), [D11](#d11-security-threats) › `TH4`.
- [`run.py`](#runpy): `_new_run`, `_build`, `_compute_day`; [`delta`](#delta): `clear_gold_table`.
- `pipeline/scripts/backfill/link_station_stock.py`: `main()`, to share its form.

#### Do

1. Write the integration tests.
2. Implement the script.
3. Update the README.

#### Check

- `bash pipeline/scripts/check-pipeline.sh` passes.

### Step 33 — `latest_fleet_use` and `dbt_compile`

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d016.s33 add the latest_fleet_use view and dbt_compile`
- **R:** R16, R18, R21
- **Model:** opus · medium
- **Review:** no

#### Scope

- `pipeline/dbt/models/gold/latest_fleet_use.sql` (new), a view built only by the acceptance script ([`latest_fleet_use`](#latest_fleet_use)); `gold.yml` (modified): its contract and its unit tests of R16, R18 and R21.
- `pipeline/dbt/models/sources.yml` (modified): `fct_system_capture_month`, `fct_episode_month` and `fct_daily_fleet_all`.
- Their variables, `fct_system_capture_month_file`, `fct_episode_month_file` and `fct_daily_fleet_all_file`, in the same files and form as those of [Step 22](#step-22--fct_daily_fleet) **DI1**, but for `run.py`, `test_run.py` and `test_parallel_run.py`: only the acceptance script fills these extracts, so `_Inputs` gains no field and `_build` names the empty file for the three.
- `pipeline/src/bikesharing/shell/dbt_runner.py` (modified): `dbt_compile`; `tests/integration/test_dbt_runner.py` (modified): `dbt_compile`.

#### Reads

- [`latest_fleet_use`](#latest_fleet_use), [`dbt_runner`](#dbt_runner), [Tests](#tests).
- [Test plan](#26-test-plan): the rows of R16, R18 and R21.

#### Do

1. Write the tests.
2. Implement the view and `dbt_compile`.

#### Check

- `bash pipeline/scripts/check-pipeline.sh` passes.

### Step 34 — Acceptance queries

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `feat: d016.s34 add the acceptance queries of Q1, Q2, Q3 and Q5`
- **R:** R29
- **Model:** opus · medium
- **Review:** code

#### Scope

- `pipeline/dbt/analyses/q1_latest_station_count.sql`, `q2_feed_quality.sql`, `q3_empty_and_full_episodes.sql`, `q5_fleet_in_use.sql` (new) ([Tests](#tests)).
- `pipeline/scripts/run_question_acceptance.py` (new): [`run_question_acceptance.py`](#run_question_acceptancepy).
- `pipeline/scripts/check-pipeline.sh` (modified): mypy also checks the script.
- Tests: `tests/unit/scripts/test_run_question_acceptance.py` (`last_whole_month`, a 31-day month and the turn of the year; `--month 2026-12` gives `today` 2027-01-01), `tests/integration/test_run_question_acceptance.py` (each query returns rows on local Delta tables; Q2 gives DQM7 with an archive capture not counting, R29).

#### Reads

- [`run_question_acceptance.py`](#run_question_acceptancepy), [Tests](#tests).

#### Do

1. Write the tests.
2. Implement the queries and the script.

#### Check

- `bash pipeline/scripts/check-pipeline.sh` passes.

### Step 35 — Rehearsal of the first load of gold on the linked copy

- **Status:** ✅ done
- **Who:** Owner, guided by Claude
- **Commit:** —
- **R:** —
- **Model:** opus · medium
- **Review:** no
- **Records:** how long each stage's load took, the result of each check, and the expected length of the pause: Step 18's link plus this whole-history load.

#### Scope

The stages of [First load of gold](#first-load-of-gold), run from C's branch with `load_gold.py --local` on the copy that Step 18 linked, following `d016-production-rollout.md` › Rehearsal of the first load.

#### Reads

- `d016-production-rollout.md` › Rehearsal of the first load.
- [First load of gold](#first-load-of-gold).

#### Do

1. Load one day; check with Claude, over a few stations, each row against the counts it comes from.
2. Delete the tables and load one week; check with Claude what goes on from one day to the next, such as an episode that crosses midnight.
3. Delete the tables and load the whole history; run `load_gold.py --local <folder> check`.

#### Check

- Each stage's check passes; a failed one is fixed in C's branch and the stage repeated.

### Step 36 — Pause: the app without its schedule

- **Status:** ✅ done
- **Who:** Claude, then Owner
- **Commit:** `chore: d016.s36 remove the pipeline's schedule for the link`
- **R:** —
- **Model:** sonnet · low
- **Review:** no

#### Scope

- `pipeline/modal_app.py` (modified), on the branch `t060.8-pause-schedule`, created from `main`: the scheduled function without its `schedule` argument, and nothing else changed ([Deployment](#deployment)).

C's branch is not merged before the link passes: its code needs the columns the link adds ([Counts already stored](#counts-already-stored)).

#### Reads

- `pipeline/modal_app.py`: the schedule.
- `d016-production-rollout.md` › Pause.

#### Do

1. Remove the schedule (Claude).
2. Push, open the PR with `Refs` to the task's issue, merge it by rebase once its checks pass, and deploy with `pipeline/scripts/deploy.sh` (owner).

#### Check

- The deployment ends with `smoke test passed`, and no run starts at the next scheduled time.

### Step 37 — Link in production

- **Status:** ✅ done
- **Who:** Owner, guided by Claude
- **Commit:** —
- **R:** R37, R38
- **Model:** sonnet · medium
- **Review:** no
- **Records:** the noted version of `station_stock`, the link's length, its days and counts, and the result of each check.

#### Scope

The counts already stored linked in production, following `d016-production-rollout.md` › Link, with the one-day token of [D11](#d11-security-threats) › `TH4`.

#### Reads

- `d016-production-rollout.md` › Link, and its contingency.

#### Do

1. Create the R2 API token `bikesharing-lakehouse-backfill`, Object Read & Write on `bikesharing-lakehouse` only, expiring after one day, and set `BACKFILL_R2_ACCESS_KEY_ID` and `BACKFILL_R2_SECRET_ACCESS_KEY` in the shell.
2. Run `link_station_stock.py` from the updated `main` with a clean working tree; note the version it prints, outside the repository. No file is edited until the link has passed or the table is restored.

#### Check

- The script passes every check. If it fails, the table is back at the noted version, and the runbook's contingency returns the schedule.

### Step 38 — The schedule back in C

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `chore: d016.s38 restore the pipeline's schedule`
- **R:** —
- **Model:** sonnet · low
- **Review:** no

#### Scope

- `pipeline/modal_app.py` (modified), on C's branch rebased by the owner on `origin/main`: the schedule as it was before Step 36.

#### Reads

- `git show` of Step 36's commit.

#### Do

1. Restore the schedule.
2. Write the Status and the results of Steps 36 and 37, here and in the runbook.

#### Check

- `git diff` of `pipeline/modal_app.py` against the commit before Step 36's shows only the CPU of Step 31.
- `bash pipeline/scripts/check-pipeline.sh` passes.

### Step 39 — C merged; first load of gold in production

- **Status:** ✅ done
- **Who:** Owner, guided by Claude
- **Commit:** —
- **R:** —
- **Model:** sonnet · medium
- **Review:** no
- **Records:** the load's length, rows per table, and the result of each automatic query.

#### Scope

C on `main`, not deployed, and the four gold tables loaded from it, following `d016-production-rollout.md` › First load of gold.

#### Reads

- `d016-production-rollout.md` › First load of gold.

#### Do

1. Push C's branch, open the PR with `Refs` to the task's issue, and merge it by rebase once its checks pass.
2. Run `load_gold.py` from the updated `main` with the one-day token, or a new one like it if it has expired.
3. Run `load_gold.py check`.

#### Check

- Every automatic query passes; if one fails, the loaded tables are deleted with `--delete` and loaded again.

### Step 40 — Second deployment; the token revoked; ALR19 and ALR20 checked

- **Status:** ✅ done
- **Who:** Owner, guided by Claude
- **Commit:** —
- **R:** R31
- **Model:** sonnet · medium
- **Review:** no
- **Records:** the first runs' outcome, and whether ALR19 or ALR20 fired.

#### Scope

C deployed, so the scheduled runs start again and catch up, following `d016-production-rollout.md` › Second deployment.

#### Reads

- `d016-production-rollout.md` › Second deployment.

#### Do

1. Deploy with `pipeline/scripts/deploy.sh`.
2. Run `terraform apply` in `monitoring/`.
3. Revoke the one-day token, and the second one if Step 39 created it.
4. Follow the runs until DSH4's discovery backlog is drained.
5. Check ALR19 and ALR20; if either fires because each run does more work, its baseline is set again in Step 42.

#### Check

- The runs succeed, the published file holds the new fields and the absent stations' list, and no one-day token is listed in R2's API tokens any more.

### Step 41 — Acceptance queries and targets of DQM5, DQM7, DQM8 and DQM9

- **Status:** ✅ done
- **Who:** Owner, then Claude
- **Commit:** `docs: d016.s41 review the targets of the feeds' quality measures`
- **R:** R29
- **Model:** opus · medium
- **Review:** no
- **Records:** each acceptance query's answer, and each measure's value per month against its target.

#### Scope

The two checks of [Done when](#14-done-when) on production data:

- the acceptance queries of Q1, Q2, Q3 and Q5, run by the owner with `run_question_acceptance.py` and the read-only token;
- the targets of DQM5, DQM7, DQM8 and DQM9, reviewed against the counts stored since October 2026, one whole local month at a time with `--month`, and `docs/data-quality.md` (modified) where a target changes. Bronze holds October from the 14th on, so October's DQM7, a share of the month's minutes, is not compared with its target; its DQM5, DQM8 and DQM9 are.

#### Reads

- [Done when](#14-done-when); `docs/data-quality.md`: the four measures, with `grep -n` first.

#### Do

1. Set the read-only token's pair in `.env`, and run `uv run --env-file ../.env --directory pipeline python scripts/run_question_acceptance.py` (owner).
2. Run it with `--month YYYY-MM` for each whole local month since October 2026 (owner).
3. Compare each month's value of each measure with its target and update `data-quality.md` where it changes (Claude).

#### Check

- Every run exits 0, with rows for every query.

### Step 42 — The run's CPU and memory set from production

- **Status:** ✅ done
- **Who:** Owner, then Claude
- **Commit:** `feat: d016.s42 set the run's CPU and memory from production`
- **R:** R31
- **Model:** sonnet · medium
- **Review:** no
- **Records:** the peak memory and CPU over the window measured, its dates, and the requests set; the new baselines and thresholds of ALR19 and ALR20.

#### Scope

The measure and adjustment of [Deployment](#deployment)'s sizing, **#6**, on a branch created from `main`:

- `pipeline/modal_app.py`, `pipeline/modal_image.py` (modified): the memory request at the peak plus 50%, rounded up to 256 MiB, and the CPU request at the run's usual use, 1 core; the limit stays at 8192 MiB.
- `monitoring/locals.tf` (modified): ALR21's threshold at 80% of the new request; ALR20's thresholds at twice the new baseline and ALR19's at 1.2 times it, as their [runbooks](../observability.md#alr19-the-pipelines-runs-grow-slower) state.
- `docs/observability.md` (modified): the thresholds of the three alerts, and the baselines of ALR19 and ALR20 with their dates.
- `monitoring/tests/alerting_pipeline.tftest.hcl`, `alerting_storage.tftest.hcl`, `dsh4_pipeline.tftest.hcl` (modified).
- `pipeline/tests/unit/shell/test_run_settings.py` (modified): the new CPU and memory requests.

#### Reads

- [Deployment](#deployment): Measure and Adjust.

#### Do

1. Read, from the end of the catch-up and for at least one whole day with a daily update, `peak_memory_mb` of `run_finished` and Modal's container CPU (owner).
2. Over some days of that same window, read the runs' p50 and p90 of `duration_s`, and the lakehouse's Class A and Class B operations per run (owner).
3. Update the requests, the thresholds and their tests (Claude).

#### Check

- `uv run --directory pipeline pytest` passes.
- `bash monitoring/scripts/check-monitoring.sh` passes.
- Inspection (R31): the diff of `monitoring/` removes no alert rule and leaves ALR6 as it was.

### Step 43 — Link script removed

- **Status:** ✅ done
- **Who:** Claude
- **Commit:** `chore: d016.s43 remove the link script once the link has passed`
- **R:** —
- **Model:** sonnet · low
- **Review:** code

#### Scope

- `pipeline/scripts/backfill/link_station_stock.py` and `pipeline/tests/integration/test_link_station_stock.py` (removed); `pipeline/scripts/backfill/README.md` (modified): only `load_gold.py`; `pipeline/scripts/check-pipeline.sh` (modified): mypy no longer names the script.

This step, Step 41 and Step 42 ship in the task's last PR, with `Closes` to its issue; the owner merges it, deploys and runs `terraform apply`.

#### Reads

- `pipeline/scripts/backfill/README.md`.

#### Do

1. Remove the script and its test, and update the README.

#### Check

- `bash pipeline/scripts/check-pipeline.sh` passes.
- `grep -rn "link_station_stock" pipeline docs` finds only this design and the runbook.

## 4. Close

<!-- The record of what the task delivered, for whoever opens this design later. -->

### 4.1 Implemented

<!-- Component — what was delivered; tests passing. In a document-only task: Deliverable — what it holds. A parent also names the children's issues created at its close; this block is not updated as they progress, since their state lives in their issues and their own working documents. The results of steps with Records are written here by those steps, when they run. -->

**Step 14, first deployment of the dimensions** (Records)

| Record | Result | Source |
|---|---|---|
| Deployment | 2026-12-19, 10:32 UTC | `pipeline/scripts/deploy.sh`, smoke test passed |
| Tables of the first `fixed_table_written` | `dim_date`, `dim_time_of_day`, `dim_system`, `plus_p_list` | Loki, `event="fixed_table_written"` |
| Discovery backlog of `station_information` at 0 | AMBici and Bicing, 2026-12-19, in the first run whose lines DSH4 showed by feed | DSH4, Discovery backlog |

The plan of `monitoring/` also changed ALR18 and ALR20, only by a `refId` that Grafana stores in each query and the configuration does not set; their queries and thresholds did not change.

**Step 18, rehearsal of the link on a local copy** (Records)

| Record | Result | Source |
|---|---|---|
| Copy | 10,486 files of `silver/` and `control/`, listed on 2026-12-21 at 16:23 UTC; `station_stock` at version 3341 | `rclone check`, 0 differences |
| Link | 69 days and 75,972,609 counts in 2 min 37 s, checks included | `link_station_stock.py --local` |
| Checks `same_rows`, `linked` and `version_in_force` | Passed, 0 rows fail each | The same run |
| Injected failure of `linked` | Exit 1 naming `linked`; the table restored to version 3341, without the two columns | `--inject-failure linked` |
| Cut and restore | Cut after 14 days; restored to version 3341, without the two columns; the repeated link passed the three checks on the same days and counts | Ctrl+C, `--restore 3341` and the link again |

**Step 35, rehearsal of the first load of gold on the linked copy** (Records)

| Record | Result | Source |
|---|---|---|
| One day, 2026-10-21 | Loaded in 5 s. The rows sampled match their counts: the last count of 6 stations, the totals of 6 captures, both systems' fleet and 4 episodes | `load_gold.py --local`, and queries over the copy |
| One week, 2026-10-20 to 2026-10-26 | Loaded in 17 s. Of the 649 times a station was empty, or full, on both sides of a midnight, 646 have one episode over it, and the other 3 are cut as D3 sets, after more than 10 min with no valid count; the hour repeated by the change of time counts in the durations | The same |
| Whole history, 2026-10-14 to 2026-12-21 | 69 days loaded in 2 min 34 s; the last day, still open, has no rows in `fct_daily_fleet` and `fct_episode` | `load_gold.py --local` |
| Automatic queries | Passed, in 24 s | `load_gold.py --local <folder> check` |
| Expected length of the pause | At least 5 min 11 s: 2 min 37 s of the link and 2 min 34 s of the load, to which production adds the network's reads and writes, `check` and the deployments | Steps 18 and 35 |

**Step 36, pause** (Records)

| Record | Result | Source |
|---|---|---|
| Deployment without the schedule | 2026-12-22, smoke test passed; Modal shows the app without a schedule | `pipeline/scripts/deploy.sh`, Modal's dashboard |
| Start of the pause | 2026-12-22, 19:17 UTC | The owner's record |

**Step 37, link in production** (Records)

| Record | Result | Source |
|---|---|---|
| Version of `station_stock` | 3453 noted before the link, 3524 after it | `link_station_stock.py` |
| Link | 2026-12-22; 70 days (2026-10-14 to 2026-12-22) and 77,246,403 counts in 13 min 43 s, checks included | The same run |
| Checks `same_rows`, `linked` and `version_in_force` | Passed, 0 rows fail each | The same run |

**Step 39, first load of gold in production** (Records)

| Record | Result | Source |
|---|---|---|
| Load | 2026-12-22; 70 days (2026-10-14 to 2026-12-22) in 31 min 41 s; the last day, still open, has no rows in `fct_daily_fleet` and `fct_episode` | `load_gold.py` |
| Rows per table | `latest_station_count` 789, `fct_system_capture` 198,366, `fct_daily_fleet` 138, `fct_episode` 481,587 | A count of each table before the second deployment |
| Automatic queries | Passed, 0 rows fail each, in 2 min 35 s | `load_gold.py check` |

**Step 40, second deployment** (Records)

| Record | Result | Source |
|---|---|---|
| Deployment | 2026-12-22, 21:46 UTC, smoke test passed; the pause lasted about 2 h 29 min | `pipeline/scripts/deploy.sh` |
| First runs | The first run drained the discovery backlog; it and the next one ended with no failure | DSH4 |
| Published file | `data_instant` 2026-12-22 22:15:39 UTC, with the new fields and 2 stations in `stations_absent_from_latest_capture` | `latest-station-count.json` |
| One-day token | Revoked on 2026-12-22; the link and the load used the same one | Cloudflare's dashboard |
| First daily update | 2026-12-23, 04:01 UTC: `fct_daily_fleet` and `fct_episode` computed for 2026-12-22 in both systems, about 23 s in all, with no failure | Loki, `event="gold_day_computed"` |
| ALR19 | Fired: the runs take about 1.20 min since the deployment, steady, against a threshold of 70 s | DSH4, Run time |
| ALR20 | Fired: from about 180 to 300 Class A operations an hour and from 1,700 to 3,000 Class B, about 75 and 750 per run at 4 runs an hour, steady but for the hour of the daily update, against thresholds of 45 and 450 | Cloudflare's dashboard |

**Step 41, acceptance queries and quality targets** (Records)

Both runs of `run_question_acceptance.py`, on 2026-12-23, exited 0. October holds data from the 14th on.

| Query | October 2026 | November 2026 |
|---|---|---|
| Q1, latest count of each station | 789 rows | 789 rows |
| Q2, quality of the feeds | AMBici 4 rows, Bicing 6 | AMBici 4 rows, Bicing 6 |
| Q3, empty and full episodes | AMBici 395 rows, Bicing 929 | AMBici 420 rows, Bicing 1,006 |
| Q5, fleet in use on 2026-12-22, the latest complete day | 24 rows per system | 24 rows per system. AMBici: fleet of 2,147, at most 11.9% in use, at 18 h; Bicing: fleet of 6,584, at most 17.1%, at 18 h |

| Measure | October 2026 | November 2026 | Target |
|---|---|---|---|
| DQM5, Bicing | 14 at most in one capture (99th percentile 9) | 26 (99th percentile 16), missed | 15, kept |
| DQM7, AMBici | 55.8%, not compared | 99.75% | 99.5%, kept |
| DQM7, Bicing | 55.8%, not compared | 98.30% | 97%, kept |
| DQM8, AMBici | 65 s at most in one capture (99th percentile 61 s) | 64 s (99th percentile 60 s) | Raised from 64 s to 65 s |
| DQM9, AMBici | 1.88% | 2.24% | 3%, kept |
| DQM9, Bicing | 3.95% | 2.49% | 4%, kept |

**Step 42, sizing from production** (Records)

Measured from the end of the catch-up, on 2026-12-22 at about 23:00 local time, to 2026-12-24 at about 10:00, with the daily updates of 2026-12-23 and 2026-12-24.

| Measure | Result | Set |
|---|---|---|
| Peak memory | 2.25 GB in the daily update, a peak seen on both days; 1.5 GB in the other runs | Request of 3328 MiB; ALR21 at 2,792 MB |
| CPU | Peaks of a few seconds, about 3 cores in the daily update and 2.2 in another run; about 1 core while they compute, and near 0 for half of the run or more | Request of 1 core |
| Run time | p90 of 90 s over 24 h; most runs between 50 s and 65 s since the night of 2026-12-23. The runs of that day were slower from about 08:00 to 22:00, with the operations on R2, the dbt times and the backlog flat; the cause is not confirmed | ALR19 at 108 s |
| Operations on R2 per run | About 80 Class A and 770 Class B over 24 h | ALR20 at 160 and 1,540 |

### 4.2 Known gaps at close

<!-- What the task leaves undone or imperfect, each with its `TODO(TNNN)` marker, which names the task that covers it (CLAUDE.md › Pending items): requirements not fully met, File layout items not delivered, TODOs citing this task. "None" is valid. -->

- `fct_episode` loses the episodes of a local day whose first count of the system comes at 23:50 or later, since the model takes the day from that count plus 10 min. Accepted, with no task: it needs a system with no counts for almost the whole day, and loses 10 min at most. If a stored day is like that, `load_gold.py check` fails with `fct_episode.counts_in_state`, and the model is then corrected.

### 4.3 Decisions taken during implementation

<!-- Decisions made after the Plan was approved, including deviations from Scope approved by the owner. Oldest first; "None" is valid.
- #: `DI1`, `DI2`… (decision during implementation).
- Applies to: anchor link(s) to the design section the decision changes, or the path of a file outside the design.
- Decision and Reason: one line each; the content goes where it applies.
- Decided at: the step where it was decided (`Step N`).
-->

| # | Applies to | Decision | Reason | Decided at |
|---|---|---|---|---|
| DI1 | [Step 8](#step-8--dim_station), [Step 10](#step-10--hand-off-of-the-dimensions-to-dbt), [File layout](#24-file-layout) | `dim_station_batch_file` reaches every invocation of dbt from Step 8, the run's as a path not yet written and the checks' as an empty Parquet file; Step 10 only writes it | dbt renders a source's location when it parses the project, so without the variable every invocation of dbt fails from the step that declares the extract | Step 8 |
| DI2 | [Step 8](#step-8--dim_station), [File layout](#24-file-layout) | The checks and the docs site load `plus_p_list` with `dbt seed` before `dbt run --empty`, and dbt inserts its rows (`fast: false`); DQR15 is a generic test of the project | `dbt run --empty` builds no seed, and `dim_station` is the first model that reads one; DuckDB reads no file outside the work folder, so it cannot load the CSV itself; no test of dbt or `dbt_utils` applies a batch's versions to the stored ones before checking them | Step 8 |
| DI3 | [`delta`](#delta), [`run.py`](#runpy) | A batch of `station_status`, and the link of the counts already stored, read every version of `dim_station` with `station_versions`, as a batch of `station_information` does; `station_versions_in_force` is dropped (Kimball's type 2: a version ends where the next one starts) | With only the versions in force and each first one, the model took the start of a later version as the end of an earlier one, overlapping the versions between them, and DQR15 failed on any station with three versions or more. The table is read whole anyway, since it has no partitions, so the full history costs no extra read | Step 9 |
| DI4 | [`delta`](#delta), [Step 9](#step-9--delta-tables-of-the-dimensions), [Step 11](#step-11--the-run-reads-station_information-and-writes-the-dimensions) | `_compact_table` takes `table_due` from Step 9, with two new functions of `delta`: `table_files` and `compact_table` | The run's maintenance reaches every key of `TABLE_PATHS`, so the tables Step 9 adds would fail each batch's compaction until Step 11; `table_partitions` and `compact` work by date partition, which these tables lack | Step 9 |
| DI5 | [`dbt_runner`](#dbt_runner), [Step 11](#step-11--the-run-reads-station_information-and-writes-the-dimensions) | `dbt_build` runs only the data tests whose parents are all selected (`--indirect-selection cautious`) | With dbt's default, a batch of `station_information` runs DQR13 through the staging of `station_status` that `+dim_station` selects, and fails on `station_stock`, which it does not build | Step 11 |
| DI6 | [`events`](#events), [Step 29](#step-29--events-and-alert-of-the-daily-update) | DSH4's Failing rules and batches counts `gold_day_failed` only with `status` `given_up`, as ALR1 does | The panel takes ALR1's events from the registry, so it would also count the attempts retried on their own, which ALR1 does not | Step 29 |
| DI7 | [First load of gold](#first-load-of-gold), [Step 32](#step-32--first-load-of-gold-script) | `check` reconciles each table of gold with `station_stock`, the episodes included, and writes the rule of the frozen count (TR69) a second time, in its own SQL (source-to-target reconciliation) | Episodes that are missing leave no wrong row, so only their source shows them; a check that shared the model's rule would share its fault, and if the two drift apart, `check` fails | Step 32 |
