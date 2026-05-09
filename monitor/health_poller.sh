#!/usr/bin/env bash
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$SCRIPT_DIR/.env" 2>/dev/null || true

log_health() {
    local ENV_ID="$1" STATUS="$2" LATENCY="$3"
    local LOG="$SCRIPT_DIR/logs/$ENV_ID/health.log"
    mkdir -p "$(dirname "$LOG")"
    echo "{\"timestamp\":\"$(date -u +%Y-%m-%dT%H:%M:%SZ)\",\"status\":$STATUS,\"latency_ms\":$LATENCY}" >> "$LOG"
}

update_status() {
    local STATE_FILE="$1" NEW_STATUS="$2"
    python3 -c "
import json
f='$STATE_FILE'
d=json.load(open(f))
d['status']='$NEW_STATUS'
json.dump(d,open(f,'w'),indent=2)
" 2>/dev/null || true
}

declare -A FAIL_COUNTS

echo "[$(date -u +%H:%M:%S)] Health poller started"

while true; do
    for STATE_FILE in "$SCRIPT_DIR/envs/"*.json; do
        [[ -f "$STATE_FILE" ]] || continue
        ENV_ID=$(python3 -c "import json; print(json.load(open('$STATE_FILE'))['id'])" 2>/dev/null) || continue
        STATUS=$(python3 -c "import json; print(json.load(open('$STATE_FILE'))['status'])" 2>/dev/null) || continue
        [[ "$STATUS" == "destroyed" ]] && continue

        URL="http://localhost/env/${ENV_ID}/health"
        START_MS=$(date +%s%3N)
        HTTP_CODE=$(curl -sf -o /dev/null -w "%{http_code}" --max-time 5 "$URL" 2>/dev/null || echo "0")
        END_MS=$(date +%s%3N)
        LATENCY=$((END_MS - START_MS))

        log_health "$ENV_ID" "$HTTP_CODE" "$LATENCY"

        if [[ "$HTTP_CODE" == "200" ]]; then
            FAIL_COUNTS[$ENV_ID]=0
            [[ "$STATUS" == "degraded" ]] && update_status "$STATE_FILE" "running"
        else
            FAIL_COUNTS[$ENV_ID]=$(( ${FAIL_COUNTS[$ENV_ID]:-0} + 1 ))
            COUNT=${FAIL_COUNTS[$ENV_ID]}
            echo "[$(date -u +%H:%M:%S)] WARNING: $ENV_ID health check failed ($COUNT/3) — HTTP $HTTP_CODE"
            if [[ $COUNT -ge 3 ]]; then
                echo "[$(date -u +%H:%M:%S)] DEGRADED: $ENV_ID marked as degraded"
                update_status "$STATE_FILE" "degraded"
            fi
        fi
    done
    sleep 30
done
