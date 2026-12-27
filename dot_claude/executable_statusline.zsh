#!/usr/bin/env zsh
#
# Claude Code statusline. Edit the *_FG colors below, or the `seg[...]`/
# `right+=` lines in main(), to change segments -- no build step.
#
# Layout: left-aligned segments, then rate limits + model/effort pushed
# flush right using $COLUMNS (set by Claude Code). When the line doesn't
# fit, segments are dropped in DROP_ORDER.
#
# Requires: zsh, git, jq, Claude Code >= 2.1.251 (for prompt_cache).
#
# Wire up in ~/.claude/settings.json (refreshInterval keeps git state
# current while the session is idle):
#   { "statusLine": { "type": "command", "command": "~/.claude/statusline.zsh",
#                     "refreshInterval": 10 } }

setopt extendedglob
zmodload zsh/datetime  # EPOCHSECONDS, strftime

# --- palette ---------------------------------------------------------------
readonly RESET=$'\e[0m'
readonly MODEL_FG=$'\e[38;2;96;96;121m'
readonly DIR_FG=$'\e[38;2;110;148;178m'
readonly BRANCH_FG=$'\e[38;2;96;96;121m'
readonly DIRTY_FG=$'\e[38;2;187;157;189m'
readonly SYNC_FG=$'\e[38;2;224;131;152m'
readonly ADD_FG=$'\e[38;2;96;96;121m'
readonly DEL_FG=$'\e[38;2;96;96;121m'
readonly CTX_FG=$'\e[38;2;243;190;124m'
readonly CACHE_FG=$'\e[38;2;127;165;99m'
readonly COLD_FG=$'\e[38;2;216;100;126m'
readonly RATE_FG=$'\e[38;2;243;190;124m'
readonly COST_FG=$'\e[38;2;216;100;126m'
readonly FAST_FG=$'\e[38;2;243;190;124m'

# Nerd-font context bar glyphs, empty (0) to full (7).
readonly -a CTX_BAR=("󰪞" "󰪟" "󰪠" "󰪡" "󰪢" "󰪣" "󰪤" "󰪥")

# Columns to leave free: Claude Code puts spacing on both sides of the row
# and truncates anything wider than $COLUMNS - 4.
readonly -i RIGHT_MARGIN=4

# From this usage % on, show a rate limit's reset time. The 7-day limit is
# hidden entirely below it.
readonly -i RATE_HIGH=70

# Left segments in display order, and the order they are dropped in when the
# line is too wide. Dir, git and context usage always stay.
readonly -a LEFT_ORDER=(dir git jj lines ctx cache cost)
readonly -a DROP_ORDER=(lines cost cache jj)

