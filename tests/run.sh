#!/bin/bash
# Runs against a throwaway HOME with stubbed macOS commands: no real notifications.
cd "$(dirname "$0")/.." || exit 1
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" LOG="$TMP/log" COCKPIT_LANG=en COCKPIT_REMIND_EVERY=30
unset COCKPIT_STATE
mkdir -p "$HOME/.claude/hooks" "$TMP/stub"
for c in terminal-notifier afplay osascript pgrep open; do
  printf '#!/bin/bash\n[ -n "$STUB_OUT" ] && [ "%s" = osascript ] && echo "$STUB_OUT"\necho "%s $*" >> "$LOG"\n' $c $c > "$TMP/stub/$c"
  chmod +x "$TMP/stub/$c"
done
export PATH="$TMP/stub:$PATH"
S="$HOME/.claude/cache/cockpit"; H="$HOME/.claude/hooks"; fails=0
# A killed process can linger as a zombie: that counts as stopped.
alive() {
  local stat
  stat=$(ps -p "$1" -o stat= 2>/dev/null) || { kill -0 "$1" 2>/dev/null; return; }
  case "$stat" in ""|Z*) return 1 ;; esac
}
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fails=$((fails+1)); fi; }
ask()  { echo "{\"session_id\":\"$1\",\"cwd\":\"/tmp/$1\",\"message\":\"needs your permission\"}" | "$H/notify-question.sh"; sleep 0.5; }

echo '{"model":"x","hooks":{"Stop":[{"matcher":"","hooks":[{"type":"command","command":"/mine.sh"}]}]}}' > "$HOME/.claude/settings.json"
cp "$HOME/.claude/settings.json" "$TMP/original.json"
echo '# mine' > "$H/notify-stop.sh"
mkdir -p "$HOME/.claude/bin"
echo '# mine fetcher' > "$HOME/.claude/bin/fetch-usage.sh"
./install.sh >/dev/null; ./install.sh >/dev/null
check "install keeps existing hooks"       'grep -q /mine.sh "$HOME/.claude/settings.json"'
check "installing twice adds hooks once"   '[ "$(grep -c notify-question.sh "$HOME/.claude/settings.json")" = 1 ]'
check "user file survives a reinstall"     'grep -q "# mine" "$H/notify-stop.sh.prima-del-cockpit"'

ask A; ask B
check "both sessions notify"               '[ "$(grep -c "^terminal-notifier" "$LOG")" = 2 ]'
pidA=$(cat "$S/A.pid")
echo '{"session_id":"A"}' | "$H/dismiss-notify.sh"
check "answering A cancels A"              '[ ! -f "$S/A.pid" ] && ! alive "$pidA"'
check "answering A leaves B reminding"     'alive "$(cat "$S/B.pid")"'
echo '{"session_id":"A","cwd":"/tmp/A"}' | "$H/notify-stop.sh"; sleep 0.5; : > "$LOG"
ask A; check "no ghost right after a stop" '! grep -q terminal-notifier "$LOG"'
ask C; check "A stopping does not mute C"  'grep -q "📁 C" "$LOG"'

ask a.b; ask ab
echo '{"session_id":"ab"}' | "$H/dismiss-notify.sh"
check "similar ids stay apart"             'ls "$S" | grep -q "^ab-.*\.pid$" && [ ! -f "$S/ab.pid" ]'
echo '{"session_id":"a.b"}' | "$H/dismiss-notify.sh"

: > "$LOG"; STUB_OUT=found "$H/focus-terminal.sh" /dev/ttys001 C iTerm.app
check "click asks for the tty and stops"   'grep -q "^osascript - /dev/ttys001" "$LOG" && ! grep -q "^open" "$LOG" && [ ! -f "$S/C.pid" ]'
: > "$LOG"; "$H/focus-terminal.sh" /dev/ttys001 C Apple_Terminal
check "unknown tty opens the right app"    'grep -q "open -a Terminal" "$LOG"'

rm "$TMP/stub/terminal-notifier"; : > "$LOG"
command -v terminal-notifier >/dev/null || { ask D; check "falls back to osascript" 'grep -q "display notification" "$LOG"'; }

mkdir -p "$HOME/.claude/bin"
printf '#!/bin/bash\necho "{\\"five_hour\\":{\\"utilization\\":41},\\"seven_day\\":{\\"utilization\\":83},\\"__source__\\":\\"api\\"}"\n' > "$HOME/.claude/bin/fetch-usage.sh"
line=$(echo '{"model":{"display_name":"M"},"cwd":"/tmp"}' | "$HOME/.claude/statusline.sh" 2>/dev/null)
check "status line in English"             'echo "$line" | grep -q "7d reset"'
line=$(echo '{"model":{"display_name":"M"},"cwd":"/tmp"}' | COCKPIT_LANG=it "$HOME/.claude/statusline.sh" 2>/dev/null)
check "status line in Italian"             'echo "$line" | grep -q "7g reset"'

pid=$(cat "$S/B.pid"); ./uninstall.sh >/dev/null; sleep 0.2
check "uninstall stops reminders"          '! alive "$pid"'
check "uninstall restores the user file"   'grep -q "# mine" "$H/notify-stop.sh"'
check "uninstall restores fetch-usage"      'grep -q "# mine fetcher" "$HOME/.claude/bin/fetch-usage.sh"'
echo '# user replacement' > "$H/notify-question.sh"
./install.sh >/dev/null; ./uninstall.sh >/dev/null
check "uninstall preserves non-Cockpit file" 'grep -q "# user replacement" "$H/notify-question.sh"'
check "uninstall removes Cockpit settings"   '! grep -q "statusLine" "$HOME/.claude/settings.json" && grep -q /mine.sh "$HOME/.claude/settings.json"'
echo; [ "$fails" = 0 ] && echo "All tests passed." || { echo "$fails failed."; exit 1; }
