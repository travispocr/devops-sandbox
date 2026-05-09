#!/usr/bin/env python3
"""DevOps Sandbox Platform — Control API"""
import os, json, subprocess, glob
from datetime import datetime, timezone
from fastapi import FastAPI, HTTPException
from pydantic import BaseModel
from typing import Optional

app = FastAPI(title="DevOps Sandbox API", version="1.0.0")

SCRIPT_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ENVS_DIR   = os.path.join(SCRIPT_DIR, "envs")
LOGS_DIR   = os.path.join(SCRIPT_DIR, "logs")

def load_state(env_id: str) -> dict:
    path = os.path.join(ENVS_DIR, f"{env_id}.json")
    if not os.path.exists(path):
        raise HTTPException(status_code=404, detail=f"Environment {env_id} not found")
    return json.load(open(path))

def list_envs() -> list:
    envs = []
    for f in glob.glob(os.path.join(ENVS_DIR, "*.json")):
        try:
            data = json.load(open(f))
            # Calculate TTL remaining
            expires = datetime.fromisoformat(data["expires_at"].replace("Z", "+00:00"))
            now = datetime.now(timezone.utc)
            remaining = max(0, int((expires - now).total_seconds()))
            data["ttl_remaining_seconds"] = remaining
            envs.append(data)
        except Exception:
            pass
    return envs

class CreateEnvRequest(BaseModel):
    name: str
    ttl: Optional[int] = 1800

class OutageRequest(BaseModel):
    mode: str  # crash|pause|network|recover

@app.get("/")
def root():
    return {"status": "DevOps Sandbox Platform", "version": "1.0.0", "docs": "/docs"}

@app.post("/envs", status_code=201)
def create_env(req: CreateEnvRequest):
    try:
        result = subprocess.run(
            ["bash", os.path.join(SCRIPT_DIR, "platform/create_env.sh"), req.name, str(req.ttl)],
            capture_output=True, text=True, timeout=60
        )
        if result.returncode != 0:
            raise HTTPException(status_code=500, detail=result.stderr)
        # Extract env ID from output
        for line in result.stdout.split("\n"):
            if "ID      :" in line:
                env_id = line.split(":")[1].strip()
                return load_state(env_id)
        return {"message": "Created", "output": result.stdout}
    except subprocess.TimeoutExpired:
        raise HTTPException(status_code=504, detail="Environment creation timed out")

@app.get("/envs")
def get_envs():
    return {"environments": list_envs(), "count": len(list_envs())}

@app.delete("/envs/{env_id}")
def destroy_env(env_id: str):
    load_state(env_id)  # verify exists
    result = subprocess.run(
        ["bash", os.path.join(SCRIPT_DIR, "platform/destroy_env.sh"), env_id],
        capture_output=True, text=True, timeout=30
    )
    if result.returncode != 0:
        raise HTTPException(status_code=500, detail=result.stderr)
    return {"message": f"Environment {env_id} destroyed"}

@app.get("/envs/{env_id}/logs")
def get_logs(env_id: str):
    load_state(env_id)
    log_file = os.path.join(LOGS_DIR, env_id, "app.log")
    if not os.path.exists(log_file):
        return {"env_id": env_id, "lines": []}
    with open(log_file) as f:
        lines = f.readlines()
    return {"env_id": env_id, "lines": [l.rstrip() for l in lines[-100:]]}

@app.get("/envs/{env_id}/health")
def get_health(env_id: str):
    load_state(env_id)
    health_file = os.path.join(LOGS_DIR, env_id, "health.log")
    if not os.path.exists(health_file):
        return {"env_id": env_id, "checks": []}
    with open(health_file) as f:
        lines = f.readlines()
    checks = []
    for line in lines[-10:]:
        try:
            checks.append(json.loads(line.strip()))
        except Exception:
            pass
    return {"env_id": env_id, "checks": checks}

@app.post("/envs/{env_id}/outage")
def trigger_outage(env_id: str, req: OutageRequest):
    load_state(env_id)
    valid_modes = ["crash", "pause", "network", "recover"]
    if req.mode not in valid_modes:
        raise HTTPException(status_code=400, detail=f"Invalid mode. Use: {valid_modes}")
    result = subprocess.run(
        ["bash", os.path.join(SCRIPT_DIR, "platform/simulate_outage.sh"),
         "--env", env_id, "--mode", req.mode],
        capture_output=True, text=True, timeout=30
    )
    if result.returncode != 0:
        raise HTTPException(status_code=500, detail=result.stderr)
    return {"env_id": env_id, "mode": req.mode, "output": result.stdout.strip()}

if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="0.0.0.0", port=5000)
