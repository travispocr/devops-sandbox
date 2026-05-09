.PHONY: up down create destroy logs health simulate clean

SHELL := /bin/bash
SCRIPT_DIR := $(shell pwd)

up:
	@echo "Starting DevOps Sandbox Platform..."
	@docker network create sandbox-platform 2>/dev/null || true
	@docker run -d --name sandbox-nginx \
		--network sandbox-platform \
		-p 80:80 \
		-v $(SCRIPT_DIR)/nginx/nginx.conf:/etc/nginx/nginx.conf:ro \
		-v $(SCRIPT_DIR)/nginx/conf.d:/etc/nginx/conf.d \
		nginx:latest 2>/dev/null || echo "Nginx already running"
	@mkdir -p logs
	@nohup bash platform/cleanup_daemon.sh > logs/cleanup.log 2>&1 &
	@echo "$$!" > logs/cleanup_daemon.pid
	@echo "Cleanup daemon started (PID: $$(cat logs/cleanup_daemon.pid))"
	@source venv/bin/activate && \
		nohup venv/bin/uvicorn platform.api:app --host 0.0.0.0 --port 5000 \
		> logs/api.log 2>&1 &
	@echo "$$!" > logs/api.pid
	@echo "API started (PID: $$(cat logs/api.pid))"
	@nohup bash monitor/health_poller.sh > logs/health_poller.log 2>&1 &
	@echo "$$!" > logs/health_poller.pid
	@echo "Health poller started"
	@echo ""
	@echo "✓ Platform is up!"
	@echo "  Nginx  : http://$(shell grep SERVER_IP .env | cut -d= -f2)"
	@echo "  API    : http://$(shell grep SERVER_IP .env | cut -d= -f2):5000"
	@echo "  Docs   : http://$(shell grep SERVER_IP .env | cut -d= -f2):5000/docs"

down:
	@echo "Stopping platform..."
	@[[ -f logs/api.pid ]] && kill $$(cat logs/api.pid) 2>/dev/null || true
	@[[ -f logs/cleanup_daemon.pid ]] && kill $$(cat logs/cleanup_daemon.pid) 2>/dev/null || true
	@[[ -f logs/health_poller.pid ]] && kill $$(cat logs/health_poller.pid) 2>/dev/null || true
	@for f in envs/*.json; do \
		[[ -f "$$f" ]] || continue; \
		ID=$$(python3 -c "import json; print(json.load(open('$$f'))['id'])"); \
		bash platform/destroy_env.sh "$$ID" 2>/dev/null || true; \
	done
	@docker rm -f sandbox-nginx 2>/dev/null || true
	@docker network rm sandbox-platform 2>/dev/null || true
	@echo "✓ Platform stopped"

create:
	@read -p "Environment name: " NAME; \
	read -p "TTL in seconds [1800]: " TTL; \
	TTL=$${TTL:-1800}; \
	bash platform/create_env.sh "$$NAME" "$$TTL"

destroy:
	@[[ -n "$(ENV)" ]] || { echo "Usage: make destroy ENV=<id>"; exit 1; }
	@bash platform/destroy_env.sh "$(ENV)"

logs:
	@[[ -n "$(ENV)" ]] || { echo "Usage: make logs ENV=<id>"; exit 1; }
	@tail -f logs/$(ENV)/app.log 2>/dev/null || echo "No logs for $(ENV)"

health:
	@echo "=== Environment Health Status ==="
	@for f in envs/*.json; do \
		[[ -f "$$f" ]] || { echo "No active environments"; break; }; \
		python3 -c " \
import json; d=json.load(open('$$f')); \
from datetime import datetime,timezone; \
exp=datetime.fromisoformat(d['expires_at'].replace('Z','+00:00')); \
rem=max(0,int((exp-datetime.now(timezone.utc)).total_seconds())); \
print(f\"  {d['id']}  status={d['status']}  ttl_remaining={rem}s\")"; \
	done

simulate:
	@[[ -n "$(ENV)" && -n "$(MODE)" ]] || { echo "Usage: make simulate ENV=<id> MODE=<crash|pause|network|recover>"; exit 1; }
	@bash platform/simulate_outage.sh --env "$(ENV)" --mode "$(MODE)"

clean:
	@echo "Wiping all state, logs, archives..."
	@$(MAKE) down 2>/dev/null || true
	@rm -rf logs/* envs/* nginx/conf.d/*.conf
	@mkdir -p logs/archived
	@echo "✓ Clean complete"
