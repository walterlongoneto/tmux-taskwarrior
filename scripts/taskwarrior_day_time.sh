#!/usr/bin/env bash
# Status-bar worker: total time worked today, across all tasks.
#
# Invoked from #() on every status-interval tick (5s by default), so it stays at
# two forks: one `tmux show-options`, one `timew summary`.
#
# The whole styled fragment is rendered here rather than in taskwarrior.tmux so
# that it can collapse to nothing without leaving an orphan icon and a coloured
# block sitting on the bar.

set -uo pipefail

CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/helpers.sh
source "$CURRENT_DIR/helpers.sh"

main() {
  tw_force_utf8_locale
  tw_load_options

  local timew_bin=${TASKWARRIOR_TMUX_TIMEW_BIN:-timew}
  local fmt_begin fmt_end icon time_format no_time_text
  fmt_begin=$(tw_option @taskwarrior_format_begin '#[fg=white,bg=colour236]')
  fmt_end=$(tw_option @taskwarrior_format_end '#[fg=default,bg=default]')
  icon=$(tw_option @taskwarrior_icon_time '⏱ ')
  time_format=$(tw_option @taskwarrior_time_format 'hm')
  no_time_text=$(tw_option @taskwarrior_no_time_text '0:00')

  local body
  if ! command -v "$timew_bin" >/dev/null 2>&1; then
    body=$no_time_text
  else
    local out seconds
    if out=$("$timew_bin" summary :day 2>/dev/null); then
      seconds=$(tw_parse_timew_total "$out")
    else
      seconds=0
    fi

    if ((seconds > 0)); then
      body=$(tw_format_duration "$seconds" "$time_format")
    else
      body=$no_time_text
    fi
  fi

  # An empty idle string means "render nothing at all", not "render an empty
  # coloured block".
  [[ -z $body ]] && return 0

  printf '%s%s%s %s\n' "$fmt_begin" "$icon" "$body" "$fmt_end"
}

main "$@"
