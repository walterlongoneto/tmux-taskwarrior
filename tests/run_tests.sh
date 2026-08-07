#!/usr/bin/env bash
# Plain-bash test harness -- no bats, no shellcheck, no jq required.

set -uo pipefail

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(dirname "$TESTS_DIR")"
FAKES="$TESTS_DIR/fakes"

# shellcheck source=scripts/helpers.sh
source "$ROOT_DIR/scripts/helpers.sh"
tw_force_utf8_locale

PASS=0
FAIL=0

assert_eq() { # <name> <expected> <actual>
  if [ "$2" = "$3" ]; then
    PASS=$((PASS + 1))
  else
    FAIL=$((FAIL + 1))
    printf 'FAIL  %s\n        expected: %q\n        actual:   %q\n' "$1" "$2" "$3"
  fi
}

assert_contains() { # <name> <haystack> <needle>
  case "$2" in
    *"$3"*) PASS=$((PASS + 1)) ;;
    *)
      FAIL=$((FAIL + 1))
      printf 'FAIL  %s\n        %q not found in:\n%s\n' "$1" "$3" "$2"
      ;;
  esac
}

assert_not_contains() { # <name> <haystack> <needle>
  case "$2" in
    *"$3"*)
      FAIL=$((FAIL + 1))
      printf 'FAIL  %s\n        %q unexpectedly present in:\n%s\n' "$1" "$3" "$2"
      ;;
    *) PASS=$((PASS + 1)) ;;
  esac
}

DESC='Exibir usuários inativos nos relatórios de usuários'

# --- tw_format_duration ------------------------------------------------------
assert_eq 'duration zero' '0:00' "$(tw_format_duration 0 hm)"
assert_eq 'duration 6:12' '6:12' "$(tw_format_duration 22364 hm)"
assert_eq 'duration rolls to the hour' '1:00' "$(tw_format_duration 3600 hm)"
assert_eq 'duration just under the hour' '0:59' "$(tw_format_duration 3599 hm)"
assert_eq 'duration hms' '6:12:44' "$(tw_format_duration 22364 hms)"
assert_eq 'duration compact hours' '6h12' "$(tw_format_duration 22364 compact)"
assert_eq 'duration compact minutes' '38m' "$(tw_format_duration 2300 compact)"
assert_eq 'duration compact seconds' '9s' "$(tw_format_duration 9 compact)"
assert_eq 'duration clamps negative' '0:00' "$(tw_format_duration -50 hm)"
assert_eq 'duration rejects garbage' '0:00' "$(tw_format_duration 'abc' hm)"

# --- tw_hms_to_seconds -------------------------------------------------------
assert_eq 'hms basic' '22364' "$(tw_hms_to_seconds '6:12:44')"
# 08 and 09 are invalid octal; without the 10# prefixes this aborts the shell.
assert_eq 'hms octal trap' '489' "$(tw_hms_to_seconds '0:08:09')"
assert_eq 'hms large hours' '445556' "$(tw_hms_to_seconds '123:45:56')"

# --- tw_truncate -------------------------------------------------------------
assert_eq 'truncate leaves short strings alone' 'short' "$(tw_truncate 'short' 20 '…')"
assert_eq 'truncate at exact length' 'exactly-ten' "$(tw_truncate 'exactly-ten' 11 '…')"
truncated=$(tw_truncate "$DESC" 20 '…')
assert_eq 'truncate honours the budget including the ellipsis' '20' "${#truncated}"
assert_eq 'truncate does not split the accent' 'Exibir usuários ina…' "$truncated"
assert_eq 'truncate with max 0 is a no-op' "$DESC" "$(tw_truncate "$DESC" 0 '…')"
assert_eq 'truncate with non-numeric max is a no-op' "$DESC" "$(tw_truncate "$DESC" 'x' '…')"

# --- tw_escape_tmux ----------------------------------------------------------
assert_eq 'escape plain hash' 'Fix ##42' "$(tw_escape_tmux 'Fix #42')"
assert_eq 'escape format directive' '##{pane_current_path}' "$(tw_escape_tmux '#{pane_current_path}')"
assert_eq 'escape style directive' '##[fg=red]' "$(tw_escape_tmux '#[fg=red]')"

# --- tw_sanitize -------------------------------------------------------------
assert_eq 'sanitize newlines' 'a b c' "$(tw_sanitize $'a\nb\tc')"

