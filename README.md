# DevOps Sandbox Platform

A self-service platform for spinning up isolated temporary environments, deploying apps, simulating outages, monitoring health, and auto-destroying everything. Think miniature Heroku with a chaos engineering toggle.

## Architecture                                                                                                                ┌─────────────────────────────────────┐
                │         sandbox-platform network    │
                │                                     │                                                        Internet ──► :80 ──►│  sandbox-nginx  ──► env-<id>:8000   │
│                                       │
:5000 ──►  │  FastAPI (sandbox_api)               │
│                                       │
│  cleanup_daemon  (TTL enforcement)    │
│  health_poller   (30s checks)         │
└─────────────────────────────────────┘
│
┌─────────▼──────────┐
│  env-<id>-net       │  (per-env isolated network)
│  sandbox-app:8000   │  (Flask demo app)
└────────────────────┘                                                                                         ## Prerequisites

- Ubuntu 22.04/24.04
- Docker 24+
- Docker Compose v2
- Python 3.12+
- make

## Quick Start (5 commands)

```bash
git clone https://github.com/travispocr/devops-sandbox
cd devops-sandbox
python3 -m venv venv && source venv/bin/activate && pip install fastapi uvicorn requests
docker build -t sandbox-app:latest platform/app/
make up
```

Then create your first environment:
```bash
make create
# Enter name: myapp
# Enter TTL: 300
```

## Subcommands

| Command | Description |
|---------|-------------|
| `make up` | Start Nginx, API, cleanup daemon, health poller |
| `make down` | Stop everything, destroy all envs |
| `make create` | Create new environment (prompts for name + TTL) |
| `make destroy ENV=<id>` | Destroy specific environment |
| `make logs ENV=<id>` | Tail environment logs |
| `make health` | Show all environment health statuses |
| `make simulate ENV=<id> MODE=<mode>` | Run outage simulation |
| `make clean` | Wipe all state, logs, archives |

## Demo Walkthrough

```bash
# 1. Start platform
make up

# 2. Create environment
bash platform/create_env.sh myapp 300

# 3. Check health
curl http://52.54.213.91/env/env-myapp-<id>/health

# 4. Simulate outage
bash platform/simulate_outage.sh --env env-myapp-<id> --mode crash

# 5. Observe degraded status (within 90s)
make health

# 6. Recover
bash platform/simulate_outage.sh --env env-myapp-<id> --mode recover

# 7. Wait for TTL or destroy manually
make destroy ENV=env-myapp-<id>

# 8. Auto-destroy test (set TTL=60)
bash platform/create_env.sh shortlived 60
# Wait 60s — cleanup daemon destroys it automatically
```

## API Endpoints

Base URL: `http://52.54.213.91:5000`
Interactive docs: `http://52.54.213.91:5000/docs`

| Method | Path | Description |
|--------|------|-------------|
| POST | /envs | Create environment |
| GET | /envs | List active environments + TTL remaining |
| DELETE | /envs/:id | Destroy environment |
| GET | /envs/:id/logs | Last 100 lines of app.log |
| GET | /envs/:id/health | Last 10 health check results |
| POST | /envs/:id/outage | Trigger outage simulation |

## Outage Modes

| Mode | Effect | Recovery |
|------|--------|---------|
| `crash` | docker kill container | Auto-restart or `recover` |
| `pause` | docker pause container | `recover` |
| `network` | Disconnect from network | `recover` |
| `recover` | Restore all of the above | — |

## Log Shipping

Uses Approach A — `docker logs -f` piped to `logs/<env-id>/app.log`.
PID stored in `logs/<env-id>/log_shipper.pid` and killed on destroy.
Query logs: `make logs ENV=<id>`

## Known Limitations

- Nginx uses container IPs (not names) due to DNS resolution timing on dynamic networks
- Health poller requires Nginx to be running to reach env `/health` endpoints
- Cleanup daemon checks every 60s so actual destroy may be up to 60s after TTL expiry
- Platform tested on Ubuntu 24.04 with Docker 27.x

## Repo Structure
devops-sandbox/
├── platform/
│   ├── app/              # Demo Flask app + Dockerfile
│   ├── create_env.sh     # Create isolated environment
│   ├── destroy_env.sh    # Destroy environment + archive logs
│   ├── cleanup_daemon.sh # TTL enforcement loop
│   ├── simulate_outage.sh# Chaos engineering tool
│   └── sandbox_api.py    # FastAPI control API
├── nginx/
│   ├── nginx.conf        # Main Nginx config
│   └── conf.d/           # Per-env location configs (auto-generated)
├── monitor/
│   └── health_poller.sh  # 30s health check loop
├── logs/                 # gitignored
├── envs/                 # gitignored
├── Makefile
└── README.md
