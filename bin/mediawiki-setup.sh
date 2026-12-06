#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
COMPOSE_DIR="$REPO_ROOT/compose"
ENV_FILE="$COMPOSE_DIR/.env.mediawiki"

read_env_val() {
  local file="$1" key="$2"
  [[ -f "$file" ]] || return 0
  awk -F= -v k="$key" '$1 == k {sub(/^[^=]*=/, ""); print; exit}' "$file"
}

CONTAINER="${MW_CONTAINER:-wiki}"
WIKI_NAME="${MW_NAME:-OM Wiki}"
SERVER_URL="${MW_SERVER:-http://localhost:8002}"
ADMIN_USER="${MW_ADMIN_USER:-admin}"
ADMIN_PASS="${MW_ADMIN_PASS:-local-admin-password}"
PRESET="${MW_PRESET:-login-edit}"
OIDC_ISSUER="${MW_OIDC_ISSUER:-}"
OIDC_CLIENT_ID="${MW_OIDC_CLIENT_ID:-}"
OIDC_CLIENT_SECRET="${MW_OIDC_CLIENT_SECRET:-}"
OIDC_LABEL="${MW_OIDC_LABEL:-Login with Casdoor}"
OUT_FILE="${MW_OUT:-$REPO_ROOT/conf/wiki/LocalSettings.php}"
FORCE_INSTALL=false

usage() {
  cat <<EOF
Usage: $(basename "$0") [options]
Initialize MediaWiki, enable PluggableAuth + OpenIDConnect, apply an access
preset, extract LocalSettings.php to conf/wiki/LocalSettings.php, and restart.

Options:
  --server URL            Public MediaWiki URL (default: $SERVER_URL)
  --wiki-name NAME        Site name (default: $WIKI_NAME)
  --admin-user USER       Initial admin username (default: $ADMIN_USER)
  --admin-pass PASS       Initial admin password (default: $ADMIN_PASS)
  --preset MODE           Access preset: login-edit | anon-edit | private (default: $PRESET)
  --oidc-issuer URL       OIDC issuer URL (e.g. http://192.168.123.142:8001)
  --oidc-client-id ID     OIDC client ID
  --oidc-client-secret S  OIDC client secret
  --oidc-label LABEL      Login button label (default: $OIDC_LABEL)
  --container NAME        MediaWiki container name (default: $CONTAINER)
  --out PATH              LocalSettings.php output path (default: $OUT_FILE)
  --force                 Re-run MediaWiki installer even if LocalSettings.php exists
  -h, --help              Show this help
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --server) SERVER_URL="$2"; shift 2 ;;
    --wiki-name) WIKI_NAME="$2"; shift 2 ;;
    --admin-user) ADMIN_USER="$2"; shift 2 ;;
    --admin-pass) ADMIN_PASS="$2"; shift 2 ;;
    --preset) PRESET="$2"; shift 2 ;;
    --oidc-issuer) OIDC_ISSUER="$2"; shift 2 ;;
    --oidc-client-id) OIDC_CLIENT_ID="$2"; shift 2 ;;
    --oidc-client-secret) OIDC_CLIENT_SECRET="$2"; shift 2 ;;
    --oidc-label) OIDC_LABEL="$2"; shift 2 ;;
    --container) CONTAINER="$2"; shift 2 ;;
    --out) OUT_FILE="$2"; shift 2 ;;
    --force) FORCE_INSTALL=true; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 1 ;;
  esac
done

case "$PRESET" in
  login-edit|anon-edit|private) ;;
  *) echo "Error: --preset must be login-edit, anon-edit, or private (got '$PRESET')." >&2; exit 1 ;;
esac

SERVER_URL="${SERVER_URL%/}"
DB_NAME="$(read_env_val "$ENV_FILE" MARIADB_DATABASE)"
DB_USER="$(read_env_val "$ENV_FILE" MARIADB_USER)"
DB_PASS="$(read_env_val "$ENV_FILE" MARIADB_PASSWORD)"
DB_NAME="${DB_NAME:-wiki}"
DB_USER="${DB_USER:-wiki}"
if [[ -z "$DB_PASS" ]]; then
  echo "Error: MARIADB_PASSWORD not found in $ENV_FILE" >&2
  exit 1
fi

mkdir -p "$(dirname "$OUT_FILE")"

# 1. Run MediaWiki installer inside container if LocalSettings.php is not yet present
if [[ "$FORCE_INSTALL" == "true" ]] || ! docker exec "$CONTAINER" test -f /var/www/mediawiki/LocalSettings.php; then
  echo "Running MediaWiki installer in container '$CONTAINER'..."
  docker exec "$CONTAINER" sh -c '
    set -e
    cd /var/www/mediawiki
    rm -f LocalSettings.php
    if [ -f maintenance/run.php ]; then
      php maintenance/run.php install \
        --dbname="$1" --dbuser="$2" --dbpass="$3" --dbserver=wiki_db \
        --lang=en --pass="$4" --scriptpath="" --server="$5" "$6" "$7"
    else
      php maintenance/install.php \
        --dbname="$1" --dbuser="$2" --dbpass="$3" --dbserver=wiki_db \
        --lang=en --pass="$4" --scriptpath="" --server="$5" "$6" "$7"
    fi
  ' _ "$DB_NAME" "$DB_USER" "$DB_PASS" "$ADMIN_PASS" "$SERVER_URL" "$WIKI_NAME" "$ADMIN_USER"
