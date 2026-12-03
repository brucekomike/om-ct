# 配置 nginx：LAN / SSL / FRP-SSL 三种模式

nginx 使用模板目录切换外部访问方式。切换前先停止 Compose，再重新生成配置；不要同时保留三个模式的配置。

## 模式选择

| 模式 | 模板目录 | 访问方式 | 证书 | FRP |
|---|---|---|---|---|
| LAN HTTP | `conf/nginx-templates/` | `http://<站点>.<MURL>` 或局域网地址 | 不管理 | 不需要 |
| 公网 SSL | `conf/nginx-templates-ssl/` | `https://<站点>.<域名>` | Certbot 自动申请 | 不需要 |
| FRP-SSL | `conf/nginx-templates-frp/` | `https://<站点>.<域名>` | FRP 公网入口后的 HTTPS | 需要 |

这三种模式使用相同的站点启用列表格式，但不应同时使用三个目录中的 `.env`。

## 一、LAN HTTP 模式

LAN 模式适合不经过互联网代理、只在局域网访问的情况。

```bash
cd conf/nginx-templates
cp .env.template .env   # 仅首次使用
```

编辑 `.env`：

```bash
MURL=""

nginx_config_list=(
  "wiki.conf"
  "cloud.conf"
  "gitlab.conf"
)
```

`MURL=""` 时局部站点配置通常依赖对应的本地 URL；可按需要填写局域网域名，例如 `MURL="lan.example"`，但请确认局域网 DNS 已解析这些域名。

生成配置：

```bash
./copy.sh
```

启动或重启 nginx：

```bash
cd ../../compose
docker compose up -d nginx
```

## 二、公网 SSL 模式

公网模式通过直接暴露的 80/443 端口申请和使用 Let's Encrypt 证书。

```bash
cd conf/nginx-templates-ssl
cp .env.template .env   # 仅首次使用
```

编辑 `.env`：

```bash
MURL="example.com"

nginx_config_list=(
  "00-realip.conf"
  "wiki-fpm.conf"
  "cloud.conf"
  "gitlab.conf"
)

nginx_doc_list=(
  "docs"
)
```

需要 DNS 已经指向本机公网 IP，并确保防火墙放行 80 和 443/TCP。

生成配置：

```bash
./copy.sh
```

Certbot 设置位于 `compose/.env.nginx`，首次测试可启用 staging，避免达到速率限制：

```bash
CERTBOT_ENABLED=1
STAGING=1
CERTBOT_EMAIL="admin@example.com"
```

确认成功后，再将 `STAGING=0` 并重启 nginx/certbot。

## 三、FRP-SSL 模式

FRP 模式适合服务器位于 NAT 后，通过公网 FRP server 对外提供 HTTPS。

首先在 FRP 模板中配置公网域名：

```bash
cd conf/nginx-templates-frp
cp .env.template .env   # 仅首次使用
```

编辑 `.env`：

```bash
MURL="example.com"

nginx_config_list=(
  "00-realip.conf"
  "wiki-fpm.conf"
  "cloud.conf"
)

nginx_doc_list=(
  "docs"
)
```

生成 nginx 配置：

```bash
./copy.sh
```

再生成 FRP 配置：

```bash
cd ../frp-templates
./copy.sh
```

启动相关服务：

```bash
cd ../../compose
docker compose up -d nginx frp-client
```

公网 FRP server 上通常启动 `frp-server`：

```bash
docker compose up -d frp-server
```

FRP 入口必须能转发完整的 443 端口流量。若证书在局域网 nginx 上终止，确认 FRP/Cloudflare 等代理不会重复 TLS；若证书在公网端终止，使用对应的 TLS passthrough 或 FRP HTTPS 配置，不要重复 Certbot。

## 切换模式的安全流程

切换前先备份实际配置：

```bash
cp -a conf/nginx conf/nginx.backup
cp -a conf/frp conf/frp.backup
```

清空由模板生成的 nginx 站点：

```bash
rm -f conf/nginx/*.conf
```

然后只运行一种模板目录的 `copy.sh`：

```bash
# LAN
cd conf/nginx-templates && ./copy.sh

# 公网 SSL
cd conf/nginx-templates-ssl && ./copy.sh

# FRP-SSL
cd conf/nginx-templates-frp && ./copy.sh
cd ../frp-templates && ./copy.sh
```

最后重建并检查 nginx：

```bash
cd ../../compose
docker compose up -d --force-recreate nginx
docker compose exec nginx nginx -t
docker compose logs --tail=100 nginx
```

## 切换模式时不要混用的配置

- 公网 SSL 和 FRP-SSL 都使用 HTTPS，但只保留其中一种模板生成的 `conf/nginx/*.conf`。
- 不要同时启动直接暴露的 443 和 FRP 转发的同一域名。
- 不要保留旧的 LAN `.env`、旧的 FRP 配置或旧的证书域名。
- 每次切换后重新生成所有站点，因为复制脚本不会删除之前已启用的配置。
- 切换域名或入口后，更新 OAuth、Casdoor、Nextcloud、GitLab、Backslash 等应用的公共 URL。

## 快速检查

```bash
cd conf/nginx-templates && grep MURL .env
cd ../nginx-templates-ssl && grep MURL .env
cd ../nginx-templates-frp && grep MURL .env
```

只应看到你选择的模式中包含实际域名或所需的 LAN 值。