#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$SCRIPT_DIR/.env" 2>/dev/null || true

ENV_ID="${1:-}"
[[ -z "$ENV_ID" ]] && { echo "Usage: $0 <env-id>"; exit 1; }

STATE_FILE="$SCRIPT_DIR/envs/${ENV_ID}.json"
LOG_DIR="$SCRIPT_DIR/logs/$ENV_ID"
ARCHIVE_DIR="$SCRIPT_DIR/logs/archived/$ENV_ID"
NGINX_CONF="$SCRIPT_DIR/nginx/conf.d/${ENV_ID}.conf"

echo "[$(date -u +%H:%M:%S)] Destroying environment: $ENV_ID"

# Kill log shipper
if [[ -f "$LOG_DIR/log_shipper.pid" ]]; then
    LOG_PID=$(cat "$LOG_DIR/log_shipper.pid")
    kill "$LOG_PID" 2>/dev/null || true
    echo "[$(date -u +%H:%M:%S)] Log shipper killed (PID: $LOG_PID)"
fi

# Stop and remove labeled containers
CONTAINERS=$(docker ps -aq --filter "label=sandbox.env=$ENV_ID" 2>/dev/null || true)
if [[ -n "$CONTAINERS" ]]; then
    docker rm -f $CONTAINERS > /dev/null 2>&1 || true
    echo "[$(date -u +%H:%M:%S)] Containers removed"
fi

# Remove Docker network
NETWORK="${ENV_ID}-net"
docker network rm "$NETWORK" 2>/dev/null || true
echo "[$(date -u +%H:%M:%S)] Network removed: $NETWORK"

# Delete Nginx config and reload
if [[ -f "$NGINX_CONF" ]]; then
    rm -f "$NGINX_CONF"
    docker exec sandbox-nginx nginx -s reload 2>/dev/null || true
    echo "[$(date -u +%H:%M:%S)] Nginx config removed and reloaded"
fi

# Archive logs
if [[ -d "$LOG_DIR" ]]; then
    mkdir -p "$ARCHIVE_DIR"
    cp -r "$LOG_DIR/." "$ARCHIVE_DIR/" 2>/dev/null || true
    rm -rf "$LOG_DIR"
    echo "[$(date -u +%H:%M:%S)] Logs archived to $ARCHIVE_DIR"
fi

# Delete state file
rm -f "$STATE_FILE"
echo "[$(date -u +%H:%M:%S)] State file deleted"
echo "[$(date -u +%H:%M:%S)] ✓ Environment $ENV_ID destroyed"
