#!/bin/bash
# Legge i rate limit reali del piano Max via API OAuth NATIVA (api.anthropic.com).
# Nessun browser. Token dal Portachiavi macOS (Claude Code lo tiene refreshato).
#
# Robustezza (più sessioni Claude in parallelo = più statusline che chiamano):
#   - LOCK atomico: una sola sessione alla volta interroga l'API (anti thundering-herd)
#   - THROTTLE: max 1 tentativo ogni TTL secondi, anche in caso di errore
#   - STALE-SERVE: su errore transitorio (429/rete) continua a mostrare l'ultimo
#     valore buono fino a MAX_STALE, invece di lampeggiare col warning
#
# Vecchio fetcher Chrome/CDP/Safari: ~/.claude/bin/fetch-usage.sh.bak-chrome-cdp-*

CACHE_DIR="$HOME/.claude/cache"
GOOD="$CACHE_DIR/usage_real.json"     # SOLO dati buoni (mai marker)
ATTEMPT="$CACHE_DIR/usage_attempt"    # mtime = ultimo tentativo di fetch
ERRF="$CACHE_DIR/usage_lasterr"       # ultimo motivo di errore
LOCK="$CACHE_DIR/usage.lock"          # lock dir atomico
TTL_OK=30                             # refresh veloce quando l'API è sana (~30s, semi-live)
TTL_BACKOFF=300                       # dopo un 429/5xx: aspetta 5 min prima di ritentare
MAX_STALE=3600                        # mostra dati buoni fino a 60 min su errore transitorio
LOCK_STALE=20                         # lock abbandonato oltre questi secondi

mkdir -p "$CACHE_DIR"
now=$(date +%s)

# Backoff adattivo: se l'ultimo esito è stato un rate-limit, rallenta i tentativi;
# altrimenti aggiorna in fretta. Il valore buono resta comunque visibile (stale-serve).
last_err=$(cat "$ERRF" 2>/dev/null)
case "$last_err" in
  api_http_429|api_http_5*) THROTTLE=$TTL_BACKOFF ;;
  *)                        THROTTLE=$TTL_OK ;;
esac

age_of() { # echo età in secondi del file ($1), o numero enorme se assente
  if [ -e "$1" ]; then echo $(( now - $(stat -f %m "$1" 2>/dev/null || echo 0) )); else echo 999999; fi
}
good_is_valid() { [ -f "$GOOD" ] && jq -e '.five_hour' "$GOOD" >/dev/null 2>&1; }

emit_marker() { # $1 = reason
  echo "{\"__needs_setup__\":true,\"reason\":\"$1\"}"
}

# Serve l'ultimo valore buono se ancora "fresco abbastanza" (< MAX_STALE),
# altrimenti un marker col motivo dato.
serve_good_or_marker() {
  local reason="$1"
  if good_is_valid && [ "$(age_of "$GOOD")" -lt "$MAX_STALE" ]; then
    cat "$GOOD"
  else
    emit_marker "${reason:-unavailable}"
  fi
}

# 1) Dati buoni e freschi → servi subito, nessuna chiamata
if good_is_valid && [ "$(age_of "$GOOD")" -lt "$TTL_OK" ]; then
  cat "$GOOD"; exit 0
fi

# 2) Throttle globale: se abbiamo tentato da poco, non richiamare l'API
if [ "$(age_of "$ATTEMPT")" -lt "$THROTTLE" ]; then
  serve_good_or_marker "$last_err"; exit 0
fi

# 3) Lock: una sola sessione fa il refresh. Se non lo ottengo, servo l'esistente.
if ! mkdir "$LOCK" 2>/dev/null; then
  # eventuale lock abbandonato → rubalo
  if [ "$(age_of "$LOCK")" -gt "$LOCK_STALE" ]; then
    rmdir "$LOCK" 2>/dev/null
    mkdir "$LOCK" 2>/dev/null || { serve_good_or_marker "$(cat "$ERRF" 2>/dev/null)"; exit 0; }
  else
    serve_good_or_marker "$(cat "$ERRF" 2>/dev/null)"; exit 0
  fi
fi
trap 'rmdir "$LOCK" 2>/dev/null' EXIT

# Ricontrolla dopo aver preso il lock (un'altra sessione potrebbe aver appena aggiornato)
if good_is_valid && [ "$(age_of "$GOOD")" -lt "$TTL_OK" ]; then cat "$GOOD"; exit 0; fi
if [ "$(age_of "$ATTEMPT")" -lt "$THROTTLE" ]; then serve_good_or_marker "$last_err"; exit 0; fi

# Segna il tentativo PRIMA della chiamata (così il throttle vale anche se fallisce)
touch "$ATTEMPT"

# Token OAuth dal Portachiavi
TOKEN=$(security find-generic-password -s "Claude Code-credentials" -w 2>/dev/null | jq -r '.claudeAiOauth.accessToken // empty' 2>/dev/null)
if [ -z "$TOKEN" ]; then
  echo "no_credentials" > "$ERRF"
  serve_good_or_marker "no_credentials"; exit 0
fi

# Chiamata API nativa
RESP=$(curl -sS --max-time 6 -w $'\n%{http_code}' "https://api.anthropic.com/api/oauth/usage" \
  -H "Authorization: Bearer $TOKEN" \
  -H "anthropic-beta: oauth-2025-04-20" \
  -H "Content-Type: application/json" 2>/dev/null)
CURL_RC=$?
HTTP_CODE=$(echo "$RESP" | tail -1)
BODY=$(echo "$RESP" | sed '$d')

if [ "$CURL_RC" -ne 0 ]; then
  echo "api_unreachable" > "$ERRF"; serve_good_or_marker "api_unreachable"; exit 0
fi
case "$HTTP_CODE" in
  200) : ;;
  401|403) echo "token_expired" > "$ERRF"; serve_good_or_marker "token_expired"; exit 0 ;;
  429)     echo "api_http_429"  > "$ERRF"; serve_good_or_marker "api_http_429";  exit 0 ;;
  *)       echo "api_http_${HTTP_CODE}" > "$ERRF"; serve_good_or_marker "api_http_${HTTP_CODE}"; exit 0 ;;
esac

if ! echo "$BODY" | jq -e '.five_hour' >/dev/null 2>&1; then
  echo "unexpected_response" > "$ERRF"; serve_good_or_marker "unexpected_response"; exit 0
fi

# Successo: aggiorna SOLO la cache buona, pulisci l'errore
ENRICHED=$(echo "$BODY" | jq '. + {__source__: "api"}' 2>/dev/null)
[ -z "$ENRICHED" ] && ENRICHED="$BODY"
echo "$ENRICHED" > "${GOOD}.tmp" && mv "${GOOD}.tmp" "$GOOD"
rm -f "$ERRF"
cat "$GOOD"
