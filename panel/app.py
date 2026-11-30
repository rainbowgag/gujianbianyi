#!/usr/bin/env python3
import os
import subprocess
from datetime import datetime
from functools import wraps

from flask import Flask, Response, jsonify, redirect, render_template, request, session, url_for

BASE = os.environ.get("FW_BUILDER", "/root/fw-builder")
SCRIPTS = os.path.join(BASE, "scripts")
LOGS = os.path.join(BASE, "logs")
USER = os.environ.get("PANEL_USER", "admin")
PASS = os.environ.get("PANEL_PASS", "admin")
LOCK = os.path.join(BASE, "logs", ".build.lock")

app = Flask(__name__)
app.secret_key = os.environ.get("PANEL_SECRET", "change-me")

ACTIONS = {
    "update_sources": ("01-update-sources.sh", "同步源码"),
    "build_ax6": ("02-build-ax6.sh", "编译 AX6"),
    "build_q30": ("03-build-q30.sh", "编译 Q30"),
    "build_pwc": ("07-build-pwc-ipk.sh", "构建 passwall-editor IPK"),
    "deploy": ("04-deploy.sh", "发布镜像"),
    "cleanup": ("05-cleanup.sh", "清理旧固件"),
}


def auth_required(fn):
    @wraps(fn)
    def wrapper(*args, **kwargs):
        if not session.get("logged_in"):
            return redirect(url_for("login", next=request.path))
        return fn(*args, **kwargs)
    return wrapper


def latest_log(name):
    import glob
    files = sorted(glob.glob(os.path.join(LOGS, f"{name}-*.log")), reverse=True)
    return files[0] if files else None


def tail(path, lines=120):
    if not path or not os.path.exists(path):
        return ""
    try:
        with open(path, "r", errors="replace") as f:
            data = f.read().splitlines()[-lines:]
        return "\n".join(data)
    except OSError:
        return ""


@app.route("/login", methods=["GET", "POST"])
def login():
    if request.method == "POST":
        if request.form.get("user") == USER and request.form.get("password") == PASS:
            session["logged_in"] = True
            return redirect(request.args.get("next") or url_for("index"))
        return render_template("login.html", error="账号或密码错误")
    return render_template("login.html", error=None)


@app.route("/logout")
def logout():
    session.pop("logged_in", None)
    return redirect(url_for("login"))


@app.route("/")
@auth_required
def index():
    return render_template("index.html", actions=ACTIONS)


@app.route("/api/status")
@auth_required
def status():
    running = os.path.exists(LOCK)
    return jsonify(
        running=running,
        ax6_log=tail(latest_log("build-ax6"), 80),
        q30_log=tail(latest_log("build-q30"), 80),
        deploy_log=tail(latest_log("deploy"), 40),
        time=datetime.now().isoformat(timespec="seconds"),
    )


@app.route("/api/run", methods=["POST"])
@auth_required
def run():
    action = request.json.get("action") if request.is_json else request.form.get("action")
    if action not in ACTIONS:
        return jsonify(ok=False, error="未知操作"), 400

    if os.path.exists(LOCK):
        return jsonify(ok=False, error="已有任务在运行，请稍后再试"), 409

    script, label = ACTIONS[action]
    log = os.path.join(LOGS, f"{label}-{datetime.now().strftime('%Y%m%d-%H%M%S')}.log")
    env = os.environ.copy()
    env["FW_BUILDER"] = BASE
    env["JOBS"] = os.environ.get("JOBS", "4")
    env.setdefault("VER", datetime.now().strftime("%d.%m.%Y"))
    env.setdefault("FW_BASE_URL", "http://3.flysub.org:25532")

    with open(LOCK, "w") as f:
        f.write(f"{label} started {datetime.now().isoformat()}\n")

    def worker():
        try:
            with open(log, "w") as f:
                subprocess.run(
                    ["bash", os.path.join(SCRIPTS, script)],
                    cwd=BASE,
                    env=env,
                    stdout=f,
                    stderr=subprocess.STDOUT,
                )
        finally:
            try:
                os.remove(LOCK)
            except FileNotFoundError:
                pass

    import threading
    threading.Thread(target=worker, daemon=True).start()
    return jsonify(ok=True, action=action, log=log)


@app.route("/log/<name>")
@auth_required
def log(name):
    path = os.path.join(LOGS, name)
    if not os.path.basename(path).endswith(".log"):
        return "bad log name", 400
    return Response(tail(path, 300), mimetype="text/plain")


if __name__ == "__main__":
    app.run(host="127.0.0.1", port=9000)
