#!/bin/bash
INPUT=$(cat)
ACTIVE=$(echo "$INPUT" | jq -r '.stop_hook_active // false' 2>/dev/null)

# Comunque, anche se siamo in stop_hook_active=true (loop goal), killa il loop
# di promemoria notifiche: l'utente ha già risposto a una eventuale domanda
PIDFILE=/tmp/claude_notify_pid
if [ -f "$PIDFILE" ]; then
  kill "$(cat "$PIDFILE")" 2>/dev/null
  rm -f "$PIDFILE"
fi

[ "$ACTIVE" = "true" ] && exit 0

# Marca timestamp Stop per evitare Notification fantasma subito dopo
date +%s > /tmp/claude_last_stop

CWD=$(echo "$INPUT" | jq -r '.cwd // ""' 2>/dev/null)
TRANSCRIPT=$(echo "$INPUT" | jq -r '.transcript_path // ""' 2>/dev/null)
[ -z "$CWD" ] && CWD="$PWD"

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
[ -z "$ROOT_NAME" ] && ROOT_NAME=$(basename "$CWD")
[ -z "$ROOT_NAME" ] && ROOT_NAME="terminale"

SUBPATH=""
if [ -n "$ROOT_PATH" ] && [ "${CWD#$ROOT_PATH/}" != "$CWD" ] && [ "$CWD" != "$ROOT_PATH" ]; then
  SUBPATH="${CWD#$ROOT_PATH/}"
fi

TTY_NAME=$(ps -p $PPID -o tty= 2>/dev/null | tr -d ' ')
TTY_PATH=""
[ -n "$TTY_NAME" ] && TTY_PATH="/dev/$TTY_NAME"

afplay -v 2.0 /System/Library/Sounds/Glass.aiff >/dev/null 2>&1 &

if command -v terminal-notifier >/dev/null 2>&1; then
  NOTIF_MSG="Torna al terminale per la risposta"
  [ -n "$SUBPATH" ] && NOTIF_MSG="[$SUBPATH] $NOTIF_MSG"
  terminal-notifier \
    -title "Claude Code · 📁 $ROOT_NAME" \
    -subtitle "Task completato" \
    -message "$NOTIF_MSG" \
    -contentImage "$HOME/.claude/assets/claude-icon.png" \
    -execute "$HOME/.claude/hooks/focus-terminal.sh '$TTY_PATH'" \
    -ignoreDnD \
    >/dev/null 2>&1 &
fi

exit 0
