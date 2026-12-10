#!/bin/sh
# Claude Overview – zaznamená událost session do ~/.claude-overview/events.log.
# Volá se jako: hook.sh <NázevUdálosti>. Vždy skončí s kódem 0, Claude nikdy neblokuje.
DIR="$HOME/.claude-overview"
LOG="$DIR/events.log"
mkdir -p "$DIR" 2>/dev/null
EVENT="${1:-unknown}"
TS=$(date +%s)

case "$EVENT" in
  PreToolUse|PostToolUse)
    # Vstup nástrojů může být velký a citlivý: ukládáme jen ID session.
    SID=$(head -c 4096 | grep -o '"session_id" *: *"[^"]*"' | head -n 1 | sed 's/.*"\([^"]*\)"$/\1/')
    cat >/dev/null 2>&1
    [ -n "$SID" ] && printf '%s\t%s\t{"session_id":"%s"}\n' "$TS" "$EVENT" "$SID" >> "$LOG"
    ;;
  *)
    LINE=$(tr '\n\r' '  ' | head -c 300000)
    [ -n "$LINE" ] && printf '%s\t%s\t%s\n' "$TS" "$EVENT" "$LINE" >> "$LOG"
    ;;
esac
exit 0
