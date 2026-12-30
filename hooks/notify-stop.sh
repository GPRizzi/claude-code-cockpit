#!/bin/bash
# Notifies when a session finishes.
. "$(dirname "$0")/cockpit-common.sh"
INPUT=$(cat)
KEY=$(session_key "$(field session_id)")
cancel_reminder "$KEY"
[ "$(field stop_hook_active)" = "true" ] && exit 0

# Lets notify-question.sh skip the generic "waiting for input" that follows a stop.
date +%s > "$COCKPIT_STATE/$KEY.stop"

resolve_project
TTY_PATH=$(find_tty)
MSG=$(t "Torna al terminale per la risposta" "Go back to the terminal for the answer")
[ -n "$SUBPATH" ] && MSG="$SUBPATH: $MSG"
play Glass
send_notification "$(t "Task completato" "Task finished")" "$MSG" &
exit 0
