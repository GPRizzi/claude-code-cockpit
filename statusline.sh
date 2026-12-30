#!/bin/bash
export LC_ALL=C
input=$(cat)

# t "italiano" "english": COCKPIT_LANG wins, otherwise the system locale decides.
t() {
  case "${COCKPIT_LANG:-${LANG:-en}}" in
    it*) printf '%s' "$1" ;;
    *)   printf '%s' "$2" ;;
  esac
}

# ─── Input JSON ──────────────────────────────────────────────────────────────
model=$(echo "$input" | jq -r '.model.display_name // "Claude"')
cwd=$(echo "$input" | jq -r '.workspace.current_dir // .cwd // ""')
transcript=$(echo "$input" | jq -r '.transcript_path // ""')
session_cost=$(echo "$input" | jq -r '.cost.total_cost_usd // 0')
session_duration_ms=$(echo "$input" | jq -r '.cost.total_duration_ms // 0')
api_duration_ms=$(echo "$input" | jq -r '.cost.total_api_duration_ms // 0')
lines_added=$(echo "$input" | jq -r '.cost.total_lines_added // 0')
lines_removed=$(echo "$input" | jq -r '.cost.total_lines_removed // 0')
style=$(echo "$input" | jq -r '.output_style.name // ""')
version=$(echo "$input" | jq -r '.version // ""')

# ─── Cwd basename + git branch ───────────────────────────────────────────────
cwd_name="?"
[ -n "$cwd" ] && cwd_name=$(basename "$cwd")

branch=""
if [ -n "$cwd" ]; then
  b=$(git -C "$cwd" symbolic-ref --short HEAD 2>/dev/null)
  if [ -n "$b" ]; then
    # Conta uncommitted changes
    dirty=$(git -C "$cwd" status --porcelain 2>/dev/null | wc -l | tr -d ' ')
    if [ "$dirty" != "0" ]; then
      branch=" ⎇ ${b}*"
    else
      branch=" ⎇ ${b}"
    fi
  fi
fi

# ─── Context window dinamico (default 200k, 1M se Opus 1M context) ───────────
ctx_max=200000
model_id=$(echo "$input" | jq -r '.model.id // ""')
if echo "$model $model_id" | grep -qiE "1m|\[1m\]"; then
  ctx_max=1000000
fi

