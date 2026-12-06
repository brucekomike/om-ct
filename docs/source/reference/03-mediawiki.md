# mediawiki

## 初始化与 OIDC (`bin/mediawiki-setup.sh`)

执行 `gen-env.sh` 后生成 `mediawiki.yaml` / `mediawiki-fpm.yaml` 和 `.env.mediawiki`（包含从 `compose/.env` 继承的 `MW_SMTP_*`）。

使用 `bin/mediawiki-setup.sh` 可自动完成数据库初始化、提取 `conf/wiki/LocalSettings.php`、启用 `PluggableAuth` + `OpenIDConnect`（含 `autocreateaccount = true`）、应用权限预设并重启 `wiki`：

```bash
./bin/mediawiki-setup.sh \
  --server https://wiki.example.com \
  --preset login-edit \
  --oidc-issuer https://casdoor.example.com \
  --oidc-client-id <client-id> \
  --oidc-client-secret <client-secret>
```

支持的 `--preset`：
- `login-edit`（默认）：匿名只读，登录后可编辑。
- `anon-edit`：允许匿名读/写。
- `private`：仅 `Main Page`、`Special:UserLogin`、`Special:PluggableAuthLogin` 对未登录用户开放。

## 授予管理员权限

OIDC 用户首次登录后，可通过 `Special:UserRights` 或 CLI 授予 `sysop` 与 `bureaucrat`：

```bash
docker exec wiki php /var/www/mediawiki/maintenance/run.php createAndPromote --sysop --bureaucrat <MediaWikiUsername>
```