# Sets REPLY to the on-screen width of $1, ignoring SGR color codes.
visible_width() {
  local plain=${1//$'\e'\[[0-9;]#m/}
  REPLY=${(m)#plain}
}

# 950 -> 950, 82400 -> 82k, 1250000 -> 1.2M
format_tokens() {
  local -i n=$1
  if ((n >= 1000000)); then
    printf '%d.%dM' $((n / 1000000)) $((n % 1000000 / 100000))
  elif ((n >= 1000)); then
    printf '%dk' $((n / 1000))
  else
    printf '%d' $n
  fi
}

# Prints " →14:30", or " →Thu" if $1 (epoch seconds) is over a day away.
reset_suffix() {
  local -i at=${1%%.*}
  ((at > 0)) || return
  local fmt='%H:%M' when
  ((at - EPOCHSECONDS > 86400)) && fmt='%a'
  strftime -s when "$fmt" $at
  print -r -- " →${when}"
}

# Parses `git status --porcelain=v2 --branch` output (passed in as $1).
# Prints "branch[*][ ⇣][⇡]", or nothing if not a repo.
git_segment() {
  local git_out=$1
  [[ -z "$git_out" ]] && return

  local branch="" dirty="" line
  local -i has_upstream=0 ahead=0 behind=0

  while IFS= read -r line; do
    [[ -z "$line" ]] && continue
    if [[ "$line" == '#'* ]]; then
      case "$line" in
      '# branch.head '*)
        branch=${line#'# branch.head '}
        [[ "$branch" == "(detached)" ]] && branch="DETACHED"
        ;;
      '# branch.upstream '*) has_upstream=1 ;;
      '# branch.ab '*)
        local ab=${line#'# branch.ab '}
        local a=${ab%% *} b=${ab##* }
        ahead=${a#+}
        behind=${b#-}
        ;;
      esac
    else
      # First non-header line means a tracked/untracked change exists.
      dirty=1
      break
    fi
  done <<<"$git_out"

  [[ -z "$branch" ]] && return

  local seg="${BRANCH_FG}${branch}${RESET}"
  [[ -n "$dirty" ]] && seg+="${DIRTY_FG}*${RESET}"
  if ((has_upstream && (ahead > 0 || behind > 0))); then
    seg+=" "
    ((behind > 0)) && seg+="${SYNC_FG}⇣${RESET}"
    ((ahead > 0)) && seg+="${SYNC_FG}⇡${RESET}"
  fi
  print -r -- "$seg"
}

# Parses the newline-separated `jj log` template output (passed in as $1):
# bookmark names, then change id. Prints "bookmark-or-change-id", or
# nothing if not a jj repo.
jj_segment() {
  local jj_out=$1
  [[ -z "$jj_out" ]] && return

  local -a lines=("${(@f)jj_out}")
  local bookmarks=$lines[1] change_id=$lines[2]
  [[ -z "$change_id" ]] && return

  local label=${bookmarks:-$change_id}
  print -r -- "${BRANCH_FG}${label}${RESET}"
}

# Last up-to-3 path components of $1, relative to $HOME, shrunk to fit
# within $2 columns.
dir_segment() {
  local cwd=$1 rel=$1
  local -i maxlen=$2
  if [[ "$cwd" == "$HOME" ]]; then
    rel="~"
  elif [[ -n "$HOME" && "$cwd" == "$HOME"/* ]]; then
    rel=${cwd#$HOME/}
  elif [[ "$cwd" != / ]]; then
    rel=${rel#/}
  fi

  local dir=$rel
  if [[ "$rel" != / ]]; then
    local -a parts=("${(@s:/:)rel}")
    local -i n=${#parts}
    local -i keep=$((n < 3 ? n : 3))
    while ((keep >= 1)); do
      dir="${(j:/:)parts[n-keep+1,n]}"
      ((${#dir} <= maxlen)) && break
      ((keep--))
    done
  fi
  print -r -- "${DIR_FG}${dir}${RESET}"
}

main() {
  local input=$(cat)

  # Start git (and jj, if installed) now so they overlap with the jq parse
  # below; their output is read from the pipes afterwards. The $+commands[]
  # check is a hash-table lookup, not a fork.
  local -i git_fd jj_fd=0
  exec {git_fd}< <(GIT_OPTIONAL_LOCKS=0 git status --porcelain=v2 --branch 2>/dev/null)
  if (( $+commands[jj] )); then
    exec {jj_fd}< <(jj log -r @ --no-graph --ignore-working-copy \
      -T 'bookmarks ++ "\n" ++ change_id.short(8) ++ "\n"' 2>/dev/null)
  fi

  # One jq fork, one field per line, in the same order as the reads below.
  # Absent, null and false all become "".
  local -a f=("${(@f)$(jq -r '
    .model.display_name // "",
    .effort.level // "",
    .fast_mode // "",
    .workspace.current_dir // "",
    .context_window.used_percentage // "",
    .cost.total_cost_usd // "",
    .cost.total_lines_added // 0,
    .cost.total_lines_removed // 0,
    (.prompt_cache | if .caching_observed then
      .warm // "",
      .expires_at // 0,
      ((.hit_ratio // 0) * 100 | round),
      .recache_tokens_if_cold // 0
    else "", 0, "", 0 end),
    .rate_limits.five_hour.used_percentage // "",
    .rate_limits.five_hour.resets_at // 0,
    .rate_limits.seven_day.used_percentage // "",
    .rate_limits.seven_day.resets_at // 0
  ' <<<"$input")}")

  local model=$f[1] effort=$f[2] fast=$f[3] cwd=$f[4] used_pct=$f[5] cost=$f[6]
  local -i added=$f[7] removed=$f[8]
  local cache_warm=$f[9] cache_expires=$f[10] cache_hit=$f[11] cache_recache=$f[12]
  local five_hour=$f[13] five_hour_reset=$f[14]
  local seven_day=$f[15] seven_day_reset=$f[16]

  local git_out=$(<&$git_fd) jj_out=""
  ((jj_fd)) && jj_out=$(<&$jj_fd)

  # --- left cluster, keyed by the names in LEFT_ORDER
  local -A seg=()

  seg[dir]=$(dir_segment "$cwd" $((${COLUMNS:-80} / 2)))
  seg[git]=$(git_segment "$git_out")
  seg[jj]=$(jj_segment "$jj_out")

  local -a lines=()
  ((added > 0)) && lines+="${ADD_FG}+${added}${RESET}"
  ((removed > 0)) && lines+="${DEL_FG}-${removed}${RESET}"
  seg[lines]="${(j: :)lines}"

  # % of the auto-compact window, so 100% is where compaction kicks in.
  if [[ -n "$used_pct" ]]; then
    local -i pct=${used_pct%%.*}
    local -i level=$(((pct * 8 + 50) / 100))
    ((level > 7)) && level=7
    seg[ctx]="${CTX_FG}${CTX_BAR[level + 1]}${pct}%${RESET}"
  fi

  # Session-wide cache hit rate, or once the cache has expired, how many
  # tokens the next message has to write to it again.
  if [[ -n "$cache_hit" ]]; then
    if [[ "$cache_warm" == true ]] && ((cache_expires > EPOCHSECONDS)); then
      seg[cache]="${CACHE_FG}↻${cache_hit}%${RESET}"
    else
      seg[cache]="${COLD_FG}↻cold"
      ((cache_recache > 0)) && seg[cache]+=" $(format_tokens $cache_recache)"
      seg[cache]+=$RESET
    fi
  fi

  [[ -n "$cost" ]] && seg[cost]="${COST_FG}\$$(printf '%.2f' "$cost")${RESET}"

  # --- right cluster: rate limits, model/effort (model flush against the edge)
  local -a right=()
  local -i rate

  if [[ -n "$five_hour" ]]; then
    rate=${five_hour%%.*}
    local rate_seg="⏱${rate}%"
    ((rate >= RATE_HIGH)) && rate_seg+=$(reset_suffix "$five_hour_reset")
    right+="${RATE_FG}${rate_seg}${RESET}"
  fi

  if [[ -n "$seven_day" ]]; then
    rate=${seven_day%%.*}
    ((rate >= RATE_HIGH)) &&
      right+="${RATE_FG}7d ${rate}%$(reset_suffix "$seven_day_reset")${RESET}"
  fi

  local model_seg="${MODEL_FG}${model}${effort:+ ($effort)}${RESET}"
  [[ -n "$fast" ]] && model_seg="${FAST_FG}↯${RESET}${model_seg}"
  right+=$model_seg

  # --- join, dropping segments until it fits
  local -i usable_cols=$((${COLUMNS:-80} - RIGHT_MARGIN)) left_len right_len pad
  local right_joined="${(j: :)right}" left_joined key REPLY
  visible_width "$right_joined"; right_len=$REPLY

  local -a drops=($DROP_ORDER) left
  while true; do
    left=()
    for key in $LEFT_ORDER; do
      [[ -n "$seg[$key]" ]] && left+="$seg[$key]"
    done
    left_joined="${(j: :)left}"
    visible_width "$left_joined"; left_len=$REPLY
    pad=$((usable_cols - left_len - right_len))
    ((pad >= 1 || ${#drops} == 0)) && break
    seg[$drops[1]]=""
    shift drops
  done

  # Still too wide: cut the path down to its last component.
  if ((pad < 1)); then
    seg[dir]=$(dir_segment "$cwd" 1)
    left[1]=$seg[dir]
    left_joined="${(j: :)left}"
    visible_width "$left_joined"; left_len=$REPLY
    pad=$((usable_cols - left_len - right_len))
    ((pad < 1)) && pad=1
  fi

  local pad_str
  printf -v pad_str '%*s' "$pad" ''

  print -r -- "${left_joined}${pad_str}${right_joined}"
}

main
