#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$SCRIPT_DIR/.env" 2>/dev/null || true

NAME="${1:-}"
TTL="${2:-${DEFAULT_TTL:-1800}}"

[[ -z "$NAME" ]] && { echo "Usage: $0 <name> [ttl_seconds]"; exit 1; }

# Generate unique env ID
ENV_ID="env-$(echo "$NAME" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9' '-' | sed 's/-*$//')-$(date +%s | tail -c 6)"
CREATED_AT=$(date -u +"%Y-%m-%dT%H:%M:%SZ")
EXPIRES_AT=$(date -u -d "+${TTL} seconds" +"%Y-%m-%dT%H:%M:%SZ" 2>/dev/null || date -u -v+${TTL}S +"%Y-%m-%dT%H:%M:%SZ")
NETWORK="${ENV_ID}-net"
LOG_DIR="$SCRIPT_DIR/logs/$ENV_ID"
STATE_FILE="$SCRIPT_DIR/envs/${ENV_ID}.json"

echo "[$(date -u +%H:%M:%S)] Creating environment: $ENV_ID (name=$NAME, ttl=${TTL}s)"

# Create log dir
mkdir -p "$LOG_DIR"

# Create dedicated Docker network
docker network create "$NETWORK" > /dev/null
echo "[$(date -u +%H:%M:%S)] Network created: $NETWORK"

# Start app container
CONTAINER_ID=$(docker run -d \
    --name "$ENV_ID" \
    --network "$NETWORK" \
    --label "sandbox.env=$ENV_ID" \
    --label "sandbox.name=$NAME" \
    -e "SANDBOX_ENV_ID=$ENV_ID" \
    -e "SANDBOX_ENV_NAME=$NAME" \
    sandbox-app:latest)

echo "[$(date -u +%H:%M:%S)] Container started: $CONTAINER_ID"

# Connect container to sandbox-platform network so Nginx can reach it
docker network connect sandbox-platform "$ENV_ID" 2>/dev/null || true

# Write state file atomically
TEMP_FILE=$(mktemp)
cat > "$TEMP_FILE" << JSON
{
  "id": "$ENV_ID",
  "name": "$NAME",
  "created_at": "$CREATED_AT",
  "expires_at": "$EXPIRES_AT",
  "ttl": $TTL,
  "status": "running",
  "container_id": "$CONTAINER_ID",
  "network": "$NETWORK",
  "url": "http://${SERVER_IP:-localhost}/env/${ENV_ID}"
}
JSON
mv "$TEMP_FILE" "$STATE_FILE"
echo "[$(date -u +%H:%M:%S)] State file written: $STATE_FILE"

# Start log shipping (Approach A)
mkdir -p "$LOG_DIR"
nohup docker logs -f "$ENV_ID" >> "$LOG_DIR/app.log" 2>&1 &
LOG_PID=$!
echo "$LOG_PID" > "$LOG_DIR/log_shipper.pid"
echo "[$(date -u +%H:%M:%S)] Log shipping started (PID: $LOG_PID)"

# Write Nginx config
# Get container IP on sandbox-platform network
CONTAINER_IP=$(docker inspect "$ENV_ID" \
    --format='{{(index .NetworkSettings.Networks "sandbox-platform").IPAddress}}')

cat > "$SCRIPT_DIR/nginx/conf.d/${ENV_ID}.conf" << NGINX
location /env/${ENV_ID}/ {
    proxy_pass http://${CONTAINER_IP}:8000/;
    proxy_set_header Host \$host;
    proxy_set_header X-Real-IP \$remote_addr;
    add_header X-Sandbox-Env ${ENV_ID} always;
}
location /env/${ENV_ID}/health {
    proxy_pass http://${CONTAINER_IP}:8000/health;
}
NGINX

# Reload Nginx
docker exec sandbox-nginx nginx -s reload 2>/dev/null || true
echo "[$(date -u +%H:%M:%S)] Nginx reloaded"

echo ""
echo "✓ Environment created!"
echo "  ID      : $ENV_ID"
echo "  Name    : $NAME"
echo "  URL     : http://${SERVER_IP:-localhost}/env/${ENV_ID}/"
echo "  Health  : http://${SERVER_IP:-localhost}/env/${ENV_ID}/health"
echo "  TTL     : ${TTL}s (expires $EXPIRES_AT)"
echo ""
