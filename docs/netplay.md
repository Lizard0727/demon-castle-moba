# Online play (peer-to-peer)

One player hosts, others join either by **room code** (NAT traversal, no port forwarding) or by direct `IP:port` (advanced fallback).
Transport is always ENetMultiplayerPeer (UDP, up to 10 humans, empty slots are AI); room-code mode only changes how the two UDP endpoints find each other.
There is **no relay (no TURN) and no matchmaking server of our own**. Everything has only been tested on 127.0.0.1 (see "Room-code mode: what is tested").

## Room-code mode (STUN + PeerJS signaling + UDP hole punching)

Why not WebRTC: the plan was godot-webrtc-native (GDExtension) + PeerJS like graffibots. That extension could not be obtained in the build sandbox
(GitHub release binaries are blocked there; only a source build for Linux would have been possible, no Windows/macOS binaries), so it is **not** bundled.
Instead (`src/net/room_link.gd`, `stun_client.gd`, `signaling_peerjs.gd`):

1. Both sides bind a UDP socket and ask public STUN servers (`assets/data/net_config.json` -> `room.stun_servers`, no secrets) for their public `ip:port` (RFC 5389).
   Two servers answering with different ports = symmetric NAT (warned about).
2. They exchange endpoints over the free public PeerJS signaling server (`wss://0.peerjs.com/peerjs`, WebSocket JSON `OFFER` / `ANSWER` relayed by peer id `dcm-<CODE>`).
   No game data goes through it. Room code = 5 chars from an unambiguous alphabet.
3. The host closes the STUN socket and starts its ENet server on the same port, then fires small datagrams at the client's public endpoint from the ENet socket
   (`ENetConnection.socket_send`) while the client starts ENet from the local port STUN measured. Same public IP (same LAN) uses the host's LAN address instead.
4. Everything after that (lobby, snapshots, commands) is the unchanged ENet path.

UI phases: 连接信令服务器 / 交换地址 / 打洞中 / 已连接. Timeouts show a Chinese error recommending Tailscale or IP direct.

### Limits (honest)
* Works for cone NATs (full / restricted / port-restricted) on both sides. **Symmetric NAT and carrier-grade NAT (many mobile / campus / ISP networks) usually fail**; there is no TURN relay.
* Depends on the public PeerJS server and Google/Cloudflare STUN being up; availability is not guaranteed (the URL and STUN list are in `net_config.json`).
* The room code only identifies the host on the signaling server; anyone who knows it can attempt to join (no password).
* Hairpin NAT (two players behind one router) is handled by using the LAN address, not by punching.

### Room-code mode: what is tested
`tests/integration/net_code_test.gd` runs host + client processes on localhost against a local stand-in (`tools/dev_signaling.gd`: PeerJS-protocol WebSocket stub + STUN responder).
It verifies room creation, code, wrong-code error, join by code, lobby roster sync and ping over the punched ENet link.
**Not tested:** the real public PeerJS server, real STUN servers, any real NAT (the sandbox has no access to them). Treat real-internet success as unverified.

## Design choice: host-authoritative, thin replica

* Host runs the unchanged `Arena` (all AI, combat, economy) plus a `NetHost` child node (`src/net/net_host.gd`).
* Clients run `ClientArena` (`src/net/client_arena.gd`), a subclass of `Arena`: same world, camera, HUD contract and Unit visuals, but every Unit is a
  `puppet` (`Unit._process` only updates visuals and calls `arena.puppet_tick`). No AI, waves, neutrals, fountain logic or damage run on the client.
* Gameplay code on the host is untouched apart from small hooks: `Arena.net_tap` / `AudioFx.net_tap` (mirror vfx, sfx, popups, beams, spawns, anim),
  `Unit.remote_human` (hero driven by commands instead of HeroAI), `Unit.puppet` forwards cast/learn/recall/spell, `Arena._add_unit` assigns `net_id`
  (structures + heroes get identical ids on host and client because spawn order is deterministic; later units are announced by a `spawn` event).

## Wire protocol (all on `/root/NetSession`, `src/net/net_session.gd`)

* Lobby (reliable): `c_hello`, `h_welcome`, `h_roster`, `c_set_hero`, `c_set_ready`, `c_set_slot`, chat, `h_start(config)`.
  The host builds the MatchConfig (bots get heroes/levels/spells); each client gets its own copy with only its slot `is_player`.
* Snapshots, 15 Hz (`net_config.json`), unreliable-ordered, zstd: per unit `id, x, z, rot, hp, max_hp, flags`
  (dead/stun/slow/root/silence/stealth/fear/madness/frenzy/recall/shield) plus a globals dictionary (scores, neutral timers, buffs) and per-hero detail
  (level, gold, items, skill levels and cooldowns, statuses, stats). Layout is documented in `net_snapshot.gd`.
* Events (reliable batch before each snapshot): `spawn`, `ev` (game_event), `notice`, `px` (PixelFx), `svfx` (SkillVfx), `popup`, `beam`, `sfx`, `anim`.
* Client commands (reliable): `move, attack(id), stop, cast, spell, learn, buy, sell, recall, ping, chat, surrender, auto_learn`.
  Client move/attack are detected by diffing `player.move_target/attack_target`, so Arena's input code is reused unchanged.
* Clients render positions `interp_delay` (0.12 s) behind the newest snapshot; jumps larger than `teleport_snap_dist` snap.

## Validation / anti-cheat (basic)

Token-bucket rate limit per peer, type/range checks on every field, points clamped to the map and cast distance, attack targets must be visible,
enemy and targetable, item ids looked up server-side, chat length/cooldown, bad commands counted and the peer kicked after `violations_before_kick`.
Surrender needs every human on the team to vote and 180 s elapsed. Limits: the host sends all units (map hack possible, fog of war is client-side),
the host can cheat freely, no encryption.

## Disconnects, pause, ping

A dropped human's hero is handed to AI (`disconnect_ai_level`) and announced; a dropped host ends the match for clients. Online never pauses
(the pause menu only overlays). `NetStatus` shows role, ping and "no data from host" warnings.

## Known limits

No client-side prediction (own hero lags RTT + 0.12 s); projectiles and ground zones are not mirrored (only their vfx/hit effects);
no reconnect; no mid-match join; hero pick is a simple grid in the lobby rather than the single-player draft screen; summoner spells default to flash+ignite.

## 手机端

触控模式下的操作（摇杆 / 技能拖动 / 小地图点按）最终仍设置 `player.move_target / attack_target`、调用 `cast_skill` 等，`ClientArena` 把它们转成同样的 move / attack / cast 指令，所以联机玩法与桌面一致（房间码 / IP 直连）。摇杆最多每 0.12 秒或方向变化 5 度重发一次移动指令。聊天框在软键盘弹出时会被抬高。详见 `docs/mobile.md`。

## Testing

`godot --headless --path . --script res://tests/integration/net_code_test.gd` tests room-code mode (above).
`godot --headless --path . --script res://tests/integration/net_test.gd` spawns a host and a client process on 127.0.0.1 and checks connection, lobby,
match start, movement, buy/move/learn/cast/attack/recall/chat, rejected malformed commands, kill events, disconnect -> AI.
Manual 2-player test: run the game twice, 联机对战 -> 创建房间 in one, 加入房间 `127.0.0.1` in the other, pick heroes, 准备, 开始游戏.
Screenshots: `xvfb-run -a -s "-screen 0 1280x720x24" godot --rendering-driver opengl3 --path . --script res://tests/integration/net_test.gd -- --shots=<dir>`
(evidence in `production/qa/evidence/net/`).
