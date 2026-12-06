#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
COMPOSE_DIR="$REPO_ROOT/compose"
NGINX_CONF_DIR="$REPO_ROOT/conf/nginx"

HOST_ADDR="${HOST_ADDR:-}"
if [[ -z "$HOST_ADDR" ]]; then
  if command -v hostname >/dev/null 2>&1; then
    HOST_ADDR="$(hostname -I 2>/dev/null | awk '{print $1}' || true)"
  fi
  HOST_ADDR="${HOST_ADDR:-localhost}"
fi

export COMPOSE_DIR NGINX_CONF_DIR HOST_ADDR

python3 - <<'PY'
import json
import os
import re
import subprocess
from pathlib import Path

compose_dir = Path(os.environ["COMPOSE_DIR"])
nginx_dir = Path(os.environ["NGINX_CONF_DIR"])
host_addr = os.environ["HOST_ADDR"]

# 1. Collect running container states from docker compose ps
services_state = {}
if (compose_dir / "compose.yaml").exists():
    try:
        out = subprocess.check_output(
            ["docker", "compose", "ps", "-a", "--format", "json"],
            cwd=compose_dir,
            stderr=subprocess.DEVNULL,
            text=True,
        )
        for line in out.splitlines():
            line = line.strip()
            if not line:
                continue
            item = json.loads(line)
            svc = item.get("Service") or item.get("Name", "")
            state = item.get("State", "unknown")
            health = item.get("Health", "")
            services_state[svc] = f"{state} ({health})" if health else state
    except Exception:
        pass

# 2. Parse nginx confs for server blocks -> urls + upstream
def parse_nginx_conf(path: Path):
    text = path.read_text(encoding="utf-8", errors="ignore")
    blocks = []
    # Match top-level server { ... } blocks by brace depth
    for m in re.finditer(r"\bserver\s*\{", text):
        start = m.end()
        depth = 1
        i = start
        while i < len(text) and depth > 0:
            if text[i] == "{":
                depth += 1
            elif text[i] == "}":
                depth -= 1
            i += 1
        body = text[start : i - 1]
        if "return 301 https://" in body and "proxy_pass" not in body and "fastcgi_pass" not in body:
            continue
        listens = re.findall(r"^\s*listen\s+(?:\[::\]:)?(\d+)([^;]*);", body, re.MULTILINE)
        server_names = re.findall(r"server_name\s+([^;]+);", body)
        upstreams = re.findall(r"(?:proxy_pass|fastcgi_pass)\s+([^;]+);", body)
        has_auth = "auth_request /oauth2/auth" in body
        blocks.append({
            "file": path.name,
            "listens": listens,
            "server_names": [s.strip() for sn in server_names for s in sn.split() if s.strip() and s.strip() != "_"],
            "upstreams": upstreams,
            "has_auth": has_auth,
        })
    return blocks

rows = []
if nginx_dir.exists():
    for conf in sorted(nginx_dir.glob("*.conf")):
        for blk in parse_nginx_conf(conf):
            urls = []
            names = blk["server_names"] or [host_addr]
            seen_ports = set()
            for port, flags in blk["listens"]:
                is_ssl = "ssl" in flags
                scheme = "https" if is_ssl else "http"
                if (scheme, port) in seen_ports:
                    continue
                seen_ports.add((scheme, port))
                for name in names:
                    if (scheme == "http" and port == "80") or (scheme == "https" and port == "443"):
                        urls.append(f"{scheme}://{name}")
                    else:
                        urls.append(f"{scheme}://{name}:{port}")
            # Infer service name from upstream
            svc_guess = conf.stem
            for u in blk["upstreams"]:
                if "oauth2-proxy" in u or "backslash-ws" in u:
                    continue
                u_host = re.sub(r"^https?://", "", u).split(":")[0].split("/")[0]
                if u_host:
                    svc_guess = u_host
                    break
            if svc_guess == "php-handler":
                svc_guess = "cloud"
            elif svc_guess == "backslash-app":
                svc_guess = "backslash-app"
            state = services_state.get(svc_guess, "unknown")
            if state == "unknown" and svc_guess == "gitlab":
                state = services_state.get("gitlab", "unknown")
            note = "oauth2-proxy" if blk["has_auth"] else ""
            rows.append((conf.stem, svc_guess, state, ", ".join(urls), note))

print(f"{'ENDPOINT':<20} {'SERVICE':<15} {'STATUS':<20} {'URLS'}")
print("-" * 90)
for ep, svc, st, urls, note in rows:
    suffix = f" [{note}]" if note else ""
    print(f"{ep:<20} {svc:<15} {st:<20} {urls}{suffix}")

if services_state:
    listed = {r[1] for r in rows}
    extras = [(k, v) for k, v in sorted(services_state.items()) if k not in listed]
    if extras:
        print("\nOther active compose services:")
        for k, v in extras:
            print(f"  {k:<22} {v}")
PY
