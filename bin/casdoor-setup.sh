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

ensure_https() {
  local u="$1"
  if [[ -n "$u" && "$u" != http://* && "$u" != https://* ]]; then
    printf 'https://%s' "$u"
  else
    printf '%s' "$u"
  fi
}

# Auto-load site URLs from the first nginx template .env found (frp -> ssl -> plain)
NGINX_ENV_FILE=""
for cand in \
  "$REPO_ROOT/conf/nginx-templates-frp/.env" \
  "$REPO_ROOT/conf/nginx-templates-ssl/.env" \
  "$REPO_ROOT/conf/nginx-templates/.env"; do
  if [[ -f "$cand" ]]; then
    NGINX_ENV_FILE="$cand"
    break
  fi
done

if [[ -n "$NGINX_ENV_FILE" ]]; then
  # shellcheck disable=SC1090
  source "$NGINX_ENV_FILE"
  echo "Loaded nginx env: $NGINX_ENV_FILE"
  [[ -n "${CASDOORURL:-}" ]] && CASDOOR_PUBLIC_URL="${CASDOOR_PUBLIC_URL:-$(ensure_https "$CASDOORURL")}"
  [[ -n "${CASDOOR_PORTAL_URL:-}" ]] && CASDOOR_PORTAL_URL="$(ensure_https "$CASDOOR_PORTAL_URL")"

  has_service_confs=false
  for c in "${nginx_config_list[@]:-}"; do
    case "$c" in
      gitlab.conf|cloud.conf|wiki.conf|wiki-fpm.conf|wikifpm.conf|overleaf.conf|trilium.conf)
        has_service_confs=true
        break
        ;;
    esac
  done

  if [[ "$has_service_confs" == true ]]; then
    for c in "${nginx_config_list[@]}"; do
      case "$c" in
        gitlab.conf)   [[ -n "${GITLABURL:-}" ]]   && GITLAB_URL="${GITLAB_URL:-$(ensure_https "$GITLABURL")}" ;;
        cloud.conf)    [[ -n "${CLOUDURL:-}" ]]    && NEXTCLOUD_URL="${NEXTCLOUD_URL:-$(ensure_https "$CLOUDURL")}" ;;
        wiki.conf|wiki-fpm.conf|wikifpm.conf)
                       [[ -n "${WIKIURL:-}" ]]     && MEDIAWIKI_URL="${MEDIAWIKI_URL:-$(ensure_https "$WIKIURL")}" ;;
        overleaf.conf) [[ -n "${OVERLEAFURL:-}" ]] && OVERLEAF_URL="${OVERLEAF_URL:-$(ensure_https "$OVERLEAFURL")}" ;;
        trilium.conf)  [[ -n "${TRILIUMURL:-}" ]]  && TRILIUM_URL="${TRILIUM_URL:-$(ensure_https "$TRILIUMURL")}" ;;
      esac
    done
  else
    [[ -n "${GITLABURL:-}" ]]   && GITLAB_URL="${GITLAB_URL:-$(ensure_https "$GITLABURL")}"
    [[ -n "${CLOUDURL:-}" ]]    && NEXTCLOUD_URL="${NEXTCLOUD_URL:-$(ensure_https "$CLOUDURL")}"
    [[ -n "${WIKIURL:-}" ]]     && MEDIAWIKI_URL="${MEDIAWIKI_URL:-$(ensure_https "$WIKIURL")}"
    [[ -n "${OVERLEAFURL:-}" ]] && OVERLEAF_URL="${OVERLEAF_URL:-$(ensure_https "$OVERLEAFURL")}"
    [[ -n "${TRILIUMURL:-}" ]]  && TRILIUM_URL="${TRILIUM_URL:-$(ensure_https "$TRILIUMURL")}"
  fi
fi

CASDOOR_URL="${CASDOOR_URL:-http://127.0.0.1:8000}"
CASDOOR_PUBLIC_URL="${CASDOOR_PUBLIC_URL:-}"
CASDOOR_ORG="${CASDOOR_ORG:-om-users}"
CASDOOR_ORG_DISPLAY="${CASDOOR_ORG_DISPLAY:-OM Users}"
CASDOOR_PORTAL_URL="${CASDOOR_PORTAL_URL:-}"
CASDOOR_ADMIN_PASSWORD="${CASDOOR_ADMIN_PASSWORD:-$(read_env_val "$COMPOSE_DIR/.env.casdoor" initAdminPassword)}"
CASDOOR_ADMIN_PASSWORD="${CASDOOR_ADMIN_PASSWORD:-local-admin-password}"

