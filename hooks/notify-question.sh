#!/bin/bash
# Notifies when a session needs an answer, then reminds you twice.
. "$(dirname "$0")/cockpit-common.sh"
COOLDOWN_SECONDS=5
REMIND_EVERY="${COCKPIT_REMIND_EVERY:-60}"

INPUT=$(cat)
KEY=$(session_key "$(field session_id)")
MESSAGE=$(field message)

[ "$(seconds_since "$COCKPIT_STATE/$KEY.stop")" -lt 3 ] && exit 0

case "$(printf '%s %s' "$MESSAGE" "$(field title)" | tr '[:upper:]' '[:lower:]')" in
  *permission*|*approve*|*confirm*|*attention*|*question*) ;;
  *) exit 0 ;;
esac

[ "$(seconds_since "$COCKPIT_STATE/$KEY.cooldown")" -lt "$COOLDOWN_SECONDS" ] && exit 0
date +%s > "$COCKPIT_STATE/$KEY.cooldown"
cancel_reminder "$KEY"

resolve_project
TTY_PATH=$(find_tty)
MSG="${MESSAGE:-$(t "Torna al terminale per rispondere" "Go back to the terminal to answer")}"
[ -n "$SUBPATH" ] && MSG="$SUBPATH: $MSG"
play Funk
send_notification "$(t "Domanda in attesa" "Waiting for your answer")" "$MSG" &

PIDFILE="$COCKPIT_STATE/$KEY.pid"
(
  for i in 1 2; do
    sleep "$REMIND_EVERY"
    [ -f "$PIDFILE" ] || exit 0
    play Funk
    send_notification "$(t "Ancora in attesa" "Still waiting")" \
      "$(t "Sta aspettando da un po'..." "It has been waiting for a while...")"
  done
  rm -f "$PIDFILE"
) </dev/null >/dev/null 2>&1 &
echo $! > "$PIDFILE"
disown
exit 0
