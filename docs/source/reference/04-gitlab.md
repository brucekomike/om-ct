# GitLab Omnibus

Compose runs the official GitLab CE Omnibus image behind the shared Nginx reverse proxy. Nginx terminates HTTPS and forwards requests over the `front_tier` Docker network to `http://gitlab:80`; GitLab's `external_url` remains HTTPS so generated links and clone URLs use the public URL.

## Setup

1. Set `GITLABURL` in the selected SSL or FRP Nginx `.env` file (default: `gitlab.$MURL`).
2. Add `gitlab.conf` to `nginx_config_list`, then regenerate the Nginx site files.
3. Run `gen-env.sh` from `compose/`, then start the stack with `docker compose up -d`.

GitLab data is stored under the `GITLAB_HOME` path in `.env.gitlab` (default `/opt/gitlab`, also synced into `compose/.env` by `gen-env.sh`). The Nginx and GitLab services communicate over `front_tier`; GitLab trusts Docker's private `172.16.0.0/12` address range for forwarded client IPs, and sets `large_client_header_buffers 8 32k;` in Omnibus Nginx for large OIDC cookies.

## Features

- **SMTP**: Seeded from `compose/.env` (`SMTP_*`) into `.env.gitlab` (`GITLAB_SMTP_*`).
- **OIDC (Casdoor)**: Enable via `GITLAB_OMNIAUTH_ENABLED=true` and `GITLAB_OIDC_*` in `.env.gitlab`. For plain-HTTP LAN testing, set `discovery: false` and `scheme: "http"` with full endpoint URLs (including `jwks_uri`).
- **GitLab Pages**: Configured via `GITLAB_PAGES_URL` (default `pages.$MURL`), `gitlab_pages['namespace_in_path'] = true`, `pages_nginx['listen_port'] = 8091`, and `gitlab-pages.conf`. Because the container serves plain HTTP (`nginx['listen_https'] = false`), also set `gitlab_pages['gitlab_server'] = 'http://127.0.0.1'` and `gitlab_pages['internal_gitlab_server'] = 'http://127.0.0.1'`; otherwise the pages daemon dials `https://<gitlab-url>:443` inside the container, gets connection-refused, and every request returns 502. The apex `pages.$MURL` returning 404 is healthy behaviour — artifacts serve under `<name>.pages.$MURL`.

## Granting Admin to an OIDC User

After the user signs in via Casdoor once, promote them via Admin Area or Rails runner:

```bash
docker exec gitlab gitlab-rails runner "u = User.find_by_username('<username>'); u.admin = true; u.save!"
```
