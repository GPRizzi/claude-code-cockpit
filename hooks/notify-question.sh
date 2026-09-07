#!/bin/bash
PIDFILE=/tmp/claude_notify_pid
COOLDOWN_FILE=/tmp/claude_notify_cooldown
COOLDOWN_SECONDS=5
LOG_FILE=/tmp/claude_notify.log

INPUT=$(cat)
MESSAGE=$(echo "$INPUT" | jq -r '.message // ""' 2>/dev/null)
TITLE=$(echo "$INPUT" | jq -r '.title // ""' 2>/dev/null)
CWD=$(echo "$INPUT" | jq -r '.cwd // ""' 2>/dev/null)
TRANSCRIPT=$(echo "$INPUT" | jq -r '.transcript_path // ""' 2>/dev/null)
[ -z "$CWD" ] && CWD="$PWD"

# Ricava la directory radice della sessione dal transcript_path:
# ~/.claude/projects/-Users-<utente>-Jarvis/abc.jsonl → $HOME/Jarvis
ROOT_PATH=""
ROOT_NAME=""
if [ -n "$TRANSCRIPT" ]; then
  PROJECT_DIR=$(basename "$(dirname "$TRANSCRIPT")")
  CANDIDATE=$(echo "$PROJECT_DIR" | sed 's|-|/|g')
  if [ -d "$CANDIDATE" ]; then
    ROOT_PATH="$CANDIDATE"
    ROOT_NAME=$(basename "$CANDIDATE")
  fi
fi
# Fallback: usa la cwd
[ -z "$ROOT_NAME" ] && ROOT_NAME=$(basename "$CWD")
[ -z "$ROOT_NAME" ] && ROOT_NAME="terminale"

# Sottocartella relativa (se cwd è dentro la root)
SUBPATH=""
if [ -n "$ROOT_PATH" ] && [ "${CWD#$ROOT_PATH/}" != "$CWD" ] && [ "$CWD" != "$ROOT_PATH" ]; then
  SUBPATH="${CWD#$ROOT_PATH/}"
fi

echo "[$(date '+%H:%M:%S')] root=\"$ROOT_NAME\" sub=\"$SUBPATH\" title=\"$TITLE\" message=\"$MESSAGE\"" >> "$LOG_FILE"

now=$(date +%s)

# Skip se è arrivato un Stop nei 3 secondi precedenti (è il "waiting for your input"
# generico che Claude Code manda dopo ogni fine task, non una vera domanda)
STOP_FILE=/tmp/claude_last_stop
if [ -f "$STOP_FILE" ]; then
  stop_age=$((now - $(cat "$STOP_FILE" 2>/dev/null || echo 0)))
  if [ "$stop_age" -lt 3 ]; then
    echo "[$(date '+%H:%M:%S')] SKIP: post-stop fantom (${stop_age}s)" >> "$LOG_FILE"
    exit 0
  fi
fi

LOW="$(echo "$MESSAGE $TITLE" | tr '[:upper:]' '[:lower:]')"
case "$LOW" in
  *"needs your permission"*|*"permission"*|*"approve"*|*"confirm"*|*"attention"*|*"question"*)
    : # vera richiesta interactive → procedi
    ;;
  *)
    exit 0
    ;;
esac
if [ -f "$COOLDOWN_FILE" ]; then
  age=$((now - $(stat -f %m "$COOLDOWN_FILE" 2>/dev/null || echo 0)))
  if [ "$age" -lt "$COOLDOWN_SECONDS" ]; then
    exit 0
  fi
fi
touch "$COOLDOWN_FILE"

if [ -f "$PIDFILE" ]; then
  kill "$(cat "$PIDFILE")" 2>/dev/null
  rm -f "$PIDFILE"
fi

TTY_NAME=$(ps -p $PPID -o tty= 2>/dev/null | tr -d ' ')
TTY_PATH=""
[ -n "$TTY_NAME" ] && TTY_PATH="/dev/$TTY_NAME"

afplay -v 2.0 /System/Library/Sounds/Funk.aiff >/dev/null 2>&1 &

if command -v terminal-notifier >/dev/null 2>&1; then
  NOTIF_MSG="${MESSAGE:-Torna al terminale per rispondere}"
  [ -n "$SUBPATH" ] && NOTIF_MSG="[$SUBPATH] $NOTIF_MSG"
  terminal-notifier \
    -title "Claude Code · 📁 $ROOT_NAME" \
    -subtitle "Domanda in attesa" \
    -message "$NOTIF_MSG" \
    -contentImage "$HOME/.claude/assets/claude-icon.png" \
    -execute "$HOME/.claude/hooks/focus-terminal.sh '$TTY_PATH'" \
    -ignoreDnD \
    >/dev/null 2>&1 &
fi

(
  for i in 1 2; do
    sleep 60
    [ -f "$PIDFILE" ] || exit 0
    afplay -v 2.0 /System/Library/Sounds/Funk.aiff >/dev/null 2>&1
    if command -v terminal-notifier >/dev/null 2>&1; then
      terminal-notifier \
        -title "Claude Code · 📁 $ROOT_NAME" \
        -subtitle "Ancora in attesa" \
        -message "Sta aspettando da un po'..." \
        -contentImage "$HOME/.claude/assets/claude-icon.png" \
        -execute "$HOME/.claude/hooks/focus-terminal.sh '$TTY_PATH'" \
        -ignoreDnD \
        >/dev/null 2>&1
    fi
  done
  rm -f "$PIDFILE"
) </dev/null >/dev/null 2>&1 &
echo $! > "$PIDFILE"
disown

exit 0
