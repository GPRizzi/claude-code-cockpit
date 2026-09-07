#!/bin/bash
# Attiva la tab Apple Terminal (o iTerm) corrispondente al tty passato come argomento.
# Usato come azione `-execute` di terminal-notifier al click della notifica.
# Killa anche il loop di notifiche ripetute (se attivo).

PIDFILE=/tmp/claude_notify_pid
if [ -f "$PIDFILE" ]; then
  kill "$(cat "$PIDFILE")" 2>/dev/null
  rm -f "$PIDFILE"
fi

TTY_PATH="${1:-}"

if [ -n "$ITERM_SESSION_ID" ] || pgrep -x "iTerm2" >/dev/null 2>&1; then
  osascript <<APPLESCRIPT >/dev/null 2>&1
tell application "iTerm" to activate
APPLESCRIPT
  exit 0
fi

osascript <<APPLESCRIPT >/dev/null 2>&1
tell application "Terminal"
    activate
    if "$TTY_PATH" is not "" then
        try
            repeat with w in windows
                repeat with t in tabs of w
                    try
                        if (tty of t as string) is "$TTY_PATH" then
                            set selected of t to true
                            set index of w to 1
                            return
                        end if
                    end try
                end repeat
            end repeat
        end try
    end if
end tell
APPLESCRIPT