# ─── Context % dal transcript ────────────────────────────────────────────────
ctx_pct=0
ctx_tokens=0
if [ -n "$transcript" ] && [ -f "$transcript" ]; then
  ctx_tokens=$(tail -200 "$transcript" 2>/dev/null | jq -s '
    [.[] | select(.type == "assistant") | .message.usage // empty |
      ((.input_tokens // 0) + (.cache_read_input_tokens // 0) + (.cache_creation_input_tokens // 0))
    ] | max // 0' 2>/dev/null)
  if [ -n "$ctx_tokens" ] && [ "$ctx_tokens" != "0" ] && [ "$ctx_tokens" != "null" ]; then
    ctx_pct=$((ctx_tokens * 100 / ctx_max))
  fi
fi
[ -z "$ctx_pct" ] && ctx_pct=0

# Formato token (es. 23k, 156k, 1.2M)
fmt_tok_short() {
  local t=$1
  if [ "$t" -ge 1000000 ] 2>/dev/null; then
    awk -v n="$t" 'BEGIN{printf "%.2fM", n/1000000}'
  elif [ "$t" -ge 1000 ] 2>/dev/null; then
    awk -v n="$t" 'BEGIN{printf "%.0fk", n/1000}'
  else
    printf "%d" "$t"
  fi
}
ctx_used_fmt=$(fmt_tok_short "$ctx_tokens")
ctx_max_fmt=$(fmt_tok_short "$ctx_max")

# ─── Progress bar visiva ─────────────────────────────────────────────────────
make_bar() {
  local pct=$1
  local filled=$((pct / 10))
  [ $filled -gt 10 ] && filled=10
  [ $filled -lt 0 ] && filled=0
  local empty=$((10 - filled))
  local bar=""
  local i
  for ((i=0; i<filled; i++)); do bar+="▰"; done
  for ((i=0; i<empty; i++)); do bar+="▱"; done
  printf "%s" "$bar"
}
ctx_bar=$(make_bar "$ctx_pct")

# ─── Durata sessione ─────────────────────────────────────────────────────────
fmt_duration() {
  local ms=$1
  local s=$((ms / 1000))
  if [ $s -lt 60 ]; then
    printf "%ds" $s
  elif [ $s -lt 3600 ]; then
    printf "%dm%02ds" $((s/60)) $((s%60))
  else
    printf "%dh%02dm" $((s/3600)) $(((s%3600)/60))
  fi
}
duration=$(fmt_duration "$session_duration_ms")

# ─── Rate limit Max reali da claude.ai (cached 60s via fetch-usage.sh) ───────
mkdir -p ~/.claude/cache
now=$(date +%s)

fmt_remaining() {
  local s=$1
  [ "$s" -lt 0 ] && s=0
  if [ "$s" -lt 60 ]; then
    printf "%ds" "$s"
  elif [ "$s" -lt 3600 ]; then
    printf "%dm" $((s/60))
  elif [ "$s" -lt 86400 ]; then
    local h=$((s/3600))
    local m=$(((s%3600)/60))
    if [ "$m" -gt 0 ]; then printf "%dh%02dm" "$h" "$m"; else printf "%dh" "$h"; fi
  else
    printf "%d%s%dh" $((s/86400)) "$(t g d)" $(((s%86400)/3600))
  fi
}

iso_to_remaining_s() {
  local iso=$1
  [ -z "$iso" ] || [ "$iso" = "null" ] && { echo 0; return; }
  local clean="${iso%.*}"
  clean="${clean%Z}"
  local target_s=$(TZ=UTC date -j -f "%Y-%m-%dT%H:%M:%S" "$clean" "+%s" 2>/dev/null)
  [ -z "$target_s" ] && { echo 0; return; }
  local diff=$((target_s - now))
  [ "$diff" -lt 0 ] && diff=0
  echo "$diff"
}

# Chiamata al fetcher (gestisce caching internamente)
USAGE_JSON=$(~/.claude/bin/fetch-usage.sh 2>/dev/null || echo '{"__needs_setup__":true}')
usage_needs_setup=$(echo "$USAGE_JSON" | jq -r '.__needs_setup__ // false' 2>/dev/null)

if [ "$usage_needs_setup" = "true" ]; then
  usage_setup_reason=$(echo "$USAGE_JSON" | jq -r '.reason // "unknown"' 2>/dev/null)
  usage_source="n/a"
  five_pct=0; five_reset_s=0
  seven_pct=0; seven_reset_s=0
  sonnet_pct=0; opus_pct=0
else
  usage_source=$(echo "$USAGE_JSON" | jq -r '.__source__ // "n/a"' 2>/dev/null)
  five_pct=$(echo "$USAGE_JSON" | jq -r '(.five_hour.utilization // 0) | floor' 2>/dev/null)
  five_reset_iso=$(echo "$USAGE_JSON" | jq -r '.five_hour.resets_at // ""' 2>/dev/null)
  five_reset_s=$(iso_to_remaining_s "$five_reset_iso")

  seven_pct=$(echo "$USAGE_JSON" | jq -r '(.seven_day.utilization // 0) | floor' 2>/dev/null)
  seven_reset_iso=$(echo "$USAGE_JSON" | jq -r '.seven_day.resets_at // ""' 2>/dev/null)
  seven_reset_s=$(iso_to_remaining_s "$seven_reset_iso")

  sonnet_pct=$(echo "$USAGE_JSON" | jq -r '(.seven_day_sonnet.utilization // 0) | floor' 2>/dev/null)
  opus_pct=$(echo "$USAGE_JSON" | jq -r '(.seven_day_opus.utilization // 0) | floor' 2>/dev/null)
fi

five_reset_fmt=$(fmt_remaining "$five_reset_s")
seven_reset_fmt=$(fmt_remaining "$seven_reset_s")

# ─── Status servizio Claude (status.claude.com) — cache 120s ─────────────────
STATUS_CACHE="$HOME/.claude/cache/status.json"
STATUS_FAIL_FLAG="$HOME/.claude/cache/status.fail"
cache_age=$([ -f "$STATUS_CACHE" ] && echo $((now - $(stat -f %m "$STATUS_CACHE" 2>/dev/null || echo 0))) || echo 99999)

fetch_ok=1
if [ "$cache_age" -gt 60 ]; then
  if curl -sS --max-time 3 "https://status.claude.com/api/v2/summary.json" > "${STATUS_CACHE}.tmp" 2>/dev/null \
     && [ -s "${STATUS_CACHE}.tmp" ]; then
    mv "${STATUS_CACHE}.tmp" "$STATUS_CACHE"
    rm -f "$STATUS_FAIL_FLAG"
  else
    rm -f "${STATUS_CACHE}.tmp"
    fetch_ok=0
    touch "$STATUS_FAIL_FLAG"
  fi
fi

# Se il fetch è fallito e cache è vecchia (>5min), distinguo: no internet vs server status down
status_offline=""
if [ -f "$STATUS_FAIL_FLAG" ] && [ "$cache_age" -gt 300 ]; then
  if ! ping -c 1 -W 1500 1.1.1.1 >/dev/null 2>&1; then
    status_offline="no_internet"
  else
    status_offline="status_page_down"
  fi
fi

status_indicator=""
status_description=""
status_affected=""
if [ -f "$STATUS_CACHE" ]; then
  status_indicator=$(jq -r '.status.indicator // "unknown"' "$STATUS_CACHE" 2>/dev/null)
  status_description=$(jq -r '.status.description // ""' "$STATUS_CACHE" 2>/dev/null)
  status_affected=$(jq -r '
    [.components[]? | select(.status != "operational") | .name] as $bad
    | if ($bad | length) == 0 then ""
      elif ($bad | length) == 1 then $bad[0]
      elif ($bad | length) <= 3 then ($bad | join(", "))
      else "\($bad[0]) +\(($bad | length) - 1)"
      end' "$STATUS_CACHE" 2>/dev/null)
fi

# ─── Formato costo sessione ──────────────────────────────────────────────────
session_cost_fmt=$(printf "%.2f" "$session_cost" 2>/dev/null || echo "0.00")

# ─── Colori ANSI ─────────────────────────────────────────────────────────────
R=$'\e[0m'
DIM=$'\e[2m'
BOLD=$'\e[1m'
CYAN=$'\e[36m'
MAGENTA=$'\e[35m'
GREEN=$'\e[32m'
YELLOW=$'\e[33m'
RED=$'\e[31m'
BLUE=$'\e[34m'
WHITE=$'\e[97m'

# Colora la barra context in base alla soglia
if [ "$ctx_pct" -ge 80 ]; then
  ctx_color=$RED
elif [ "$ctx_pct" -ge 50 ]; then
  ctx_color=$YELLOW
else
  ctx_color=$GREEN
fi

# Colora le barre per soglia
color_for_pct() {
  local p=$1
  if [ "$p" -ge 80 ]; then echo "$RED"
  elif [ "$p" -ge 50 ]; then echo "$YELLOW"
  else echo "$GREEN"
  fi
}
five_color=$(color_for_pct "$five_pct")
seven_color=$(color_for_pct "$seven_pct")

five_bar=$(make_bar "$five_pct")
seven_bar=$(make_bar "$seven_pct")

# ─── Style + lines info ──────────────────────────────────────────────────────
style_info=""
[ -n "$style" ] && [ "$style" != "default" ] && style_info=" ${DIM}│${R} 🎨 ${style}"

lines_info=""
if [ "$lines_added" != "0" ] || [ "$lines_removed" != "0" ]; then
  lines_info=" ${DIM}│${R} ${GREEN}+${lines_added}${R}${DIM}/${R}${RED}-${lines_removed}${R}"
fi

# ─── Output (2 righe) ────────────────────────────────────────────────────────
sep="${DIM}│${R}"

# Riga 1: identità sessione
printf "${CYAN}${BOLD}🤖 %s${R} %s ${BLUE}📁 %s${MAGENTA}%s${R} %s ⏱  %s %s ${GREEN}\$%s${R}%s%s\n" \
  "$model" "$sep" "$cwd_name" "$branch" "$sep" "$duration" "$sep" "$session_cost_fmt" "$style_info" "$lines_info"

# Riga 2: context
printf "${ctx_color}%s %d%%${R} ${DIM}ctx (%s/%s)${R}\n" \
  "$ctx_bar" "$ctx_pct" "$ctx_used_fmt" "$ctx_max_fmt"

# Riga 3: rate limit reali Max via API nativa (oppure hint)
if [ "$usage_needs_setup" = "true" ]; then
  case "$usage_setup_reason" in
    no_credentials)
      printf "${RED}⚠  $(t "Nessun token in Portachiavi" "No token in Keychain")${R} ${DIM}$(t "→ rilancia 'claude' o /login" "→ run 'claude' again or /login")${R}"
      ;;
    token_expired)
      printf "${RED}⚠  $(t "Sessione scaduta" "Session expired")${R} ${DIM}$(t "→ rilancia 'claude' o /login" "→ run 'claude' again or /login")${R}"
      ;;
    api_unreachable)
      printf "${YELLOW}⚠  $(t "API utilizzo non raggiungibile" "Usage API unreachable")${R} ${DIM}$(t "— controlla la rete" "— check your network")${R}"
      ;;
    api_http_*)
      printf "${YELLOW}⚠  $(t "API utilizzo:" "Usage API:") %s${R}" "$usage_setup_reason"
      ;;
    *)
      printf "${YELLOW}⚠  $(t "Limiti Max non disponibili" "Plan limits unavailable") (%s)${R}" "$usage_setup_reason"
      ;;
  esac
