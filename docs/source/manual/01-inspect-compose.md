# 查看 compose

`compose/` 目录包含所有 docker compose 相关文件：

- **`compose.yaml`**：主入口，通过 `include` 列表引入各服务的 compose 文件，按需注释即可启用/停用服务。
- **`templates/zz-*.yaml`**：各服务的 compose 模板，变量由环境变量插值。
- **`templates/.env.*.template`**：各服务的环境变量模板，其中的 `$(generate_token)` 会在生成时填入随机值。
- **`gen-env.sh`**：生成脚本，读取 `../conf/nginx-templates-ssl/.env`，把上述模板渲染为 `compose/` 下的 `*.yaml` 与 `.env.*`。已存在的文件不会被覆盖，可重复运行：

  ```bash
  cd compose
  ./gen-env.sh
  ```

- **`.env.*`**：各服务实际使用的环境变量文件，需要手动检查调整，常见的必填项：
  - `.env.nginx`：`CERTBOT_EMAIL`（证书申请）、`CERTBOT_ENABLED` / `STAGING`（建议先用 `STAGING=1` 测试）。
  - `.env.openldap`：`LDAP_INIT_ORG_DN`、`LDAP_INIT_ORG_NAME` 等组织信息（`gen-env.sh` 运行时也会提示这一点）。
  - `.env.nextcloud`：SMTP 相关配置（`SMTP_HOST`、`SMTP_PORT`、`SMTP_NAME` 等）。
  - `.env.weblate`：管理员账号与邮箱（`WEBLATE_ADMIN_NAME`、`WEBLATE_ADMIN_EMAIL` 等）。
  - 各文件的 `http(s)_proxy` / `HTTP(S)_PROXY`：按需填写。

如需在多个文件间保持相同的随机密码，请手动同步。

## 内存占用参考

在 Ubuntu 26.04 LTS（31 GiB RAM，测试机 `BK-T480`）上同时运行核心服务栈（17 个运行中容器）时的实测内存占用：

- **宿主机总内存**：31 GiB（已用约 12 GiB，可用约 18 GiB）
- **全部运行中容器合计**：约 8.64 GiB
  - `gitlab`（GitLab CE 18.9.0，含 Puma / Sidekiq / PostgreSQL / Redis / GitLab Pages）：**7.70 GiB**
  - 其余 16 个容器合计：**约 0.94 GiB**
    - `cloud` (Nextcloud FPM)：175.6 MiB，`cloud_db`：104.6 MiB
    - `backslash-worker`：141.2 MiB，`backslash-app`：86.4 MiB，`backslash-db`：54.0 MiB，`backslash-ws`：19.9 MiB，`backslash-redis`：14.2 MiB
    - `trilium`：98.8 MiB
    - `wiki_db`：98.1 MiB，`wiki` (MediaWiki FPM)：51.0 MiB
    - `dev-ct` (code-server)：88.8 MiB
    - `casdoor_db`：73.6 MiB，`casdoor`：31.7 MiB
    - `nginx`：13.6 MiB，`oauth2-proxy`：7.3 MiB，`rustpad`：1.8 MiB

如果不启用 GitLab，整套其余服务可在 2 GiB 以内内存环境中运行；启用 GitLab 时建议宿主机至少配置 16 GiB 内存。
