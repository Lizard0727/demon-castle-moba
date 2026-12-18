# 魔王城联机中继（Cloudflare 免费版）

这是 `tools/relay/server.js` 的 Cloudflare Workers 版本，协议完全一样，游戏不用改。
朋友之间能直连时不经过这里；连不上（手机流量、运营商大内网、UDP 被挡）时游戏会自动改走中继。

## 部署（只做一次）
1. 打开 dash.cloudflare.com，用邮箱注册并登录（免费）。
2. 左边菜单点 **Workers 和 Pages**，再点 **创建**。
3. 选 **导入存储库**，连接 GitHub，选 `demon-castle-moba`。
4. 分支选 `netplay-simple`（合并后改成 `main`），根目录填 `tools/relay-cf`，其他保持默认。
5. 点 **部署**。完成后会得到一个网址，例如 `https://demon-castle-relay.你的名字.workers.dev`。
6. 把网址里的 `https://` 换成 `wss://`，填进 `assets/data/net_config.json` 的 `room.relay_url`，例如
   `"relay_url": "wss://demon-castle-relay.你的名字.workers.dev/"`。

也可以在电脑上用命令部署：`cd tools/relay-cf && npm install && npx wrangler login && npx wrangler deploy`。

## 免费额度（Workers 免费版）
- 每天 10 万次请求。中继收到的 WebSocket 消息每 20 条算 1 次，发出的不算。
- 直连的对局不占额度。全部走中继的 5 人对局，大约每天能玩 10 场。超过额度当天中继会拒绝连接，不会扣钱。
- 打开 `https://你的网址/health` 可以看到当前房间数和转发量。

## 开发和测试
- 本地运行：`npm install && npx wrangler dev --port 8799`
- 协议测试：`RELAY_URL=ws://127.0.0.1:8799/ node test_remote.cjs`（28 项）
- 游戏连线测试：`RELAY_PORT=8799 godot --headless --path . --script res://tests/integration/net_relay_test.gd`

和 Node 版的不同：所有房间和好友在线状态放在同一个 Durable Object 里（位置偏向亚太），没有内置 STUN（游戏用公共 STUN），
不按发送队列丢包。
