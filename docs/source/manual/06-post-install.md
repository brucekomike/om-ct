# 安装后配置

## 1. 查看已启用服务与 URL

```bash
./bin/status.sh
```

## 2. 初始化 Casdoor 组织与各应用 OIDC/SAML

```bash
./bin/casdoor-setup.sh --org om-users --portal-url https://portal.example.com \
  --gitlab-url https://gitlab.example.com \
  --nextcloud-url https://cloud.example.com \
  --mediawiki-url https://wiki.example.com \
  --overleaf-url https://overleaf.example.com
```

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
