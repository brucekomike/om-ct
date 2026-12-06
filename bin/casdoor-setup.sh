#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
COMPOSE_DIR="$REPO_ROOT/compose"

read_env_val() {
  local file="$1" key="$2"
  [[ -f "$file" ]] || return 0
  awk -F= -v k="$key" '$1 == k {sub(/^[^=]*=/, ""); print; exit}' "$file"
}

CASDOOR_URL="${CASDOOR_URL:-http://127.0.0.1:8000}"
CASDOOR_ORG="${CASDOOR_ORG:-om-users}"
CASDOOR_ORG_DISPLAY="${CASDOOR_ORG_DISPLAY:-OM Users}"
CASDOOR_PORTAL_URL="${CASDOOR_PORTAL_URL:-}"
CASDOOR_ADMIN_PASSWORD="${CASDOOR_ADMIN_PASSWORD:-$(read_env_val "$COMPOSE_DIR/.env.casdoor" initAdminPassword)}"
CASDOOR_ADMIN_PASSWORD="${CASDOOR_ADMIN_PASSWORD:-local-admin-password}"
CASDOOR_APP_NAME="${CASDOOR_APP_NAME:-app-oauth2-proxy}"
CASDOOR_CLIENT_ID="${CASDOOR_CLIENT_ID:-$(read_env_val "$COMPOSE_DIR/.env.oauth2-proxy" OAUTH2_PROXY_CLIENT_ID)}"
CASDOOR_CLIENT_ID="${CASDOOR_CLIENT_ID:-rustpad-local}"
CASDOOR_CLIENT_SECRET="${CASDOOR_CLIENT_SECRET:-$(read_env_val "$COMPOSE_DIR/.env.oauth2-proxy" OAUTH2_PROXY_CLIENT_SECRET)}"
CASDOOR_CLIENT_SECRET="${CASDOOR_CLIENT_SECRET:-local-only-client-secret}"
CASDOOR_REDIRECT_URI="${CASDOOR_REDIRECT_URI:-$(read_env_val "$COMPOSE_DIR/.env.oauth2-proxy" OAUTH2_PROXY_REDIRECT_URL)}"
CASDOOR_REDIRECT_URI="${CASDOOR_REDIRECT_URI:-http://oauth2.localhost:4180/oauth2/callback}"

usage() {
  cat <<EOF
Usage: $(basename "$0") [options]
Configure a non-built-in Casdoor organization for user self-service and an OIDC app.

Options:
  --url URL              Casdoor admin/API base URL (default: $CASDOOR_URL)
  --org NAME             Non-built-in organization name (default: $CASDOOR_ORG)
  --org-display NAME     Organization display name (default: $CASDOOR_ORG_DISPLAY)
  --portal-url URL       User self-service portal URL (default: same as --url)
  --admin-password PASS  built-in/admin password (default: from compose/.env.casdoor)
  --app NAME             OIDC application name (default: $CASDOOR_APP_NAME)
  --client-id ID         OIDC client ID (default: $CASDOOR_CLIENT_ID)
  --client-secret SEC    OIDC client secret
  --redirect-uri URI     OIDC redirect URI (default: $CASDOOR_REDIRECT_URI)
  -h, --help             Show this help
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --url) CASDOOR_URL="$2"; shift 2 ;;
    --org) CASDOOR_ORG="$2"; shift 2 ;;
    --org-display) CASDOOR_ORG_DISPLAY="$2"; shift 2 ;;
    --portal-url) CASDOOR_PORTAL_URL="$2"; shift 2 ;;
    --admin-password) CASDOOR_ADMIN_PASSWORD="$2"; shift 2 ;;
    --app) CASDOOR_APP_NAME="$2"; shift 2 ;;
    --client-id) CASDOOR_CLIENT_ID="$2"; shift 2 ;;
    --client-secret) CASDOOR_CLIENT_SECRET="$2"; shift 2 ;;
    --redirect-uri) CASDOOR_REDIRECT_URI="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 1 ;;
  esac
done

if [[ "$CASDOOR_ORG" == "built-in" ]]; then
  echo "Error: --org must be a non-built-in organization (got 'built-in')." >&2
  exit 1
fi

CASDOOR_URL="${CASDOOR_URL%/}"
CASDOOR_PORTAL_URL="${CASDOOR_PORTAL_URL:-$CASDOOR_URL}"
CASDOOR_PORTAL_URL="${CASDOOR_PORTAL_URL%/}"

COOKIE_JAR="$(mktemp)"
trap 'rm -f "$COOKIE_JAR"' EXIT

export CASDOOR_URL CASDOOR_ORG CASDOOR_ORG_DISPLAY CASDOOR_PORTAL_URL \
  CASDOOR_ADMIN_PASSWORD CASDOOR_APP_NAME CASDOOR_CLIENT_ID \
  CASDOOR_CLIENT_SECRET CASDOOR_REDIRECT_URI COOKIE_JAR

