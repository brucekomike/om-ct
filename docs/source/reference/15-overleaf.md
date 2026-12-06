# Overleaf CE+

`zz-overleaf.yaml` builds `yu-i-i/overleaf-cep` (`ext-ce` branch) with MongoDB 8 (`--replSet overleaf`), Redis, and SAML support.

## Setup

1. Enable `overleaf.yaml` in `compose/compose.yaml` and `overleaf.conf` in Nginx (`proxy_pass http://overleaf:80`).
2. Run `bin/casdoor-setup.sh --overleaf-url https://overleaf.example.com` to create `app-overleaf-saml` (with `enableSamlC14n10: true`, `useEmailAsSamlNameId: true`) and export Casdoor's signing certificate to `conf/overleaf/certs/idp_cert.pem`.
3. In `.env.overleaf`, keep `OVERLEAF_SAML_EMAIL_FIELD=nameID` and `OVERLEAF_SAML_ISSUER` / `OVERLEAF_SAML_AUDIENCE` pointing to `<overleaf-url>/saml/meta`.
4. `zz-overleaf.yaml` mounts `00-buffers.conf` into `/etc/nginx/conf.d/00-buffers.conf` so Overleaf's internal Nginx accepts large OIDC/SAML cookies.