fi

# 2. Extract generated LocalSettings.php to host
if [[ ! -f "$OUT_FILE" ]] || [[ "$FORCE_INSTALL" == "true" ]]; then
  docker cp "$CONTAINER:/var/www/mediawiki/LocalSettings.php" "$OUT_FILE"
  echo "Extracted LocalSettings.php -> $OUT_FILE"
fi

# 3. Update managed configuration block (presets + OIDC + SMTP)
export OUT_FILE SERVER_URL PRESET OIDC_ISSUER OIDC_CLIENT_ID OIDC_CLIENT_SECRET OIDC_LABEL
python3 - <<'PY'
import os
import re
from pathlib import Path

out_path = Path(os.environ["OUT_FILE"])
text = out_path.read_text(encoding="utf-8")

start_marker = "# >>> om-ct-setup >>>"
end_marker = "# <<< om-ct-setup <<<"
text = re.sub(
    rf"\n?{re.escape(start_marker)}.*?{re.escape(end_marker)}\n?",
    "\n",
    text,
    flags=re.DOTALL,
)

server_url = os.environ["SERVER_URL"]
preset = os.environ["PRESET"]
issuer = os.environ["OIDC_ISSUER"].rstrip("/")
cid = os.environ["OIDC_CLIENT_ID"]
csec = os.environ["OIDC_CLIENT_SECRET"]
label = os.environ["OIDC_LABEL"]

if preset == "anon-edit":
    perm_block = """
// Preset: anon-edit
$wgGroupPermissions['*']['read'] = true;
$wgGroupPermissions['*']['edit'] = true;
"""
elif preset == "private":
    perm_block = """
// Preset: private (only Main Page + login endpoints are public)
$wgGroupPermissions['*']['read'] = false;
$wgGroupPermissions['*']['edit'] = false;
$wgGroupPermissions['*']['createaccount'] = false;
$wgGroupPermissions['*']['autocreateaccount'] = true;
$wgGroupPermissions['user']['read'] = true;
$wgGroupPermissions['user']['edit'] = true;
$wgWhitelistRead = [
    'Main Page',
    'Special:UserLogin',
    'Special:PluggableAuthLogin',
];
"""
else:
    perm_block = """
// Preset: login-edit
$wgGroupPermissions['*']['read'] = true;
$wgGroupPermissions['*']['edit'] = false;
$wgGroupPermissions['*']['createaccount'] = false;
$wgGroupPermissions['*']['autocreateaccount'] = true;
$wgGroupPermissions['user']['edit'] = true;
"""

oidc_block = ""
if issuer and cid and csec:
    oidc_block = f"""
// OIDC via PluggableAuth + OpenIDConnect
if ( is_dir( "$IP/extensions/PluggableAuth" ) && is_dir( "$IP/extensions/OpenIDConnect" ) ) {{
    wfLoadExtension( 'PluggableAuth' );
    wfLoadExtension( 'OpenIDConnect' );
    $wgPluggableAuth_EnableAutoLogin = false;
    $wgPluggableAuth_EnableLocalLogin = true;
    $wgPluggableAuth_Config['{label}'] = [
        'plugin' => 'OpenIDConnect',
        'data' => [
            'providerURL' => '{issuer}',
            'clientID' => '{cid}',
            'clientsecret' => '{csec}',
            'scope' => [ 'openid', 'profile', 'email' ],
        ],
    ];
}}
"""

smtp_block = """
// SMTP seeded from compose/.env.mediawiki (MW_SMTP_*)
if ( getenv( 'MW_SMTP_HOST' ) ) {
    $wgSMTP = [
        'host' => getenv( 'MW_SMTP_HOST' ),
        'IDHost' => parse_url( $wgServer, PHP_URL_HOST ) ?: 'localhost',
        'port' => (int)( getenv( 'MW_SMTP_PORT' ) ?: 587 ),
        'auth' => (bool)getenv( 'MW_SMTP_USER' ),
        'username' => getenv( 'MW_SMTP_USER' ) ?: '',
        'password' => getenv( 'MW_SMTP_PASSWORD' ) ?: '',
    ];
    if ( getenv( 'MW_SMTP_FROM' ) ) {
        $wgPasswordSender = getenv( 'MW_SMTP_FROM' );
        $wgEmergencyContact = getenv( 'MW_SMTP_FROM' );
    }
}
"""

managed = f"""
{start_marker}
$wgServer = '{server_url}';
{perm_block.strip()}
{oidc_block.strip()}
{smtp_block.strip()}
{end_marker}
"""

out_path.write_text(text.rstrip() + "\n" + managed, encoding="utf-8")
print(f"Updated {out_path} (preset={preset}, oidc={'enabled' if oidc_block else 'skipped'})")
PY

# 4. Copy updated LocalSettings.php into container, run DB update for extensions, and restart
docker cp "$OUT_FILE" "$CONTAINER:/var/www/mediawiki/LocalSettings.php"
docker exec "$CONTAINER" sh -c '
  cd /var/www/mediawiki
  if [ -f maintenance/run.php ]; then
    php maintenance/run.php update --quick
  else
    php maintenance/update.php --quick
  fi
'
(cd "$COMPOSE_DIR" && docker compose restart "$CONTAINER")
echo "MediaWiki setup complete and container '$CONTAINER' restarted."
