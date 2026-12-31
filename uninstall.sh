#!/usr/bin/env bash
# Removes the cockpit from ~/.claude and puts back the files install.sh set aside.
set -euo pipefail
QUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEST="$HOME/.claude"
. "$QUI/hooks/cockpit-common.sh"
S="$DEST/settings.json"
command -v python3 >/dev/null 2>&1 || { echo "python3?"; exit 1; }

for f in "$COCKPIT_STATE"/*.pid; do
  [ -f "$f" ] && cancel_reminder "$(basename "$f" .pid)"
done

# First settings.json, so that no session calls a file that is gone.
if [ -f "$S" ]; then
  cp "$S" "$(free_name "$S.backup-$(date +%Y%m%d-%H%M%S)")"
  python3 - "$S" "$DEST" "$COCKPIT_STATE/added" <<'PY'
import json, sys
from pathlib import Path
p, dest = Path(sys.argv[1]), Path(sys.argv[2])
s = json.loads(p.read_text() or "{}")
def ours(path):  # a file with a saved original belongs to the user: keep its entry
    return not Path(str(path) + ".prima-del-cockpit").exists()
names = ["notify-question", "notify-stop", "notify-subagent", "dismiss-notify"]
cmds = {str(dest / "hooks" / f"{n}.sh") for n in names if ours(dest / "hooks" / f"{n}.sh")}
# entries the installer wrote down as its own go away in any case
added = Path(sys.argv[3]).read_text().splitlines() if Path(sys.argv[3]).exists() else []
hooks = s.get("hooks", {})
for event in list(hooks):
    kept = []
    for entry in hooks[event]:
        before = entry.get("hooks", [])
        after = [h for h in before if h.get("command") not in cmds and f"{event} {h.get('command')}" not in added]
        if after or not before:
            kept.append({**entry, "hooks": after} if before else entry)
    if kept: hooks[event] = kept
    else: del hooks[event]
if "hooks" in s and not hooks: del s["hooks"]
line = dest / "statusline.sh"
if s.get("statusLine", {}).get("command") == str(line) and (ours(line) or "statusLine" in added): del s["statusLine"]
p.write_text(json.dumps(s, indent=2, ensure_ascii=False) + "\n")
PY
fi

restore_or_remove() {
  local kept
  if [ -e "$1.prima-del-cockpit" ] || [ -L "$1.prima-del-cockpit" ]; then
    if [ -e "$1" ] && ! is_cockpit_file "$1" "$QUI"; then
      kept="$(free_name "$1.edited")"
      mv "$1" "$kept"
      echo "$(t "  il file che avevi modificato è in $kept" "  the file you had edited is now $kept")"
    fi
    mv "$1.prima-del-cockpit" "$1"
  elif is_cockpit_file "$1" "$QUI"; then
    rm -f "$1"
  elif [ -e "$1" ]; then
    echo "$(t "  lasciato $1: è cambiato dopo l'installazione" "  left $1: it changed after the installation")"
  fi
}
for f in "$QUI"/hooks/*.sh; do restore_or_remove "$DEST/hooks/$(basename "$f")"; done
restore_or_remove "$DEST/statusline.sh"
restore_or_remove "$DEST/bin/fetch-usage.sh"
rm -f "$COCKPIT_STATE"/{installed,added} "$COCKPIT_STATE"/*.{pid,stop,cooldown}
rmdir "$COCKPIT_STATE" 2>/dev/null || true
echo "$(t "Cockpit rimosso. Riavvia le sessioni aperte." "Cockpit removed. Restart any open sessions.")"
