#!/usr/bin/env bash
# Checks one recording rule against the logs of one UTC day, run by the owner from the
# project root (d012, Backtest): reads the rule's entry of the recording_rules local, so the
# expression checked is the deployed one, less its offset; runs it over the day through
# Grafana's data source proxy to Loki, one sample per window as the rule writes them; and
# compares that series with direct queries of the same events over the whole day.
# Usage: bash monitoring/scripts/backtest.sh <REC ID> [YYYY-MM-DD], yesterday by default.
# Exit 0: every check passes.
# Exit 1: a check fails, a query fails or its answer cannot be read, or the day has no
# event to check.
# Exit 2: unknown ID, bad date, or a missing tool, .env or variable.
#
# Never turn on command tracing (bash's xtrace option): it would print the secrets loaded
# from .env (d012, Backtest).
set -Eeuo pipefail

# Any other failure, such as an answer jq cannot read, is a failed run, not a usage error.
# A failure that exits 1 has said why already, so it is not reported twice.
trap 'status=$?; if ((status != 1)); then echo "Failed: the command at line $LINENO of backtest.sh exited $status." >&2; fi; exit 1' ERR

cd "$(dirname "$0")/../.."

stop() {
  echo "Stopped: $1" >&2
  exit 2
}

for tool in terraform jq curl; do
  command -v "$tool" > /dev/null || stop "$tool is not installed."
done

