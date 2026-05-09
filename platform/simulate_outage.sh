#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

ENV_ID="" MODE=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        --env) ENV_ID="$2"; shift 2 ;;
        --mode) MODE="$2"; shift 2 ;;
        *) echo "Unknown arg: $1"; exit 1 ;;
    esac
done

[[ -z "$ENV_ID" || -z "$MODE" ]] && { echo "Usage: $0 --env <id> --mode <crash|pause|network|recover>"; exit 1; }

# Guard: never run against platform containers
for PROTECTED in sandbox-nginx sandbox-api sandbox-cleanup; do
    if [[ "$ENV_ID" == "$PROTECTED" ]]; then
        echo "ERROR: Cannot simulate outage on protected container: $PROTECTED"
        exit 1
    fi
done

STATE_FILE="$SCRIPT_DIR/envs/${ENV_ID}.json"
[[ -f "$STATE_FILE" ]] || { echo "ERROR: Environment $ENV_ID not found"; exit 1; }

echo "[$(date -u +%H:%M:%S)] Simulating '$MODE' outage on $ENV_ID"

case "$MODE" in
    crash)
        docker kill "$ENV_ID"
        echo "✓ Container killed — health monitor should detect within 90s"
        ;;
    pause)
        docker pause "$ENV_ID"
        echo "✓ Container paused — recover with: $0 --env $ENV_ID --mode recover"
        ;;
    network)
        NETWORK="${ENV_ID}-net"
        docker network disconnect "$NETWORK" "$ENV_ID"
        echo "✓ Container disconnected from $NETWORK"
        ;;
    recover)
        # Try unpause
        docker unpause "$ENV_ID" 2>/dev/null && echo "✓ Unpaused" || true
        # Try restart if stopped
        docker start "$ENV_ID" 2>/dev/null && echo "✓ Restarted" || true
        # Try reconnect network
        NETWORK="${ENV_ID}-net"
        docker network connect "$NETWORK" "$ENV_ID" 2>/dev/null && echo "✓ Network reconnected" || true
        docker network connect sandbox-platform "$ENV_ID" 2>/dev/null || true
        # Update state
        python3 -c "
import json
f='$STATE_FILE'
d=json.load(open(f))
d['status']='running'
json.dump(d,open(f,'w'),indent=2)
" 2>/dev/null || true
        echo "✓ Recovery complete for $ENV_ID"
        ;;
    *)
        echo "ERROR: Unknown mode '$MODE'. Use: crash|pause|network|recover"
        exit 1
        ;;
esac