# oauth2-proxy (protects rustpad + dev-ct)
CASDOOR_APP_NAME="${CASDOOR_APP_NAME:-app-oauth2-proxy}"
CASDOOR_CLIENT_ID="${CASDOOR_CLIENT_ID:-$(read_env_val "$COMPOSE_DIR/.env.oauth2-proxy" OAUTH2_PROXY_CLIENT_ID)}"
CASDOOR_CLIENT_ID="${CASDOOR_CLIENT_ID:-rustpad-local}"
CASDOOR_CLIENT_SECRET="${CASDOOR_CLIENT_SECRET:-$(read_env_val "$COMPOSE_DIR/.env.oauth2-proxy" OAUTH2_PROXY_CLIENT_SECRET)}"
CASDOOR_CLIENT_SECRET="${CASDOOR_CLIENT_SECRET:-local-only-client-secret}"
CASDOOR_REDIRECT_URI="${CASDOOR_REDIRECT_URI:-$(read_env_val "$COMPOSE_DIR/.env.oauth2-proxy" OAUTH2_PROXY_REDIRECT_URL)}"
if [[ -z "$CASDOOR_REDIRECT_URI" && -n "${OAUTH2URL:-}" ]]; then
  CASDOOR_REDIRECT_URI="$(ensure_https "$OAUTH2URL")/oauth2/callback"
fi
CASDOOR_REDIRECT_URI="${CASDOOR_REDIRECT_URI:-http://oauth2.localhost:4180/oauth2/callback}"

# Optional per-service base URLs (e.g. https://gitlab.example.com or http://192.168.123.142:8005)
GITLAB_URL="${GITLAB_URL:-}"
NEXTCLOUD_URL="${NEXTCLOUD_URL:-}"
MEDIAWIKI_URL="${MEDIAWIKI_URL:-}"
AGENTFORGE_URL="${AGENTFORGE_URL:-}"
if [[ -z "$AGENTFORGE_URL" && -n "${AGENTFORGEURL:-}" ]]; then AGENTFORGE_URL="$(ensure_https "$AGENTFORGEURL")"; fi
OVERLEAF_URL="${OVERLEAF_URL:-}"
OVERLEAF_CERT_OUT="${OVERLEAF_CERT_OUT:-$REPO_ROOT/conf/overleaf/certs/idp_cert.pem}"
TRILIUM_URL="${TRILIUM_URL:-}"
TRILIUM_USER="${TRILIUM_USER:-}"
TRILIUM_GROUP="${TRILIUM_GROUP:-trilium-owner}"

usage() {
  cat <<EOF
Usage: $(basename "$0") [options]
Batch-configure a non-built-in Casdoor org, self-service portal, OIDC apps
(oauth2-proxy, GitLab, Nextcloud, MediaWiki), Overleaf SAML, and optional
single-user Trilium OIDC + group permission.

Options:
  --url URL                Casdoor admin/API base URL (default: $CASDOOR_URL)
  --public-url URL         Casdoor browser-facing URL for SAML/Trilium output
  --org NAME               Non-built-in organization name (default: $CASDOOR_ORG)
  --org-display NAME       Organization display name (default: $CASDOOR_ORG_DISPLAY)
  --portal-url URL         User self-service portal URL (default: same as --public-url/--url)
  --admin-password PASS    built-in/admin password (default: from compose/.env.casdoor)
  --app NAME               oauth2-proxy OIDC app name (default: $CASDOOR_APP_NAME)
  --client-id ID           oauth2-proxy OIDC client ID (default: $CASDOOR_CLIENT_ID)
  --client-secret SEC      oauth2-proxy OIDC client secret
  --redirect-uri URI       oauth2-proxy OIDC redirect URI (default: $CASDOOR_REDIRECT_URI)
  --gitlab-url URL         Create/update GitLab OIDC app (<url>/users/auth/openid_connect/callback)
  --nextcloud-url URL      Create/update Nextcloud OIDC app (<url>/apps/user_oidc/code)
  --mediawiki-url URL      Create/update MediaWiki OIDC app (<url>/Special:PluggableAuthLogin)
  --agentforge-url URL     Create/update AgentForge OIDC app (<url>/auth/callback); also fills compose/.env.agentforge
  --overleaf-url URL       Create/update Overleaf SAML app (<url>/saml/login/callback) & export cert
  --overleaf-cert-out PATH Path to write Casdoor SAML IdP cert (default: $OVERLEAF_CERT_OUT)
  --trilium-url URL        Create/update single-user Trilium OIDC app (<url>/callback)
  -u, --trilium-user USER  Single allowed user in --org for Trilium group & permission
  --trilium-group GROUP    Group name for Trilium access (default: $TRILIUM_GROUP)
  -h, --help               Show this help
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --url) CASDOOR_URL="$2"; shift 2 ;;
    --public-url) CASDOOR_PUBLIC_URL="$2"; shift 2 ;;
    --org) CASDOOR_ORG="$2"; shift 2 ;;
    --org-display) CASDOOR_ORG_DISPLAY="$2"; shift 2 ;;
    --portal-url) CASDOOR_PORTAL_URL="$2"; shift 2 ;;
    --admin-password) CASDOOR_ADMIN_PASSWORD="$2"; shift 2 ;;
    --app) CASDOOR_APP_NAME="$2"; shift 2 ;;
    --client-id) CASDOOR_CLIENT_ID="$2"; shift 2 ;;
    --client-secret) CASDOOR_CLIENT_SECRET="$2"; shift 2 ;;
    --redirect-uri) CASDOOR_REDIRECT_URI="$2"; shift 2 ;;
    --gitlab-url) GITLAB_URL="$2"; shift 2 ;;
    --nextcloud-url) NEXTCLOUD_URL="$2"; shift 2 ;;
    --mediawiki-url) MEDIAWIKI_URL="$2"; shift 2 ;;
    --agentforge-url) AGENTFORGE_URL="$2"; shift 2 ;;
    --overleaf-url) OVERLEAF_URL="$2"; shift 2 ;;
    --overleaf-cert-out) OVERLEAF_CERT_OUT="$2"; shift 2 ;;
    --trilium-url) TRILIUM_URL="$2"; shift 2 ;;
    -u|--trilium-user) TRILIUM_USER="$2"; shift 2 ;;
    --trilium-group) TRILIUM_GROUP="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 1 ;;
  esac
