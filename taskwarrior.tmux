#!/usr/bin/env bash
# TPM entry point. Runs once when tmux loads its config.
#
# Substitutes #{taskwarrior_time} inside status-left / status-right with the
# #() invocation of the worker. No styling happens here: the worker owns the
# whole rendered fragment so it can collapse to nothing when there is nothing to
# show, instead of leaving an orphan icon and a coloured block on the bar.

CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

get_tmux_option() {
  local option_value
  option_value=$(tmux show-option -gqv "$1")
  if [ -z "$option_value" ]; then echo "$2"; else echo "$option_value"; fi
}

update_status() {
  local status_value placeholder
  status_value="$(get_tmux_option "$1")"
  [ -z "$status_value" ] && return
  # Global replacement, so a placeholder may appear more than once.
  for placeholder in "${placeholders[@]}"; do
    status_value="${status_value//$placeholder/$command}"
  done
  tmux set-option -gq "$1" "$status_value"
}

# The segment used to show only the day total, and was named after it.
# #{taskwarrior_day_time} stays accepted so an existing status line keeps
# working -- both spellings render the same fragment.
placeholders=("\#{taskwarrior_time}" "\#{taskwarrior_day_time}")
command="#($CURRENT_DIR/scripts/taskwarrior_time.sh)"

update_status "status-left"
update_status "status-right"

# The window-rename half needs a Taskwarrior hook, which TPM cannot install for
# us -- it only manages files under ~/.tmux/plugins. Nudge once rather than
# failing, since the status-bar half works without it.
if [ "$(get_tmux_option "@taskwarrior_hook_warning" "on")" = "on" ] &&
  [ ! -e "$HOME/.task/hooks/on-modify.tmux-window" ]; then
  tmux display-message "tmux-taskwarrior: run 'make install' in $CURRENT_DIR to enable window renaming"
fi