else
  case "$usage_source" in
    api)       src_tag="API" ;;
    *)         src_tag="?" ;;
  esac
  printf "${five_color}🕐 %s %d%%${R} ${DIM}5h reset %s${R} %s ${seven_color}📅 %s %d%%${R} ${DIM}%s reset %s${R} ${DIM}· %s${R}" \
    "$five_bar" "$five_pct" "$five_reset_fmt" "$sep" \
    "$seven_bar" "$seven_pct" "$(t 7g 7d)" "$seven_reset_fmt" "$src_tag"
fi

# ─── Sentinel: autonomia armata? ────────────────────────────────────────────
# Serve a vedere a colpo d'occhio se la continuazione automatica è ATTIVA.
# Senza questo indicatore non si distingue una sessione normale da una che
# ripartirà da sola a ogni stop — ed è esattamente la confusione da evitare.
sentinel_goal=$(sqlite3 "$HOME/.claude/goal/goals.sqlite" \
  "SELECT session_id FROM goals WHERE status='active' LIMIT 1;" 2>/dev/null | head -1)
if [ -n "$sentinel_goal" ]; then
  safe_sid=$(echo "$sentinel_goal" | tr -cd 'A-Za-z0-9_-' | cut -c1-64)
  sent_state="$HOME/.claude/sentinel/state/${safe_sid}.json"
  sent_cont=$(jq -r '.continues // 0' "$sent_state" 2>/dev/null || echo 0)
  printf " %s ${YELLOW}$(t "🎯 autonomo" "🎯 autonomous")${R} ${DIM}(%s $(t "cicli)" "cycles)")${R}" "$sep" "$sent_cont"
  # Se il progetto ha una lista di obiettivi, il colpo d'occhio piu' utile e'
  # a che punto e': 3/12 fatti, quanti in corso, quanti fermi ad aspettare te.
  sentinel_todo=$("$HOME/.claude/bin/sentinel-todo.sh" --breve 2>/dev/null)
  [ -n "$sentinel_todo" ] && printf " ${DIM}·${R} ${BLUE}📋 %s${R}" "$sentinel_todo"
