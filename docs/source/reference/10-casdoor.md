# Casdoor

Casdoor + `oauth2-proxy` is the default authentication stack in `compose/templates/zz-compose.yaml`. `gen-env.sh` generates `casdoor.yaml` and `.env.casdoor` (backed by PostgreSQL; local default `http://casdoor.localhost:8000`, initial `built-in/admin` password `local-admin-password`).

## OIDC issuer and `origin`

Casdoor derives the `issuer` in `/.well-known/openid-configuration` from the
`origin` value in `compose/.env.casdoor` (generated default `http://:8000`).
Set it to the public URL — `origin=https://casdoor.$MURL` — and recreate the
service before starting oauth2-proxy; otherwise oauth2-proxy aborts with
`oidc: issuer did not match the issuer returned by provider`.

## Invite-only registration (default on lif-base)

User creation requires an invitation code; open self-signup is disabled.
Applied per application via the admin API on `http://127.0.0.1:8000`:

- `disableSelfSignup: true` — leaves only provider sign-in (first SSO login)
  and admin-handed invitation codes (see `IsSelfSignupEnabled` upstream:
  `EnableSignUp && !DisableSelfSignup`).
- `signupItems`: append `{"name": "Invitation code", "visible": true,
  "required": true, "rule": "None", ...}`.
- Invitation objects are looked up by **owner = organization name** (e.g.
  `om-users`), not `admin`; the wildcard `application` value is the literal
  **`All`** (not `ALL`). `code` is a regex-anchored pattern and `defaultCode`
  must match it (use the same literal string for a fixed code).

Endpoints: `POST /api/add-invitation`, `PUT /api/update-invitation?id=<org>/<name>`,
`GET /api/get-invitations?owner=<org>`. A signup without a code fails with
"the application does not allow to sign up new account"; a wrong code with
"Invitation code is invalid"; a valid code proceeds to the normal email
verification step.

Invite link format (also shown on the Invitations page): the signup page with
`?invitationCode=<code>` appended, e.g. `https://portal.$MURL/signup/<app>?invitationCode=<code>`
(casdoor builds `%s/signup/%s?invitationCode=%s` in `GetInvitationLink`).

Current default invitation (quota 100, all apps): see lif-base Casdoor →
Invitations → `om-users/default-invite`.

## Batch Setup (`bin/casdoor-setup.sh`)

`bin/casdoor-setup.sh` connects to Casdoor's admin API on `http://127.0.0.1:8000` (so it works before public nginx access is up) and auto-loads domain/site settings from the first `.env` found in:

1. `conf/nginx-templates-frp/.env`
2. `conf/nginx-templates-ssl/.env`
3. `conf/nginx-templates/.env`

It reads `CASDOORURL`, `CASDOOR_PORTAL_URL`, `CASDOOR_ORG`, `OAUTH2URL`, and enabled sites from `nginx_config_list` (or all non-empty `*URL` variables if `nginx_config_list` has no service entries). In an FRP environment with `.env` configured, simply run:

```bash
./bin/casdoor-setup.sh
```

Explicit CLI flags (`--public-url`, `--gitlab-url`, `-u <trilium-user>`, etc.) override the auto-loaded values:

```bash
./bin/casdoor-setup.sh \
  --url http://127.0.0.1:8000 \
  --public-url https://casdoor.example.com \
  --org om-users \
  --portal-url https://portal.example.com \
  --gitlab-url https://gitlab.example.com \
  --nextcloud-url https://cloud.example.com \
  --mediawiki-url https://wiki.example.com \
  --overleaf-url https://overleaf.example.com \
  --trilium-url https://trilium.example.com -u <owner-username>
```

### Per-App Auto-Configuration Status

- **Overleaf SAML**: Fully auto-configured — `casdoor-setup.sh` creates `app-overleaf-saml` (`enableSamlC14n10: true`, `useEmailAsSamlNameId: true`) and exports `cert-built-in` to `conf/overleaf/certs/idp_cert.pem`, matching `compose/.env.overleaf`.
- **OAuth2 Proxy** (`rustpad`, `dev-ct`): `casdoor-setup.sh` reads `OAUTH2_PROXY_CLIENT_ID`, `OAUTH2_PROXY_CLIENT_SECRET`, and `OAUTH2_PROXY_REDIRECT_URL` from `compose/.env.oauth2-proxy` (`OAUTH2_PROXY_OIDC_GROUPS_CLAIM=groups`). For FRP/HTTPS deployments, update `OAUTH2_PROXY_OIDC_ISSUER_URL` and `OAUTH2_PROXY_REDIRECT_URL` in `.env.oauth2-proxy` to `https://...`.
- **GitLab**: Fill `GITLAB_OMNIAUTH_ENABLED=true`, `GITLAB_OIDC_CLIENT_ID`, and `GITLAB_OIDC_CLIENT_SECRET` in `compose/.env.gitlab`, then regenerate `gitlab.yaml` (`cd compose && rm -f gitlab.yaml && ./gen-env.sh`).
- **Trilium (single-user)**: `--trilium-url` + `-u <user>` creates `app-trilium` (self-signup disabled), group `trilium-owner`, and Casbin `Application` permission `allow-trilium-owner`; add the printed `TRILIUM_OAUTH_*` variables to `compose/trilium.yaml`.
- **Nextcloud & MediaWiki**: `casdoor-setup.sh` registers `app-nextcloud` and `app-mediawiki` and prints their credentials; configure Nextcloud via `user_oidc` and MediaWiki via `bin/mediawiki-setup.sh`.
