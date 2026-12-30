#!/bin/bash
# Brings the tab that owns a tty to the front. Runs when a notification is clicked.
# Usage: focus-terminal.sh <tty> <session key> <TERM_PROGRAM>
. "$(dirname "$0")/cockpit-common.sh"
TTY_PATH="${1:-}"
cancel_reminder "$(session_key "${2:-}")"

focus_iterm() {
  osascript - "$TTY_PATH" 2>/dev/null <<'APPLESCRIPT'
on run argv
  tell application "iTerm"
    repeat with w in windows
      repeat with t in tabs of w
        repeat with s in sessions of t
          if (tty of s) is (item 1 of argv) then
            tell w to select
            tell t to select
            tell s to select
            activate
            return "found"
          end if
        end repeat
      end repeat
    end repeat
  end tell
end run
APPLESCRIPT
}

focus_terminal() {
  osascript - "$TTY_PATH" 2>/dev/null <<'APPLESCRIPT'
on run argv
  tell application "Terminal"
    repeat with w in windows
      repeat with t in tabs of w
        try
          if (tty of t) is (item 1 of argv) then
            set selected of t to true
            set index of w to 1
            activate
            return "found"
          end if
        end try
      end repeat
    end repeat
  end tell
end run
APPLESCRIPT
}

# Both apps may be open: ask each one which owns the tty instead of guessing.
if [ -n "$TTY_PATH" ]; then
  if pgrep -x iTerm2 >/dev/null 2>&1 && [ "$(focus_iterm)" = found ]; then exit 0; fi
  if pgrep -x Terminal >/dev/null 2>&1 && [ "$(focus_terminal)" = found ]; then exit 0; fi
fi

# Tab not found: at least bring the right app forward.
case "${3:-}" in
  iTerm.app)      open -a iTerm ;;
  Apple_Terminal) open -a Terminal ;;
esac
exit 0
