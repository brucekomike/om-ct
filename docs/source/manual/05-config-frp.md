# 配置 frp（可选）

frp 用于把位于 NAT 之后的服务器对外暴露。它和 nginx 有两种组合：

- **LAN**：不使用 frp，也不需要 `nginx-templates-frp/`。
- **公网 SSL**：使用 `nginx-templates-ssl/`，直接暴露或由公网基础设施终止 TLS。
- **FRP-SSL**：使用 `nginx-templates-frp/`，再生成 `conf/frp/` 配置。

切换前先阅读 {doc}`04-config-nginx`，因为旧 nginx 配置不会由生成脚本自动删除。

## 使用 FRP-SSL 模板

先准备 FRP 专用 nginx 环境：

```bash
cd conf/nginx-templates-frp
cp .env.template .env   # 仅首次使用
```

设置公共域名和站点：

```bash
MURL="example.com"

nginx_config_list=(
  "00-realip.conf"
  "wiki-fpm.conf"
  "cloud.conf"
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

`copy.sh` 会按以下顺序读取 nginx `.env`：

1. `conf/nginx-templates/.env`
2. `conf/nginx-templates-ssl/.env`
3. `conf/nginx-templates-frp/.env`

建议明确使用 FRP 模板，以免模板切换后继续读取旧域名。

脚本会把以下文件渲染到 `conf/frp/`：

- `frpc.toml`
- `frps.toml`
- `conf.d/frpc.toml`

## LAN 模式关闭 FRP

使用 LAN nginx 模板并停止 FRP 容器：

```bash
cd conf/nginx-templates
./copy.sh

cd ../../compose
docker compose stop frp-client frp-server
```

清除旧的 FRP 代理配置后再切换，避免公网入口继续指向旧站点。

## 公网 SSL 模式关闭 FRP

使用 SSL nginx 模板，并只停止相关 FRP 容器：

```bash
cd conf/nginx-templates-ssl
./copy.sh

cd ../../compose
docker compose stop frp-client frp-server
```

确保公网 DNS 和防火墙直接指向该服务器的 80/443/TCP；不要同时让 FRP server 发布相同域名。

## 切换前后的检查

每次切换只保留一个 nginx 模板目录的已生成站点：

```bash
rm -f conf/nginx/*.conf
cd conf/nginx-templates-frp
./copy.sh
cd ../frp-templates
./copy.sh
```

检查最终代理域名：

```bash
grep -R 'customDomains\|serverAddr\|serverPort' conf/frp
```

检查 nginx：

```bash
cd compose
docker compose exec nginx nginx -t
docker compose logs --tail=100 frp-client
```

FRP 代理中的 `name` 必须唯一；多个 NAT 客户端不能使用相同名称。
