#!/usr/bin/env bash
# Status-bar worker: time spent on the task running right now, falling back to
# the total worked today when no task is running. The icon says which of the two
# is on screen.
#
# Invoked from #() on every status-interval tick (5s by default), so it stays at
# three forks: one `tmux show-options`, and two `timew` -- one to ask whether a
# task is running, one to add up its time.
#
# The whole styled fragment is rendered here rather than in taskwarrior.tmux so
# that it can collapse to nothing without leaving an orphan icon and a coloured
# block sitting on the bar.

set -uo pipefail

CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/helpers.sh
source "$CURRENT_DIR/helpers.sh"

# Sum of today's intervals for the running task, or the running interval alone
# when @taskwarrior_task_time_scope says so. Echoes seconds; the caller has
# already established that a task is running.
task_seconds() {
  local timew_bin=$1 scope=$2 duration=$3 tags=$4
  local interval seconds out

  interval=$(tw_iso_duration_to_seconds "$duration")
  if [[ $scope != day ]] || [[ -z $tags ]]; then
    printf '%s' "$interval"
    return
  fi

  # Before bash 4.4, expanding an empty array under `set -u` aborts the script
  # as an unbound variable -- so the count is checked, not assumed.
  tw_split_tags "$tags"
  if ((${#TW_TAGS[@]} == 0)); then
    printf '%s' "$interval"
    return
  fi

  # A task description is one timewarrior tag, so the filter is exact. It can
  # still fail: timewarrior's parser reads a single-word tag that happens to be
  # a date ("yesterday") as part of the range and rejects the command. The
  # running interval is the honest answer when that happens.
  if ! out=$("$timew_bin" summary :day "${TW_TAGS[@]}" 2>/dev/null); then
    printf '%s' "$interval"
    return
  fi

  seconds=$(tw_parse_timew_total "$out")
  # :day clips at midnight, so a task started yesterday and still running would
  # otherwise report less than the interval that is on screen right now.
  ((seconds < interval)) && seconds=$interval
  printf '%s' "$seconds"
}

# Total across every task today. Zero when timewarrior has nothing to report.
day_seconds() {
  local timew_bin=$1 out
  if out=$("$timew_bin" summary :day 2>/dev/null); then
    tw_parse_timew_total "$out"
  else
    printf '0'
  fi
}

main() {
  tw_force_utf8_locale
  tw_load_options

  local timew_bin=${TASKWARRIOR_TMUX_TIMEW_BIN:-timew}
  local fmt_begin fmt_end icon_task icon_day time_format no_time_text scope
  fmt_begin=$(tw_option @taskwarrior_format_begin '#[fg=white,bg=colour236]')
  fmt_end=$(tw_option @taskwarrior_format_end '#[fg=default,bg=default]')
  icon_task=$(tw_option @taskwarrior_icon_task '▸ ')
  icon_day=$(tw_option @taskwarrior_icon_time '⏱ ')
  time_format=$(tw_option @taskwarrior_time_format 'hm')
  no_time_text=$(tw_option @taskwarrior_no_time_text '0:00')
  scope=$(tw_option @taskwarrior_task_time_scope 'day')

  local icon=$icon_day body=''

  if ! command -v "$timew_bin" >/dev/null 2>&1; then
    body=$no_time_text
  else
    # Both DOM references in one fork. There is no dom.active.* to read when
    # nothing is being tracked -- timewarrior fails the whole command, and that
    # failure *is* the "no task running" signal.
    local dom duration tags seconds
    if dom=$("$timew_bin" get dom.active.duration dom.active.tags 2>/dev/null) && [[ -n $dom ]]; then
      duration=${dom%% *}
      tags=${dom#* }
      # No space at all means the interval carries no tags.
      [[ $tags == "$dom" ]] && tags=''

      icon=$icon_task
      seconds=$(task_seconds "$timew_bin" "$scope" "$duration" "$tags")
      # A task that just started sits at 0:00, and that is information rather
      # than silence -- the icon says a task is running. Only the idle branch
      # is allowed to go quiet.
      body=$(tw_format_duration "$seconds" "$time_format")
    else
      seconds=$(day_seconds "$timew_bin")
      if ((seconds > 0)); then
        body=$(tw_format_duration "$seconds" "$time_format")
      else
        body=$no_time_text
      fi
    fi
  fi

  # An empty idle string means "render nothing at all", not "render an empty
  # coloured block".
  [[ -z $body ]] && return 0

  printf '%s%s%s %s\n' "$fmt_begin" "$icon" "$body" "$fmt_end"
}

main "$@"
