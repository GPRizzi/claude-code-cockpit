#!/usr/bin/env bash
# Installa il cockpit in ~/.claude, senza sovrascriverti niente alla cieca.
#
# Cosa fa:
#   - copia gli hook e la statusline in ~/.claude/
#   - fa una copia di sicurezza di settings.json prima di toccarlo
#   - aggiunge gli hook a settings.json SENZA rimuovere quelli che hai già
#
# Cosa NON fa: non installa dipendenze e non tocca le tue permission rules.

set -euo pipefail
QUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEST="$HOME/.claude"
. "$QUI/hooks/cockpit-common.sh"

echo "$(t "── Cockpit per Claude Code ──" "── Claude Code Cockpit ──")"
echo

# ── dipendenze ────────────────────────────────────────────────────────────
manca=0
for c in jq python3; do
  command -v "$c" >/dev/null 2>&1 || { echo "$(t "  MANCA: $c (obbligatorio)" "  MISSING: $c (required)")"; manca=1; }
done
if ! command -v terminal-notifier >/dev/null 2>&1; then
  echo "$(t "  manca: terminal-notifier — le notifiche ripiegheranno su osascript," "  missing: terminal-notifier — notifications will fall back to osascript,")"
  echo "$(t "         che però non sa portarti sulla finestra giusta al click." "         which cannot take you to the right window on click.")"
  echo "$(t "         Consigliato:  brew install terminal-notifier" "         Recommended:  brew install terminal-notifier")"
fi
[ "$manca" = 1 ] && { echo; echo "$(t "Installa quello che manca e riprova." "Install what is missing and try again.")"; exit 1; }

# ── file ──────────────────────────────────────────────────────────────────
mkdir -p "$DEST/hooks" "$DEST/bin" "$DEST/assets" "$DEST/cache"
for f in "$QUI"/hooks/*.sh; do
  b=$(basename "$f")
  if [ -f "$DEST/hooks/$b" ] && ! cmp -s "$f" "$DEST/hooks/$b" \
     && [ ! -f "$DEST/hooks/$b.prima-del-cockpit" ] && ! grep -q "claude_notify_pid\|cockpit-common\|COCKPIT_STATE" "$DEST/hooks/$b"; then
    cp "$DEST/hooks/$b" "$DEST/hooks/$b.prima-del-cockpit"
    echo "$(t "  salvato il tuo $b come $b.prima-del-cockpit" "  saved your $b as $b.prima-del-cockpit")"
  fi
  cp "$f" "$DEST/hooks/$b"; chmod +x "$DEST/hooks/$b"
done
cp "$QUI/bin/fetch-usage.sh" "$DEST/bin/"; chmod +x "$DEST/bin/fetch-usage.sh"

if [ -f "$DEST/statusline.sh" ] && ! cmp -s "$QUI/statusline.sh" "$DEST/statusline.sh" \
   && [ ! -f "$DEST/statusline.sh.prima-del-cockpit" ] && ! grep -q "fetch-usage.sh" "$DEST/statusline.sh"; then
  cp "$DEST/statusline.sh" "$DEST/statusline.sh.prima-del-cockpit"
  echo "$(t "  salvata la tua statusline come statusline.sh.prima-del-cockpit" "  saved your status line as statusline.sh.prima-del-cockpit")"
fi
cp "$QUI/statusline.sh" "$DEST/"; chmod +x "$DEST/statusline.sh"
echo "$(t "  file copiati in $DEST" "  files copied to $DEST")"

# ── settings.json ─────────────────────────────────────────────────────────
S="$DEST/settings.json"
[ -f "$S" ] || echo '{}' > "$S"
cp "$S" "$S.backup-$(date +%Y%m%d-%H%M%S)"
echo "$(t "  backup di settings.json fatto" "  settings.json backed up")"

python3 - "$S" "$(t it en)" <<'PY'
import json, sys
from pathlib import Path
p = Path(sys.argv[1])
T = lambda it, en: it if sys.argv[2] == "it" else en
s = json.loads(p.read_text() or "{}")
h = s.setdefault("hooks", {})
H = str(Path.home() / ".claude" / "hooks")

def aggiungi(evento, matcher, script):
    """Aggiunge l'hook solo se non c'è già. Non rimuove mai niente: chi installa
    questo probabilmente ha già i suoi hook e non deve perderli."""
    voci = h.setdefault(evento, [])
    cmd = f"{H}/{script}"
    if any(cmd in hk.get("command", "") for v in voci for hk in v.get("hooks", [])):
        print(T("  già presente", "  already there") + f": {evento} → {script}"); return
    for v in voci:
        if v.get("matcher", "") == matcher:
            v.setdefault("hooks", []).append({"type": "command", "command": cmd}); break
    else:
        voci.append({"matcher": matcher, "hooks": [{"type": "command", "command": cmd}]})
    print(T("  aggiunto", "  added") + f": {evento} → {script}")

aggiungi("Notification", "", "notify-question.sh")
aggiungi("Stop", "", "notify-stop.sh")
aggiungi("SubagentStop", "", "notify-subagent.sh")
aggiungi("PreToolUse", "", "dismiss-notify.sh")
aggiungi("UserPromptSubmit", "", "dismiss-notify.sh")

if "statusLine" not in s:
    s["statusLine"] = {"type": "command",
                       "command": str(Path.home() / ".claude" / "statusline.sh"),
                       "refreshInterval": 30}
    print(T("  statusline attivata", "  status line enabled"))
else:
    print(T("  statusline: ne hai già una configurata, non la tocco", "  status line: you already have one configured, leaving it alone"))

p.write_text(json.dumps(s, indent=2, ensure_ascii=False) + "\n")
PY

echo
echo "$(t "Fatto. Riavvia le sessioni di Claude Code: hook e statusline si leggono" "Done. Restart your Claude Code sessions: hooks and status line are read")"
echo "$(t "all'avvio, quindi le sessioni già aperte non li vedranno." "at startup, so sessions already open will not see them.")"
echo
if [ ! -f "$DEST/assets/claude-icon.png" ]; then
  echo "$(t "Icona delle notifiche: metti un PNG quadrato in" "Notification icon: put a square PNG at")"
  echo "  $DEST/assets/claude-icon.png"
  echo "$(t "e comparirà dentro le notifiche. Senza, funziona lo stesso senza immagine." "and it will appear in notifications. Everything works without it too.")"
fi
