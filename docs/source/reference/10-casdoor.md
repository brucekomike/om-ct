# Casdoor

Casdoor + `oauth2-proxy` is the default authentication stack in `compose/templates/zz-compose.yaml`. `gen-env.sh` generates `casdoor.yaml` and `.env.casdoor` (backed by PostgreSQL; local default `http://casdoor.localhost:8000`, initial `built-in/admin` password `local-admin-password`).

## Batch Setup (`bin/casdoor-setup.sh`)

Run `bin/casdoor-setup.sh` to create/update a non-built-in organization (`--org`, default `om-users`), configure the user self-service portal (`portal.$MURL` via `casdoor-portal.conf`), and register OIDC/SAML clients:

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

- **OAuth2 Proxy**: protects `rustpad` and `dev-ct` (`OAUTH2_PROXY_OIDC_GROUPS_CLAIM=groups`).
- **Overleaf SAML**: creates `app-overleaf-saml` with `enableSamlC14n10: true`, `useEmailAsSamlNameId: true`, and exports `cert-built-in` to `conf/overleaf/certs/idp_cert.pem`.
- **Trilium (single-user)**: `--trilium-url` + `-u <user>` creates `app-trilium` (self-signup disabled), group `trilium-owner`, and Casbin `Application` permission `allow-trilium-owner` so only that user's group can sign in.
