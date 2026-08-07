#!/usr/bin/env bash
# Shared helpers for tmux-taskwarrior.
# This file is sourced, never executed.

# Bash slices strings by character only under a UTF-8 locale. The tmux server
# inherits its environment from whichever client started it, which is not
# guaranteed to be UTF-8; under LC_ALL=C the slice operators go byte-wise and
# cut accented characters in half.
tw_force_utf8_locale() {
  case "${LC_ALL:-${LC_CTYPE:-${LANG:-}}}" in
    *UTF-8* | *utf-8* | *UTF8* | *utf8*) return 0 ;;
  esac

  local avail
  avail=$(locale -a 2>/dev/null) || return 0

  local candidate
  for candidate in C.utf8 C.UTF-8 en_US.utf8 en_US.UTF-8; do
    if grep -qxF "$candidate" <<<"$avail"; then
      export LC_ALL="$candidate"
      return 0
    fi
  done
}

# Collapse anything that would break the single-line status bar.
tw_sanitize() {
  local s=$1
  s=${s//$'\n'/ }
  s=${s//$'\r'/ }
  s=${s//$'\t'/ }
  printf '%s' "$s"
}

# tw_truncate <string> <max_chars> <ellipsis>
# The ellipsis is charged against the budget, so the result never exceeds
# max_chars display columns.
tw_truncate() {
  local s=$1 max=$2 ell=${3:-…} keep
  [[ $max =~ ^[0-9]+$ ]] || {
    printf '%s' "$s"
    return
  }
  if ((max == 0)) || ((${#s} <= max)); then
    printf '%s' "$s"
    return
  fi
  keep=$((max - ${#ell}))
  ((keep < 0)) && keep=0
  printf '%s%s' "${s:0:keep}" "$ell"
}

# tmux re-expands the output of #() as a format string, so a task description
# containing '#' or '#{...}' would be interpreted rather than displayed.
# Doubling '#' neutralises '#[', '#{' and '#(' in one stroke.
#
# Apply this ONLY to untrusted text (descriptions), never to the user's
# @taskwarrior_format_* values whose '#[fg=...]' is deliberate styling.
#
# Window names do NOT need this: tmux substitutes #W literally without
# re-expanding it, so doubling there would display a literal '##'.
tw_escape_tmux() {
  printf '%s' "${1//#/##}"
}

# tw_hms_to_seconds "6:12:40" -> 22360
# The 10# prefixes are load-bearing: "08" and "09" are invalid octal and would
# abort the arithmetic evaluation.
tw_hms_to_seconds() {
  local h m s
  IFS=: read -r h m s <<<"$1"
  printf '%s' $((10#${h:-0} * 3600 + 10#${m:-0} * 60 + 10#${s:-0}))
}

# tw_format_duration <seconds> <hm|hms|compact>
tw_format_duration() {
  local total=$1 style=${2:-hm} h m s
  [[ $total =~ ^-?[0-9]+$ ]] || total=0
  ((total < 0)) && total=0
  h=$((total / 3600))
  m=$(((total % 3600) / 60))
  s=$((total % 60))

  case $style in
    hms) printf '%d:%02d:%02d' "$h" "$m" "$s" ;;
    compact)
      if ((h > 0)); then
        printf '%dh%02d' "$h" "$m"
      elif ((m > 0)); then
        printf '%dm' "$m"
      else
        printf '%ds' "$s"
      fi
      ;;
    *) printf '%d:%02d' "$h" "$m" ;;
  esac
}

# Extract the day total out of `timew summary` output.
#
# The table body also contains H:MM:SS values in its per-interval columns, so we
# anchor on the LAST line that ends in one -- timewarrior always prints the
# grand total last. Returns 0 seconds when timewarrior printed
# "No filtered data found in the range ...", which it does with exit status 0.
tw_parse_timew_total() {
  local out=$1 line
  line=$(grep -E '[0-9]+:[0-9]{2}:[0-9]{2}[[:space:]]*$' <<<"$out" | tail -n1)
  if [[ -z $line ]]; then
    printf '0'
    return 0
  fi
  line=${line%"${line##*[![:space:]]}"} # strip trailing whitespace
  tw_hms_to_seconds "${line##* }"
}

# tw_iso_duration_to_seconds "PT1H2M3S" -> 3723
#
# `timew get dom.active.duration` answers in ISO-8601 duration syntax. Only the
# fields timewarrior can emit for an interval are handled -- days, hours,
# minutes, seconds. An interval has two real endpoints, so months and years,
# whose length is not fixed, never appear.
#
# 'M' is minutes after the 'T' and months before it; the in_time flag is what
# tells them apart. The 10#0 prefix covers both the octal trap and an absent
# number ("PT S" would otherwise abort the arithmetic).
tw_iso_duration_to_seconds() {
  local s=$1 total=0 num='' in_time=0 i c
  if [[ $s != P* ]]; then
    printf '0'
    return
  fi
  s=${s#P}
  for ((i = 0; i < ${#s}; i++)); do
    c=${s:i:1}
    case $c in
      [0-9]) num+=$c ;;
      T)
        in_time=1
        num=''
        ;;
      D) total=$((total + 10#0$num * 86400)) num='' ;;
      W) total=$((total + 10#0$num * 604800)) num='' ;;
      H) total=$((total + 10#0$num * 3600)) num='' ;;
      M)
        ((in_time)) && total=$((total + 10#0$num * 60))
        num=''
        ;;
      S) total=$((total + 10#0$num)) num='' ;;
      *) num='' ;;
    esac
  done
  printf '%s' "$total"
}

# tw_split_tags <raw> -- fills the TW_TAGS array.
#
# `timew get dom.active.tags` prints the tags space-separated, quoting only the
# ones that need it and backslash-escaping quotes inside them:
#
#     projX "Exibir usuários inativos" "ele disse \"oi\""
#
# Splitting on whitespace would shatter a task description into one bogus tag
# per word, and the summary filtered by those tags would match nothing.
declare -ga TW_TAGS=()
tw_split_tags() {
  local s=$1 tok='' open=0 esc=0 i c
  TW_TAGS=()
  for ((i = 0; i < ${#s}; i++)); do
    c=${s:i:1}
    if ((esc)); then
      tok+=$c
      esc=0
      continue
    fi
    case $c in
      '\') if ((open)); then esc=1; else tok+=$c; fi ;;
      '"') open=$((1 - open)) ;;
      ' ' | $'\t')
        if ((open)); then
          tok+=$c
        else
          [[ -n $tok ]] && TW_TAGS+=("$tok")
          tok=''
        fi
        ;;
      *) tok+=$c ;;
    esac
  done
  [[ -n $tok ]] && TW_TAGS+=("$tok")
  return 0
}

# Read every @taskwarrior_* option in a single `tmux show-options` fork rather
# than one fork per option -- this runs on every status-bar refresh.
declare -gA TW_OPT=()
tw_load_options() {
  local line key val
  while IFS= read -r line; do
    [[ $line == @taskwarrior_* ]] || continue
    key=${line%% *}
    val=${line#* }
    # show-options wraps values containing spaces in double quotes.
    [[ $val == '"'*'"' ]] && val=${val:1:${#val}-2}
    TW_OPT["$key"]=$val
  done < <(tmux show-options -g 2>/dev/null)
}

# tw_option <@name> <default>
tw_option() {
  local v=${TW_OPT[$1]-}
  if [[ -n $v ]]; then printf '%s' "$v"; else printf '%s' "$2"; fi
}
