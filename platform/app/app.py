from flask import Flask, jsonify
import os, time, socket

app = Flask(__name__)
START = time.time()

@app.route("/")
def index():
    return jsonify({
        "message": "Hello from DevOps Sandbox!",
        "env_id": os.environ.get("SANDBOX_ENV_ID", "unknown"),
        "env_name": os.environ.get("SANDBOX_ENV_NAME", "unknown"),
        "hostname": socket.gethostname()
    })

@app.route("/health")
def health():
    return jsonify({
        "status": "ok",
        "uptime": round(time.time() - START, 2),
        "env_id": os.environ.get("SANDBOX_ENV_ID", "unknown")
    })

if __name__ == "__main__":
    app.run(host="0.0.0.0", port=8000)
