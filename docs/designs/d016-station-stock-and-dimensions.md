<!--
Design doc template. A design doc is the working document of one task: Spec (what and why), Plan (how), Steps (implementation), Close (what was delivered).
It is detailed enough that Code can implement it without making design decisions.
Sections marked Optional are kept only when they apply.
Kind: a build task builds code or configuration and has every block. A document-only task delivers documents only, written during the Spec and the Plan, and has no Steps block. A parent is a document-only task with children (`TNNN.M`): it holds what its children share, and its Children section.
-->

# Design: Station stock and its dimensions

- **Task:** T060.8
- **Kind:** build
- **ADRs:** `<ADRs this design must respect, or "none">`
- **New ADRs from this doc:** `<ADRs created during this design, or "none">`

## Status

<!-- State: Draft 📝 · Ready for implementation 🎬 · In progress 🔄 · Complete ✅. A document-only task goes from Draft to Complete.
Phase: the blocks and reviews completed. A document-only task shows only Spec · Plan · Plan review.
Current: where work resumes (the step being implemented, or the block and section of the design; — when complete), plus only what the next session cannot derive from the document, such as an instruction from the owner. Nothing it can re-derive: options, recommendations, files to read, later sections. A document-only task names the section. -->

- State: Draft 📝
- Phase: [ ] Spec · [ ] Plan · [ ] Plan review · [ ] Steps · [ ] Steps review
- Current: Spec, requirements over D1–D11; no open question is left.
  - **How to ask:** start by recalling which guiding question it answers, for whom, and how the answer could look on the page, as orientation only. Then explain the problem in plain words, with an example, before the options.
  - **How to write a decision:** in the form that reads best (paragraph, list or table).
  - **What the owner prefers:** not to estimate what was not observed, nor to add rules for cases no capture has shown.
  - **Data model:** nothing is decided until the owner has understood and approved it. In the Plan, each table is presented on its own, with its columns and example rows.
  - **To correct in the Plan:** two rows of the table in [data-model › Business processes](../data-model.md#business-processes) are out of date. Q5 still uses the latest count, not complete days (D4), and Q8 still lists name and capacity as changes (D6).

## 1. Spec — what and why

<!-- What the result does seen from outside, not how it is built. The test: if whoever uses the result would notice a change, it belongs here; if not, it belongs to the Plan. External systems and their data (feeds, fields) may be named. -->

### 1.1 Context

<!-- 2–4 sentences for a reader with no prior context: the problem or need and why it matters now; who or what uses the result; where things stand today, including any design or spike this builds on. No solution here: it starts in Decided at framing. For a correction: current vs expected behaviour and how to reproduce it. -->

The station stock, the count of vehicles and free docks at every AMBici and Bicing station in each capture, is the base fact of the model, but today it exists only in the first version that the walking skeleton of T060.1 built, so the project captures data around the clock and cannot yet answer its [guiding questions](d002-requirements.md#guiding-questions). This task is the first slice after the skeleton to answer them: Q1 without the split by type, Q2, Q3, Q5 and Q8, as [d007 › Children](d007-pipeline-design.md#16-children) sets. T060.3, T060.4 and T060.6 build on its result, and so will the public page of T041.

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

- **A station missing from that capture** has no current count: showing an earlier one would present old data as current, against [d002 › R7](d002-requirements.md#requirements). It is still shown, without a count and with the time it was last seen, since its absence affects whoever wants to use it. It gets a count again with the first capture that lists it, and leaves the answer once its removal is confirmed (D6).
- **A station whose attributes have not arrived yet** has its current count, with its name, position and capacity unknown: `station_status` is captured every minute and `station_information` every hour, and the first can list a station before the second does ([s002](../spikes/s002-bicing-realtime-capture.md)). Its attributes are completed when they arrive, and its earlier counts belong to the same station, following Kimball's late-arriving dimension.
- **A station out of service** keeps its current count, with `is_renting` and `is_returning` telling why it rents or accepts nothing; a Bicing one has no vehicle count ([data-model › TR9](../data-model.md#station-stock)).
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

A station is empty in a count with no vehicles available, and full in one with no docks available. An episode is a run of consecutive counts of a station in that state, and it measures only what was observed: it ends at the first count that shows a vehicle, or a free dock, and is cut where the counts stop telling the station's state. It answers Q3. Three things cut it:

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
| Moment of most use | The capture of the day with the fewest vehicles at stations |

Taking them all from the same day has three advantages: the share never goes below zero, nothing is assumed about today's fleet, and every past day has its value, so the fleet and its use can be followed over time.

What counts in them:

- **Vehicles at stations** are the available ones plus the disabled ones, which are not in use. AMBici does not publish its disabled vehicles ([d005 › D15](d005-data-model.md#d15-disabled-vehicles-and-docks)), so one that breaks down during the day looks in use.
- **A Bicing station out of service** gives no count of its available vehicles ([data-model › TR9](../data-model.md#station-stock)), which look in use while it is closed. This is not corrected: about 5 stations are closed at a time, with about 10 vehicles each, under 1% of those at stations.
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

#### D6. Changes to the station network

The project does not operate the systems, so it presents as a change to the network only what the feed shows with a clear signal, and in doubt presents nothing: a false change is worse than a missed one. The station dimension still keeps every change as published ([data-model › TR28](../data-model.md#dimensions)). Q8 is answered by three kinds of change:

- **An added station:** one seen for the first time, dated by its first count with `is_installed` true. It is called added, not new, since it may be an old one that closed before capture began and reopens; the network gains a station either way. The stations of the first capture of each system are the starting point, not additions.
- **A removed station:** one absent from the feed for 90 days in a row, counting only the days on which its system was captured. It is dated by the last time it was seen. If it comes back later, it is shown as reopened, and its removal stays, since both were observed.
- **A relocated station:** one whose coordinates are 50 m or more from its reference location, which is the first one seen and, after each relocation, the new one. Small corrections of the position stay out, and several of them count only if together they reach 50 m. In Bicing's archive, four stations changed position within 5 min, by up to about 35 m, which looks like a correction in bulk ([station_changes.csv](../../spikes/bicing-spike/historical-data/analysis/station_changes.csv)).

Until those 90 days pass, an absence is an effect on the service, not a change to the network, and Q1 shows it from the first capture (D1). In Bicing's archive, 2 of the 5 stations that disappeared between March and June 2026 came back after at least one whole calendar month ([summary › 6a](../../spikes/bicing-spike/historical-data/analysis/summary.md)).

What would change it:

- A source where the operator announces its changes to the network; they are then taken from it.
- A relocation that is undone soon after, which would point to a wrong position in the feed; a new position then has to last before it counts. None has been seen: the three moves of 50 m or more in Bicing's archive were not undone in it.
- A system that renumbers its stations, which would show the whole network as added and, 90 days later, as removed, and would split each station's history in two; how to link the old identifiers to the new ones is then decided on the real data. None has been seen: 541 of Bicing's 543 stations kept their identifier between its archive of August 2026 and the feed of October ([s004 › 6d](../spikes/s004-bicing-historical-data.md)).

Rejected:

- Capacity as a change to the network, even when the new value lasts, since a rise may be an extension or the end of a breakdown, and the feed does not tell them apart: Bicing's archive has 151–220 changes of capacity per month, many of them back and forth ([s004 › 6c](../spikes/s004-bicing-historical-data.md)).
- The name as a change to the network, since sponsors, typos and rewordings change it while the station stays the same.
- A relocation only when coordinates and name change together, with no threshold and catching shorter moves, since it misses the longest one in the archive, about 100 m at station `458`, and depends on the name.
- Absences and removals in one list with a state per station, simpler, since temporary absences would again appear among the changes to the network.

**refines [d002 › Q8](d002-requirements.md#guiding-questions)**

#### D7. Upkeep of the +P list

The list of AMBici's +P stations is rebuilt by hand with the script of [d005 › D18](d005-data-model.md#d18-ambicis-p-stations) every 3 months, and whenever Q8 shows an added AMBici station (D6). It needs a fixed interval because a station that already exists can gain +P with no change in the GBFS feed: the operator counted 14 +P stations in July 2024 and 57 later ([AMBici › `station_status`](../sources/ambici.md#station_status)). Until the next rebuild, such a station shows as full with no mention of its +P spaces, and DQM9 counts the bikes in them as errors.

- **An added station** has no +P until the list is rebuilt.
- **A station that disappears** keeps its row until then, with no effect, since no current count matches it.

What would change it: rebuilds that often find changes; the interval is then shortened, or the rebuild automated.

Rejected: a scheduled job that rebuilds the list and opens a pull request, since it adds a workflow to maintain, with permission to open pull requests, and automatic reads of a feed with no stated licence, for a list that rarely changes.

**extends [d005 › D18](d005-data-model.md#d18-ambicis-p-stations)**

#### D8. Published answers

Only the answer to Q1 is published as a file; those to Q2, Q3, Q5 and Q8 are kept in gold, where one acceptance query per question checks them on real data ([d007 › D2](d007-pipeline-design.md#d2-visualization-after-all-slices)). A published file has a contract to maintain, and its shape depends on the screen that reads it: Q3 alone could need the list of episodes, a summary per station and hour, or a ranking of stations. Following consumer-driven contracts, T041 defines each of those files when it designs its screen. Nothing is lost by waiting, since gold keeps the history from now on.

Q1's file already has its shape, set by [d008 › D2](d008-pipeline-platform-and-walking-skeleton.md#d2-published-file-the-latest-count-of-each-station). This task adds to it:

- five attributes of the station: its name, latitude, longitude, capacity and whether it has +P, which explains why a full AMBici station may still take bikes (D7). The first four are unknown until they arrive (D1); +P always has a value, since it comes from the project's own list. The places, such as the neighbourhood, are added by T060.6, which builds them;
- the mark of a frozen count (D2);
- the stations missing from the latest capture, without a count and with the same five attributes and the time they were last seen (D1).

Rejected: publishing Q5 and Q8 too, small and with a fairly predictable shape, since each adds a contract that nobody reads until T041, and their daily data would need its own limit in the alert on the age of published files (DQM10).

#### D9. Indicators that alert the owner

This task adds no alert. Following Google's SRE practice, an alert must call for an action, and of the four indicators of D5 only one always does:

| Indicator | What the owner can do when it misses its target | Alert |
|---|---|---|
| DQM7, minutes with a capture | Review capture | [ALR6](../observability.md#alerts), already in production |
| DQM5, frozen counts | Nothing: the stations are the provider's, and each frozen count is already marked (D2) | None |
| DQM8, lateness of each capture | Nothing: the delay is the provider's | None |
| DQM9, counts above capacity | In Bicing, nothing; in AMBici, check whether the +P list is out of date | None: it is looked at when the list is rebuilt (D7) |

The three without an alert are followed in gold.

What would change it: an indicator whose miss calls for an action that cannot wait for the next rebuild of the list; it then gets an alert.

Rejected: a ticket when AMBici misses DQM9's target, to rebuild the +P list sooner, since one station that gains +P barely moves the share of the whole network, so the ticket could miss the very case it is for, and it would need a new event from the pipeline, because Grafana does not read gold.

**refines [d007 › Children](d007-pipeline-design.md#16-children)**

#### D10. What already runs in production keeps working

The pipeline has run in production since November 2026, and this task builds on what it wrote without breaking it:

- **The stored counts,** which go back to October 2026, keep every value as written, as [d008 › D1](d008-pipeline-platform-and-walking-skeleton.md#d1-first-version-of-the-station-stock) sets, and are linked to the new dimensions like any new count. Without that link, a question such as a station's capacity in October would have no answer.
- **The published file** keeps its fields with their name and meaning, and only gains new ones. The stations of D1 that the latest capture does not list go in a list of their own, `stations_absent_from_latest_capture`, with their attributes and the time they were last seen, next to `stations`, which holds the rest.
- **The alerts** all stay in force. Each run does more work, so ALR19 (slower runs) and ALR20 (more operations on R2) may fire after the deployment; their [runbooks](../observability.md#runbooks) already provide for a new baseline.

Rejected: the absent stations in the same list as the rest, with unknown values allowed, since the file would no longer guarantee fields that always have a value today, such as `is_renting`, and the page would have to tell an absent station from one out of service.

#### D11. Security threats

This task adds no credential, service or permission, so the controls of [d008 › D10](d008-pipeline-platform-and-walking-skeleton.md#d10-security-of-the-skeleton) and [d007 › D8](d007-pipeline-design.md#d8-pipeline-security-threats) apply as they stand and are not repeated. One STRIDE pass over D1–D10 leaves the threats below, which come from what is new: text written by the provider in the published file, a file that also reads the dimensions, and stored counts that are linked to them.

| # | Threat (STRIDE) | Impact | Control | Requirement |
|---|---|---|---|---|
| `TH1` | Tampering: a text of the feed, such as a station's name, holds markup or SQL | A script runs in the visitor's browser, or a query changes the tables | The text is stored and published as it comes, always as data and never as part of a query; following OWASP's output encoding, the page escapes it when it shows it (Out of scope) | |
| `TH2` | Information disclosure: the published file shows internal columns of the dimensions, such as their keys or lineage | The internal structure is revealed | The file is built only from an explicit list of fields, in `stations` and in `stations_absent_from_latest_capture` (D10) | |
| `TH3` | Tampering: linking the stored counts to the dimensions (D10) changes, loses or duplicates some of them | The history in production is wrong, with no sign of it | The stored counts are compared before and after the link: the same rows with the same values, and only the link is new; otherwise, the previous state is restored | |

A false value from the provider, such as a wrong position, is a matter of data quality, not of security (D5, D6).

### 1.3 Requirements

<!-- Optional. The acceptance criteria, cited by number in the Test plan and the steps. They translate Decided at framing and cite the decision they come from; nothing is decided here.
One behaviour per requirement, verifiable, with a measurable threshold where one applies. Written in EARS:
- Ubiquitous: The <system> shall <response>.
- Event: When <trigger>, the <system> shall <response>.
- State: While <state>, the <system> shall <response>.
- Unwanted: If <condition>, then the <system> shall <response>.
- Optional: Where <feature is included>, the <system> shall <response>.
Only requirements specific to this task; project-wide rules (CLAUDE.md, ADRs) are not repeated. -->

- **R1** The pipeline shall take as a station's current count its row in the latest capture of its system, however old that capture is and whether or not the station is in service, and publish it with its capture time, `is_renting` and `is_returning`. (D1)
- **R2** Only while a station is missing from the latest capture of its system and its removal is not confirmed, the pipeline shall publish it without a count and with the time it was last seen. (D1, D6)
- **R3** While a station's attributes have not arrived, the pipeline shall store its counts and publish its current one, with its name, latitude, longitude and capacity as unknown. (D1)
- **R4** When the attributes of a station that lacked them arrive, the pipeline shall complete them for that same station, so that its earlier counts have them too. (D1)
- **R5** The pipeline shall mark a count as frozen only when it is a Bicing one and its `last_reported` is more than 1 h older than its capture time, judging each count on its own. (D2)
- **R6** The pipeline shall not change the values of a count because it is frozen. (D2)
- **R7** The pipeline shall record as an empty episode each run of consecutive counts of a station with no vehicles available, `is_renting` true and not frozen. (D3)
- **R8** The pipeline shall record as a full episode each run of consecutive counts of a station with no docks available, `is_returning` true and not frozen. (D3)
- **R9** When the count that follows an episode's last one shows a vehicle available, for an empty episode, or a dock available, for a full one, and does not cut it (R10), the pipeline shall end the episode at that count. (D3)
- **R10** If the count that follows an episode's last one comes more than 10 min after it, lacks the service flag the episode needs or is frozen, then the pipeline shall cut the episode at its last count, whatever the following one shows; 10 min or less, even with captures missing in between, shall not cut it. (D3)
- **R11** When a station is still empty or full at the first valid count after a cut, the pipeline shall start a new episode at that count. (D3)
- **R12** The pipeline shall measure an episode's duration from its first count to the count that ends it (R9) or, if it was cut or is still running, to its last count. (D3)
- **R13** The pipeline shall mark an episode's duration as a minimum unless both its end and its start were seen: its end, when a count ends it (R9); its start, when the station's previous count came 10 min or less before the episode's first one, had the service flag the episode needs, was not frozen and showed a vehicle available, for an empty episode, or a dock available, for a full one. (D3)

### 1.4 Done when

<!-- Optional. Only what closes this task and Requirements cannot express: operational actions, checks on real data, understanding. The general closing rule is checked in `.claude/skills/implement/review.md`. -->

- The targets of DQM5, DQM7, DQM8 and DQM9 are reviewed right after the deployment, with no waiting period, against the counts already stored since October 2026. DQM5's was measured with 24 h instead of the 1 h of D2, and DQM9's for AMBici with its +P stations included.

### 1.5 Out of scope

<!-- Optional. What someone could expect and will not be done, each item pointing to the task that covers it. -->

- Use by neighbourhood or post code — T060.3, which measures it with movements ([d002 › Q4, Q7](d002-requirements.md#guiding-questions)). The share of the fleet in use holds only for a whole system: a bike that leaves a zone may be parked in another, not in use.
  - TODO(T060.3): decide which measures of Q4, Q6 and Q7 are also given relative to size, so that zones and stations of different size compare: per dock, as Q4's trips per dock already are, or per vehicle usually at the zone's stations (departures over the mean stock, the inventory turnover).
- TODO(T060.6): add the station's places, such as its neighbourhood, to the published file, once it builds them (D8).
- TODO(T041): define and publish the files that answer Q2, Q3, Q5 and Q8, with the screens that read them (D8).
- TODO(T041): give the reader a guided path from each question to its answer, since the page is what shows the answers.
- TODO(T041): escape the feeds' texts, such as station names, when the page shows them (D11, `TH1`).

### 1.6 Open questions

<!-- Optional. The decisions still to take about the what, in dependency order. Each one closes as a decision in Decided at framing and leaves the table, so it is empty at Spec approval. Questions about the how are Plan decisions. -->

| OQ | Question | Depends on | Notes |
|---|---|---|---|

## 2. Plan — how

<!-- 2-3 sentences -->

### 2.1 Approach

<!-- Detailed plan organized by #### blocks.
Block `3. Steps` is written using this plan. In a document-only task, Approach lists the main and supporting deliverables instead, each already written.
A block may end with `Options considered`, with pros and cons, only for a decision asked of the owner, and listing only the alternatives that Decided at framing's item 3 keeps; a decision with none such has no Options considered.
-->

#### Carried-over inputs

Rules of the data model that move to the worksheet of the table they describe, keeping their IDs:

| Worksheet | Rules | Origin |
|---|---|---|
| Station stock | TR3, TR5, TR6, TR7, TR8, TR10 | [data-model › Station stock](../data-model.md#station-stock) |
| Station stock | TR53 | [data-model › Drill-across, service and timeliness](../data-model.md#drill-across-service-and-timeliness) |
| Station dimension | TR32, TR44 | [data-model › Dimensions](../data-model.md#dimensions) |
| +P list | TR46 | [data-model › Dimensions](../data-model.md#dimensions) |

### 2.2 Decision summary

<!-- It logs decisions about the plan, including changes. Oldest first.
Entries follow .claude/rules/docs/decision-log.md (log only, change links).
- Applies to: anchor link(s) to the section where the decision is applied, named in one or two words.
- Decided at: the Status phase where it was decided (Plan, Steps), or `<phase> review` when decided while reviewing that phase.
- R: Requirement affected.
-->

| # | Applies to | Decision | Reason | R | Decided at |
|---|---|---|---|---|---|
| | | | | | |

### 2.3 Architecture

<!-- Optional. One diagram and 2–3 sentences. -->

### 2.4 File layout

<!-- Every file and folder the task creates or modifies, documents included, as a tree: (new) or (modified), and its purpose or change in one line. A task that adds a component also lists its CI job in `.github/workflows/ci.yml` (recipe in `.claude/rules/code/ci.md`), and its version files, manifest and lockfile (`.claude/rules/code/dependencies.md`). -->

```text
<path>/
└── <file>      (new)        <purpose>
```

### 2.5 Components

<!-- Optional. One subsection per component. The contract is exact, in the component's own language, never pseudocode. -->

#### `<ComponentName>`

- **Responsibility:** `<one sentence>`
- **Location:** `path/to/file`
- **Contract:**

```python
```

### 2.6 Test plan

<!-- Optional. Every requirement has at least one verification method (IADT: Inspection, Analysis, Demonstration, Test). Test is the default, at the lowest level that can verify the requirement. Another method only when no test can: Inspection for configuration or documents, Analysis for production data or measurements, Demonstration for behaviour observed end to end, such as a third-party service. -->

| R | Method | What is verified | Level |
|---|---|---|---|
| R1 | Test / Inspection / Analysis / Demonstration | | unit / integration / e2e; — for other methods |

### 2.7 Breaking changes

<!-- Optional. Shared models or interfaces this design changes, and how their dependants are handled. -->

| File | Why it breaks | Strategy |
|---|---|---|
| | | |

### 2.8 What does not change

<!-- Optional. Code or documents that must not be modified. Out of scope limits the what; this section limits the how. -->

-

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

### Step 1 — `<Title>`

- **Status:** 💤 todo
- **Who:** Owner
- **Commit:** following the Git conventions in CLAUDE.md, with the design and step ID first in the description: `<type>: dNNN.sN <description>`.
- **R:** R1, R3 (or —)
- **Model:** `<model · effort>` (or —)
- **Review:** `<code | security | code and security | no>`
- **Records:** `<what the step writes in 4.1 Implemented>` (optional)

#### Scope

<!-- The result of the step. List the components, the files created or changed (code, tests, docs), and the tests from the Test plan that cover it. A reviewer should know what the diff will contain from this section alone. -->

#### Reads

<!-- List of reads containing what to read (be specific with paragraph or line), what contains the read, and why it is interesting here.  -->

#### Do

<!-- Numbered actions in execution order, one verb each (write, implement, update, run). Every file named here must appear in Scope; add nothing Scope does not list. -->

#### Check

<!-- command/s or verification with a yes/no result. -->

## 4. Close

<!-- The record of what the task delivered, for whoever opens this design later. -->

### 4.1 Implemented

<!-- Component — what was delivered; tests passing. In a document-only task: Deliverable — what it holds. A parent also names the children's issues created at its close; this block is not updated as they progress, since their state lives in their issues and their own working documents. The results of steps with Records are written here by those steps, when they run. -->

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
| | | | | |