python3 - <<'PY'
import json
import os
import sys
import urllib.parse
import urllib.request
import http.cookiejar

base = os.environ["CASDOOR_URL"]
org = os.environ["CASDOOR_ORG"]
org_display = os.environ["CASDOOR_ORG_DISPLAY"]
portal_url = os.environ["CASDOOR_PORTAL_URL"]
admin_pw = os.environ["CASDOOR_ADMIN_PASSWORD"]
app_name = os.environ["CASDOOR_APP_NAME"]
client_id = os.environ["CASDOOR_CLIENT_ID"]
client_secret = os.environ["CASDOOR_CLIENT_SECRET"]
redirect_uri = os.environ["CASDOOR_REDIRECT_URI"]

cj = http.cookiejar.MozillaCookieJar()
opener = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(cj))

def api(path, data=None):
    url = f"{base}{path}"
    body = None
    headers = {}
    if data is not None:
        body = json.dumps(data).encode("utf-8")
        headers["Content-Type"] = "application/json"
    req = urllib.request.Request(url, data=body, headers=headers)
    with opener.open(req, timeout=15) as resp:
        res = json.loads(resp.read().decode("utf-8"))
    if res.get("status") != "ok":
        raise RuntimeError(f"{path} failed: {res}")
    return res

# 1. Login as built-in/admin
api("/api/login", {
    "application": "app-built-in",
    "organization": "built-in",
    "username": "admin",
    "password": admin_pw,
    "type": "login",
})
print(f"Authenticated as built-in/admin at {base}")

# 2. Create or update non-built-in organization
existing_org = api(f"/api/get-organization?id={urllib.parse.quote('admin/' + org)}").get("data")
org_payload = {
    "owner": "admin",
    "name": org,
    "displayName": org_display,
    "websiteUrl": portal_url,
    "passwordType": "bcrypt",
    "passwordOptions": ["AtLeast6"],
    "defaultAvatar": "https://cdn.casbin.org/img/casbin.svg",
    "initScore": 2000,
    "enableSoftDeletion": False,
    "isProfilePublic": False,
}
if existing_org:
    existing_org.update(org_payload)
    api(f"/api/update-organization?id={urllib.parse.quote('admin/' + org)}", existing_org)
    print(f"Updated organization: {org}")
else:
    api("/api/add-organization", org_payload)
    print(f"Created organization: {org}")

# 3. Create or update OIDC application in that non-built-in organization
existing_app = api(f"/api/get-application?id={urllib.parse.quote('admin/' + app_name)}").get("data")
if not existing_app:
    all_apps = api("/api/get-applications?owner=admin").get("data") or []
    for candidate in all_apps:
        if candidate.get("clientId") == client_id:
            existing_app = candidate
            app_name = candidate["name"]
            break
app_payload = {
    "owner": "admin",
    "name": app_name,
    "displayName": app_name,
    "organization": org,
    "cert": "cert-built-in",
    "enablePassword": True,
    "enableSignUp": True,
    "disableSelfSignup": False,
    "enableSigninSession": False,
    "clientId": client_id,
    "clientSecret": client_secret,
    "redirectUris": [redirect_uri],
    "tokenFormat": "JWT",
    "expireInHours": 168,
    "signupItems": [
        {"name": "ID", "visible": False, "required": False, "rule": "Random"},
        {"name": "Username", "visible": True, "required": True, "rule": "None"},
        {"name": "Display name", "visible": True, "required": True, "rule": "None"},
        {"name": "Password", "visible": True, "required": True, "rule": "None"},
        {"name": "Email", "visible": True, "required": True, "rule": "Normal"},
    ],
    "grantTypes": ["authorization_code", "refresh_token"],
}
if existing_app:
    existing_app.update(app_payload)
    api(f"/api/update-application?id={urllib.parse.quote('admin/' + app_name)}", existing_app)
    print(f"Updated OIDC application: {app_name} (org={org}, clientId={client_id})")
else:
    api("/api/add-application", app_payload)
    print(f"Created OIDC application: {app_name} (org={org}, clientId={client_id})")

# 4. Link defaultApplication on org
org_obj = api(f"/api/get-organization?id={urllib.parse.quote('admin/' + org)}").get("data")
if org_obj and org_obj.get("defaultApplication") != app_name:
    org_obj["defaultApplication"] = app_name
    api(f"/api/update-organization?id={urllib.parse.quote('admin/' + org)}", org_obj)

print("\nSelf-service portal URLs:")
print(f"  Portal root : {portal_url}/")
print(f"  Sign in     : {portal_url}/login/{org}")
print(f"  Sign up     : {portal_url}/signup/{org}")
print(f"  Account     : {portal_url}/account")
PY
