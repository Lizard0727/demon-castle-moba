# 魔王城 中继服务器 (tools/relay)

One small dependency-free Node.js program (`server.js`, Node >= 18) that makes room-code play work on networks where
peer-to-peer cannot (symmetric NAT, carrier-grade NAT, mobile data, UDP-blocking firewalls). One WebSocket endpoint does:

1. **Relay** - rooms by code; game packets are forwarded host <-> clients. Used only when direct UDP fails (~8 s).
2. **Signaling** - the hole-punching address exchange (so the public PeerJS server is no longer needed).
3. **Presence** - friend codes, online status (大厅 / 组队 / 对战) and real-time room invites between mutual friends.

It stores nothing about players except, optionally (`DATA_FILE`), the SHA-256 of each friend code's random token.
Traffic: only relayed matches cost bandwidth (the host's snapshot stream, tens of KB/s per relayed client; limits `HOST_BPS` / `CLIENT_BPS`); direct matches cost nothing.

After deploying, players enter the URL in game (联机对战 -> 中继服务器 -> 保存; stored in `user://net_user.json`), or you
ship it in `assets/data/net_config.json`:

```json
"room": { "relay_url": "wss://your-relay.example.com/" }
```

Check it is up: `curl https://your-relay.example.com/health` -> `{"ok":true,...}`.

## Run locally

```sh
node tools/relay/server.js --port=8787            # ws://127.0.0.1:8787/
node tools/relay/test.js                          # protocol test (Node >= 22)
```

Options (env var / flag): `PORT` / `--port` (8787), `HOST` / `--host` (0.0.0.0), `RELAY_PATH` (only accept this
WebSocket path), `TRUST_PROXY=1` (per-IP limits use X-Forwarded-For; set it behind Fly / Render / nginx / Caddy),
`STUN_PORT` / `--stun` (also answer STUN on this UDP port; VPS only), `DATA_FILE` (persist friend-code claims),
`MAX_CONNS`, `MAX_CONNS_PER_IP`, `MAX_ROOMS`, `MAX_PEERS`, `HOST_BPS`, `CLIENT_BPS`, `MSGS_PER_SEC`, `IDLE_MS`, `QUIET=1`.

## Option A: Fly.io (always-on, pick a region near the players)

```sh
curl -L https://fly.io/install.sh | sh          # or: brew install flyctl / iwr https://fly.io/install.ps1 -useb | iex
fly auth signup                                 # or: fly auth login
cd tools/relay
# edit fly.toml: set app = "<unique-name>" and primary_region (sin = Singapore, hkg = Hong Kong, nrt = Tokyo)
fly launch --copy-config --no-deploy --name <unique-name>
fly deploy
curl https://<unique-name>.fly.dev/health
```

`relay_url` = `wss://<unique-name>.fly.dev/`. `fly.toml` keeps one machine running (`auto_stop_machines = "off"`)
because a stopped machine would drop presence and invites. Logs: `fly logs`.

## Option B: Render (free tier sleeps)

1. Push this repository to GitHub (tools/relay must be in it).
2. https://dashboard.render.com -> New -> Web Service -> connect the repository.
3. Settings: Runtime **Node**, Root Directory `tools/relay`, Build Command `true`, Start Command `node server.js`,
   Health Check Path `/health`, Environment variable `TRUST_PROXY=1` (Render sets `PORT` itself).
4. Create; `relay_url` = `wss://<service-name>.onrender.com/`.

The free instance spins down after 15 minutes without traffic and takes ~30-60 s to wake: the first room after a
pause may fall back to "直连失败" until it is awake. Use a paid instance (or Fly / a VPS) for reliable invites.

## Option C: any Linux VPS (Ubuntu / Debian), with TLS via Caddy

```sh
# on the VPS, as root
apt-get update && apt-get install -y nodejs caddy git      # Node >= 18 (Debian 12 / Ubuntu 24.04 ship it)
useradd --system --create-home dcmrelay
git clone --depth 1 <your repository URL> /opt/demon-castle   # or scp tools/relay/server.js to /opt/demon-castle/tools/relay/
cat > /etc/systemd/system/dcm-relay.service <<'EOF'
[Unit]
Description=Demon Castle relay
After=network.target
[Service]
User=dcmrelay
Environment=PORT=8787 HOST=127.0.0.1 TRUST_PROXY=1 STUN_PORT=3478 DATA_FILE=/home/dcmrelay/claims.json
ExecStart=/usr/bin/node /opt/demon-castle/tools/relay/server.js
Restart=always
[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload && systemctl enable --now dcm-relay
# TLS: point a DNS name (relay.example.com) at the VPS, then
printf 'relay.example.com {\n\treverse_proxy 127.0.0.1:8787\n}\n' > /etc/caddy/Caddyfile && systemctl reload caddy
ufw allow 80,443/tcp; ufw allow 3478/udp           # if ufw is enabled
curl https://relay.example.com/health
```

`relay_url` = `wss://relay.example.com/`. With `STUN_PORT` you may also add `"relay.example.com:3478"` to
`room.stun_servers`. Without a domain you can use `ws://<ip>:8787/` (set `HOST=0.0.0.0`, open 8787/tcp) - unencrypted,
fine for testing.

## Option D (optional): next to the GraffiBots server

If you already run the GraffiBots Node server somewhere, the relay can run on the same machine as a second process
(Option C with another port and a second Caddy / nginx site or path), without touching GraffiBots' code:

```sh
PORT=8788 HOST=127.0.0.1 TRUST_PROXY=1 node /opt/demon-castle/tools/relay/server.js
# nginx: location /dcm/ { proxy_pass http://127.0.0.1:8788/; proxy_http_version 1.1;
#        proxy_set_header Upgrade $http_upgrade; proxy_set_header Connection "upgrade"; proxy_read_timeout 120s; }
```

`relay_url` = `wss://<graffibots-host>/dcm/`. (`server.js` also exports `attach(httpServer, {path})` to mount into
another Node HTTP server, but that requires editing that server; the separate process is the safer option.)

## What is tested

`tests/integration/net_relay_test.gd` (ladder scenarios against this server, incl. +100 ms latency via
`latency_proxy.js`), `tests/integration/friends_test.gd` (friends / invites UI), `tools/netlab/nat_lab.sh` (real Linux
NAT routers in network namespaces), `node tools/relay/test.js` (protocol). **Not tested:** a deployment on the internet
(Fly / Render / VPS, TLS through their proxies) and the Dockerfile (no Docker daemon in the build sandbox).
