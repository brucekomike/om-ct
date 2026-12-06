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
source ../conf/nginx-templates-ssl/.env
BACKSLASHURL="${BACKSLASHURL:-backslash.$MURL}"
GITLAB_PAGES_URL="${GITLAB_PAGES_URL:-pages.$MURL}"
GITLAB_PAGES_NAMESPACE_IN_PATH="${GITLAB_PAGES_NAMESPACE_IN_PATH:-true}"
for i in templates/.*.template;do
  gen_env "$i" "$(basename "$i" .template)"
done
source .env.gitlab
if [[ ! -f .env ]] || ! grep -q '^GITLAB_HOME=' .env; then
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

echo "==== ATTENTION attention ATTENTION===="
echo ""
echo ".env.openldap needs manual adjustments"
echo ""
echo "==== ATTENTION attention ATTENTION===="
