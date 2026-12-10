# 安装后配置

## 1. 查看已启用服务与 URL

```bash
./bin/status.sh
```

## 2. 初始化 Casdoor 组织与各应用 OIDC/SAML

在 FRP（或 SSL）环境下，`bin/casdoor-setup.sh` 会按 `conf/nginx-templates-frp/.env` → `conf/nginx-templates-ssl/.env` → `conf/nginx-templates/.env` 的顺序自动加载第一个存在的配置，并默认通过宿主机的 `http://127.0.0.1:8000` 访问 Casdoor 管理接口（无需公网暴露即可执行），自动为 `nginx_config_list` 中已启用的站点创建 OIDC/SAML 应用：

```bash
./bin/casdoor-setup.sh
```

若启用了单用户 Trilium，可追加 `-u <owner-username>`；也可以通过 `--*-url` 显式覆盖自动读取的域名。

脚本输出各应用的 `clientId` 与 `clientSecret` 后，按各应用支持情况完成对接：

- **Overleaf（SAML）**：脚本已自动导出 `conf/overleaf/certs/idp_cert.pem`，`compose/.env.overleaf` 已由 `gen-env.sh` 预设好 SAML 参数，无需额外修改。
- **oauth2-proxy（保护 `rustpad` / `dev-ct`）**：脚本会读取 `compose/.env.oauth2-proxy` 中的 `CLIENT_ID` / `CLIENT_SECRET`；在 FRP 生产环境下，确认 `.env.oauth2-proxy` 中的 `OAUTH2_PROXY_OIDC_ISSUER_URL=https://casdoor.<MURL>` 与 `OAUTH2_PROXY_REDIRECT_URL=https://oauth2.<MURL>/oauth2/callback` 使用 `https://`。
- **GitLab**：将输出的 `clientId` / `clientSecret` 填入 `compose/.env.gitlab`（并设 `GITLAB_OMNIAUTH_ENABLED=true`、`GITLAB_OIDC_ISSUER=https://casdoor.<MURL>`、`GITLAB_OIDC_REDIRECT_URI=https://gitlab.<MURL>/users/auth/openid_connect/callback`），然后重建 `gitlab.yaml`：
  ```bash
  cd compose && rm -f gitlab.yaml && ./gen-env.sh
  ```
- **Trilium**：将脚本输出的 `TRILIUM_OAUTH_*` 环境变量添加到 `compose/trilium.yaml`（或写入 `conf/trilium/config.ini`）。
- **Nextcloud**：在 Nextcloud 的 `user_oidc` 应用设置中填入输出的 `clientId`、`clientSecret` 与 `https://casdoor.<MURL>`。

## 3. 初始化 MediaWiki

```bash
./bin/mediawiki-setup.sh --server https://wiki.example.com --preset login-edit \
  --oidc-issuer https://casdoor.example.com --oidc-client-id <id> --oidc-client-secret <secret>
```

## 4. 为 OIDC 用户授予管理员权限

- **GitLab**:
  ```bash
  docker exec gitlab gitlab-rails runner "u = User.find_by_username('<username>'); u.admin = true; u.save!"
  ```
- **MediaWiki**:
  ```bash
  docker exec wiki php /var/www/mediawiki/maintenance/run.php createAndPromote --sysop --bureaucrat <MediaWikiUsername>
  ```
- **Nextcloud**:
  ```bash
  docker exec -u www-data cloud php occ user:list
  docker exec -u www-data cloud php occ group:adduser admin <user-id>
  ```
