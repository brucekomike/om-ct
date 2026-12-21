#!/bin/bash
# process env file
# usage: $0 <env file>
function generate_token() {
  # Generate a random string of 32 alphanumeric characters
  head /dev/urandom | tr -dc A-Za-z0-9_.- | head -c 32
}
function gen_env(){
  source_conf="$1"
  processed_name="${2:-${1%.template}}"
  if [[ -f $processed_name ]];then
    echo "$processed_name exists"
  else
    env_contents=$(cat $source_conf)
    eval "echo \"$env_contents\"" | tee $processed_name > /dev/null
    echo "$processed_name file generated"
  fi
}
function gen_yaml(){
  source_conf="$1"
  processed_name="$2"
  if [[ -f $processed_name ]];then
    echo "$processed_name exists"
  else
    env_contents=$(cat $source_conf)
    eval "echo \"$env_contents\"" | tee $processed_name > /dev/null
    echo "$processed_name file generated"
  fi
}
# Seed central SMTP defaults into compose/.env if missing, then load them
seed_env_default() {
  local key="$1" val="$2"
  if ! grep -q "^${key}=" .env; then
    echo "${key}=${val}" >> .env
  fi
}

first_run=false
if [[ ! -f .env ]]; then
  touch .env
  first_run=true
fi

seed_env_default "SMTP_ENABLE" "false"
seed_env_default "SMTP_HOST" ""
seed_env_default "SMTP_PORT" "587"
seed_env_default "SMTP_SECURE" ""
seed_env_default "SMTP_AUTHTYPE" "LOGIN"
seed_env_default "SMTP_USER" ""
seed_env_default "SMTP_PASSWORD" ""
seed_env_default "SMTP_FROM" ""
seed_env_default "MAIL_FROM_ADDRESS" ""
seed_env_default "SMTP_DOMAIN" ""

if [[ "$first_run" == true ]]; then
  echo "No .env file found. Created .env with SMTP defaults."
  echo "Please edit .env and re-run $0."
  exit 1
fi

source ../conf/nginx-templates-ssl/.env
BACKSLASHURL="${BACKSLASHURL:-backslash.$MURL}"
AGENTFORGEURL="${AGENTFORGEURL:-agentforge.$MURL}"
OVERLEAFURL="${OVERLEAFURL:-overleaf.$MURL}"
GITLAB_PAGES_URL="${GITLAB_PAGES_URL:-pages.$MURL}"
GITLAB_PAGES_NAMESPACE_IN_PATH="${GITLAB_PAGES_NAMESPACE_IN_PATH:-true}"

set -a
source .env
set +a

# Derive MAIL_FROM_ADDRESS and SMTP_DOMAIN from SMTP_FROM (e.g. user@domain) if left empty
if [[ "$SMTP_FROM" == *@* ]]; then
  MAIL_FROM_ADDRESS="${MAIL_FROM_ADDRESS:-${SMTP_FROM%%@*}}"
  SMTP_DOMAIN="${SMTP_DOMAIN:-${SMTP_FROM#*@}}"
fi

# Derive GitLab / Overleaf SMTP auth/TLS settings from central SMTP_* if not explicitly set
GITLAB_SMTP_AUTHENTICATION="${GITLAB_SMTP_AUTHENTICATION:-$(printf '%s' "${SMTP_AUTHTYPE:-login}" | tr '[:upper:]' '[:lower:]')}"
if [[ "$(printf '%s' "${SMTP_SECURE:-}" | tr '[:upper:]' '[:lower:]')" == "ssl" ]]; then
  GITLAB_SMTP_TLS="${GITLAB_SMTP_TLS:-true}"
  GITLAB_SMTP_ENABLE_STARTTLS_AUTO="${GITLAB_SMTP_ENABLE_STARTTLS_AUTO:-false}"
  OVERLEAF_EMAIL_SMTP_SECURE="${OVERLEAF_EMAIL_SMTP_SECURE:-true}"
else
  GITLAB_SMTP_TLS="${GITLAB_SMTP_TLS:-false}"
  GITLAB_SMTP_ENABLE_STARTTLS_AUTO="${GITLAB_SMTP_ENABLE_STARTTLS_AUTO:-true}"
  OVERLEAF_EMAIL_SMTP_SECURE="${OVERLEAF_EMAIL_SMTP_SECURE:-false}"
fi

for i in templates/.*.template;do
  gen_env "$i" "$(basename "$i" .template)"
done
source .env.gitlab
if ! grep -q '^GITLAB_HOME=' .env; then
  echo "GITLAB_HOME=$GITLAB_HOME" >> .env
  echo ".env updated with GITLAB_HOME"
fi

gen_yaml templates/zz-compose.yaml compose.yaml
gen_yaml templates/zz-mediawiki.yaml mediawiki.yaml
gen_yaml templates/zz-mediawiki-fpm.yaml mediawiki-fpm.yaml
gen_yaml templates/zz-nginx.yaml nginx.yaml
gen_yaml templates/zz-nginx-certbot.yaml nginx-certbot.yaml
gen_yaml templates/zz-gitlab.yaml gitlab.yaml
gen_yaml templates/zz-nextcloud.yaml nextcloud.yaml
gen_yaml templates/zz-keycloak.yaml keycloak.yaml
gen_yaml templates/zz-casdoor.yaml casdoor.yaml
gen_yaml templates/zz-oauth2-proxy.yaml oauth2-proxy.yaml
gen_yaml templates/zz-rustpad.yaml rustpad.yaml
gen_yaml templates/zz-backslash.yaml backslash.yaml
gen_yaml templates/zz-openldap.yaml openldap.yaml
gen_yaml templates/zz-weblate.yaml weblate.yaml
gen_yaml templates/zz-openlist.yaml openlist.yaml
gen_yaml templates/zz-frp-client.yaml frp-client.yaml
gen_yaml templates/zz-frp-server.yaml frp-server.yaml
# standalone variants (dev/test)
gen_yaml templates/za-nextcloud.yaml za-nextcloud.yaml
gen_yaml templates/zb-keycloak.yaml zb-keycloak.yaml
gen_yaml templates/zz-trilium.yaml trilium.yaml
gen_yaml templates/zz-dev-ct.yaml dev-ct.yaml
gen_yaml templates/zz-agentforge.yaml agentforge.yaml
gen_yaml templates/zz-overleaf.yaml overleaf.yaml

echo "==== ATTENTION attention ATTENTION===="
echo ""
echo ".env.openldap needs manual adjustments"
echo ""
echo "==== ATTENTION attention ATTENTION===="