# Order matters: escaping before truncating would make '#' cost two characters
# and blow the budget.
ordered=$(tw_escape_tmux "$(tw_truncate "$(tw_sanitize '#### padding text here')" 10 '…')")
assert_eq 'sanitize -> truncate -> escape keeps the budget' '########' "${ordered:0:8}"

# --- tw_parse_timew_total ----------------------------------------------------
real_output=$(TW_FAKE_SCENARIO=data "$FAKES/timew" summary :day)
assert_eq 'parses the grand total, not an interval row' '22364' "$(tw_parse_timew_total "$real_output")"

empty_output=$(TW_FAKE_SCENARIO=empty "$FAKES/timew" summary :day)
assert_eq 'no data today parses as zero' '0' "$(tw_parse_timew_total "$empty_output")"
assert_eq 'empty output parses as zero' '0' "$(tw_parse_timew_total '')"

filtered_output=$(TW_FAKE_SCENARIO=data "$FAKES/timew" summary :day 'Exibir usuários inativos')
assert_eq 'parses the total of a filtered summary' '12225' "$(tw_parse_timew_total "$filtered_output")"

# --- tw_iso_duration_to_seconds ----------------------------------------------
assert_eq 'iso duration full' '5025' "$(tw_iso_duration_to_seconds 'PT1H23M45S')"
assert_eq 'iso duration minutes only' '1200' "$(tw_iso_duration_to_seconds 'PT20M')"
assert_eq 'iso duration seconds only' '9' "$(tw_iso_duration_to_seconds 'PT9S')"
assert_eq 'iso duration zero' '0' "$(tw_iso_duration_to_seconds 'PT0S')"
# 08 and 09 are invalid octal here too.
assert_eq 'iso duration octal trap' '489' "$(tw_iso_duration_to_seconds 'PT08M09S')"
assert_eq 'iso duration with days' '93784' "$(tw_iso_duration_to_seconds 'P1DT2H3M4S')"
# 'M' before the T is months, after it is minutes. Timewarrior never emits the
# former, but reading it as 60 seconds would be a silent 30-day error.
assert_eq 'iso duration ignores months' '3600' "$(tw_iso_duration_to_seconds 'P2MT1H')"
assert_eq 'iso duration rejects garbage' '0' "$(tw_iso_duration_to_seconds 'abc')"
assert_eq 'iso duration rejects empty' '0' "$(tw_iso_duration_to_seconds '')"

# --- tw_split_tags -----------------------------------------------------------
tw_split_tags 'projX "Exibir usuários inativos"'
assert_eq 'split finds both tags' '2' "${#TW_TAGS[@]}"
assert_eq 'split keeps the bare tag' 'projX' "${TW_TAGS[0]}"
assert_eq 'split keeps a quoted tag whole' 'Exibir usuários inativos' "${TW_TAGS[1]}"

tw_split_tags '"ele disse \"oi\" ok" proj2'
assert_eq 'split unescapes inner quotes' 'ele disse "oi" ok' "${TW_TAGS[0]}"
assert_eq 'split resumes after the escaped quotes' 'proj2' "${TW_TAGS[1]}"

tw_split_tags 'solo'
assert_eq 'split handles a single bare tag' 'solo' "${TW_TAGS[0]}"
tw_split_tags ''
assert_eq 'split of nothing yields nothing' '0' "${#TW_TAGS[@]}"

# --- status-bar worker (integration, fake timew) -----------------------------
WORKER="$ROOT_DIR/scripts/taskwarrior_time.sh"

# The fake tmux answers `show-options -g`, so these assertions do not depend on
# the @taskwarrior_* options the developer has set for real.
run_worker() { # <scenario> [<@option value>...]
  local scenario=$1 opts=''
  shift
  [ "$#" -gt 0 ] && opts=$(printf '%s\n' "$@")
  env PATH="$FAKES:$PATH" FAKE_TMUX_OPTIONS="$opts" \
    TASKWARRIOR_TMUX_TIMEW_BIN="${TW_TEST_BIN:-$FAKES/timew}" \
    TW_FAKE_SCENARIO="$scenario" "$WORKER"
}

# Task running: today's total for *that* task (2:00 earlier + 1:23:45 now),
# not the 6:12 the whole day adds up to.
out=$(run_worker active)
assert_contains 'worker renders the running task total' "$out" '3:23'
assert_not_contains 'worker does not render the day total while a task runs' "$out" '6:12'
assert_contains 'a running task gets the task icon' "$out" '▸ '
assert_not_contains 'a running task does not get the day icon' "$out" '⏱ '

