#!/usr/bin/env bash
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOG="$SCRIPT_DIR/logs/cleanup.log"
mkdir -p "$SCRIPT_DIR/logs"

log() { echo "[$(date -u +%Y-%m-%dT%H:%M:%SZ)] $*" | tee -a "$LOG"; }

log "Cleanup daemon started (PID: $$)"

while true; do
    for STATE_FILE in "$SCRIPT_DIR/envs/"*.json 2>/dev/null; do
        [[ -f "$STATE_FILE" ]] || continue
        ENV_ID=$(python3 -c "import json,sys; print(json.load(open('$STATE_FILE'))['id'])" 2>/dev/null) || continue
        EXPIRES_AT=$(python3 -c "import json,sys; print(json.load(open('$STATE_FILE'))['expires_at'])" 2>/dev/null) || continue
        STATUS=$(python3 -c "import json,sys; print(json.load(open('$STATE_FILE'))['status'])" 2>/dev/null) || continue
        NOW=$(date -u +%s)
        EXPIRY=$(date -u -d "$EXPIRES_AT" +%s 2>/dev/null || echo 0)
        if [[ $NOW -gt $EXPIRY ]]; then
            log "TTL expired for $ENV_ID — destroying..."
            bash "$SCRIPT_DIR/platform/destroy_env.sh" "$ENV_ID" >> "$LOG" 2>&1 && \
                log "Auto-destroyed: $ENV_ID" || \
                log "ERROR: Failed to destroy $ENV_ID"
        fi
    done
    sleep 60
done
