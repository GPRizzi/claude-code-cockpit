#!/bin/bash
PIDFILE=/tmp/claude_notify_pid
if [ -f "$PIDFILE" ]; then
  kill "$(cat "$PIDFILE")" 2>/dev/null
  rm -f "$PIDFILE"
fi
exit 0