# Only the running interval, on request.
out=$(run_worker active '@taskwarrior_task_time_scope interval')
assert_contains 'scope=interval renders the running interval alone' "$out" '1:23'
assert_not_contains 'scope=interval ignores the rest of the day' "$out" '3:23'

# Both icons are the user's to change.
out=$(run_worker active '@taskwarrior_icon_task [*] ')
assert_contains 'the task icon is configurable' "$out" '[*] 3:23'
out=$(run_worker data '@taskwarrior_icon_time [t] ')
assert_contains 'the day icon is configurable' "$out" '[t] 6:12'

# An interval with no tags has nothing to filter by: the interval itself is the
# only honest answer.
out=$(run_worker active_untagged)
assert_contains 'an untagged interval falls back to its own duration' "$out" '0:20'
assert_contains 'an untagged interval still counts as a running task' "$out" '▸ '

# Timewarrior rejecting the tag filter must not blank the segment.
out=$(run_worker active_filter_fails)
assert_contains 'a rejected tag filter falls back to the interval' "$out" '0:40'
assert_contains 'a rejected tag filter keeps the task icon' "$out" '▸ '

# No task running: back to the day total, under the other icon.
out=$(run_worker data)
assert_contains 'worker renders the day total when idle' "$out" '6:12'
assert_contains 'the day total gets the clock icon' "$out" '⏱ '
assert_not_contains 'the day total does not get the task icon' "$out" '▸ '

out=$(run_worker empty)
assert_contains 'worker shows 0:00 when nothing is tracked' "$out" '0:00'

out=$(TW_TEST_BIN=/nonexistent run_worker data)
rc=$?
assert_eq 'worker exits 0 without timew' '0' "$rc"
assert_contains 'worker degrades to 0:00 without timew' "$out" '0:00'

out=$(run_worker fail)
assert_contains 'worker survives a failing timew' "$out" '0:00'

# --- hook: the pass-through contract -----------------------------------------
# This is the invariant that matters most: a hook that mangles its stdout breaks
# `task start` itself.
HOOK="$ROOT_DIR/hooks/on-modify.tmux-window"

STOPPED='{"description":"Exibir usuários inativos","status":"pending","uuid":"aaa-111"}'
STARTED='{"description":"Exibir usuários inativos","start":"20260731T175512Z","status":"pending","uuid":"aaa-111"}'
DONE='{"description":"Exibir usuários inativos","end":"20260731T190000Z","status":"completed","uuid":"aaa-111"}'
# A description that itself contains the text a naive substring check looks for.
TRAP='{"description":"document the \"start\": field","status":"pending","uuid":"bbb-222"}'

run_hook() { # <original> <modified>
  printf '%s\n%s\n' "$1" "$2" | env -u TMUX -u TMUX_PANE "$HOOK"
}

assert_eq 'hook echoes the modified task verbatim (start)' "$STARTED" "$(run_hook "$STOPPED" "$STARTED")"
assert_eq 'hook echoes the modified task verbatim (stop)' "$STOPPED" "$(run_hook "$STARTED" "$STOPPED")"
assert_eq 'hook echoes the modified task verbatim (done)' "$DONE" "$(run_hook "$STARTED" "$DONE")"
assert_eq 'hook echoes the modified task verbatim (no transition)' "$TRAP" "$(run_hook "$TRAP" "$TRAP")"

printf '%s\n%s\n' "$STOPPED" "$STARTED" | env -u TMUX -u TMUX_PANE "$HOOK" >/dev/null
assert_eq 'hook exits 0 outside tmux' '0' "$?"

printf 'not json\nstill not json\n' | "$HOOK" >/dev/null 2>&1
assert_eq 'hook exits 0 on malformed input' '0' "$?"

# A PATH holding the interpreter but no tmux at all. (Emptying PATH entirely
# would only prove that /usr/bin/env cannot find python3.)
NO_TMUX_BIN=$(mktemp -d)
ln -s "$(command -v python3)" "$NO_TMUX_BIN/python3"
printf '%s\n%s\n' "$STOPPED" "$STARTED" | env PATH="$NO_TMUX_BIN" TMUX=fake TMUX_PANE=%9 "$HOOK" >/dev/null
assert_eq 'hook exits 0 when tmux is missing' '0' "$?"
rm -rf "$NO_TMUX_BIN"