done

if [[ "$CASDOOR_ORG" == "built-in" ]]; then
  echo "Error: --org must be a non-built-in organization (got 'built-in')." >&2
  exit 1
fi

CASDOOR_URL="${CASDOOR_URL%/}"
CASDOOR_PUBLIC_URL="${CASDOOR_PUBLIC_URL:-$CASDOOR_URL}"
CASDOOR_PUBLIC_URL="${CASDOOR_PUBLIC_URL%/}"
CASDOOR_PORTAL_URL="${CASDOOR_PORTAL_URL:-$CASDOOR_PUBLIC_URL}"
CASDOOR_PORTAL_URL="${CASDOOR_PORTAL_URL%/}"

export CASDOOR_URL CASDOOR_PUBLIC_URL CASDOOR_ORG CASDOOR_ORG_DISPLAY CASDOOR_PORTAL_URL \
  CASDOOR_ADMIN_PASSWORD CASDOOR_APP_NAME CASDOOR_CLIENT_ID \
  CASDOOR_CLIENT_SECRET CASDOOR_REDIRECT_URI \
  GITLAB_URL NEXTCLOUD_URL MEDIAWIKI_URL AGENTFORGE_URL COMPOSE_DIR OVERLEAF_URL OVERLEAF_CERT_OUT \
  TRILIUM_URL TRILIUM_USER TRILIUM_GROUP

python3 - <<'PY'
import json
import os
import secrets
import urllib.parse
import urllib.request
import http.cookiejar
from pathlib import Path

base = os.environ["CASDOOR_URL"]
pub_url = os.environ["CASDOOR_PUBLIC_URL"]
org = os.environ["CASDOOR_ORG"]
org_display = os.environ["CASDOOR_ORG_DISPLAY"]
portal_url = os.environ["CASDOOR_PORTAL_URL"]
admin_pw = os.environ["CASDOOR_ADMIN_PASSWORD"]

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

all_apps = api("/api/get-applications?owner=admin").get("data") or []

