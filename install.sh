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

echo "── Cockpit per Claude Code ──"
echo

# ── dipendenze ────────────────────────────────────────────────────────────
manca=0
for c in jq python3; do
  command -v "$c" >/dev/null 2>&1 || { echo "  MANCA: $c (obbligatorio)"; manca=1; }
done
if ! command -v terminal-notifier >/dev/null 2>&1; then
  echo "  manca: terminal-notifier — le notifiche ripiegheranno su osascript,"
  echo "         che però non sa portarti sulla finestra giusta al click."
  echo "         Consigliato:  brew install terminal-notifier"
fi
[ "$manca" = 1 ] && { echo; echo "Installa quello che manca e riprova."; exit 1; }

# ── file ──────────────────────────────────────────────────────────────────
mkdir -p "$DEST/hooks" "$DEST/bin" "$DEST/assets" "$DEST/cache"
for f in "$QUI"/hooks/*.sh; do
  b=$(basename "$f")
  if [ -f "$DEST/hooks/$b" ] && ! cmp -s "$f" "$DEST/hooks/$b"; then
    cp "$DEST/hooks/$b" "$DEST/hooks/$b.prima-del-cockpit"
    echo "  salvato il tuo $b come $b.prima-del-cockpit"
  fi
  cp "$f" "$DEST/hooks/$b"; chmod +x "$DEST/hooks/$b"
done
cp "$QUI/bin/fetch-usage.sh" "$DEST/bin/"; chmod +x "$DEST/bin/fetch-usage.sh"

if [ -f "$DEST/statusline.sh" ] && ! cmp -s "$QUI/statusline.sh" "$DEST/statusline.sh"; then
  cp "$DEST/statusline.sh" "$DEST/statusline.sh.prima-del-cockpit"
  echo "  salvata la tua statusline come statusline.sh.prima-del-cockpit"
fi
cp "$QUI/statusline.sh" "$DEST/"; chmod +x "$DEST/statusline.sh"
echo "  file copiati in $DEST"

# ── settings.json ─────────────────────────────────────────────────────────
S="$DEST/settings.json"
[ -f "$S" ] || echo '{}' > "$S"
cp "$S" "$S.backup-$(date +%Y%m%d-%H%M%S)"
echo "  backup di settings.json fatto"

python3 - "$S" <<'PY'
import json, sys
from pathlib import Path
p = Path(sys.argv[1])
s = json.loads(p.read_text() or "{}")
h = s.setdefault("hooks", {})
H = str(Path.home() / ".claude" / "hooks")

def aggiungi(evento, matcher, script):
    """Aggiunge l'hook solo se non c'è già. Non rimuove mai niente: chi installa
    questo probabilmente ha già i suoi hook e non deve perderli."""
    voci = h.setdefault(evento, [])
    cmd = f"{H}/{script}"
    if any(cmd in hk.get("command", "") for v in voci for hk in v.get("hooks", [])):
        print(f"  già presente: {evento} → {script}"); return
    for v in voci:
        if v.get("matcher", "") == matcher:
            v.setdefault("hooks", []).append({"type": "command", "command": cmd}); break
    else:
        voci.append({"matcher": matcher, "hooks": [{"type": "command", "command": cmd}]})
    print(f"  aggiunto: {evento} → {script}")

aggiungi("Notification", "", "notify-question.sh")
aggiungi("Stop", "", "notify-stop.sh")
aggiungi("SubagentStop", "", "notify-subagent.sh")
aggiungi("PreToolUse", "", "dismiss-notify.sh")
aggiungi("UserPromptSubmit", "", "dismiss-notify.sh")

if "statusLine" not in s:
    s["statusLine"] = {"type": "command",
                       "command": str(Path.home() / ".claude" / "statusline.sh"),
                       "refreshInterval": 30}
    print("  statusline attivata")
else:
    print("  statusline: ne hai già una configurata, non la tocco")

p.write_text(json.dumps(s, indent=2, ensure_ascii=False) + "\n")
PY

echo
echo "Fatto. Riavvia le sessioni di Claude Code: hook e statusline si leggono"
echo "all'avvio, quindi le sessioni già aperte non li vedranno."
echo
if [ ! -f "$DEST/assets/claude-icon.png" ]; then
  echo "Icona delle notifiche: metti un PNG quadrato in"
  echo "  $DEST/assets/claude-icon.png"
  echo "e comparirà dentro le notifiche. Senza, funziona lo stesso senza immagine."
fi
