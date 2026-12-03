# OpenList

[OpenList](https://github.com/OpenListTeam/OpenList) is a self-hosted file list and storage aggregator with WebDAV, forked from AList. `gen-env.sh` generates `openlist.yaml`. The server listens on port `5244`, is reachable as `http://openlist:5244` on the `front_tier` network, and is published to `127.0.0.1:5244` so it can be tested at `http://localhost:5244` without nginx.

## Setup

1. Set `OPENLISTURL` in the selected SSL or FRP nginx `.env` file (default: `openlist.$MURL`).
2. Add `openlist.conf` to `nginx_config_list` in that file, then regenerate nginx sites.
3. Enable the `openlist.yaml` include in `compose.yaml` and run `docker compose up -d openlist` from the `compose` directory.
4. Visit `https://$OPENLISTURL`. A new installation has no administrator yet: the web setup form creates the `admin` account, and the password must be at least four characters.

To create the administrator without the web form, set `OPENLIST_ADMIN_PASSWORD` in the service environment; OpenList then prints the created password to the console (`docker logs openlist`). After initialization, change the password with `docker exec -it openlist ./openlist admin set NEW_PASSWORD`, reset it to a random value with `admin random`, and print the current admin token with `admin token`.

## Data and permissions

All state (the SQLite database, `config.json`, keys) lives in `/opt/openlist/data`, mounted from the `openlist_data` volume. Keep that volume when recreating the stack. Since v4.1.0 the image runs as its built-in `openlist` user (UID 1001, GID 1001) and the `PUID` and `PGID` variables no longer exist, so `openlist-data-init` owns the volume for that user before the server starts; the entrypoint exits when the directory is not writable. Only `UMASK` (default `022`, override with `OPENLIST_UMASK`) and `TZ` (default UTC) are worth setting here.

## Notes

OpenList authenticates its own users, so this site is deliberately not placed behind OAuth2 Proxy: WebDAV clients such as rclone cannot complete an OAuth sign-in. The supplied nginx sites remove the upload size limit, disable request buffering, and raise the read and send timeouts so large transfers and WebDAV writes are streamed instead of spooled on the proxy host. The Compose healthcheck polls `GET /ping`, which answers `pong` without authentication.