# --- hook: rename behaviour with a fake tmux ---------------------------------
LOG=$(mktemp)
hook_with_tmux() { # <original> <modified>  [env assignments via caller]
  : >"$LOG"
  printf '%s\n%s\n' "$1" "$2" |
    env PATH="$FAKES:$PATH" TMUX=fake TMUX_PANE=%9 FAKE_TMUX_LOG="$LOG" \
      "${FAKE_ENV[@]}" "$HOOK" >/dev/null
  cat "$LOG"
}

FAKE_ENV=()
log=$(hook_with_tmux "$STOPPED" "$STARTED")
assert_contains 'start renames the window' "$log" 'rename-window -t %9'
assert_contains 'start applies the prefix and truncation' "$log" '▸ Exibir usuários inativos'
assert_contains 'start disables automatic-rename' "$log" 'automatic-rename off'
assert_contains 'start saves the previous name' "$log" '@taskwarrior_saved_name original-name'
assert_contains 'start records the owning task' "$log" '@taskwarrior_uuid aaa-111'

# Pins the default budget: a 63-character description keeps 49 characters plus
# the ellipsis. Lowering the default silently would go unnoticed otherwise.
LONG='{"description":"Exibir usuários inativos há mais de 90 dias no relatório mensal","start":"20260731T175512Z","status":"pending","uuid":"aaa-111"}'
log=$(hook_with_tmux "$STOPPED" "$LONG")
assert_contains 'start truncates at the default 50 characters' "$log" '▸ Exibir usuários inativos há mais de 90 dias no re…'

# A second task started in a window already owned must not overwrite the saved
# original name -- otherwise it could never be restored.
FAKE_ENV=(FAKE_TMUX_UUID=aaa-111)
log=$(hook_with_tmux "$STOPPED" '{"description":"Segunda task","start":"20260731T180000Z","status":"pending","uuid":"ccc-333"}')
assert_contains 'second task still renames' "$log" 'rename-window -t %9'
assert_not_contains 'second task does not re-save the window name' "$log" '@taskwarrior_saved_name'

FAKE_ENV=(FAKE_TMUX_UUID=aaa-111 FAKE_TMUX_SAVED_NAME=original-name)
log=$(hook_with_tmux "$STARTED" "$STOPPED")
assert_contains 'stop restores the previous name' "$log" 'rename-window -t %9 original-name'
assert_contains 'stop unsets automatic-rename when it was inherited' "$log" '-u automatic-rename'
assert_contains 'stop clears the ownership marker' "$log" '-u @taskwarrior_uuid'

FAKE_ENV=(FAKE_TMUX_UUID=aaa-111 FAKE_TMUX_SAVED_NAME=original-name FAKE_TMUX_SAVED_AUTO=off)
log=$(hook_with_tmux "$STARTED" "$STOPPED")
assert_contains 'stop restores an explicit automatic-rename value' "$log" 'automatic-rename off'

# Stopping a task that no longer owns the window must leave it alone.
FAKE_ENV=(FAKE_TMUX_UUID=ccc-333 FAKE_TMUX_SAVED_NAME=original-name)
log=$(hook_with_tmux "$STARTED" "$STOPPED")
assert_not_contains 'stopping a non-owning task does not rename' "$log" 'rename-window'

FAKE_ENV=(FAKE_TMUX_UUID=aaa-111 FAKE_TMUX_SAVED_NAME=original-name)
log=$(hook_with_tmux "$STARTED" "$DONE")
assert_contains 'task done restores the window' "$log" 'rename-window -t %9 original-name'

# `task done` on a task that was never started: no transition at all.
FAKE_ENV=()
log=$(hook_with_tmux "$STOPPED" '{"description":"Exibir usuários inativos","status":"completed","uuid":"aaa-111"}')
assert_not_contains 'done on a stopped task is a no-op' "$log" 'rename-window'

# The false positive a substring check would hit: this description contains the
# literal text "start": but the task was never started.
FAKE_ENV=()
log=$(hook_with_tmux "$TRAP" "$TRAP")
assert_not_contains 'a description containing "start": is not a transition' "$log" 'rename-window'

# Editing the description of a running task updates the name in place.
FAKE_ENV=(FAKE_TMUX_UUID=aaa-111)
RETITLED='{"description":"Titulo novo","start":"20260731T175512Z","status":"pending","uuid":"aaa-111"}'
log=$(hook_with_tmux "$STARTED" "$RETITLED")
assert_contains 'retitling a running task renames the window' "$log" '▸ Titulo novo'
assert_not_contains 'retitling does not re-save the original name' "$log" '@taskwarrior_saved_name'

rm -f "$LOG"

# --- summary -----------------------------------------------------------------
printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
