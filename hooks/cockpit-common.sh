#!/bin/bash
# Shared helpers, sourced by the other hooks. Must stay bash 3.2 compatible (macOS).

COCKPIT_STATE="${COCKPIT_STATE:-$HOME/.claude/cache/cockpit}"
mkdir -p "$COCKPIT_STATE" 2>/dev/null

# t "italiano" "english": COCKPIT_LANG wins, otherwise the system locale decides.
t() {
  case "${COCKPIT_LANG:-${LANG:-en}}" in
    it*) printf '%s' "$1" ;;
    *)   printf '%s' "$2" ;;
  esac
}

# True only for a file the installer wrote and nobody has changed since. Fingerprints of what
# was installed are in $COCKPIT_STATE/installed; versions/known has those of earlier releases.
is_cockpit_file() { # $1 = file, $2 = folder of the repository
  [ -f "$1" ] || return 1
  grep -qxF "$(shasum -a 256 < "$1" | cut -c1-64)" "$COCKPIT_STATE/installed" "$2/versions/known" 2>/dev/null
}

# First free name: $1, then $1.2, $1.3 and so on.
free_name() {
  local name="$1" n=2
  while [ -e "$name" ] || [ -L "$name" ]; do name="$1.$n"; n=$((n + 1)); done
  printf '%s' "$name"
}

field() { printf '%s' "$INPUT" | jq -r --arg k "$1" '.[$k] // ""' 2>/dev/null; }

# Every state file is per session: one session must never silence another.
session_key() {
  local k
  k=$(printf '%s' "$1" | tr -cd 'A-Za-z0-9_-' | cut -c1-64)
  # Ids that clean up to the same name (a.b and ab) must stay apart.
  [ "$k" = "$1" ] || k="$k-$(printf '%s' "$1" | shasum -a 256 | cut -c1-8)"
  printf '%s' "${k:-default}"
}

cancel_reminder() { # $1 = session key
  local f="$COCKPIT_STATE/$1.pid"
  [ -f "$f" ] || return 0
  local pid; pid=$(cat "$f")
  # After a restart the number may be gone, or belong to another program.
  case "$(ps -p "$pid" -o command= 2>/dev/null)" in
    *notify-question.sh*) kill "$pid" 2>/dev/null ;;
  esac
  rm -f "$f"
}

# Seconds since the epoch stored in a file; a huge number if there is none.
seconds_since() {
  local then
  then=$(cat "$1" 2>/dev/null)
  case "$then" in ''|*[!0-9]*) echo 999999 ;; *) echo $(( $(date +%s) - then )) ;; esac
}

# Walk up the process tree: a hook's direct parent may have no terminal.
find_tty() {
  local pid=$PPID name i
  for i in 1 2 3 4 5 6 7 8; do
    [ -n "$pid" ] && [ "$pid" -gt 1 ] 2>/dev/null || return 0
    name=$(ps -p "$pid" -o tty= 2>/dev/null | tr -d ' ')
    case "$name" in ''|'?'*) ;; *) printf '/dev/%s' "$name"; return 0 ;; esac
    pid=$(ps -p "$pid" -o ppid= 2>/dev/null | tr -d ' ')
  done
}

# Sets ROOT_NAME and SUBPATH from the hook input.
resolve_project() {
  local cwd transcript candidate root=""
  cwd=$(field cwd); [ -z "$cwd" ] && cwd="$PWD"
  transcript=$(field transcript_path)
  if [ -n "$transcript" ]; then
    # The encoded project directory is converted back to its root path.
    candidate=$(basename "$(dirname "$transcript")" | sed 's|-|/|g')
    [ -d "$candidate" ] && root="$candidate"
  fi
  ROOT_NAME=$(basename "${root:-$cwd}")
  SUBPATH=""
  if [ -n "$root" ] && [ "${cwd#"$root"/}" != "$cwd" ]; then SUBPATH="${cwd#"$root"/}"; fi
}

play() { afplay -v 2.0 "/System/Library/Sounds/$1.aiff" >/dev/null 2>&1 & }

send_notification() { # $1 = subtitle, $2 = message
  local title="Claude Code · 📁 $ROOT_NAME" icon="$HOME/.claude/assets/claude-icon.png"
  if command -v terminal-notifier >/dev/null 2>&1; then
    set -- -title "$title" -subtitle "$1" -message "$2" -ignoreDnD \
      -execute "'$HOME/.claude/hooks/focus-terminal.sh' '$TTY_PATH' '$KEY' '$(printf '%s' "${TERM_PROGRAM:-}" | tr -cd 'A-Za-z0-9._-')'"
    [ -f "$icon" ] && set -- "$@" -contentImage "$icon"
    terminal-notifier "$@" >/dev/null 2>&1
  else
    # Text goes in as arguments, never as AppleScript source.
    osascript -e 'on run argv' \
      -e 'display notification (item 3 of argv) with title (item 1 of argv) subtitle (item 2 of argv)' \
      -e 'end run' "$title" "$1" "$2" >/dev/null 2>&1
  fi
}