if [[ $# -lt 1 || $# -gt 2 ]]; then
  stop "usage: bash monitoring/scripts/backtest.sh <REC ID> [YYYY-MM-DD]"
fi
id="$1"
# The ID is written into a Terraform expression below, so only the REC form gets there.
[[ "$id" =~ ^REC[0-9]+$ ]] || stop "unknown ID $id; expected REC followed by a number."

# 1. Day: 00:00 to 24:00 UTC, in Unix seconds. jq does the date arithmetic, since date's
# options differ between macOS and Linux.
now="$(jq -n 'now | floor')"
if [[ $# -eq 2 ]]; then
  day="$2"
  [[ "$day" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || stop "bad date $day; expected YYYY-MM-DD."
  # Parsing accepts a day that does not exist, such as 02-30, and rolls it over; the round
  # trip rejects it.
  day_start="$(jq -n --arg d "$day" 'try ("\($d)T00:00:00Z" | fromdateiso8601
    | select((todateiso8601 | .[0:10]) == $d)) catch empty')"
  [[ -n "$day_start" ]] || stop "bad date $day; no such day."
else
  day_start=$((now - now % 86400 - 86400))
  day="$(jq -nr --argjson t "$day_start" '$t | todateiso8601 | .[0:10]')"
fi
day_end=$((day_start + 86400))

# 2. Secrets: the values Terraform already uses; no value is ever printed.
[[ -f .env ]] || stop ".env not found at the project root."
set -a
# shellcheck source=/dev/null
source .env
set +a
for var in TF_VAR_grafana_url TF_VAR_grafana_auth TF_VAR_loki_datasource_uid; do
  [[ -n "${!var:-}" ]] || stop "$var is not set in .env."
done

# 3. Rule: read with terraform console, which evaluates the configuration with no call to
# Grafana. A new worktree, or a changed lock file, lacks the locked provider until it is
# initialised.
terraform -chdir=monitoring init -input=false -lockfile=readonly > /dev/null
rule="$(echo "jsonencode(lookup(local.recording_rules, \"$id\", null))" \
  | terraform -chdir=monitoring console | jq -c 'fromjson')"
[[ "$rule" != "null" ]] || stop "unknown ID $id; it is not in the recording_rules local."
attr() {
  jq -r "$1" <<< "$rule"
}
kind="$(attr '.kind')"
expr="$(attr '.expr')"
field="$(attr '.field // ""')"
systems="$(attr '.systems | join(" ")')"
scale="$(attr '.scale')"
interval_s="$(attr '.interval_s')"
offset_s="$(attr '.offset_s')"
labels="$(attr '.labels | join(", ")')"

# The rule's last window of the day is read offset_s after midnight; before that the day is
# not complete in Loki.
if ((day_end + offset_s > now)); then
  if [[ $# -eq 1 ]]; then
    stop "yesterday's last window is not complete in Loki yet; run again in $((day_end + offset_s - now)) s."
  fi
  stop "bad date $day; its last window is complete in Loki only $offset_s s after its end."
fi

# The direct queries are built from the rule's attributes, not from its expression, so they
# check the expression rather than repeat it.
stream="$(attr '.selector')"
events="$(attr '.events | join("|")')"
if [[ -n "$events" ]]; then
  stream+=" | event=~\"$events\""
fi
stream+=" | json"
scaled=""
if [[ "$scale" != "1" ]]; then
  scaled=" * $scale"
fi
# A range aggregation over each field the rule reads, from a template whose @field@ names
# it: the rule's own field, or, for a field held once per system, each system's
# <system>_<field> labelled with its system and joined with `or`, as the rule reads them.
over_fields() {
  local template="$1" system joined=""
  if [[ -z "$systems" ]]; then
    echo "${template//@field@/$field}"
    return
  fi
  for system in $systems; do
    joined+="${joined:+ or }label_replace(${template//@field@/${system}_$field}, \"system\", \"$system\", \"\", \"\")"
  done
  echo "$joined"
}

# 4. Queries: through Grafana's data source proxy to Loki. The token goes in a header read
# from a file descriptor, so it is not in curl's arguments. Times are in nanoseconds, the
# form Loki documents.
loki() {
  local endpoint="$1" response
  shift
  if ! response="$(curl --silent --show-error --fail-with-body --get \
    --header @<(printf 'Authorization: Bearer %s\n' "$TF_VAR_grafana_auth") \
    "$@" \
    "${TF_VAR_grafana_url%/}/api/datasources/proxy/uid/${TF_VAR_loki_datasource_uid}/loki/api/v1/$endpoint")"; then
    echo "Failed: the query to Loki's $endpoint failed: $response" >&2
    exit 1
  fi
  if [[ "$(jq -r '.status' <<< "$response")" != "success" ]]; then
    echo "Failed: Loki's $endpoint did not succeed: $response" >&2
    exit 1
  fi
  echo "$response"
}
# An expression with no offset, evaluated once per interval: the first evaluation reads the
# day's first window and the last one its last, so the series holds the windows the rule
# reads for that day.
over_intervals() {
  local first=$((day_start + interval_s)) response misaligned
  response="$(loki query_range --data-urlencode "query=$1" \
    --data-urlencode "start=${first}000000000" \
    --data-urlencode "end=${day_end}000000000" \
    --data-urlencode "step=${interval_s}s")"
  # Loki can align a range query's evaluations to its step, which would move every window
  # off the day, so each sample must fall on a time requested.
  misaligned="$(jq --argjson first "$first" --argjson step "$interval_s" \
    '[.data.result[].values[][0] | floor | select((. - $first) % $step != 0)] | length' <<< "$response")"
  if [[ "$misaligned" != "0" ]]; then
    echo "Failed: Loki moved the evaluations off the times requested; the windows do not read the day." >&2
    exit 1
  fi
  echo "$response"
}
# One query over the whole day.
over_day() {
  loki query --data-urlencode "query=$1" --data-urlencode "time=${day_end}000000000"
}

# 5. Checks. A series is keyed by its labels, so each combination is compared on its own.
key='def key: .metric | to_entries | sort_by(.key) | map("\(.key)=\(.value)") | join(", ") | "{\(.)}";'
# {labels: f(the series' values)} of a range query.
per_series() {
  jq -c "$key [.data.result[] | {key: key, value: (.values | map(.[1] | tonumber) | $2)}] | from_entries" <<< "$1"
}
# {labels: value} of an instant query.
per_vector() {
  jq -c "$key [.data.result[] | {key: key, value: (.value[1] | tonumber)}] | from_entries" <<< "$1"
}
failed=0
# Prints a check with its two values, its total by sum or max, and each combination that
# differs; a combination found on one side only differs too.
compare() {
  local title="$1" total="$2" series="$3" direct="$4" result
  result="$(jq -rn --arg title "$title" --arg total "$total" --argjson a "$series" --argjson b "$direct" '
    def total(m): [m[]] | if length == 0 then 0 elif $total == "max" then max else add end;
    ([$a, $b] | map(keys) | add | unique) as $keys
    | [$keys[] | select($a[.] != $b[.]) | "  \(.): series \($a[.] // "none"), direct \($b[.] // "none")"] as $diff
    | "\(if ($diff | length) == 0 then "PASS" else "FAIL" end)  \($title): series \(total($a)), direct \(total($b))",
      $diff[]')"
  echo "$result"
  [[ "$result" == PASS* ]] || failed=1
}
# Prints a check that a list of samples is empty, with each sample found.
expect_none() {
  local title="$1" found="$2" count
  count="$(jq 'length' <<< "$found")"
  if [[ "$count" == "0" ]]; then
    echo "PASS  $title: 0"
  else
    echo "FAIL  $title: $count"
    jq -r '.[] | "  \(.)"' <<< "$found"
    failed=1
  fi
}
# The time a window starts, from the time of the evaluation that reads it.
window='def window(t): (t - $step) | todateiso8601;'

echo "Backtest of $id ($kind) on $day, UTC"
echo "Expression: $expr"

# Loki aligns a range query's evaluations to multiples of its step, which an offset that is
# not one cannot be added to. So the expression runs without its offset, evaluated at the
# ends of the day's windows: it reads the same windows the deployed rule does. Every offset
# must be the rule's, so that nothing else in the expression changes.
rule_offset=" offset ${offset_s}s"
unshifted="${expr//"$rule_offset"/}"
if [[ "$unshifted" == "$expr" || "$unshifted" =~ [[:space:]]offset[[:space:]] ]]; then
  echo "Failed: the expression's offsets are not all$rule_offset, so it cannot be checked." >&2
  exit 1
fi
echo "Run without$rule_offset, at the end of each window of the day."

series="$(over_intervals "$unshifted")"
if [[ "$kind" == "counter" ]]; then
  direct="$(over_day "sum by ($labels) (count_over_time($stream [86400s]))")"
  events_total="$(jq '[.data.result[].value[1] | tonumber] | add // 0' <<< "$direct")"
  if [[ "$events_total" == "0" ]]; then
    echo "Failed: no event of $id's stream on $day, so there is nothing to check." >&2
    exit 1
  fi
  # Check 1: each event is counted once, in the window it falls in.
  compare "Sum of the series = count over the day" sum "$(per_series "$series" add)" "$(per_vector "$direct")"
  # Check 2: a rule never writes 0; an interval with no event has no sample, which is what
  # ALR8 reads as silence.
  zeros="$(jq -c --argjson step "$interval_s" "$key $window"'
    [.data.result[] | key as $k | .values[] | select(.[1] | tonumber == 0) | "\($k) at \(window(.[0]))"]' <<< "$series")"
  expect_none "Samples of 0" "$zeros"
else
  carrying="$stream | @field@ != \"\""
  direct_count="$(over_day "sum by ($labels) ($(over_fields "count_over_time($carrying [86400s])"))")"
  events_total="$(jq '[.data.result[].value[1] | tonumber] | add // 0' <<< "$direct_count")"
  if [[ "$events_total" == "0" ]]; then
    echo "Failed: no event of $id's stream carries $field on $day, so there is nothing to check." >&2
    exit 1
  fi
  # The events that carry the field, counted window by window.
  per_interval="$(over_intervals "sum by ($labels) ($(over_fields "count_over_time($carrying [${interval_s}s])"))")"
  # Check 1: each event falls in one window of the day, and each window with an event has a
  # sample. A window can hold several events, such as when a slow pass ends in the next
  # one's window, and the rule writes one value for them.
  compare "Events counted by window = events that carry $field over the day" sum "$(per_series "$per_interval" add)" "$(per_vector "$direct_count")"
  compare "Samples of the series = windows with an event that carries $field" sum "$(per_series "$series" length)" "$(per_series "$per_interval" length)"
  # Check 2: the day's largest value, in the field's base units.
  direct_max="$(over_day "max by ($labels) ($(over_fields "max_over_time($stream | unwrap @field@ [86400s])"))$scaled")"
  compare "Largest value of the series = largest $field over the day" max "$(per_series "$series" max)" "$(per_vector "$direct_max")"
  # Check 3: an interval with no event that carries the field has no sample.
  # Both responses are read as files, since a day of samples can exceed the size of a
  # command's arguments.
  stray="$(jq -c -s --argjson step "$interval_s" "$key $window"'
    .[0] as $s | .[1] as $c
    | ([$c.data.result[] | key as $k | .values[] | {key: "\($k)@\(.[0])", value: true}] | from_entries) as $with_events
    | [$s.data.result[] | key as $k | .values[] | select($with_events["\($k)@\(.[0])"] | not)
       | "\($k) at \(window(.[0]))"]' <(echo "$series") <(echo "$per_interval"))"
  expect_none "Samples in an interval with no event" "$stray"
  # Output: the windows whose sample stands for several events; they fail no check.
  echo "Windows with several events:"
  jq -r --argjson step "$interval_s" "$key $window"'
    [.data.result[] | key as $k | .values[] | select(.[1] | tonumber > 1)
     | "  \($k) at \(window(.[0])): \(.[1])"]
    | if length == 0 then "  none" else .[] end' <<< "$per_interval"
fi

# Output: the intervals in which no series has a sample, merged into runs of windows.
echo "Empty intervals, by window:"
jq -r --argjson step "$interval_s" \
  --argjson first "$((day_start + interval_s))" --argjson last "$day_end" "$window"'
  ([.data.result[].values[][0] | floor] | unique) as $seen
  | ([range($first; $last + 1; $step)] - $seen)
  | reduce .[] as $t ([]; if length > 0 and .[-1][1] + $step == $t then .[-1][1] = $t else . + [[$t, $t]] end)
  | if length == 0 then "  none" else .[] | "  \(window(.[0])) to \(.[1] | todateiso8601)" end' <<< "$series"

if ((failed)); then
  echo "Result: FAIL"
  exit 1
fi
echo "Result: PASS"
