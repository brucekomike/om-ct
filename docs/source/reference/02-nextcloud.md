# nextcloud
## 安装应用
需要先临时启动 `za-nextcloud.yaml`，再通过 shell 安装应用：

```shell
docker compose -f za-nextcloud.yaml up
```
```shell
docker compose -f za-nextcloud.yaml exec -u www-data cloud bash
```
```shell
php occ config:system:set proxy --value "http://127.0.0.1:7890"
```
```shell
php occ app:install <package name>
```

期间可以顺手给 nextcloud 配置 proxy。

Alternatively (and as deployed on lif-base), set `HTTP_PROXY`/`HTTPS_PROXY`
plus `NO_PROXY=localhost,127.0.0.1,cloud_db,.$MURL` in `compose/.env.nextcloud`
so the container itself proxies outbound downloads; the app store works from a
plain `docker exec cloud ...` shell. The container has no sudo — run `occ` as
root (`docker exec cloud su - www-data -s /bin/bash -c "cd /var/www/nextcloud && php occ …"`
or just `docker exec cloud php /var/www/nextcloud/occ …`).

## Recommended applications

```shell
nci="docker exec cloud php /var/www/nextcloud/occ app:install "
$nci calendar
$nci tasks
$nci appointments
$nci collectives
$nci contacts
$nci registration
$nci groupfolders
$nci deck
$nci spreed          # Talk
$nci forms
$nci announcementcenter
$nci notes
$nci analytics
$nci money
$nci cospend
$nci external
$nci secrets
$nci terms_of_service
$nci user_oidc       # SSO with Casdoor — see below
```

`user_oidc` is **not** built into Nextcloud; it is a separate app
(https://github.com/nextcloud/user_oidc, published by Nextcloud GmbH). If
`occ app:install user_oidc` reports "not found on the appstore" even with a
working proxy, install the official built release manually — the GitHub
*source* archive lacks the compiled JS and must not be used:

```shell
# host (via workstation proxy if lif-base cannot reach GitHub release assets):
# https://github.com/nextcloud-releases/user_oidc/releases/download/v8.13.0/user_oidc-v8.13.0.tar.gz
docker cp user_oidc-v8.13.0.tar.gz cloud:/tmp/
docker exec cloud sh -c "cd /tmp && tar xzf user_oidc-v8.13.0.tar.gz \
  && rm -rf /var/www/nextcloud/apps/user_oidc \
  && mv user_oidc /var/www/nextcloud/apps/user_oidc"
docker exec cloud su - www-data -s /bin/bash -c \
  "cd /var/www/nextcloud && php occ app:enable user_oidc"
```

## Automated OIDC (Casdoor) setup

Prerequisites, in order:

1. **Casdoor app registered** — `bin/casdoor-setup.sh` creates `app-nextcloud`
   with redirect `https://cloud.$MURL/apps/user_oidc/code` and prints the
   client id/secret.
2. **Nextcloud installed** — `occ maintenance:install` (fresh volumes need this
   once; the compose file only ships code + db).
3. **HTTPS identity** — the reverse proxy terminates TLS, so set:

```shell
occ config:system:set overwriteprotocol --value=https
occ config:system:set overwrite.cli.url --value=https://cloud.$MURL
occ config:system:set trusted_domains 1 --value=cloud.$MURL
```

Without `trusted_domains` every app route (including `user_oidc`) answers
"Access through untrusted domain", which looks like a broken SSO but is not.

4. **Provider registration:**

```shell
occ user_oidc:provider casdoor \
  -c <clientId from casdoor-setup.sh> \
  -s <clientSecret from casdoor-setup.sh> \
  -d https://casdoor.$MURL/.well-known/openid-configuration \
  -o 'openid email profile' --unique-uid 0 --check-bearer 1
```

5. **Verify:** `curl -I https://cloud.$MURL/index.php/apps/user_oidc/login/1`
   must return `303` with a `Location` pointing at
   `https://casdoor.$MURL/login/oauth/authorize?...client_id=<clientId>...`.
   (On Nextcloud < 34 the login-page button is registered by
   `OC_App::registerLogIn` in the app's `boot()`; with user_oidc 8.x on
   Nextcloud 32 the button may not render even though the flow works — the
   direct route above is the canonical entry point in that case. Newer
   user_oidc releases target the `IAlternativeLoginProvider` API on NC ≥ 34.)

Provisioning note: first OIDC sign-in creates the Nextcloud user from the
token claims (`sub`/`email`/`name`, scope `openid email profile`); account
lifecycle is gated by Casdoor invitations — see
[10-casdoor](10-casdoor.md#invite-only-registration-default-on-lif-base).