fi
printf "\n"

# Riga 4: status servizio Claude (https://status.claude.com) o connettività
if [ "$status_offline" = "no_internet" ]; then
  printf "${RED}📡 $(t "PROBLEMA TUO: sei offline" "YOUR SIDE: you are offline")${R} ${DIM}$(t "— controlla rete/Wi-Fi" "— check network/Wi-Fi")${R}"
elif [ "$status_offline" = "status_page_down" ]; then
  printf "${YELLOW}⚠  $(t "Rete ok ma status.claude.com non risponde" "Network ok but status.claude.com is not responding")${R} ${DIM}$(t "— probabile problema rete" "— probably a network problem")${R}"
else
case "$status_indicator" in
  none)
    printf "${GREEN}✅ $(t "Anthropic operativo" "Anthropic operational")${R} ${DIM}$(t "— eventuali errori sono lato tuo" "— any errors are on your side")${R}"
    ;;
  minor)
    if [ -n "$status_affected" ]; then
      printf "${YELLOW}🟡 $(t "PROBLEMA ANTHROPIC" "ANTHROPIC ISSUE"): %s${R} ${DIM}(%s)${R}" "$status_affected" "$status_description"
    else
      printf "${YELLOW}🟡 $(t "PROBLEMA ANTHROPIC" "ANTHROPIC ISSUE"): %s${R}" "$status_description"
    fi
    ;;
  major)
    if [ -n "$status_affected" ]; then
      printf "${RED}🟠 $(t "OUTAGE ANTHROPIC" "ANTHROPIC OUTAGE"): %s${R} ${DIM}(%s)${R}" "$status_affected" "$status_description"
    else
      printf "${RED}🟠 $(t "OUTAGE ANTHROPIC" "ANTHROPIC OUTAGE"): %s${R}" "$status_description"
    fi
    ;;
  critical)
    if [ -n "$status_affected" ]; then
      printf "${RED}🔴 $(t "OUTAGE CRITICO ANTHROPIC" "CRITICAL ANTHROPIC OUTAGE"): %s${R} ${DIM}(%s)${R}" "$status_affected" "$status_description"
    else
      printf "${RED}🔴 $(t "OUTAGE CRITICO ANTHROPIC" "CRITICAL ANTHROPIC OUTAGE"): %s${R}" "$status_description"
    fi
    ;;
  maintenance)
    printf "${BLUE}🛠  $(t "MANUTENZIONE ANTHROPIC" "ANTHROPIC MAINTENANCE"): %s${R}" "${status_affected:-$status_description}"
    ;;
  *)
    printf "${DIM}❔ $(t "Status Anthropic non disponibile (rete ok)" "Anthropic status unavailable (network ok)")${R}"
    ;;
esac
fi