def upsert_app(name, display_name, redirect_uris, client_id=None, client_secret=None, extra=None):
    existing = api(f"/api/get-application?id={urllib.parse.quote('admin/' + name)}").get("data")
    if not existing and client_id:
        for cand in all_apps:
            if cand.get("clientId") == client_id:
                existing = cand
                name = cand["name"]
                break
    cid = client_id or (existing.get("clientId") if existing else secrets.token_hex(10))
    csec = client_secret or (existing.get("clientSecret") if existing else secrets.token_hex(20))
    payload = {
        "owner": "admin",
        "name": name,
        "displayName": display_name,
        "organization": org,
        "cert": "cert-built-in",
        "enablePassword": True,
        "enableSignUp": True,
        "disableSelfSignup": False,
        "enableSigninSession": False,
        "clientId": cid,
        "clientSecret": csec,
        "redirectUris": redirect_uris,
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
    if extra:
        payload.update(extra)
    if existing:
        existing.update(payload)
        api(f"/api/update-application?id={urllib.parse.quote('admin/' + name)}", existing)
        action = "Updated"
    else:
        api("/api/add-application", payload)
        action = "Created"
    print(f"{action} app: {name} (org={org}, clientId={cid})")
    return name, cid, csec

summary = []

# 3. oauth2-proxy app (protects rustpad + dev-ct)
proxy_name, proxy_cid, proxy_csec = upsert_app(
    os.environ["CASDOOR_APP_NAME"],
    "OAuth2 Proxy (Rustpad & dev-ct)",
    [os.environ["CASDOOR_REDIRECT_URI"]],
    client_id=os.environ["CASDOOR_CLIENT_ID"],
    client_secret=os.environ["CASDOOR_CLIENT_SECRET"],
)
summary.append(("oauth2-proxy", proxy_name, proxy_cid, proxy_csec, os.environ["CASDOOR_REDIRECT_URI"]))

# 4. Link defaultApplication on org
org_obj = api(f"/api/get-organization?id={urllib.parse.quote('admin/' + org)}").get("data")
if org_obj and org_obj.get("defaultApplication") != proxy_name:
    org_obj["defaultApplication"] = proxy_name
    api(f"/api/update-organization?id={urllib.parse.quote('admin/' + org)}", org_obj)

# 5. Optional OIDC apps for GitLab, Nextcloud, MediaWiki
if os.environ["GITLAB_URL"]:
    u = os.environ["GITLAB_URL"].rstrip("/")
    cb = f"{u}/users/auth/openid_connect/callback"
    n, cid, csec = upsert_app("app-gitlab", "GitLab", [cb])
    summary.append(("gitlab", n, cid, csec, cb))

if os.environ["NEXTCLOUD_URL"]:
    u = os.environ["NEXTCLOUD_URL"].rstrip("/")
    cb = f"{u}/apps/user_oidc/code"
    n, cid, csec = upsert_app("app-nextcloud", "Nextcloud", [cb])
    summary.append(("nextcloud", n, cid, csec, cb))

if os.environ["MEDIAWIKI_URL"]:
    u = os.environ["MEDIAWIKI_URL"].rstrip("/")
    cb = f"{u}/Special:PluggableAuthLogin"
    cb_index = f"{u}/index.php?title=Special:PluggableAuthLogin"
    n, cid, csec = upsert_app("app-mediawiki", "MediaWiki", [cb, cb_index])
    summary.append(("mediawiki", n, cid, csec, cb_index))

if os.environ["AGENTFORGE_URL"]:
    u = os.environ["AGENTFORGE_URL"].rstrip("/")
    cb = f"{u}/auth/callback"
    n, cid, csec = upsert_app("app-agentforge", "AgentForge", [cb])
    summary.append(("agentforge", n, cid, csec, cb))
    envf = Path(os.environ.get("COMPOSE_DIR", "")) / ".env.agentforge"
    if envf.is_file():
        import re
        txt = envf.read_text()
        for k, v in (("OIDC_CLIENT_ID", cid), ("OIDC_CLIENT_SECRET", csec)):
            line = f"{k}={v}"
            txt = re.sub(rf"(?m)^{k}=.*$", line, txt) if re.search(rf"(?m)^{k}=", txt) else txt + f"\n{line}\n"
        envf.write_text(txt)
        print(f"updated {envf} (recreate the agentforge service to apply)")

# 6. Optional SAML app for Overleaf CE+ & export cert
if os.environ["OVERLEAF_URL"]:
    u = os.environ["OVERLEAF_URL"].rstrip("/")
    acs = f"{u}/saml/login/callback"
    slo = f"{u}/saml/logout/callback"
    meta = f"{u}/saml/meta"
    metadata = f"{u}/saml/metadata"
    n, cid, csec = upsert_app(
        "app-overleaf-saml",
        "Overleaf CE+ (SAML)",
        [acs, meta, metadata],
        extra={
            "samlReplyUrl": acs,
            "samlSingleLogoutUrl": slo,
            "enableSamlC14n10": True,
            "enableSamlAssertionSignature": True,
            "useEmailAsSamlNameId": True,
        },
    )
    cert_out = Path(os.environ["OVERLEAF_CERT_OUT"])
    cert_out.parent.mkdir(parents=True, exist_ok=True)
    cert_pem = api("/api/get-cert?id=admin/cert-built-in")["data"]["certificate"]
    cert_out.write_text(cert_pem, encoding="utf-8")
    print(f"Exported SAML IdP cert to {cert_out}")
    summary.append(("overleaf-saml", n, cid, "-", acs))

# 7. Optional single-user Trilium OIDC app + group + permission
trilium_url = os.environ["TRILIUM_URL"].rstrip("/")
trilium_user = os.environ["TRILIUM_USER"].strip()
trilium_group = os.environ["TRILIUM_GROUP"].strip()
if trilium_url or trilium_user:
    if not trilium_url:
        raise RuntimeError("--trilium-url is required when -u/--trilium-user is set")
    group_id = f"{org}/{trilium_group}"
    existing_grp = api(f"/api/get-group?id={urllib.parse.quote(group_id)}").get("data")
    grp_users = [f"{org}/{trilium_user}"] if trilium_user else []
    grp_payload = {
        "owner": org,
        "name": trilium_group,
        "displayName": trilium_group,
        "type": "Physical",
        "parentId": org,
        "isTopGroup": True,
        "isEnabled": True,
        "users": grp_users,
    }
    if existing_grp:
        existing_grp.update(grp_payload)
        api(f"/api/update-group?id={urllib.parse.quote(group_id)}", existing_grp)
        print(f"Updated group: {group_id}")
    else:
        api("/api/add-group", grp_payload)
        print(f"Created group: {group_id}")

    if trilium_user:
        user_id = f"{org}/{trilium_user}"
        user_obj = api(f"/api/get-user?id={urllib.parse.quote(user_id)}").get("data")
        if user_obj:
            groups = list(user_obj.get("groups") or [])
            if group_id not in groups:
                groups.append(group_id)
                user_obj["groups"] = groups
                api(f"/api/update-user?id={urllib.parse.quote(user_id)}", user_obj)
                print(f"Added {user_id} to group {group_id}")
        else:
            print(f"Note: user {user_id} not found yet; add {group_id} after user signup/creation.")

    cb = f"{trilium_url}/callback"
    n, cid, csec = upsert_app(
        "app-trilium",
        "TriliumNext",
        [cb],
        extra={"enableSignUp": False, "disableSelfSignup": True},
    )
    summary.append(("trilium", n, cid, csec, cb))

    perm_name = "allow-trilium-owner"
    perm_id = f"{org}/{perm_name}"
    existing_perm = api(f"/api/get-permission?id={urllib.parse.quote(perm_id)}").get("data")
    perm_payload = {
        "owner": org,
        "name": perm_name,
        "displayName": "Allow Trilium Owner",
        "description": f"Restrict {n} to {group_id}",
        "users": [],
        "groups": [group_id],
        "roles": [],
        "domains": [],
        "model": "built-in/user-model-built-in",
        "resourceType": "Application",
        "resources": [n],
        "actions": ["Read", "Write", "Admin"],
        "effect": "Allow",
        "isEnabled": True,
        "state": "Approved",
    }
    if existing_perm:
        existing_perm.update(perm_payload)
        api(f"/api/update-permission?id={urllib.parse.quote(perm_id)}", existing_perm)
        print(f"Updated permission: {perm_id}")
    else:
        api("/api/add-permission", perm_payload)
        print(f"Created permission: {perm_id}")

print("\nSelf-service portal URLs:")
print(f"  Portal root : {portal_url}/")
print(f"  Sign in     : {portal_url}/login/{org}")
print(f"  Sign up     : {portal_url}/signup/{org}")
print(f"  Account     : {portal_url}/account")

print("\nConfigured applications:")
for svc, n, cid, csec, cb in summary:
    print(f"  {svc:<14} app={n}  clientId={cid}  clientSecret={csec}  callback={cb}")
if os.environ["OVERLEAF_URL"]:
    print(f"\nOverleaf SAML entrypoint: {pub_url}/api/saml/redirect/admin/app-overleaf-saml")
if trilium_url:
    t_cid, t_csec = next((cid, csec) for svc, _, cid, csec, _ in summary if svc == "trilium")
    print("\nTriliumNext OIDC env:")
    print(f"  TRILIUM_OAUTH_BASE_URL={trilium_url}")
    print(f"  TRILIUM_OAUTH_ISSUER_BASE_URL={pub_url}")
    print("  TRILIUM_OAUTH_ISSUER_NAME=Casdoor")
    print(f"  TRILIUM_OAUTH_CLIENT_ID={t_cid}")
    print(f"  TRILIUM_OAUTH_CLIENT_SECRET={t_csec}")
PY
