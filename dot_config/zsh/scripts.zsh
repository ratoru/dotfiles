#!/usr/bin/env zsh
# ---------------------------------------
# Utility Functions
# ---------------------------------------

# Allows lazygit to switch directory
lg() {
  export LAZYGIT_NEW_DIR_FILE=~/.lazygit/newdir

  lazygit "$@"
  if [ -f "$LAZYGIT_NEW_DIR_FILE" ]; then
    cd "$(cat "$LAZYGIT_NEW_DIR_FILE")"
    rm -f "$LAZYGIT_NEW_DIR_FILE"
  fi
}

# Assume AWS Profile for current terminal session
function aws-prof() {
  if [ -z "$1" ]; then
    echo ${AWS_PROFILE}
  else
    export AWS_PROFILE=$@
  fi
}

# Create a new directory and enter it
function mkd() {
  mkdir -p "$@" && cd "$_"
}

# Change working directory to the top-most Finder window location -- macOS only
function cdf() { # short for `cdfinder`
  cd "$(osascript -e 'tell app "Finder" to POSIX path of (insertion location as alias)')"
}

# Determine size of a file or total size of a directory
function fs() {
  if du -b /dev/null >/dev/null 2>&1; then
    local arg=-sbh
  else
    local arg=-sh
  fi
  if [[ -n "$@" ]]; then
    du $arg -- "$@"
  else
    du $arg .[^.]* ./*
  fi
}

# Create a data URL from a file
function dataurl() {
  local mimeType=$(file -b --mime-type "$1")
  if [[ $mimeType == text/* ]]; then
    mimeType="${mimeType};charset=utf-8"
  fi
  echo "data:${mimeType};base64,$(openssl base64 -in "$1" | tr -d '\n')"
}

# Recursively delete files that match a certain pattern
# (by default delete all `.DS_Store` files)
# Thanks @wilto - github.com/Wilto/dotfiles/blob/master/bash/functions/cleanup
function cleanup() {
  local q="${1:-*.DS_Store}"
  find . -type f -name "$q" -ls -delete
}

# README: Combine ripgrep, fzf, bat for very fancy CLI searching
# https://junegunn.github.io/fzf/tips/ripgrep-integration/
# ripgrep->fzf->vim [QUERY]
function rfv() (
  RELOAD='reload:rg --column --color=always --smart-case {q} || :'
  OPENER='if [[ $FZF_SELECT_COUNT -eq 0 ]]; then
            nvim {1} +{2}     # No selection. Open the current line in nvim.
          else
            nvim +cw -q {+f}  # Build quickfix list for the selected items.
          fi'
  fzf </dev/null \
    --disabled --ansi --multi \
    --bind "start:$RELOAD" --bind "change:$RELOAD" \
    --bind "enter:become:$OPENER" \
    --bind "ctrl-o:execute:$OPENER" \
    --bind 'alt-a:select-all,alt-d:deselect-all,ctrl-/:toggle-preview' \
    --delimiter : \
    --preview 'bat --style=full --color=always --highlight-line {2} {1}' \
    --preview-window '~4,+{2}+4/3,<80(up)' \
    --query "$*"
)

# Change ghostty config on the fly.
function ghosttyc {
  local GHOSTTY_DIR="$HOME/.config/ghostty"
  local CMD="sed -i '' 's:\(config-file = {1}\)/.*:\1/{2}:' $GHOSTTY_DIR/config && osascript -so -e 'tell application \"Ghostty\" to activate' -e 'tell application \"System Events\" to keystroke \",\" using {command down, shift down}'"
  fd \
    --type f \
    --exclude 'config' \
    --exclude 'README.md' \
    --base-directory $GHOSTTY_DIR |
    fzf \
      --style full \
      --layout=reverse \
      --list-label=" Settings " \
      --preview "bat --color=always --style=numbers -l INI $GHOSTTY_DIR/{}" \
      --preview-label=" Preview " \
      --delimiter=/ \
      --bind="enter:become:$CMD"
}

# Launch a project in a new Rex session, using zoxide to find the directory.
# Opens four tabs: claude, nvim, lazygit, and a shell split in two. Programs are
# typed into a shell, so quitting one leaves you at a prompt.
p() {
  local target_dir created session block tab
  target_dir=$(zoxide query "$1" 2>/dev/null)
  if [[ -z "$target_dir" ]]; then
    echo "No match found in zoxide for: $1"
    return 1
  fi

  # Fall back to the installed server's CLI when `rex` isn't on PATH.
  local rex="${commands[rex]:-$HOME/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex}"

  created=$("$rex" new "${target_dir:t}" -c "$target_dir" --window claude --json) || return
  session=$(jq -er '.session_id' <<<"$created") || return
  block=$(jq -er '.initial_windows[0].block_ids[0]' <<<"$created") || return
  "$rex" send -s "$session" -b "$block" claude
  "$rex" send-key -s "$session" -b "$block" enter

  for tab in nvim lazygit shell; do
    created=$("$rex" window new "$tab" -s "$session" -c "$target_dir" --focus=false --json) || return
    block=$(jq -er '.block_ids[0]' <<<"$created") || return
    if [[ "$tab" == shell ]]; then
      "$rex" split -s "$session" -b "$block" -c "$target_dir" --focus=false >/dev/null
    else
      "$rex" send -s "$session" -b "$block" "$tab"
      "$rex" send-key -s "$session" -b "$block" enter
    fi
  done

  # Switching the app to the new session needs Remote Control enabled in Rex.
  open -a Rex
  "$rex" do session.select session_id="$session" &>/dev/null ||
    echo "Created Rex session '${target_dir:t}'. Select it in Rex, or turn on Remote Control (Settings > General) to switch automatically."
}

# Show most used commands
function historystat {
  history 0 | awk '{print $2}' | sort | uniq -c | sort -n -r | head
}

# Measure the prompt speed
function promptspeed {
  for i in $(seq 1 10); do /usr/bin/time zsh -i -c exit; done
}

# Fzf over open ports
function ports {
  sudo netstat -tulpn | grep LISTEN | fzf
}

# Start timer and send MacOS notification.
# Useful to remember to take eye-breaks.
# You will have to enable notifications for 'Script Editor'.
function timer() {
  local input=$1
  local seconds=0

  # Default to minutes if no unit is given
  if [[ "$input" =~ ^[0-9]+$ ]]; then
    seconds=$((input * 60))
  elif [[ "$input" =~ ^([0-9]+)([smh])$ ]]; then
    local value=${match[1]}
    local unit=${match[2]}
    case $unit in
    s) seconds=$value ;;
    m) seconds=$((value * 60)) ;;
    h) seconds=$((value * 3600)) ;;
    *)
      echo "Unknown time unit."
      return 1
      ;;
    esac
  else
    echo "Usage: timer <number>[s|m|h] (e.g., 30s, 20m, 1h). Default unit is minutes."
    return 1
  fi

  echo "Timer set for $seconds seconds."
  sleep $seconds
  if [[ "$OSTYPE" == "darwin"* ]]; then
    osascript -e 'display notification "Your timer has elapsed." with title "Time is up" sound name "Morse"'
  else
    echo -e "\a"
    echo "Time is up!"
  fi
}
