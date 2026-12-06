# OAuth2 Proxy

`gen-env.sh` generates `oauth2-proxy.yaml` and `.env.oauth2-proxy`. Local defaults use Casdoor as the OIDC provider at `http://casdoor.localhost:8000` and the callback at `http://oauth2.localhost:4180/oauth2/callback`. OAuth2 Proxy serves RustPad as its upstream, while the nginx site can also use its auth-request endpoint.

## Setup

1. Start Casdoor and visit `http://casdoor.localhost:8000` to sign in as `built-in/admin`. The default local password is `local-admin-password`.
2. Create a Casdoor OIDC application with:
   - Client ID: `rustpad-local`
   - Client secret: `local-only-client-secret`
   - Redirect URL(s): `http://oauth2.localhost:4180/oauth2/callback` (or the nginx-proxied callback URL, e.g. `https://<host>/oauth2/callback`)
   - Certificate: `cert-built-in` (or another valid JWT signing certificate; leaving `cert` empty causes OIDC login to fail with `Unauthorized operation`)
   - Grant types: `authorization_code`, `refresh_token`
3. Ensure the signing-in Casdoor user has a verified email (`emailVerified: true`). Otherwise OAuth2 Proxy rejects `/oauth2/callback` with `403` (`email in id_token (...) isn't verified`) unless `OAUTH2_PROXY_INSECURE_OIDC_ALLOW_UNVERIFIED_EMAIL=true` is set in `.env.oauth2-proxy`.
4. Start RustPad, Casdoor, and OAuth2 Proxy with Compose, then visit `http://oauth2.localhost:4180`.

For a public deployment, replace the localhost hostnames, local client secret and admin password; use the public HTTPS URLs and enable secure cookies.

## Nginx `auth_request` & buffer sizing

When placing services (such as `rustpad` and `dev-ct`) behind nginx `auth_request /oauth2/auth`:

- **Shared cookie session**: Set `OAUTH2_PROXY_COOKIE_DOMAINS` (e.g. `.$MURL` or the shared host/IP) and `OAUTH2_PROXY_WHITELIST_DOMAINS` (e.g. `.$MURL` or `host:*`) so the `_oauth2_proxy` session cookie and `X-Auth-Request-Redirect` work across all protected services.
- **Large header / proxy buffers**: Casdoor's OIDC token response (~8–9 KB) causes OAuth2 Proxy's cookie session store to split `_oauth2_proxy` across multiple `Set-Cookie` headers. Without larger buffers, nginx returns `502 Bad Gateway` (`upstream sent too big header`) on `/oauth2/callback`. Add to the protected `server` block (already included in the `rustpad.conf` and `oauth2-proxy.conf` templates):

  ```nginx
  large_client_header_buffers 4 32k;
  proxy_buffer_size 16k;
  proxy_buffers 4 32k;
  proxy_busy_buffers_size 64k;
  ```

## Local Docker testing

The standard service templates default to localhost URLs. From the repository root, create the nginx environment file if it does not exist, then generate the Compose service files:

```sh
cp conf/nginx-templates-ssl/.env.template conf/nginx-templates-ssl/.env
cd compose
./gen-env.sh
```

Test RustPad directly, without the authentication services:

```sh
docker compose up -d rustpad
```

Open `http://localhost:3030`.

Test Casdoor by itself (plus its database):

```sh
docker compose up -d casdoor_db casdoor
```

Open `http://casdoor.localhost:8000`. Its OIDC discovery document is at `http://casdoor.localhost:8000/.well-known/openid-configuration`.

After creating the OIDC application described above, test the complete login path:

```sh
docker compose up -d casdoor_db casdoor rustpad oauth2-proxy
```

Visit `http://oauth2.localhost:4180`; after Casdoor sign-in, OAuth2 Proxy should return you to RustPad. The published service ports are bound to `127.0.0.1`. To stop the services, run `docker compose stop casdoor_db casdoor rustpad oauth2-proxy`.
