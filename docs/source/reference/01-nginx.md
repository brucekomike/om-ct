# nginx
nginx 有两个变体：vanila 版和与 certbot 集成的版本。

## Dynamic upstream resolution

All FRP site templates use Docker's embedded DNS (`resolver 127.0.0.11 valid=30s;`,
set once at http level via `00-resolver.conf`) together with variable
`proxy_pass`/`fastcgi_pass` (`set $app_upstream http://app:port;`). Nginx then
resolves the container name at request time instead of config-load time: a
backend being stopped, restarting, or not yet started never makes nginx fail to
start or reload — the site returns 502 until the container is back. Static
`proxy_pass` without variables breaks this (see the historical
`host not found in upstream "casdoor"` crash).

When adding a new app vhost, follow the pattern in `zz-casdoor.yaml` /
`nginx-templates-frp/casdoor.conf`. The templates keep the leading backslash
(`\$var`) because `copy.sh` renders them through `eval`.

## certbot variant (`nginx-certbot.yaml`)

- Certificates live in the `nginx_secrets` volume under
  `/etc/letsencrypt/live/<cert-name>/`; every vhost points at the same
  fullchain (one multi-SAN cert for all domains).
- `STAGING=0` in `.env.nginx` is required for public service. A staging-CA
  certificate looks valid to `openssl` but is rejected by browsers and by
  in-container clients (oauth2-proxy OIDC discovery `unknown authority`).
  To switch an already-issued staging cert, set `STAGING=0`, delete the
  cert (`certbot delete --cert-name <name>` or clear its files in the
  volume), and recreate the container so it re-issues in production.
- ACME HTTP-01/TLS-ALPN works through the FRP `https` tunnel; no host port 443
  mapping is needed.

## PHP-FPM sites and shared volumes

`wiki-fpm.conf` and `cloud.conf` build `SCRIPT_FILENAME` from paths inside the
PHP container. The certbot nginx service must also mount the app volumes
(`mediawiki_full:/var/www/mediawiki`, `cloud_full:/var/www/nextcloud`) so
Nextcloud's `try_files $fastcgi_script_name =404` sees the files; without the
mount every PHP request 404s while the containers look healthy.

## Pitfall: `extra_hosts`

Do not leave `extra_hosts: overleaf:host-gateway` (or similar) on the nginx
service when the app runs as a compose service. The entry shadows Docker DNS,
so requests loop back to the host's port 80 — typically producing an endless
HTTP→HTTPS `301` to the same URL that persists even after the app container is
stopped.
